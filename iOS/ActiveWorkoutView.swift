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
    /// Where the last check was pressed, and the pages' place on the screen: the rest is born from there.
    @State private var checkedAt: CGPoint?
    @State private var area = CGRect.zero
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
        return VStack(spacing: 0) {
            WorkoutHeader(
                log: log, bpm: active.bpm, current: showsList ? log.current() : page ?? log.current(),
                records: active.records, isResting: isResting, nags: nags)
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
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.06, anchor: birth).combined(with: .opacity),
                        removal: .scale(scale: 1.12).combined(with: .opacity)))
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
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { area = $0 }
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

    /// The pressed check, in the unit space of the dial, which is at the top of the pages and about 250 tall.
    private var birth: UnitPoint {
        guard let checkedAt, area.width > 0 else { return .center }
        return UnitPoint(x: (checkedAt.x - area.minX) / area.width, y: (checkedAt.y - area.minY) / 250)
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
            records: active.records, showsHero: showsHero, restsEnded: restsEnded, onCheck: { checkedAt = $0 }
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
        // Ticks on whole seconds of the rest.
        TimelineView(.periodic(from: end.addingTimeInterval(-3600), by: 1)) { context in
            let left = max(0, end.timeIntervalSince(context.date))
            let total = end.timeIntervalSince(log.lastSetAt ?? context.date)
            let share = total > 0 ? min(1, left / total) : 0
            let second = Int(left.rounded())
            // The last ten seconds: the ticks light up and it beats once a second.
            let beat = second <= 10 ? second : 0
            Group { if isCompact {
                HStack(spacing: 8) {
                    time(left, size: 56).pulse(on: beat, to: 1.1)
                    Spacer()
                    buttons
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ZStack {
                        arc(1).foregroundStyle(.white.opacity(beat > 0 ? 0.24 : 0.12))
                        arc(share).foregroundStyle(beat > 0 ? Color.white : .sky)
                        time(left, size: 92)
                    }
                    .pulse(on: beat, to: 1.07)
                    .frame(width: 236, height: 236)
                    // The arc is open at the bottom, where the buttons sit.
                    .padding(.top, 12).padding(.bottom, -40)
                    buttons
                }
                .frame(maxWidth: .infinity)
            } }
            .sensoryFeedback(.impact(weight: .light), trigger: second) { _, new in (1...3).contains(new) }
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
                        Capsule().fill(.white.opacity(0.16))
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
                    .overlay(alignment: .trailing) { if !still { rising } }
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
            // Just past the total, never over it.
            .alignmentGuide(.trailing) { $0[.leading] - 10 }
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
