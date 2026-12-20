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
                        .font(.title.bold())
                    WorkoutNumbers(workout: workout)
                    if pending > 0 {
                        Text("\(pending) sets not done will be left out.").font(.footnote).foregroundStyle(.secondary)
                    }
                    if Keychain.read() != nil {
                        Toggle("Also save to Hevy", isOn: $toHevy).tint(.done).font(.headline)
                    }
                    Button(isSaving ? "Saving…" : "Save workout") { Task { await save(workout) } }
                        .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
                        .disabled(isSaving)
                }
                .padding()
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .screen()
        .navigationBarBackButtonHidden(isSaving)
        .alert(message.map { Text($0) } ?? Text(verbatim: ""), isPresented: Binding { message != nil } set: { _ in }) {
            // The workout is already on the iPhone, and can be sent again from the history.
            Button("OK") { close() }
        }
    }

    private func save(_ workout: CompletedWorkout) async {
        isSaving = true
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

    private func close() { active.finish() }
}

/// Duration, volume, sets and reps.
struct WorkoutNumbers: View {
    let workout: CompletedWorkout

    var body: some View {
        let minutes = Duration.seconds(workout.endedAt.timeIntervalSince(workout.startedAt))
        Grid(horizontalSpacing: 12, verticalSpacing: 16) {
            GridRow {
                Stat(
                    title: "Duration",
                    value: Text(minutes.formatted(.units(allowed: [.hours, .minutes], width: .narrow))), font: .number(.title)
                )
                Stat(title: "Volume", value: Text(workout.volumeKg.kilograms), font: .number(.title))
            }
            GridRow {
                Stat(title: "Sets", value: Text(String(workout.setCount)), font: .number(.title))
                Stat(
                    title: "Reps", value: Text(String(workout.exercises.flatMap(\.sets).reduce(0) { $0 + $1.reps })),
                    font: .number(.title)
                )
            }
        }
    }
}
