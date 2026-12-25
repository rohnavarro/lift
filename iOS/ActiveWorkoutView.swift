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
    /// Rests that ran out by themselves, and the times one was then left waiting.
    @State private var restsEnded = 0
    @State private var nags = 0
    /// His own here: the one of the tabs is under this screen.
    @State private var life = KiloLife()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        let isStage = !showsList && !log.exercises.isEmpty
        return VStack(spacing: 0) {
            if isStage {
                warning
                WorkoutStage(
                    log: binding, page: $page, history: library.workouts, records: active.records, live: live(log),
                    movement: countedSet == nil ? active.movement : counter.movement, isResting: isResting, restsEnded: restsEnded, nags: nags,
                    isTyping: isTyping, onCount: { id in Task { await count(id, in: log) } }, onStopCounting: finishCounting,
                    onAdd: { addsExercise = true }, onFinish: { showsFinish = true })
                    .onSilk()
            } else {
                WorkoutHeader(
                    log: log, bpm: active.bpm, current: log.current(), records: active.records, isResting: isResting, nags: nags)
                list(log, binding, liveExercise: liveExercise)
            }
        }
        .background {
            if isStage { Silk(inks: Subject.training.silk).ignoresSafeArea() } else { Backdrop(subject: .training).ignoresSafeArea() }
        }
        .toolbarBackground(.clear, for: .navigationBar)
        .toolbarBackgroundVisibility(isStage ? .visible : .automatic, for: .navigationBar)
        .toolbarColorScheme(isStage ? .dark : .light, for: .navigationBar)
        .overlay { if isStage { KiloActor(life: life) } }
        .environment(life)
        .navigationTitle(log.title)
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isTyping = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isTyping = false }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: { Label("Minimize", systemImage: "chevron.down") }
            }
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(timerInterval: log.startedAt...Date.distantFuture, countsDown: false)
                        .font(.figure(.title3)).multilineTextAlignment(.center).frame(width: 110)
                        .accessibilityLabel(Text("Duration"))
                    if isStage {
                        HStack(spacing: 8) {
                            if let bpm = active.bpm {
                                Label { Text(String(bpm)) } icon: { Image(systemName: "heart.fill") }.labelStyle(.titleAndIcon)
                                    .accessibilityLabel(Text("Heart rate")).accessibilityValue(Text(String(bpm)))
                            }
                            Text("\(log.doneSets) of \(log.totalSets)")
                        }
                        .font(.caption2.weight(.semibold)).opacity(0.8)
                    }
                }
                .foregroundStyle(isStage ? .white : Color.ink)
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
            // On the stage it is the last thing the big button says.
            if !isStage {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Finish") { showsFinish = true }.disabled(log.doneSets == 0)
                }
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
            let motion: Animation? = reduceMotion || Moving.isFrozen ? nil : .spring(duration: 0.45, bounce: 0.18)
            withAnimation(motion) { isResting = end > .now }
            guard end > .now else { return }
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            withAnimation(motion) { isResting = false }
            // Back in the app long after the end, it is no news.
            guard end.timeIntervalSinceNow > -2 else { return }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            restsEnded += 1
            try? await Task.sleep(for: .seconds(30))
            if !Task.isCancelled { nags += 1 }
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
        .modifier(ShowsTypedSet())
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isResting, !isTyping, let end = log.restEndsAt {
                RestDial(log: binding, end: end)
                    // Or slivers of the sets would show under it.
                    .background(Color.screen)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    @ViewBuilder private var warning: some View {
        if let warning = sensors.warning { Text(warning).font(.footnote).foregroundStyle(Color.partial).padding(.horizontal, 16) }
    }

    private func cards(_ log: WorkoutLog, _ binding: Binding<WorkoutLog>) -> some View {
        ExerciseCards(
            log: binding, history: library.workouts, liveSet: live(log)?.set, liveReps: live(log)?.reps,
            movement: countedSet == nil ? active.movement : counter.movement,
            onCount: { id in Task { await count(id, in: log) } }, onStopCounting: finishCounting,
            records: active.records, restsEnded: restsEnded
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

/// The rest while it runs, over the list, and what can be done about it.
private struct RestDial: View {
    @Binding var log: WorkoutLog
    let end: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Ticks on whole seconds of the rest.
        TimelineView(.periodic(from: end.addingTimeInterval(-3600), by: 1)) { context in
            let left = max(0, end.timeIntervalSince(context.date))
            let second = Int(left.rounded())
            // The last ten seconds: it beats once a second.
            let beat = second <= 10 ? second : 0
            HStack(spacing: 8) {
                time(left).pulse(on: beat, to: 1.1)
                Spacer()
                buttons
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .sensoryFeedback(.impact(weight: .light), trigger: second) { _, new in (1...3).contains(new) }
        }
    }

    private func time(_ left: TimeInterval) -> some View {
        VStack(spacing: 0) {
            Text("Rest").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            Text(clock(left)).font(.poster(56))
                .contentTransition(.numericText(countsDown: true))
                .animation(reduceMotion ? nil : .snappy, value: left)
        }
        .accessibilityElement(children: .combine)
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

/// Always on screen: a segment per exercise, filled by its sets, Kilo on the current one, and the totals.
private struct WorkoutHeader: View {
    let log: WorkoutLog
    let bpm: Int?
    let current: UUID?
    let records: Set<UUID>
    let isResting: Bool
    let nags: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lifts = 0
    @State private var flips = 0
    @State private var isCheering = false
    /// What the last set added, and how many have.
    @State private var gain = 0.0
    @State private var gains = 0

    var body: some View {
        let still = reduceMotion || Moving.isFrozen
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                kilo(still: still)
                HStack(spacing: 5) {
                    ForEach(log.exercises) { exercise in
                        let done = Double(exercise.sets.count(where: \.isDone)) / Double(max(exercise.sets.count, 1))
                        Capsule().fill(Color.raised)
                            .overlay { Capsule().fill(Color.done).scaleEffect(x: done, anchor: .leading) }
                            .clipShape(.capsule)
                            .frame(height: 5)
                            .animation(still ? nil : .spring(duration: 0.5, bounce: 0.3), value: done)
                    }
                }
                .accessibilityHidden(true)
            }
            HStack {
                Text(log.volumeKg.kilograms)
                    .contentTransition(.numericText(value: log.volumeKg))
                    .animation(still ? nil : .snappy, value: log.volumeKg)
                    .pulse(on: gains, to: 1.2)
                // Beside the total, never over it.
                if !still { rising }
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
        .padding(.top, 2).padding(.bottom, 8)
        .onChange(of: [Double(log.doneSets), Double(records.count), log.volumeKg]) { old, new in
            if new[1] > old[1] {
                flips += 1
                isCheering = true
            } else if new[0] > old[0] {
                lifts += 1
            }
            if new[0] > old[0], new[2] > old[2] {
                gain = new[2] - old[2]
                gains += 1
            }
        }
        .task(id: flips) {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { isCheering = false }
        }
    }

    /// Stands on the progress line, over the exercise being done.
    @ViewBuilder private func kilo(still: Bool) -> some View {
        if let index = log.exercises.firstIndex(where: { $0.id == current }) {
            GeometryReader { line in
                let step = (line.size.width + 5) / Double(log.exercises.count)
                Mascot(mood: isCheering ? .happy : isResting ? .waiting : .normal)
                    .frame(width: 34, height: 18)
                    .kiloMove(.lift, on: lifts)
                    .kiloMove(.flip, on: flips)
                    .kiloMove(.nag, on: nags)
                    .offset(x: step * Double(index) + (step - 5) / 2 - 17)
                    .animation(still ? nil : .spring(duration: 0.5, bounce: 0.15), value: index)
            }
            .frame(height: 18)
        }
    }

    /// "+600 kg" goes up into the total and is gone.
    private var rising: some View {
        Text(verbatim: "+\(gain.kilograms)")
            .foregroundStyle(Color.done)
            .fixedSize()
            .keyframeAnimator(initialValue: (y: 0.0, opacity: 0.0), trigger: gains) { text, value in
                text.offset(y: value.y).opacity(value.opacity)
            } keyframes: { _ in
                KeyframeTrack(\.y) {
                    MoveKeyframe(26)
                    CubicKeyframe(0, duration: 0.35)
                    CubicKeyframe(0, duration: 0.55)
                }
                KeyframeTrack(\.opacity) {
                    MoveKeyframe(0)
                    LinearKeyframe(1, duration: 0.15)
                    LinearKeyframe(1, duration: 0.55)
                    LinearKeyframe(0, duration: 0.2)
                }
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

private extension View {
    /// One beat each time `trigger` changes.
    func pulse(on trigger: Int, to peak: Double) -> some View { modifier(Pulse(trigger: trigger, peak: peak)) }
}

private struct Pulse: ViewModifier {
    let trigger: Int
    let peak: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion || Moving.isFrozen {
            content
        } else {
            content.keyframeAnimator(initialValue: 1.0, trigger: trigger) { view, scale in
                view.scaleEffect(scale)
            } keyframes: { _ in
                CubicKeyframe(peak, duration: 0.12)
                CubicKeyframe(1, duration: 0.3)
            }
        }
    }
}
