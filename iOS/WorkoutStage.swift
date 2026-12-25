import Core
import SwiftUI

/// The workout in progress, an exercise at a time: Kilo is the bar and gains a plate for each set done, the number in dots is
/// the reps or the rest, and every set of the exercise is on the card, with the one to do now open.
struct WorkoutStage: View {
    @Binding var log: WorkoutLog
    /// The exercise on screen.
    @Binding var page: UUID?
    let history: [CompletedWorkout]
    let records: Set<UUID>
    /// The set being counted, and the reps so far.
    let live: (set: UUID, reps: Int)?
    let movement: SetDetector.Movement?
    let isResting: Bool
    /// Rests that ran out by themselves, and the times one was then left waiting.
    let restsEnded: Int
    let nags: Int
    let isTyping: Bool
    let onCount: (UUID) -> Void
    let onStopCounting: () -> Void
    let onAdd: () -> Void
    let onFinish: () -> Void

    @Environment(KiloLife.self) private var life
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The row the user opened, over the next one to do.
    @State private var picked: UUID?
    /// Done, but Kilo is still in the air: it looks done when he lands on it.
    @State private var stamping: UUID?
    @State private var stamps = 0
    @State private var followers: [UUID] = []
    @State private var replaced: UUID?
    @State private var evolving: UUID?

    private var still: Bool { reduceMotion || Moving.isFrozen }

    private var exercise: LoggedExercise {
        log.exercises.first { $0.id == page } ?? log.exercises.first { $0.id == log.current() } ?? log.exercises[log.exercises.count - 1]
    }

    /// The set whose numbers are open: the one tapped, or the next to do.
    private var opened: LoggedSet? {
        guard stamping == nil else { return nil }
        return exercise.sets.first { $0.id == picked } ?? exercise.sets.first { !$0.isDone }
    }

    var body: some View {
        let exercise = exercise
        let isLive = exercise.sets.contains { $0.id == live?.set }
        VStack(spacing: 10) {
            // While a number is typed the keyboard takes their room.
            if !isTyping {
                strip(exercise)
                bar(exercise)
                now(exercise, isLive: isLive)
            }
            sets(exercise)
            mainButton(exercise)
        }
        .padding(.horizontal, 12).padding(.bottom, 4)
        .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: stamps)
        .sensoryFeedback(.success, trigger: records.count) { $1 > $0 }
        .modifier(ExerciseSheets(log: $log, replaced: $replaced, evolving: $evolving))
        // Kept even when nothing was chosen, so finishing an exercise does not change the screen by itself.
        .onChange(of: exercise.id, initial: true) {
            page = exercise.id
            picked = nil
            life.hop()
        }
        // A set being counted is always on screen.
        .onChange(of: live?.set, initial: true) {
            if let set = live?.set, let id = log.current(live: set) { page = id }
        }
        // On to the next one after the last set. A sensor's count stays until the user has seen it.
        .onChange(of: log.exercises.filter(\.isSettled).map(\.id)) { old, new in
            guard !isTyping, let page, new.contains(page), !old.contains(page) else { return }
            Task {
                // Long enough to see him stamp it.
                if !still { try? await Task.sleep(for: .seconds(1.6)) }
                guard self.page == page, let next = log.current() else { return }
                withAnimation(still ? nil : .snappy) { self.page = next }
            }
        }
        .onChange(of: records) { old, new in
            guard new.count > old.count else { return }
            life.feel(.happy, for: 2)
            life.say(String(localized: "A record. Noted."))
        }
        .onChange(of: restsEnded) {
            life.feel(.surprised, for: 0.8)
            life.hop()
            life.say(String(localized: "Let's go."))
        }
        .onChange(of: nags) {
            life.feel(.angry, for: 2)
            life.hop()
            life.say(String(localized: "The rest is over."))
        }
    }

    // MARK: The exercises

    private func strip(_ current: LoggedExercise) -> some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(log.exercises) { exercise in
                        let isOn = exercise.id == current.id
                        let done = exercise.sets.count(where: \.isDone)
                        Button { withAnimation(still ? nil : .snappy) { page = exercise.id } } label: {
                            Group {
                                if FigureView.has(exercise.name) {
                                    FigureView(exercise.name, size: .small, moves: false).frame(width: 60, height: 45)
                                } else {
                                    Text(verbatim: String(exercise.name.prefix(1))).font(.poster(26))
                                }
                            }
                            .frame(width: 54, height: 54)
                            .onPaper()
                            .background(.white)
                            .clipShape(.circle)
                            .opacity(isOn ? 1 : 0.55)
                            .overlay { if isOn { Circle().strokeBorder(Color.ink, lineWidth: 3).padding(-2) } }
                            .overlay(alignment: .bottomTrailing) {
                                if done > 0 {
                                    Group {
                                        if exercise.isDone { Image(systemName: "checkmark") } else { Text(verbatim: String(done)) }
                                    }
                                    .font(.caption2.weight(.bold)).foregroundStyle(.white)
                                    .frame(width: 20, height: 20).background(Color.ink, in: .circle)
                                }
                            }
                        }
                        .accessibilityLabel(Text(exercise.name))
                        .accessibilityValue(Text("\(done) of \(exercise.sets.count)"))
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                        .id(exercise.id)
                    }
                    Button(action: onAdd) {
                        Image(systemName: "plus").font(.headline).frame(width: 54, height: 54).background(.white.opacity(0.16), in: .circle)
                    }
                    .accessibilityLabel(Text("Add exercise"))
                }
                .buttonStyle(.plain)
                .padding(.vertical, 4).padding(.horizontal, 4)
            }
            .scrollIndicators(.hidden)
            .onChange(of: current.id, initial: true) { withAnimation(still ? nil : .snappy) { scroll.scrollTo(current.id) } }
        }
    }

    /// Kilo with the plates of the sets already done, the same on both sides.
    private func bar(_ exercise: LoggedExercise) -> some View {
        let done = exercise.sets.count { $0.isDone && $0.id != stamping }
        return ZStack {
            Capsule().fill(.white.opacity(0.85)).frame(height: 6)
            HStack(spacing: 4) {
                plates(done, from: -160)
                KiloSpot(
                    id: "bar", width: 104, mood: isResting ? .sleepy : .normal, lineEdge: .top,
                    lines: [String(localized: "Focus on the set."), String(localized: "Less talking, more lifting.")])
                plates(done, from: 160)
            }
        }
        .frame(height: 74)
        .animation(still ? nil : .spring(duration: 0.5, bounce: 0.35), value: done)
        .zIndex(1)
    }

    private func plates(_ done: Int, from side: Double) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<min(done, 8), id: \.self) { index in
                // The first one is next to him on either side.
                let place = side > 0 ? index : min(done, 8) - 1 - index
                Capsule().fill(place.isMultiple(of: 2) ? Color.white : Color(hex: 0xC3A9FF))
                    .frame(width: 9, height: 74 - 8 * Double(place / 2))
            }
            .transition(.offset(x: side).combined(with: .opacity))
        }
        .accessibilityHidden(true)
    }

    // MARK: Now

    private func now(_ exercise: LoggedExercise, isLive: Bool) -> some View {
        let set = isLive ? exercise.sets.first { $0.id == live?.set } : opened
        return HStack(spacing: 12) {
            if FigureView.has(exercise.name) {
                Button { evolving = exercise.id } label: {
                    FigureView(exercise.name, size: .large, isFar: isLive ? movement?.isFar : nil)
                        .id(exercise.id)
                        .frame(width: 172, height: 140)
                        .onPaper()
                        .background(.white)
                        .clipShape(.rect(cornerRadius: 30))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("See progress"))
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 0) {
                    Text(exercise.name).font(.poster(26)).lineLimit(2).minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                    ExerciseMenu(log: $log, id: exercise.id, inWorkout: true, replaced: $replaced, evolving: $evolving)
                }
                Spacer(minLength: 0)
                if isResting, let end = log.restEndsAt {
                    TimelineView(.periodic(from: end.addingTimeInterval(-3600), by: 1)) { context in
                        let left = max(0, end.timeIntervalSince(context.date))
                        let second = Int(left.rounded())
                        Dots("\(second / 60):" + String(format: "%02d", second % 60), size: 7)
                            .sensoryFeedback(.impact(weight: .light), trigger: second) { (1...3).contains($1) }
                    }
                    Text("Rest")
                } else if let set {
                    Dots(String(isLive ? live?.reps ?? 0 : set.reps ?? 0), size: 8.5)
                    if isLive {
                        Text("of \(set.reps ?? 0), with \((set.weightKg ?? 0).kilograms)")
                    } else {
                        Text("reps, with \((set.weightKg ?? 0).kilograms)")
                    }
                } else {
                    Image(systemName: "checkmark").font(.system(size: 48, weight: .black))
                }
            }
            .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(height: 140)
    }

    // MARK: The sets

    private func sets(_ exercise: LoggedExercise) -> some View {
        let last = history.lastTime(exercise)?.sets ?? []
        return ScrollView {
            VStack(spacing: 2) {
                ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { index, set in
                    row(index, set, exercise, previous: exercise.previous(index, in: last)).id(set.id)
                }
                HStack(spacing: 0) {
                    Button {
                        if let i = log.exercises.firstIndex(where: { $0.id == exercise.id }) { log.exercises[i].addSet() }
                        life.feel(.happy)
                        life.say(String(localized: "One more? I like it."))
                    } label: { Label("Set", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 48).contentShape(.rect) }
                        .accessibilityLabel(Text("Add set"))
                    if exercise.placement != .wrist, live == nil, let next = exercise.sets.first(where: { !$0.isDone }) {
                        Button { onCount(next.id) } label: {
                            Label("Count here", systemImage: "iphone.radiowaves.left.and.right").frame(maxWidth: .infinity, minHeight: 48).contentShape(.rect)
                        }
                    }
                }
                .buttonStyle(.plain)
                .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(6)
            .animation(still ? nil : .spring(duration: 0.35, bounce: 0.15), value: opened?.id)
            .animation(still ? nil : .spring(duration: 0.35, bounce: 0.15), value: stamping)
            .onTapGesture { closeKeyboard() }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .modifier(ShowsTypedSet())
        .background(Color.card, in: .rect(cornerRadius: 32))
        .clipShape(.rect(cornerRadius: 32))
        // Last, so the card itself is paper too.
        .onPaper()
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private func row(_ index: Int, _ set: LoggedSet, _ exercise: LoggedExercise, previous: CompletedSet?) -> some View {
        let isDone = set.isDone && set.id != stamping
        let isOpen = opened?.id == set.id
        let full = set.ranges == nil ? nil : exercise.fullRange(history: history)
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                SetTypeMenu(log: $log, exercise: exercise.id, set: set, number: index + 1)
                if !isOpen || isDone {
                    Text(verbatim: "\((set.weightKg ?? 0).formatted()) × \(set.reps.map(String.init) ?? "–")").font(.poster(26)).fixedSize()
                }
                Spacer(minLength: 0)
                if isDone {
                    if records.contains(set.id) {
                        Text("Record").font(.caption.weight(.bold)).foregroundStyle(Color.ink)
                            .padding(.horizontal, 9).padding(.vertical, 4).background(Color.record, in: .capsule)
                            .transition(.scale.combined(with: .opacity))
                    }
                    if let ranges = set.ranges.flatMap({ RepRange.fitted($0, to: set.reps ?? 0) }), let full {
                        RepBars(sizes: ranges.map { $0.share(of: full).out }, short: RepRange.short, barColor: .white).frame(maxWidth: 90)
                    }
                } else if set.id == live?.set {
                    if exercise.placement == .wrist { Text("The watch is counting") } else { Text("This iPhone is counting") }
                } else if let previous {
                    Text("last time \((previous.weightKg ?? 0).formatted()) × \(previous.reps)")
                }
                Button { set.isDone ? log.setDone(set.id, false) : check(set) } label: {
                    Image(systemName: "checkmark").font(.footnote.weight(.black))
                        .foregroundStyle(isDone ? Color.done : .clear)
                        .frame(width: 32, height: 32)
                        .background { if isDone { Circle().fill(.white) } else { Circle().strokeBorder(Color.primary.opacity(0.18), lineWidth: 2) } }
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .kiloTarget(set.id.uuidString, life)
                .disabled((set.reps ?? 0) == 0)
                .accessibilityLabel(Text("Set \(index + 1) done"))
                .accessibilityAddTraits(set.isDone ? .isSelected : [])
                // The checkmark symbol says it is selected by itself.
                .accessibilityRemoveTraits(set.isDone ? [] : .isSelected)
            }
            .font(.footnote).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(isDone ? Color.white : .secondary)
            .contentShape(.rect)
            .onTapGesture {
                closeKeyboard()
                picked = picked == set.id ? nil : set.id
            }
            if set.id == live?.set, let movement {
                MovementChart(movement: movement, isLive: true)
            } else if isOpen {
                HStack(spacing: 8) {
                    stepper(
                        "kg", field: "Weight in kg, set \(index + 1)", less: "Less weight", more: "More weight", value: weight(set), allowsDecimals: true,
                        onFocus: { followers = exercise.followers(of: set.id) },
                        step: { change(set, up: $0, previous: previous) })
                    stepper(
                        String(localized: "reps"), field: "Reps, set \(index + 1)", less: "Fewer reps", more: "More reps", value: reps(set),
                        allowsDecimals: false, onFocus: {},
                        step: { up in reps(set).wrappedValue = Double(max(1, (set.reps ?? 0) + (up ? 1 : -1))) })
                }
                if isDone, let count = set.reps { RepQuality(reps: count, ranges: set.ranges, full: full).frame(maxWidth: .infinity, alignment: .leading) }
            }
            if isDone, set.counted != nil {
                CountedCheck(log: $log, set: set, index: index, exercise: exercise, history: history)
            }
        }
        .padding(.leading, 8).padding(.trailing, 4).padding(.vertical, 2)
        .padding(.bottom, isOpen ? 8 : 0)
        .environment(\.colorScheme, isDone ? .dark : .light)
        .foregroundStyle(isDone ? Color.white : .ink)
        .background {
            RoundedRectangle(cornerRadius: 26).fill(isDone ? Color(Palette.accent) : isOpen ? .raised.opacity(0.6) : .clear)
                .environment(\.colorScheme, .light)
        }
    }

    private func stepper(
        _ unit: String, field: LocalizedStringKey, less: LocalizedStringKey, more: LocalizedStringKey, value: Binding<Double?>, allowsDecimals: Bool,
        onFocus: @escaping () -> Void, step: @escaping (Bool) -> Void
    ) -> some View {
        HStack(spacing: 0) {
            Button { step(false) } label: { Image(systemName: "minus").frame(width: 40, height: 44).contentShape(.rect) }
                .accessibilityLabel(Text(less))
            VStack(spacing: -4) {
                NumberField(title: field, value: value, allowsDecimals: allowsDecimals, isBare: true, onFocus: onFocus)
                Text(verbatim: unit).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            Button { step(true) } label: { Image(systemName: "plus").frame(width: 40, height: 44).contentShape(.rect) }
                .accessibilityLabel(Text(more))
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .font(.headline)
        .foregroundStyle(Color.ink)
        .padding(.vertical, 4)
        .background(.white, in: .capsule)
        .environment(\.colorScheme, .light)
    }

    // MARK: Changes

    private func weight(_ set: LoggedSet) -> Binding<Double?> {
        Binding { log.set(set.id)?.weightKg } set: { new in
            for e in log.exercises.indices {
                for s in log.exercises[e].sets.indices where log.exercises[e].sets[s].id == set.id || followers.contains(log.exercises[e].sets[s].id) {
                    log.exercises[e].sets[s].weightKg = new
                }
            }
        }
    }

    private func reps(_ set: LoggedSet) -> Binding<Double?> {
        Binding { log.set(set.id)?.repsValue } set: { new in
            for e in log.exercises.indices {
                if let s = log.exercises[e].sets.firstIndex(where: { $0.id == set.id }) { log.exercises[e].sets[s].repsValue = new }
            }
        }
    }

    /// A plate of 1.25 on each side, or a kilo where that would be too much.
    private func change(_ set: LoggedSet, up: Bool, previous: CompletedSet?) {
        let old = set.weightKg ?? 0
        let step = (up ? old < 10 : old <= 10) ? 1 : 2.5
        let new = max(0, old + (up ? step : -step))
        log.setWeight(set.id, to: new)
        if up, let before = previous?.weightKg, new > before, old <= before {
            life.feel(.pushing)
            life.say(String(localized: "More than last time. Good."))
        } else if !up {
            life.say(String(localized: "That's fine. Technique first."))
        }
    }

    /// Saved at once; what waits for Kilo to land is only how it looks.
    private func check(_ set: LoggedSet) {
        closeKeyboard()
        guard (set.reps ?? 0) > 0 else { return }
        picked = nil
        if !still, !isTyping, !life.isAway {
            stamping = set.id
            // He may be picked up on the way.
            Task {
                try? await Task.sleep(for: .seconds(1))
                if stamping == set.id { stamping = nil }
            }
            life.feel(.pushing, for: 0.5)
            life.visit(set.id.uuidString, width: 74, stay: 0.5) {
                stamping = nil
                stamps += 1
                life.feel(.happy)
                if !records.contains(set.id) {
                    life.say([String(localized: "Stamped."), String(localized: "That was heavy."), String(localized: "Clean one.")][stamps % 3], for: 1.2)
                }
            }
        } else {
            stamps += 1
        }
        log.setDone(set.id, true)
    }

    private func closeKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    // MARK: The one button

    @ViewBuilder private func mainButton(_ exercise: LoggedExercise) -> some View {
        HStack(spacing: 8) {
            if isResting, let end = log.restEndsAt {
                Button { log.restEndsAt = end.addingTimeInterval(30) } label: {
                    Text(verbatim: "+30 s").font(.headline).padding(.horizontal, 22).frame(height: 60).background(.white.opacity(0.18), in: .capsule)
                }
                .accessibilityLabel(Text("Add 30 seconds"))
                big("Skip rest") { log.restEndsAt = nil }
            } else if let set = live?.set, log.set(set) != nil, log.exercises.first(where: { $0.sets.contains { $0.id == set } })?.placement != .wrist {
                big("Done", action: onStopCounting)
            } else if log.upcoming.isEmpty, picked == nil {
                big("Finish", action: onFinish)
            } else if let opened, !opened.isDone {
                big("Set done") { check(opened) }.disabled((opened.reps ?? 0) == 0)
            } else if picked != nil {
                big("Close") {
                    closeKeyboard()
                    picked = nil
                }
            } else {
                big("Next exercise") { withAnimation(still ? nil : .snappy) { page = log.current() } }
            }
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact, trigger: log.restEndsAt)
    }

    private func big(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 60).background(Color.ink, in: .capsule)
        }
    }
}

private extension WorkoutLog {
    func set(_ id: UUID) -> LoggedSet? { exercises.lazy.flatMap(\.sets).first { $0.id == id } }
}
