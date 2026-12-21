import Core
import SwiftUI

struct HistoryView: View {
    var body: some View {
        NavigationStack { HistoryList() }
    }
}

/// Every finished workout, under the body card. Also opened from the Training tab.
struct HistoryList: View {
    @Environment(Library.self) private var library
    @State private var undo: Undo?

    var body: some View {
        List {
            Section { BodyCard() }.listRowBackground(Color.card)
            if library.workouts.isEmpty {
                ContentUnavailableView(
                    "No workouts yet", systemImage: "calendar", description: Text("What you finish shows up here.")
                )
                .listRowBackground(Color.clear)
            }
            ForEach(library.workouts) { workout in
                Section {
                    NavigationLink { CompletedWorkoutView(workout: workout) } label: {
                        WorkoutCard(workout: workout, isInHevy: library.sentToHevy.contains(workout.id.uuidString))
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button("Delete workout", systemImage: "trash", role: .destructive) { delete(workout) }
                    }
                }
                .listRowBackground(Color.card)
            }
        }
        .listSectionSpacing(12)
        .scrollContentBackground(.hidden)
        .screen()
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .undoBar($undo)
    }

    private func delete(_ workout: CompletedWorkout) {
        library.delete(workout)
        // The recordings stay, so writing the file back restores everything.
        undo = Undo { _ = library.save(workout) }
    }
}

private struct WorkoutCard: View {
    let workout: CompletedWorkout
    let isInHevy: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(workout.title).font(.headline)
                Spacer()
                if isInHevy { Label("In Hevy", systemImage: "checkmark").font(.footnote.bold()).foregroundStyle(Color.done) }
            }
            Text(workout.startedAt, format: .dateTime.weekday(.wide).day().month(.wide)).font(.subheadline).foregroundStyle(.secondary)
            HStack {
                let duration = Duration.seconds(workout.endedAt.timeIntervalSince(workout.startedAt))
                Stat(title: "Duration", value: Text(duration.formatted(.units(allowed: [.hours, .minutes], width: .narrow))))
                Stat(title: "Volume", value: Text(workout.volumeKg.kilograms))
                Stat(title: "Sets", value: Text(String(workout.setCount)))
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(workout.exercises.enumerated()), id: \.offset) { _, exercise in
                    Text(verbatim: "\(exercise.sets.count) × \(exercise.name)").font(.subheadline)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct CompletedWorkoutView: View {
    let workout: CompletedWorkout
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var isSending = false
    @State private var confirmsDelete = false
    @State private var message: LocalizedStringKey?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(workout.startedAt, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute()).foregroundStyle(.secondary)
                WorkoutNumbers(workout: workout)
                ForEach(Array(workout.exercises.enumerated()), id: \.offset) { _, exercise in
                    let full = RepRange.full(library.workouts.ranges(of: exercise.name, hevyTemplateID: exercise.hevyTemplateID))
                    VStack(alignment: .leading, spacing: 10) {
                        Text(exercise.name).font(.headline)
                        ForEach(Array(exercise.sets.enumerated()), id: \.offset) { _, set in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("\(set.reps) reps")
                                    Spacer()
                                    if let weight = set.weightKg { Text(weight.kilograms) }
                                }
                                .font(.number(.body))
                                RepQuality(reps: set.reps, ranges: set.ranges, full: full)
                            }
                        }
                    }
                    .card()
                }
                if library.sentToHevy.contains(workout.id.uuidString) {
                    Label("Sent to Hevy", systemImage: "checkmark").foregroundStyle(Color.done)
                } else {
                    Button("Send to Hevy") { Task { await send() } }
                        .buttonStyle(PillButtonStyle(fills: true)).disabled(isSending)
                }
                let recordings = library.recordings(of: workout)
                if !recordings.isEmpty {
                    ShareLink("Export recordings", items: recordings).buttonStyle(PillButtonStyle(fills: true))
                }
                Button("Delete workout", role: .destructive) { confirmsDelete = true }.frame(maxWidth: .infinity)
            }
            .padding()
        }
        .screen()
        .navigationTitle(workout.title)
        .confirmationDialog("Delete this workout from the iPhone?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete workout", role: .destructive) {
                library.delete(workout)
                dismiss()
            }
        }
        .messageAlert($message)
    }

    private func send() async {
        isSending = true
        message = await library.sendToHevy(workout)
        isSending = false
    }
}
