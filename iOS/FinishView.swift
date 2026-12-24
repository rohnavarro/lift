import Core
import SwiftUI

/// The last look before saving.
struct FinishView: View {
    @Environment(Library.self) private var library
    @Environment(ActiveWorkout.self) private var active
    @State private var workout: CompletedWorkout?
    @State private var toHevy = Keychain.read() != nil
    @State private var isSaving = false
    @State private var message: LocalizedStringKey?

    private let pending: Int

    init(log: WorkoutLog) {
        _workout = State(initialValue: log.finished())
        pending = log.totalSets - log.doneSets
    }

    var body: some View {
        ScrollView {
            if let workout {
                VStack(alignment: .leading, spacing: 20) {
                    TextField("Workout name", text: Binding { workout.title } set: { self.workout?.title = $0 })
                        .font(.poster(40))
                    WorkoutNumbers(workout: workout)
                    if pending > 0 {
                        Text("\(pending) sets not done will be left out.").font(.footnote).foregroundStyle(.secondary)
                    }
                    if Keychain.read() != nil {
                        Toggle("Also save to Hevy", isOn: $toHevy).font(.headline)
                    }
                    Button(isSaving ? "Saving…" : "Save workout") { Task { await save(workout) } }
                        .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
                        .disabled(isSaving)
                }
                .padding()
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .screen(.training)
        .navigationBarBackButtonHidden(isSaving)
        .alert(message.map { Text($0) } ?? Text(verbatim: ""), isPresented: Binding { message != nil } set: { _ in }) {
            // The workout is already on the iPhone, and can be sent again from the history.
            Button("OK") { close() }
        }
    }

    private func save(_ workout: CompletedWorkout) async {
        isSaving = true
        var workout = workout
        // The watch may have started recording after this screen opened.
        if active.log?.watchRecords == true { workout.writesHealth = nil }
        guard library.save(workout) else {
            isSaving = false
            return
        }
        if toHevy, !library.sentToHevy.contains(workout.id.uuidString), let failure = await library.sendToHevy(workout) {
            message = failure
        } else {
            close()
        }
    }

    private func close() {
        active.summary = workout
        active.finish()
    }
}

extension View {
    /// The running workout, then the summary of what was saved. For every place that opens it.
    func workoutCover(isPresented: Binding<Bool>) -> some View { modifier(WorkoutCover(isPresented: isPresented)) }
}

private extension EnvironmentValues {
    /// A `workoutCover` further out already covers this view.
    @Entry var hasWorkoutCover = false
}

private struct WorkoutCover: ViewModifier {
    @Binding var isPresented: Bool
    @Environment(ActiveWorkout.self) private var active
    @State private var summary: CompletedWorkout?
    @Environment(\.hasWorkoutCover) private var isNested

    func body(content: Content) -> some View {
        content
            .environment(\.hasWorkoutCover, true)
            .fullScreenCover(isPresented: $isPresented, onDismiss: showSummary) {
                ActiveWorkoutView()
                    .tint(Subject.training.color)
                    .onAppear { active.isOnScreen = true }
                    .onDisappear { active.isOnScreen = false }
            }
            .sheet(item: $summary) { WorkoutSummary(workout: $0).tint(Subject.training.color) }
            // Finished on the watch, with no workout screen here to close.
            .onChange(of: active.summary?.id, initial: true) { _, id in
                if id != nil, !isNested, !active.isOnScreen { showSummary() }
            }
            // A tap on the Live Activity. Only the outermost cover answers: it is there whatever the tab.
            .onOpenURL { url in
                if url == WorkoutLink.url, !isNested, active.log != nil, !active.isOnScreen { isPresented = true }
            }
    }

    private func showSummary() {
        summary = active.summary
        active.summary = nil
    }
}

/// The volume large, then duration, sets and reps.
struct WorkoutNumbers: View {
    let workout: CompletedWorkout
    /// Off, the volume waits at zero and rolls up when this turns on.
    var isIn = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Volume").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                CountingKg(kg: isIn ? workout.volumeKg : 0, total: workout.volumeKg)
                    .font(.poster(88)).lineLimit(1).minimumScaleFactor(0.5)
                    .animation(Moving.isFrozen ? nil : .easeOut(duration: 0.8), value: isIn)
            }
            .accessibilityElement(children: .combine)
            Stats {
                Stat(
                    title: "Duration",
                    value: Text(workout.endedAt.timeIntervalSince(workout.startedAt).hoursAndMinutes), font: .figure(.title)
                )
                Stat(title: "Sets", value: Text(String(workout.setCount)), font: .figure(.title))
                Stat(
                    title: "Reps", value: Text(String(workout.exercises.flatMap(\.sets).reduce(0) { $0 + $1.reps })),
                    font: .figure(.title)
                )
            }
        }
    }
}

/// A load that runs up to its value instead of jumping to it.
private struct CountingKg: View, Animatable {
    var kg: Double
    let total: Double

    var animatableData: Double {
        get { kg }
        set { kg = newValue }
    }

    // Whole kilos on the way, so the decimals don't flicker.
    var body: some View { Text((kg == total ? total : kg.rounded()).kilograms) }
}

/// Shown after saving: the numbers, what was beaten and what was trained.
struct WorkoutSummary: View {
    let workout: CompletedWorkout
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var records: [PersonalRecord] = []
    @State private var hops = 0
    /// How far the sequence under Kilo has got: one card, or one record, per step.
    @State private var step = 0
    @State private var isSending = false
    @State private var message: LocalizedStringKey?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Mascot(mood: .happy)
                    .frame(height: 80)
                    .kiloMove(records.isEmpty ? .lift : .flip, on: hops)
                    // Room for the jump.
                    .padding(.top, 56)
                VStack(spacing: 4) {
                    Text(comment).font(.headline).multilineTextAlignment(.center)
                    Text(workout.title).font(.subheadline).foregroundStyle(.secondary)
                }
                .lands(reached(1))
                // The big number first, then the records in gold, then the muscles.
                WorkoutNumbers(workout: workout, isIn: reached(2))
                    .lands(reached(2), .impact(weight: .light))
                if !records.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(records.enumerated()), id: \.offset) { index, record in
                            RecordRow(record: record).stamps(reached(3 + index))
                        }
                    }
                }
                musclesCard(isIn: reached(3 + records.count))
                    .lands(reached(3 + records.count), .impact(weight: .light))
                PosterShare(workout: workout, delay: atOnce ? 0 : 1.5)
                    .lands(reached(4 + records.count))
                if Keychain.read() != nil, !library.sentToHevy.contains(workout.id.uuidString) {
                    Button("Send to Hevy") { Task { await send() } }
                        .buttonStyle(PillButtonStyle(fills: true)).disabled(isSending)
                        .lands(reached(4 + records.count))
                }
            }
            .padding()
        }
        .screen(.training)
        .safeAreaInset(edge: .bottom) {
            Button("Done") { dismiss() }
                .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
                .padding(.horizontal).padding(.bottom, 8)
        }
        .messageAlert($message)
        .task {
            records = library.records(in: workout)
            guard !atOnce else { return }
            // The sheet is still sliding up.
            try? await Task.sleep(for: .seconds(0.3))
            hops += 1
            for next in 1...(4 + records.count) {
                withAnimation(.spring(duration: 0.3, bounce: 0.2)) { step = next }
                try? await Task.sleep(for: .seconds(0.15))
            }
        }
    }

    /// No sequence with Reduce Motion, nor in UI tests, where XCTest waits for the app to go idle.
    private var atOnce: Bool { reduceMotion || Moving.isFrozen }

    private func reached(_ card: Int) -> Bool { atOnce || step >= card }

    private var comment: LocalizedStringKey {
        switch records.count {
        case 0: "Done. Showing up is what counts."
        case 1: "A new record. That's how it's done."
        default: "\(records.count) new records. You were on fire."
        }
    }

    /// The more sets a muscle got, the stronger its color.
    @ViewBuilder private func musclesCard(isIn: Bool) -> some View {
        let sets = [workout].setsPerMuscle(catalog: library.catalog)
        let muscles = Muscle.allCases.filter { sets[$0] != nil }.sorted { sets[$0]! > sets[$1]! }
        if let top = muscles.first.flatMap({ sets[$0] }) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Muscles trained").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], spacing: 8) {
                    ForEach(muscles, id: \.self) { muscle in
                        HStack(spacing: 4) {
                            Text(muscle.title).lineLimit(1).minimumScaleFactor(0.7)
                            Spacer(minLength: 4)
                            Text(sets[muscle]!.formatted(.number.precision(.fractionLength(0...1)))).monospacedDigit()
                        }
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        // A bar: as long as its share of the muscle trained most.
                        .background(alignment: .leading) {
                            GeometryReader { area in
                                Color.done.frame(width: isIn ? area.size.width * sets[muscle]! / top : 0)
                                    .animation(atOnce ? nil : .spring(duration: 0.6).delay(0.1), value: isIn)
                            }
                        }
                        .background(Color.done.opacity(0.2))
                        .clipShape(.capsule)
                        .accessibilityElement(children: .combine)
                    }
                }
                Text("Sets per muscle. A set counts half for a muscle it only helps.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func send() async {
        isSending = true
        message = await library.sendToHevy(workout)
        isSending = false
    }
}

private extension View {
    /// Fades and rises into place, with a tap of its own as it lands.
    func lands(_ isIn: Bool, _ haptic: SensoryFeedback? = nil) -> some View {
        opacity(isIn ? 1 : 0).offset(y: isIn ? 0 : 16)
            .sensoryFeedback(trigger: isIn) { _, isIn in isIn ? haptic : nil }
    }
}

private extension View {
    /// A record comes down on the page: from larger than life, with a heavy tap.
    func stamps(_ isIn: Bool) -> some View {
        scaleEffect(isIn ? 1 : 1.25).opacity(isIn ? 1 : 0)
            .sensoryFeedback(trigger: isIn) { _, isIn in isIn ? .impact(weight: .heavy) : nil }
    }
}

/// "Bench Press · Heaviest weight — 62.5 kg, before: 60 kg".
struct RecordRow: View {
    let record: PersonalRecord

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "trophy.fill").foregroundStyle(Color.record)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.exercise).font(.subheadline.weight(.semibold))
                Text(record.kind.title).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(value).font(.figure(.title2)).foregroundStyle(Color.record)
                Text("Before: \(describe(record.previous))").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var value: String {
        guard record.kind == .reps, record.weightKg > 0 else { return describe(record.value) }
        return describe(record.value) + " · " + record.weightKg.kilograms
    }

    private func describe(_ number: Double) -> String {
        record.kind == .reps ? String(localized: "\(Int(number)) reps") : number.kilograms
    }
}

private extension PersonalRecord.Kind {
    var title: LocalizedStringKey {
        switch self {
        case .weight: "Heaviest weight"
        case .oneRepMax: "Estimated 1RM"
        case .reps: "Most reps"
        case .setVolume: "Best set volume"
        }
    }
}
