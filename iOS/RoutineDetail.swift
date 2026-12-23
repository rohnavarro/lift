import Core
import SwiftUI

/// A look at a routine before starting it: what it trains, about how long it takes, and each exercise with last time's loads.
struct RoutineDetail: View {
    let id: String
    let onStart: (WorkoutLog) -> Void

    @Environment(Library.self) private var library
    @Environment(ActiveWorkout.self) private var active
    @Environment(\.dismiss) private var dismiss
    @State private var edits = false
    @State private var confirmsDelete = false

    var body: some View {
        // Looked up by id, to show it as it is after an edit.
        if let plan = library.payload.plans.first(where: { $0.id == id }) { content(plan) }
    }

    private func content(_ plan: Plan) -> some View {
        let muscles = plan.muscles(catalog: library.catalog)
        // The same loads that Start will fill in.
        let exercises = WorkoutLog(plan: plan, history: library.workouts).exercises
        return List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Stat(
                        title: "Estimated duration",
                        value: Text(Duration.seconds(plan.estimatedDuration).formatted(.units(allowed: [.hours, .minutes], width: .narrow))),
                        font: .poster(64)
                    )
                    if !muscles.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
                            ForEach(muscles.primaryMuscles, id: \.self) { chip($0, isPrimary: true) }
                            ForEach(muscles.secondaryMuscles, id: \.self) { chip($0, isPrimary: false) }
                        }
                    }
                }
                .padding(.vertical, 4)
                .listRowSeparator(.hidden)
            }
            .listRowBackground(Color.clear)
            Section {
                ForEach(Array(exercises.enumerated()), id: \.offset) { _, exercise in
                    NavigationLink { ExerciseProgressView(name: exercise.name, hevyTemplateID: exercise.hevyTemplateID) } label: {
                        HStack(spacing: 12) {
                            FigureThumbnail(exercise: exercise.name)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(exercise.name).font(.headline)
                                ForEach(Array(exercise.setGroups.enumerated()), id: \.offset) { _, group in
                                    Text(describe(group)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            } footer: {
                if let unsupported = plan.unsupported {
                    Text("Left out, no reps to count: \(unsupported.joined(separator: ", "))")
                }
            }
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .screen(.training)
        .navigationTitle(plan.name)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button("Start") {
                onStart(WorkoutLog(plan: plan, history: library.workouts))
                dismiss()
            }
            .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
            .accessibilityLabel(Text("Start \(plan.name)"))
            .disabled(active.log != nil)
            .padding(.horizontal).padding(.bottom, 8)
        }
        .toolbar {
            Menu {
                Button("Edit routine", systemImage: "pencil") { edits = true }
                Button("Delete routine", systemImage: "trash", role: .destructive) { confirmsDelete = true }
            } label: {
                Label("Options", systemImage: "ellipsis")
            }
        }
        .sheet(isPresented: $edits) { RoutineEditor(plan: plan) }
        .confirmationDialog("Delete this routine from Kilo?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete routine", role: .destructive) {
                dismiss()
                library.delete(plan)
            }
        }
    }

    private func chip(_ muscle: Muscle, isPrimary: Bool) -> some View {
        Text(muscle.title)
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .foregroundStyle(isPrimary ? Color.primary : .secondary)
            .background(isPrimary ? Color.sky.opacity(0.28) : .raised, in: .capsule)
            .accessibilityValue(isPrimary ? Text("Main muscle") : Text("Secondary muscle"))
    }

    /// "3 × 10 · 60 kg".
    private func describe(_ group: SetGroup) -> String {
        var parts = ["\(group.count) × \(group.reps.map(String.init) ?? "–")"]
        if let weight = group.weightKg { parts.append(weight.kilograms) }
        if group.type == .warmup { parts.append(String(localized: "Warm-up")) }
        return parts.joined(separator: " · ")
    }
}
