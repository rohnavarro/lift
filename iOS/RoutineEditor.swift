import Core
import SwiftUI

struct RoutineEditor: View {
    /// nil creates one.
    let plan: Plan?

    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var draft: WorkoutLog
    /// `draft` as it opened.
    @State private var original: WorkoutLog
    @State private var weekdays: Set<Int>
    @State private var alsoInHevy = Keychain.read() != nil
    @State private var addsExercise = false
    @State private var isSaving = false
    @State private var message: LocalizedStringKey?

    init(plan: Plan?) {
        self.plan = plan
        let draft = plan.map { WorkoutLog(plan: $0) } ?? WorkoutLog(title: "")
        _draft = State(initialValue: draft)
        _original = State(initialValue: draft)
        _weekdays = State(initialValue: plan?.weekdays ?? [])
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    TextField("Routine name", text: $draft.title)
                        .font(.poster(40))
                        .padding(.horizontal, 16)
                    WeekdayPicker(days: $weekdays).padding(.horizontal, 16)
                    ExerciseCards(log: $draft)
                    Button { addsExercise = true } label: { Label("Add exercise", systemImage: "plus") }
                        .buttonStyle(PillButtonStyle(fills: true))
                        .padding(.horizontal, 16)
                    if plan != nil {
                        Text("Changes stay in Kilo. A routine that is already in Hevy does not change there.")
                            .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 16)
                    } else if Keychain.read() != nil {
                        Toggle("Also create in Hevy", isOn: $alsoInHevy).padding(.horizontal, 16)
                    }
                }
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .modifier(ShowsTypedSet())
            .screen(.training)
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
        let days = weekdays.isEmpty ? nil : weekdays
        // Only the days changed: a newer `updatedAt` would stop the routine from taking changes made in Hevy.
        if var same = plan, draft == original {
            same.weekdays = days
            library.save(same)
            dismiss()
            return
        }
        var new = draft.plan(id: plan?.id ?? UUID().uuidString, unsupported: plan?.unsupported)
        new.weekdays = days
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

/// The weekdays a routine is trained on, Sunday first, as Calendar lists them.
private struct WeekdayPicker: View {
    @Binding var days: Set<Int>

    var body: some View {
        let calendar = Calendar.current
        let trainingDays = CommitmentStore.shared.rules.trainingDays(on: Days.key(Date()))
        VStack(alignment: .leading, spacing: 8) {
            Text("Training days").font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { index in
                    // Numbered from Monday, 1, to Sunday, 7.
                    let day = index == 0 ? 7 : index
                    let isOn = days.contains(day)
                    let trains = trainingDays.contains(day)
                    Button { days.formSymmetricDifference([day]) } label: {
                        Text(verbatim: calendar.veryShortStandaloneWeekdaySymbols[index])
                            .font(.headline)
                            .foregroundStyle(isOn ? Color.onPlate : .primary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(isOn ? Color.plate : Color.raised, in: .capsule)
                    }
                    .buttonStyle(.plain)
                    // Rest days can't be chosen; one chosen before can still be taken out.
                    .disabled(!trains && !isOn)
                    .opacity(trains ? 1 : 0.35)
                    .accessibilityLabel(Text(verbatim: calendar.standaloneWeekdaySymbols[index]))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
    }
}
