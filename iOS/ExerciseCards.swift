import Core
import SwiftUI

/// The table of every exercise: in a workout, or in a routine being edited.
struct ExerciseCards: View {
    @Binding var log: WorkoutLog
    /// nil in a routine, which has nothing to compare or check.
    var history: [CompletedWorkout]?
    var liveSet: UUID?
    var liveReps: Int?
    var movement: SetDetector.Movement?
    var onCount: (UUID) -> Void = { _ in }
    var onStopCounting: () -> Void = {}
    /// The sets that beat everything before them.
    var records: Set<UUID> = []
    /// Grows when a rest runs out by itself: the set to do now lights up.
    var restsEnded = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var replaced: UUID?
    /// Whose progress is open.
    @State private var evolving: UUID?
    /// The sets that take the load being typed. Chosen when the field opens: halfway through a number it may equal another set's.
    @State private var followers: [UUID] = []
    @Environment(\.showSet) private var showSet
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Only for the two-line row: the header and the rows share it.
    @ScaledMetric private var setWidth = 40.0

    var body: some View {
        ForEach(log.exercises) { exercise in
            // The id is for scrolling to it. Looked up by id: a text field can still write after its row is gone.
            card(Binding {
                log.exercises.first { $0.id == exercise.id } ?? exercise
            } set: { new in
                if let i = log.exercises.firstIndex(where: { $0.id == exercise.id }) { log.exercises[i] = new }
            })
            .id(exercise.id)
        }
        .modifier(ExerciseSheets(log: $log, replaced: $replaced, evolving: $evolving))
    }

    private func card(_ exercise: Binding<LoggedExercise>) -> some View {
        let value = exercise.wrappedValue
        let last = history?.lastTime(value)?.sets ?? []
        let isCurrent = history != nil && FigureView.has(value.name) && value.id == log.current(live: liveSet)
        let next = history == nil ? nil : log.upcoming.first?.id
        return VStack(alignment: .leading, spacing: 8) {
            if isCurrent {
                ExerciseHero(exercise: value.name, isFar: value.sets.contains { $0.id == liveSet } ? movement?.isFar : nil)
                    // Its page has the exercise in 3D. In VoiceOver, "See progress" opens it.
                    .contentShape(.rect)
                    .onTapGesture { evolving = value.id }
            }
            HStack(alignment: isCurrent || !FigureView.has(value.name) ? .firstTextBaseline : .center, spacing: 12) {
                if !isCurrent { FigureThumbnail(exercise: value.name) }
                Text(value.name).font(.poster(34)).lineLimit(2).minimumScaleFactor(0.7)
                Spacer()
                ExerciseMenu(log: $log, id: value.id, inWorkout: history != nil, replaced: $replaced, evolving: $evolving)
            }
            .padding(.horizontal, 16)
            Group {
                let rest = clock(Double(value.restSeconds)), warmup = clock(Double(value.rest(after: .warmup)))
                if value.sets.contains(where: { $0.type == .warmup }) {
                    Text("Rest of \(rest), \(warmup) after warm-ups")
                } else {
                    Text("Rest of \(rest)")
                }
            }
            .font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 16)
            columns(
                Text("Set"), Text("Previous"), Text(verbatim: "kg"), Text("Reps"), Text(verbatim: "")
            )
            .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 16)
            VStack(spacing: 0) {
                ForEach(Array(value.sets.enumerated()), id: \.element.id) { index, set in
                    if set.id == liveSet, let liveReps {
                        liveRow(number: index + 1, reps: liveReps, isPhone: value.placement != .wrist)
                        if let movement { MovementChart(movement: movement, isLive: true).padding(.horizontal, 12).padding(.vertical, 8) }
                    } else {
                        SwipeToRemove(label: Text("Remove set \(index + 1)")) {
                            withAnimation { exercise.wrappedValue.sets.removeAll { $0.id == set.id } }
                        } row: {
                            row(index, set, exercise, previous: value.previous(index, in: last))
                                .modifier(RowFlash(trigger: restsEnded, isOn: set.id == next))
                                // The set to do now.
                                .overlay(alignment: .leading) {
                                    if set.id == next { Color.sky.frame(width: 4) }
                                }
                        }
                        .id(set.id)
                    }
                }
            }
            HStack {
                Button { exercise.wrappedValue.addSet() } label: { Label("Set", systemImage: "plus") }
                    .buttonStyle(PillButtonStyle(fills: true))
                    .accessibilityLabel(Text("Add set"))
                if history != nil, value.placement != .wrist, liveSet == nil, let next = value.sets.first(where: { !$0.isDone }) {
                    Button { onCount(next.id) } label: { Label("Count here", systemImage: "iphone.radiowaves.left.and.right") }
                        .buttonStyle(PillButtonStyle(fills: true))
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, isCurrent ? 0 : 12)
        .padding(.bottom, 16)
        // A bar with a button over the keyboard would cover the checks, and the number pad has no key for it.
        .onTapGesture { closeKeyboard() }
    }

    private var still: Bool { reduceMotion || Moving.isFrozen }

    private func closeKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    @ViewBuilder
    private func columns(_ set: some View, _ previous: some View, _ kg: some View, _ reps: some View, _ check: some View) -> some View {
        // With large text the numbers get a line of their own.
        if typeSize.isAccessibilitySize {
            VStack(spacing: 4) {
                HStack(spacing: 8) {
                    set.frame(width: setWidth)
                    if history != nil {
                        previous.frame(maxWidth: .infinity)
                        check
                    } else {
                        Spacer()
                    }
                }
                HStack(spacing: 8) {
                    kg.frame(maxWidth: .infinity)
                    reps.frame(maxWidth: .infinity)
                }
            }
        } else {
            HStack(spacing: 8) {
                set.frame(width: 40)
                if history != nil { previous.frame(maxWidth: .infinity) }
                kg.frame(maxWidth: history == nil ? .infinity : 92)
                reps.frame(maxWidth: history == nil ? .infinity : 64)
                if history != nil { check.frame(width: 52) }
            }
        }
    }

    private func row(_ index: Int, _ set: LoggedSet, _ exercise: Binding<LoggedExercise>, previous: CompletedSet?) -> some View {
        func field(_ path: WritableKeyPath<LoggedSet, Double?>) -> Binding<Double?> {
            Binding {
                exercise.wrappedValue.sets.first { $0.id == set.id }?[keyPath: path]
            } set: { new in
                if let i = exercise.wrappedValue.sets.firstIndex(where: { $0.id == set.id }) {
                    exercise.wrappedValue.sets[i][keyPath: path] = new
                }
            }
        }
        let weight = Binding { field(\.weightKg).wrappedValue } set: { new in
            var changed = exercise.wrappedValue
            for i in changed.sets.indices where changed.sets[i].id == set.id || followers.contains(changed.sets[i].id) {
                changed.sets[i].weightKg = new
            }
            exercise.wrappedValue = changed
        }
        return VStack(alignment: .leading, spacing: 4) {
            columns(
                SetTypeMenu(log: $log, exercise: exercise.wrappedValue.id, set: set, number: index + 1),
                Text(previous.map { "\(($0.weightKg ?? 0).formatted()) × \($0.reps)" } ?? "–")
                    .font(.system(.subheadline).width(.condensed)).foregroundStyle(.secondary).lineLimit(typeSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.7),
                NumberField(title: "Weight in kg, set \(index + 1)", value: weight, allowsDecimals: true, onFocus: {
                    followers = exercise.wrappedValue.followers(of: set.id)
                    showSet(set.id)
                }),
                NumberField(title: "Reps, set \(index + 1)", value: field(\.repsValue), allowsDecimals: false, onFocus: { showSet(set.id) }),
                CheckButton(isDone: set.isDone) {
                    closeKeyboard()
                    log.setDone(set.id, !set.isDone)
                }
                .disabled((set.reps ?? 0) == 0)
                .accessibilityLabel(Text("Set \(index + 1) done"))
                .accessibilityAddTraits(set.isDone ? .isSelected : [])
            )
            if records.contains(set.id) {
                Label("New record", systemImage: "trophy.fill").font(.footnote.weight(.heavy))
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color.record, in: .capsule)
                    .padding(.leading, 48)
                    .transition(.scale.combined(with: .opacity))
            }
            if set.isDone, let reps = set.reps {
                RepQuality(reps: reps, ranges: set.ranges, full: exercise.wrappedValue.fullRange(history: history ?? [])).padding(.leading, 48)
            }
            if set.isDone {
                CountedCheck(log: $log, set: set, index: index, exercise: exercise.wrappedValue, history: history ?? []).padding(.leading, 48)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        // A done set fills its row from the check.
        .background {
            Color.doneRow.scaleEffect(x: set.isDone ? 1 : 0, anchor: .trailing)
        }
        .modifier(Gleam(isOn: records.contains(set.id)))
        // Undoing is quiet.
        .animation(still ? nil : set.isDone ? .spring(duration: 0.4) : .easeOut(duration: 0.15), value: set.isDone)
        .animation(still ? nil : .spring(duration: 0.4, bounce: 0.3), value: records.contains(set.id))
        // One thud for a set; a record has its own, heavier.
        .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: set.isDone) { _, isDone in isDone && !records.contains(set.id) }
        .sensoryFeedback(.success, trigger: records.contains(set.id)) { _, isRecord in isRecord }
    }

    private func liveRow(number: Int, reps: Int, isPhone: Bool) -> some View {
        HStack(spacing: 16) {
            Text(String(reps)).font(.poster(72)).contentTransition(.numericText())
            VStack(alignment: .leading) {
                Text("Set \(number)").font(.headline)
                if isPhone { Text("This iPhone is counting") } else { Text("The watch is counting") }
            }
            Spacer()
            if isPhone { Button("Done", action: onStopCounting).buttonStyle(PillButtonStyle()) }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color.ink)
        .environment(\.colorScheme, .dark)
        .padding(.vertical, 4)
    }
}

/// Sinks under the finger; once done, violet fills it from the middle and the check draws itself.
private struct CheckButton: View {
    let isDone: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let still = reduceMotion || Moving.isFrozen
        Button(action: action) {
            ZStack {
                Circle().fill(Color.raised)
                Image(systemName: "checkmark").font(.headline).foregroundStyle(.secondary)
                Circle().fill(Color.done).scaleEffect(isDone ? 1 : 0.01).opacity(isDone ? 1 : 0)
                Tick().trim(from: 0, to: isDone ? 1 : 0)
                    .stroke(Color.onDone, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                    .frame(width: 20, height: 15)
                    .animation(still ? nil : isDone ? .easeOut(duration: 0.25).delay(0.12) : .easeOut(duration: 0.1), value: isDone)
            }
            .frame(width: 52, height: 52)
            .contentShape(.circle)
            .animation(still ? nil : isDone ? .spring(duration: 0.3, bounce: 0.2) : .easeOut(duration: 0.15), value: isDone)
        }
        .buttonStyle(Sink(still: still))
    }

    private struct Sink: ButtonStyle {
        let still: Bool
        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.82 : 1)
                .opacity(isEnabled ? 1 : 0.4)
                .animation(still ? nil : .spring(duration: 0.2, bounce: 0.3), value: configuration.isPressed)
        }
    }

    private struct Tick: Shape {
        func path(in rect: CGRect) -> Path {
            Path {
                $0.move(to: CGPoint(x: rect.minX, y: rect.midY))
                $0.addLine(to: CGPoint(x: rect.width * 0.36, y: rect.maxY))
                $0.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            }
        }
    }
}

/// A band of gold crosses the row once, when its set becomes a record.
private struct Gleam: ViewModifier {
    let isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var times = 0

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { area in
                    LinearGradient(colors: [.clear, .record.opacity(0.75), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 160)
                        // 0 and 1 are both out of the row.
                        .keyframeAnimator(initialValue: 0.0, trigger: times) { band, share in
                            band.offset(x: share * (area.size.width + 160) - 160)
                        } keyframes: { _ in
                            MoveKeyframe(0)
                            CubicKeyframe(1, duration: 0.8)
                        }
                }
                .clipped()
                .allowsHitTesting(false)
            }
            .onChange(of: isOn) { if isOn, !reduceMotion, !Moving.isFrozen { times += 1 } }
    }
}

/// Two blinks of the resting blue over the set to do now.
private struct RowFlash: ViewModifier {
    let trigger: Int
    let isOn: Bool

    func body(content: Content) -> some View {
        content.overlay {
            Color.sky
                .keyframeAnimator(initialValue: 0.0, trigger: trigger) { color, opacity in
                    color.opacity(isOn ? opacity : 0)
                } keyframes: { _ in
                    CubicKeyframe(0.45, duration: 0.15)
                    CubicKeyframe(0.05, duration: 0.2)
                    CubicKeyframe(0.35, duration: 0.15)
                    CubicKeyframe(0, duration: 0.4)
                }
                .allowsHitTesting(false)
        }
    }
}

/// What can be done to an exercise, but its sets.
struct ExerciseMenu: View {
    @Binding var log: WorkoutLog
    let id: UUID
    /// A routine has no order to do it in, nor progress to see.
    let inWorkout: Bool
    @Binding var replaced: UUID?
    @Binding var evolving: UUID?

    var body: some View {
        if let index = log.exercises.firstIndex(where: { $0.id == id }) {
            let value = log.exercises[index]
            let exercise = Binding { log.exercises.first { $0.id == id } ?? value } set: { new in
                if let i = log.exercises.firstIndex(where: { $0.id == id }) { log.exercises[i] = new }
            }
            Menu {
                if inWorkout {
                    Button("Do it now", systemImage: "play") { log.focus = id }
                    Button("See progress", systemImage: "chart.line.uptrend.xyaxis") { evolving = id }
                }
                restPicker("Rest", exercise.restSeconds)
                restPicker("Rest after warm-ups", Binding { exercise.wrappedValue.rest(after: .warmup) } set: {
                    exercise.wrappedValue.warmupRestSeconds = $0
                })
                if index > 0 { Button("Move up", systemImage: "arrow.up") { log.exercises.swapAt(index, index - 1) } }
                if index + 1 < log.exercises.count {
                    Button("Move down", systemImage: "arrow.down") { log.exercises.swapAt(index, index + 1) }
                }
                Button("Replace exercise", systemImage: "arrow.triangle.2.circlepath") { replaced = id }
                Button("Remove exercise", systemImage: "trash", role: .destructive) { log.exercises.removeAll { $0.id == id } }
            } label: {
                Label("Options", systemImage: "ellipsis").labelStyle(.iconOnly).font(.headline).frame(minWidth: 44, minHeight: 32).contentShape(.rect)
            }
            .foregroundStyle(.secondary)
        }
    }

    private func restPicker(_ title: LocalizedStringKey, _ seconds: Binding<Int>) -> some View {
        Picker(title, systemImage: "timer", selection: seconds) {
            // The current value may not be one of the usual ones.
            ForEach(Set([0, 15, 30, 45, 60, 90, 120, 150, 180, 240, 300, seconds.wrappedValue]).sorted(), id: \.self) {
                Text(clock(Double($0))).tag($0)
            }
        }
        .pickerStyle(.menu)
    }
}

/// The number of a set, or its letter; a tap changes its type or removes it.
struct SetTypeMenu: View {
    @Binding var log: WorkoutLog
    let exercise: UUID
    let set: LoggedSet
    let number: Int

    var body: some View {
        let type = Binding { set.type ?? .normal } set: { new in
            change { sets in
                if let i = sets.firstIndex(where: { $0.id == set.id }) { sets[i].type = new == .normal ? nil : new }
            }
        }
        Menu {
            Picker("Set type", selection: type) {
                Text("Normal").tag(SetType.normal)
                Text("Warm-up").tag(SetType.warmup)
                Text("Failure").tag(SetType.failure)
                Text("Drop set").tag(SetType.dropset)
            }
            Button("Remove set", systemImage: "trash", role: .destructive) { change { $0.removeAll { $0.id == set.id } } }
        } label: {
            Group {
                switch set.type ?? .normal {
                case .normal: Text(String(number))
                case .warmup: Text("W")
                case .failure: Text("F").foregroundStyle(Color.partial)
                case .dropset: Text("D")
                }
            }
            .font(.poster(24)).frame(minWidth: 40, minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Options for set \(number)"))
    }

    private func change(_ edit: (inout [LoggedSet]) -> Void) {
        if let e = log.exercises.firstIndex(where: { $0.id == exercise }) { edit(&log.exercises[e].sets) }
    }
}

/// What a sensor counted waits for the user's word, and sometimes for how many reps were left. Nothing on a set checked by hand.
struct CountedCheck: View {
    @Binding var log: WorkoutLog
    let set: LoggedSet
    let index: Int
    let exercise: LoggedExercise
    let history: [CompletedWorkout]

    var body: some View {
        if let counted = set.counted {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Kilo counted \(counted)").foregroundStyle(.secondary)
                    Spacer()
                    if set.confirmed == true {
                        Label("Checked", systemImage: "checkmark")
                    } else {
                        Button("That's right") { log.confirm(set.id) }.buttonStyle(.bordered).tint(Color.sky)
                    }
                }
                .font(.footnote)
                if set.reps == counted, set.confirmed != true || set.reserve != nil,
                   RepRange.slowdown(set.ranges, reps: counted) != nil, history.asksReserve(index, of: exercise) {
                    ReserveButtons(chosen: set.reserve) { log.answer(set.id, reserve: $0) }
                }
            }
        }
    }
}

/// The progress of an exercise, and the list to replace one from.
struct ExerciseSheets: ViewModifier {
    @Binding var log: WorkoutLog
    @Binding var replaced: UUID?
    /// Whose progress is open.
    @Binding var evolving: UUID?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding { evolving != nil } set: { if !$0 { evolving = nil } }) {
                if let exercise = log.exercises.first(where: { $0.id == evolving }) {
                    NavigationStack {
                        ExerciseProgressView(name: exercise.name, hevyTemplateID: exercise.hevyTemplateID)
                            .toolbar { Button("Done") { evolving = nil } }
                    }
                    // It may open from silk.
                    .onPaper()
                }
            }
            .sheet(isPresented: Binding { replaced != nil } set: { if !$0 { replaced = nil } }) {
                ExercisePicker { new in
                    guard let i = log.exercises.firstIndex(where: { $0.id == replaced }) else { return }
                    log.exercises[i].name = new.title
                    log.exercises[i].pattern = new.pattern
                    log.exercises[i].placement = Placement(for: new.pattern)
                    log.exercises[i].hevyTemplateID = new.hevyTemplateID
                }
                .onPaper()
            }
    }
}

extension LoggedExercise {
    /// From this workout and the last ones, so a day that is shorter than usual shows too.
    func fullRange(history: [CompletedWorkout]) -> RepRange? {
        .full(history.ranges(of: name, hevyTemplateID: hevyTemplateID) + sets.flatMap { set in
            set.ranges.flatMap { RepRange.fitted($0, to: set.reps ?? 0) } ?? []
        })
    }
}

extension LoggedSet {
    var repsValue: Double? {
        get { reps.map(Double.init) }
        set {
            reps = newValue.map { Int(min($0, 999)) }
            // Typing over what a sensor counted is a correction.
            if counted != nil { confirmed = true }
        }
    }
}

extension EnvironmentValues {
    /// Scrolls a set above the keyboard.
    @Entry var showSet: (UUID) -> Void = { _ in }
}

/// For the scroll view around `ExerciseCards`. Each row is itself a scroll view, for its delete button, so the system
/// does not bring the field being typed out from under the keyboard.
struct ShowsTypedSet: ViewModifier {
    func body(content: Content) -> some View {
        ScrollViewReader { scroll in
            content.environment(\.showSet) { id in
                Task {
                    // There is no room to scroll until the keyboard is up.
                    try? await Task.sleep(for: .seconds(0.35))
                    withAnimation { scroll.scrollTo(id, anchor: UnitPoint(x: 0.5, y: 0.3)) }
                }
            }
        }
    }
}

/// Tapping clears the field to type a new number; leaving it empty keeps the old one.
/// Every digit counts, so a set can be checked with the keyboard still open.
struct NumberField: View {
    let title: LocalizedStringKey
    @Binding var value: Double?
    let allowsDecimals: Bool
    /// Inside a stepper, which is its ground.
    var isBare = false
    var onFocus: () -> Void = {}
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var shown: String { value.map { $0.formatted(.number.grouping(.never).precision(.fractionLength(0...2))) } ?? "" }

    var body: some View {
        TextField(title, text: $text, prompt: Text(shown.isEmpty ? "–" : shown))
            .labelsHidden()
            .accessibilityLabel(Text(title))
            .keyboardType(allowsDecimals ? .decimalPad : .numberPad)
            .multilineTextAlignment(.center)
            .font(.poster(isBare ? 28 : 32))
            .focused($isFocused)
            .frame(minHeight: isBare ? 36 : 52)
            .background(Color.primary.opacity(isBare ? 0 : isFocused ? 0.14 : 0.06), in: .rect(cornerRadius: 12))
            .onAppear { text = shown }
            .onChange(of: isFocused) {
                text = isFocused ? "" : shown
                if isFocused { onFocus() }
            }
            .onChange(of: value) { if !isFocused { text = shown } }
            .onChange(of: text) {
                guard isFocused, let number = Double(text.replacing(",", with: ".")), number.isFinite, number >= 0 else { return }
                value = min(number, 9999)
            }
    }
}
