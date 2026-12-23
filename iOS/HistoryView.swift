import Core
import SwiftUI

/// Every finished workout, or how each exercise is going. Opened from the Training tab.
struct HistoryList: View {
    @Environment(Library.self) private var library
    @State private var undo: Undo?
    @State private var showsExercises = false
    @Namespace private var zoom
    /// Each goes over the whole history, so they are made once.
    @State private var exercises: [(exercise: CompletedExercise, progress: ExerciseProgress)] = []

    var body: some View {
        List {
            if library.workouts.isEmpty {
                ContentUnavailableView(
                    "No workouts yet", systemImage: "calendar", description: Text("What you finish shows up here.")
                )
                .listRowBackground(Color.clear)
            }
            if showsExercises { ExerciseList(rows: exercises) }
            ForEach(showsExercises ? [] : library.workouts) { workout in
                NavigationLink {
                    CompletedWorkoutView(workout: workout).navigationTransition(.zoom(sourceID: workout.id, in: zoom))
                } label: {
                    WorkoutRow(workout: workout, isInHevy: library.sentToHevy.contains(workout.id.uuidString))
                        .matchedTransitionSource(id: workout.id, in: zoom)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button("Delete workout", systemImage: "trash", role: .destructive) { delete(workout) }
                }
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .screen(.training)
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("History", selection: $showsExercises) {
                    Text("Workouts").tag(false)
                    Text("Exercises").tag(true)
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
        // On the list, not on its rows: with no rows yet, nothing there would run it.
        .onChange(of: library.workouts, initial: true) {
            exercises = library.workouts.exercisesDone.compactMap { exercise in
                library.progress(name: exercise.name, hevyTemplateID: exercise.hevyTemplateID).map { (exercise, $0) }
            }
        }
        .undoBar($undo)
    }

    private func delete(_ workout: CompletedWorkout) {
        library.delete(workout)
        // The recordings stay, so writing the file back restores everything.
        undo = Undo { _ = library.save(workout) }
    }
}

private struct WorkoutRow: View {
    let workout: CompletedWorkout
    let isInHevy: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(workout.title).font(.poster(30))
                Spacer()
                if isInHevy { Label("In Hevy", systemImage: "checkmark").font(.footnote.bold()).foregroundStyle(Color.done) }
            }
            Text(workout.startedAt, format: .dateTime.weekday(.wide).day().month(.wide)).font(.subheadline).foregroundStyle(.secondary)
            Stats {
                let duration = Duration.seconds(workout.endedAt.timeIntervalSince(workout.startedAt))
                Stat(title: "Duration", value: Text(duration.formatted(.units(allowed: [.hours, .minutes], width: .narrow))), font: .figure(.title3))
                Stat(title: "Volume", value: Text(workout.volumeKg.kilograms), font: .figure(.title3))
                Stat(title: "Sets", value: Text(String(workout.setCount)), font: .figure(.title3))
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(workout.exercises.enumerated()), id: \.offset) { _, exercise in
                    Text(verbatim: "\(exercise.sets.count) × \(exercise.name)").font(.subheadline)
                }
            }
        }
        .padding(.vertical, 8)
    }
}

struct CompletedWorkoutView: View {
    @Environment(Library.self) private var library
    private let opened: CompletedWorkout
    /// As it is now, after a load is corrected.
    private var workout: CompletedWorkout { library.workouts.first { $0.id == opened.id } ?? opened }

    init(workout: CompletedWorkout) { opened = workout }

    @Environment(\.dismiss) private var dismiss
    @State private var isSending = false
    @State private var confirmsDelete = false
    @State private var message: LocalizedStringKey?
    @State private var load: SetLoad?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                Text(workout.startedAt, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute()).foregroundStyle(.secondary)
                WorkoutNumbers(workout: workout)
                ForEach(Array(workout.exercises.enumerated()), id: \.offset) { e, exercise in
                    let full = RepRange.full(library.workouts.ranges(of: exercise.name, hevyTemplateID: exercise.hevyTemplateID))
                    VStack(alignment: .leading, spacing: 10) {
                        NavigationLink { ExerciseProgressView(name: exercise.name, hevyTemplateID: exercise.hevyTemplateID) } label: {
                            HStack(spacing: 12) {
                                FigureThumbnail(exercise: exercise.name)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(exercise.name).font(.headline).multilineTextAlignment(.leading)
                                    if let change = library.progress(name: exercise.name, hevyTemplateID: exercise.hevyTemplateID)?
                                        .change(on: workout.startedAt) { ChangeText(change: change) }
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        ForEach(Array(exercise.sets.enumerated()), id: \.offset) { s, set in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("\(set.reps) reps")
                                    Spacer()
                                    Button { load = SetLoad(workout: workout, exercise: e, set: s) } label: {
                                        set.weightKg.map { Text($0.kilograms) } ?? Text("Set the load").foregroundStyle(Color.sky)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .font(.figure(.body))
                                RepQuality(reps: set.reps, ranges: set.ranges, full: full)
                            }
                        }
                    }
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
                PosterShare(workout: workout)
                Button("Delete workout", role: .destructive) { confirmsDelete = true }.frame(maxWidth: .infinity)
            }
            .padding()
        }
        .screen(.training)
        .navigationTitle(workout.title)
        .confirmationDialog("Delete this workout from the iPhone?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete workout", role: .destructive) {
                library.delete(workout)
                dismiss()
            }
        }
        .messageAlert($message)
        .loadAlert($load)
    }

    private func send() async {
        isSending = true
        message = await library.sendToHevy(workout)
        isSending = false
    }
}
