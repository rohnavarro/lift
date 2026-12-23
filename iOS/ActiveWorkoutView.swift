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

    var body: some View {
        NavigationStack {
            if let log = active.log { content(log) }
        }
        .onChange(of: active.log == nil) { if active.log == nil { dismiss() } }
        .onDisappear { stopCounting() }
    }

    private func content(_ log: WorkoutLog) -> some View {
        let binding = Binding { active.log ?? log } set: { active.change(to: $0) }
        let liveExercise = live(log).flatMap { log.current(live: $0.set) }
        return VStack(spacing: 0) {
            WorkoutHeader(log: log, bpm: active.bpm)
            if showsList || log.exercises.isEmpty {
                list(log, binding, liveExercise: liveExercise)
            } else {
                pages(log, binding, liveExercise: liveExercise)
            }
        }
        // Blue while resting.
        .screen(isResting ? .sleep : .training)
        .navigationTitle(log.title)
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isTyping = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isTyping = false }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: { Label("Minimize", systemImage: "chevron.down") }
            }
            ToolbarItem(placement: .principal) {
                Text(timerInterval: log.startedAt...Date.distantFuture, countsDown: false)
                    .font(.poster(28)).multilineTextAlignment(.center).frame(width: 110)
                    .accessibilityLabel(Text("Duration"))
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
            .padding(.bottom, 32)
        }
        // So the figure, the count and the curve are all on screen.
        .onChange(of: liveExercise, initial: true) {
            if let liveExercise { withAnimation { scroll.scrollTo(liveExercise, anchor: .top) } }
        }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isResting, !isTyping, let end = log.restEndsAt {
                RestDial(log: binding, end: end, isCompact: true)
                    // Or slivers of the sets would show under it.
                    .background(Color.screen)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    /// One exercise at a time. Swiping, or the row at the bottom, goes to the others.
    private func pages(_ log: WorkoutLog, _ binding: Binding<WorkoutLog>, liveExercise: UUID?) -> some View {
        let exercises = log.exercises
        let current = log.current()
        let index = exercises.firstIndex { $0.id == page } ?? exercises.firstIndex { $0.id == current } ?? exercises.count - 1
        let shown = exercises[index].id
        return VStack(spacing: 8) {
            // The rest takes the top, where the figure was; it would take the room of the sets while a number is typed.
            if isResting, !isTyping, let end = log.restEndsAt {
                RestDial(log: binding, end: end)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
            // Lazy: only the pages on screen are built.
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(exercises) { exercise in
                        ScrollView {
                            VStack(spacing: 12) {
                                warning
                                cards(log, binding, only: exercise.id, showsHero: !isResting)
                                actions
                            }
                            .padding(.bottom, 16)
                        }
                        // Not the paging of the outer one.
                        .scrollTargetBehavior(FreeScroll())
                        .scrollDismissesKeyboard(.interactively)
                        .containerRelativeFrame(.horizontal)
                        .id(exercise.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: Binding<UUID?> { shown } set: { if let new = $0 { page = new } })
            .scrollIndicators(.hidden)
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
        if let warning = sensors.warning { Text(warning).font(.footnote).foregroundStyle(Color.partial).padding(.horizontal, 16) }
    }

    private func cards(_ log: WorkoutLog, _ binding: Binding<WorkoutLog>, only: UUID? = nil, showsHero: Bool = true) -> some View {
        ExerciseCards(
            log: binding, history: library.workouts, liveSet: live(log)?.set, liveReps: live(log)?.reps,
            movement: countedSet == nil ? active.movement : counter.movement,
            onCount: { id in Task { await count(id, in: log) } }, onStopCounting: finishCounting, only: only,
            records: active.records, showsHero: showsHero
        )
    }

    @ViewBuilder private var actions: some View {
        Button { addsExercise = true } label: { Label("Add exercise", systemImage: "plus") }
            .buttonStyle(PillButtonStyle(fills: true))
            .padding(.horizontal, 16)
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

private struct FreeScroll: ScrollTargetBehavior {
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {}
}

/// The rest while it runs, to be read from arm's length, and what can be done about it. Compact over a list.
private struct RestDial: View {
    @Binding var log: WorkoutLog
    let end: Date
    var isCompact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: log.startedAt, by: 1)) { context in
            let left = max(0, end.timeIntervalSince(context.date))
            let total = end.timeIntervalSince(log.lastSetAt ?? context.date)
            let share = total > 0 ? min(1, left / total) : 0
            if isCompact {
                HStack(spacing: 8) {
                    time(left, size: 56)
                    Spacer()
                    buttons
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ZStack {
                        arc(1).foregroundStyle(.white.opacity(0.12))
                        arc(share).foregroundStyle(Color.sky)
                        time(left, size: 92)
                    }
                    .frame(width: 236, height: 236)
                    // The arc is open at the bottom, where the buttons sit.
                    .padding(.top, 12).padding(.bottom, -40)
                    buttons
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func time(_ left: TimeInterval, size: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text("Rest").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            Text(clock(left)).font(.poster(size))
                .contentTransition(.numericText(countsDown: true))
                .animation(reduceMotion ? nil : .snappy, value: left)
        }
        .accessibilityElement(children: .combine)
    }

    private func arc(_ share: Double) -> some View {
        Circle().inset(by: 14).trim(from: 0, to: 0.75 * share)
            .stroke(style: StrokeStyle(lineWidth: 24, dash: [5, 8.5]))
            .rotationEffect(.degrees(135))
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            Button { log.restEndsAt = end.addingTimeInterval(30) } label: { Text(verbatim: "+30 s") }
                .accessibilityLabel(Text("Add 30 seconds"))
            Button("Skip") { log.restEndsAt = nil }.accessibilityLabel(Text("Skip rest"))
        }
        .buttonStyle(PillButtonStyle())
        .sensoryFeedback(.impact, trigger: end)
    }
}

/// Always on screen: a segment per exercise, filled by its sets, and the totals.
private struct WorkoutHeader: View {
    let log: WorkoutLog
    let bpm: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 5) {
                ForEach(log.exercises) { exercise in
                    let done = Double(exercise.sets.count(where: \.isDone)) / Double(max(exercise.sets.count, 1))
                    Capsule().fill(.white.opacity(0.16))
                        .overlay { Capsule().fill(Color.done).scaleEffect(x: done, anchor: .leading) }
                        .clipShape(.capsule)
                        .frame(height: 5)
                        .animation(reduceMotion ? nil : .spring, value: done)
                }
            }
            .accessibilityHidden(true)
            HStack {
                Text(log.volumeKg.kilograms)
                Spacer()
                if let bpm {
                    Label { Text(String(bpm)) } icon: { Image(systemName: "heart.fill") }
                        .accessibilityLabel(Text("Heart rate")).accessibilityValue(Text(String(bpm)))
                    Spacer()
                }
                Text("\(log.doneSets) of \(log.totalSets)")
            }
            .font(.figure(.title3))
            .contentTransition(.numericText())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}
