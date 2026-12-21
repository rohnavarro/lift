import Core
import SwiftUI

struct RoutineEditor: View {
    /// nil creates one.
    let plan: Plan?

    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var draft: WorkoutLog
    @State private var alsoInHevy = Keychain.read() != nil
    @State private var addsExercise = false
    @State private var isSaving = false
    @State private var message: LocalizedStringKey?

    init(plan: Plan?) {
        self.plan = plan
        _draft = State(initialValue: plan.map { WorkoutLog(plan: $0) } ?? WorkoutLog(title: ""))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    TextField("Routine name", text: $draft.title)
                        .font(.title2.bold())
                        .padding(16)
                        .background(Color.card, in: .rect(cornerRadius: 20))
                    ExerciseCards(log: $draft)
                    Button { addsExercise = true } label: { Label("Add exercise", systemImage: "plus") }
                        .buttonStyle(PillButtonStyle(fills: true))
                    if plan != nil {
                        Text("Changes stay in Kilo. A routine that is already in Hevy does not change there.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else if Keychain.read() != nil {
                        Toggle("Also create in Hevy", isOn: $alsoInHevy).tint(.done).padding(.horizontal, 8)
                    }
                }
                .padding(12)
            }
            .scrollDismissesKeyboard(.interactively)
            .screen()
            .navigationTitle(plan == nil ? "New routine" : "Edit routine")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isSaving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(isSaving || draft.title.trimmingCharacters(in: .whitespaces).isEmpty || draft.exercises.isEmpty)
                }
            }
            .sheet(isPresented: $addsExercise) {
                ExercisePicker { draft.exercises.append(LoggedExercise($0, history: library.workouts)) }
            }
            .messageAlert($message)
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        var new = draft.plan(id: plan?.id ?? UUID().uuidString, unsupported: plan?.unsupported)
        if plan == nil, alsoInHevy, let key = Keychain.read() {
            do {
                // Hevy's id, so that importing later does not duplicate it.
                new.id = try await HevyClient(apiKey: key).create(new)
                new.updatedAt = Date()
            } catch is URLError {
                message = "The connection failed and the routine may have been created. Check Hevy before trying again."
                return
            } catch {
                message = hevyMessage(for: error)
                return
            }
        }
        library.save(new)
        dismiss()
    }
}
