import Core
import SwiftUI

struct ActiveWorkoutView: View {
    @Environment(Library.self) private var library
    @Environment(ActiveWorkout.self) private var active
    @Environment(LiveCounter.self) private var counter
    @Environment(Sensors.self) private var sensors
    @Environment(\.dismiss) private var dismiss
    @State private var addsExercise = false
    @State private var showsFinish = false
    /// The set this iPhone is counting, strapped to the machine or in the pocket.
    @State private var countedSet: UUID?
    /// The whole workout in one list, instead of one exercise at a time.
    @AppStorage("workoutShowsList") private var showsList = false
    /// The exercise on screen, when there is only one.
    @State private var page: UUID?
    @State private var isTyping = false
    @State private var isResting = false
    /// The records before this workout, read once: nothing older changes while it runs.
    @State private var book = RecordBook()

    var body: some View {
        NavigationStack {
            if let log = active.log { content(log) }
        }
        .onAppear { book = library.recordBook }
        .onChange(of: active.log == nil) { if active.log == nil { dismiss() } }
        .onDisappear { stopCounting() }
    }

    private func content(_ log: WorkoutLog) -> some View {
        let binding = Binding { active.log ?? log } set: { active.change(to: $0) }
        let liveExercise = live(log).flatMap { log.current(live: $0.set) }
        return Group {
            if showsList || log.exercises.isEmpty {
                list(log, binding, liveExercise: liveExercise)
            } else {
                pages(log, binding, liveExercise: liveExercise)
            }
        }
        .screen()
        .navigationTitle(log.title)
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isTyping = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isTyping = false }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: { Label("Minimize", systemImage: "chevron.down") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showsList.toggle(); page = nil } label: {
                    if showsList {
                        Label("One exercise at a time", systemImage: "rectangle.portrait")
                    } else {
                        Label("All exercises", systemImage: "list.bullet")
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Finish") { showsFinish = true }.disabled(log.doneSets == 0)
            }
        }
        .navigationDestination(isPresented: $showsFinish) { FinishView(log: log) }
        .sheet(isPresented: $addsExercise) {
            ExercisePicker {
                let new = LoggedExercise($0, history: library.workouts)
                binding.wrappedValue.exercises.append(new)
                page = new.id
            }
        }
        // Restarted whenever the end of the rest changes.
        .task(id: log.restEndsAt) {
            let end = log.restEndsAt ?? .distantPast
            withAnimation { isResting = end > .now }
            guard end > .now else { return }
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            withAnimation { isResting = false }
            // Back in the app long after the end, it is no news.
            if end.timeIntervalSinceNow > -2 { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        }
    }

    private func list(_ log: WorkoutLog, _ binding: Binding<WorkoutLog>, liveExercise: UUID?) -> some View {
        ScrollViewReader { scroll in ScrollView {
            VStack(spacing: 12) {
                warning
                if log.exercises.isEmpty {
                    Text("Add the first exercise to start logging.").foregroundStyle(.secondary).padding(.vertical, 32)
                }
                cards(log, binding)
                actions
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 32)
        }
        // So the figure, the count and the curve are all on screen.
        .onChange(of: liveExercise, initial: true) {
            if let liveExercise { withAnimation { scroll.scrollTo(liveExercise, anchor: .top) } }
        }
        }
        .scrollDismissesKeyboard(.interactively)
        // Opaque here, where the cards scroll under it.
        .safeAreaInset(edge: .top, spacing: 8) { WorkoutStats(log: log, bpm: active.bpm).background(Color.screen) }
        .safeAreaInset(edge: .bottom, spacing: 0) { rest(binding) }
    }

    /// One exercise at a time. Swiping, or the row at the bottom, goes to the others.
    private func pages(_ log: WorkoutLog, _ binding: Binding<WorkoutLog>, liveExercise: UUID?) -> some View {
        let exercises = log.exercises
        let current = log.current()
        let index = exercises.firstIndex { $0.id == page } ?? exercises.firstIndex { $0.id == current } ?? exercises.count - 1
        let shown = exercises[index].id
        return VStack(spacing: 8) {
            WorkoutStats(log: log, bpm: active.bpm)
            TabView(selection: Binding { shown } set: { page = $0 }) {
                ForEach(exercises) { exercise in
                    ScrollView {
                        VStack(spacing: 12) {
                            warning
                            cards(log, binding, only: exercise.id)
                            actions
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 16)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .tag(exercise.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            rest(binding)
            // It would take the room of the sets while a number is typed.
            if !isTyping { pager(exercises, at: index) }
        }
        // Kept even when nothing was swiped, so finishing an exercise does not change the screen by itself.
        .onChange(of: shown, initial: true) {
            if !exercises.contains(where: { $0.id == page }) { page = shown }
        }
        // A set being counted is always on screen.
        .onChange(of: liveExercise, initial: true) {
            if let liveExercise { withAnimation { page = liveExercise } }
        }
        // On to the next one after the last set. A sensor's count stays until the user has seen it.
        .onChange(of: exercises.filter(\.isSettled).map(\.id)) { old, new in
            guard !isTyping, let page, new.contains(page), !old.contains(page), let next = active.log?.current() else { return }
            withAnimation { self.page = next }
        }
    }

    /// It would take the room of the sets while a number is typed.
    @ViewBuilder private func rest(_ log: Binding<WorkoutLog>) -> some View {
        if isResting, !isTyping, let end = log.wrappedValue.restEndsAt {
            RestBar(log: log, end: end).padding(.horizontal, 12).padding(.bottom, 8)
                // In the list, a sliver of a button under the bar would show, and take the tap.
                .background(Color.screen)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func pager(_ exercises: [LoggedExercise], at index: Int) -> some View {
        HStack(spacing: 8) {
            if index > 0 {
                Button { withAnimation { page = exercises[index - 1].id } } label: {
                    Label("Previous exercise", systemImage: "chevron.left").labelStyle(.iconOnly)
                }
                .buttonStyle(PillButtonStyle())
            }
            if index + 1 < exercises.count {
                Button { withAnimation { page = exercises[index + 1].id } } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("Next").font(.footnote).opacity(0.7)
                            Text(exercises[index + 1].name)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                }
                .buttonStyle(PillButtonStyle(isPrimary: exercises[index].isDone, fills: true))
            } else {
                Spacer()
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    @ViewBuilder private var warning: some View {
        if let warning = sensors.warning { Text(warning).font(.footnote).foregroundStyle(Color.partial) }
    }

    private func cards(_ log: WorkoutLog, _ binding: Binding<WorkoutLog>, only: UUID? = nil) -> some View {
        ExerciseCards(
            log: binding, history: library.workouts, liveSet: live(log)?.set, liveReps: live(log)?.reps,
            movement: countedSet == nil ? active.movement : counter.movement,
            onCount: { id in Task { await count(id, in: log) } }, onStopCounting: finishCounting, only: only,
            records: book.recordSets(in: log)
        )
    }

    @ViewBuilder private var actions: some View {
        Button { addsExercise = true } label: { Label("Add exercise", systemImage: "plus") }
            .buttonStyle(PillButtonStyle(fills: true))
        DiscardButton { active.discard() }.padding(.top, 12)
    }

    private func live(_ log: WorkoutLog) -> (set: UUID, reps: Int)? {
        if let countedSet {
            if case .counting(let reps) = counter.phase { return (countedSet, reps) }
            return (countedSet, 0)
        }
        guard let reps = active.liveReps, let next = log.upcoming.first else { return nil }
        return (next.id, reps)
    }

    private func count(_ id: UUID, in log: WorkoutLog) async {
        guard countedSet == nil, let set = log.upcoming.first(where: { $0.id == id }) else { return }
        countedSet = id
        counter.onPhase = { if case .done(let reps) = $0 { counted(reps) } }
        await counter.start(library.payload.parameters(for: set.pattern))
        if counter.phase == .off { countedSet = nil }
    }

    private func finishCounting() {
        if let reps = counter.finishSet() { counted(reps) } else { stopCounting() }
    }

    private func counted(_ reps: Int) {
        guard let id = countedSet, var log = active.log else { return }
        let sizes = counter.sizes, ranges = counter.ranges
        stopCounting()
        if let set = log.upcoming.first(where: { $0.id == id }) {
            library.keep(counter.takeRecording(
                name: set.exercise, pattern: set.pattern, placement: set.placement, reps: reps, setID: id))
        }
        log.apply(SetResult(setID: id, reps: reps, sizes: sizes, ranges: ranges))
        active.change(to: log)
    }

    private func stopCounting() {
        guard countedSet != nil else { return }
        countedSet = nil
        counter.onPhase = nil
        counter.stop()
        Task { await sensors.endWorkout(save: false) }
    }
}

/// Each page has its own, so one button asks. On the button: iOS 26 draws the dialog as a balloon pointing at the view that carries it.
private struct DiscardButton: View {
    let discard: () -> Void
    @State private var confirms = false

    var body: some View {
        Button("Discard workout", role: .destructive) { confirms = true }
            .confirmationDialog("Discard this workout?", isPresented: $confirms, titleVisibility: .visible) {
                Button("Discard workout", role: .destructive, action: discard)
            }
    }
}

/// The rest while it runs, to be read from arm's length, and what can be done about it.
private struct RestBar: View {
    @Binding var log: WorkoutLog
    let end: Date

    var body: some View {
        TimelineView(.periodic(from: log.startedAt, by: 1)) { context in
            let left = max(0, end.timeIntervalSince(context.date))
            let total = end.timeIntervalSince(log.lastSetAt ?? context.date)
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Rest").font(.footnote).foregroundStyle(.secondary)
                        Text(clock(left)).font(.figure(.largeTitle)).monospacedDigit().foregroundStyle(Color.sky)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer()
                    Button { log.restEndsAt = end.addingTimeInterval(30) } label: { Text(verbatim: "+30 s") }
                        .accessibilityLabel(Text("Add 30 seconds"))
                    Button("Skip") { log.restEndsAt = nil }.accessibilityLabel(Text("Skip rest"))
                }
                .buttonStyle(PillButtonStyle())
                Capsule().fill(.white.opacity(0.17)).frame(height: 4)
                    .overlay {
                        Capsule().fill(Color.sky).scaleEffect(x: total > 0 ? min(1, left / total) : 0, anchor: .leading)
                    }
                    .clipShape(.capsule)
            }
        }
        .card()
    }
}

/// Always on screen.
private struct WorkoutStats: View {
    let log: WorkoutLog
    let bpm: Int?

    var body: some View {
        TimelineView(.periodic(from: log.startedAt, by: 1)) { context in
            Stats(alignment: .top) {
                Stat(title: "Duration", value: Text(clock(context.date.timeIntervalSince(log.startedAt))))
                Stat(title: "Volume", value: Text(log.volumeKg.kilograms))
                Stat(title: "Sets", value: Text("\(log.doneSets) of \(log.totalSets)"))
                if let bpm { Stat(title: "Heart rate", value: Text(String(bpm))) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}
