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
    @State private var confirmsDiscard = false
    /// The set this iPhone is counting, strapped to the machine or in the pocket.
    @State private var countedSet: UUID?

    var body: some View {
        NavigationStack {
            if let log = active.log { content(log) }
        }
        .onChange(of: active.log == nil) { if active.log == nil { dismiss() } }
        .onDisappear { stopCounting() }
    }

    private func content(_ log: WorkoutLog) -> some View {
        let binding = Binding { active.log ?? log } set: { active.change(to: $0) }
        let liveExercise = live(log).flatMap { live in log.exercises.first { $0.sets.contains { $0.id == live.set } }?.id }
        return ScrollViewReader { scroll in ScrollView {
            VStack(spacing: 12) {
                if let warning = sensors.warning { Text(warning).font(.footnote).foregroundStyle(Color.partial) }
                if log.exercises.isEmpty {
                    Text("Add the first exercise to start logging.").foregroundStyle(.secondary).padding(.vertical, 32)
                }
                ExerciseCards(
                    log: binding, history: library.workouts, liveSet: live(log)?.set, liveReps: live(log)?.reps,
                    movement: countedSet == nil ? active.movement : counter.movement,
                    onCount: { id in Task { await count(id, in: log) } }, onStopCounting: finishCounting
                )
                Button { addsExercise = true } label: { Label("Add exercise", systemImage: "plus") }
                    .buttonStyle(PillButtonStyle(fills: true))
                Button("Discard workout", role: .destructive) { confirmsDiscard = true }
                    // On the button: iOS 26 draws the dialog as a balloon pointing at the view that carries it.
                    .confirmationDialog("Discard this workout?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                        Button("Discard workout", role: .destructive) { active.discard() }
                    }
                    .padding(.top, 12)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 32)
        }
        // So the figure, the count and the curve are all on screen.
        .onChange(of: liveExercise, initial: true) {
            if let liveExercise { withAnimation { scroll.scrollTo(liveExercise, anchor: .top) } }
        }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 8) { WorkoutStats(log: binding, bpm: active.bpm) }
        .screen()
        .navigationTitle(log.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: { Label("Minimize", systemImage: "chevron.down") }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Finish") { showsFinish = true }.disabled(log.doneSets == 0)
            }
        }
        .navigationDestination(isPresented: $showsFinish) { FinishView(log: log) }
        .sheet(isPresented: $addsExercise) {
            ExercisePicker { binding.wrappedValue.exercises.append(LoggedExercise($0, history: library.workouts)) }
        }
        // Restarted whenever the end of the rest changes.
        .task(id: log.restEndsAt) {
            guard let end = log.restEndsAt, end > .now else { return }
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
            if !Task.isCancelled { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        }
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
            library.keep(counter.takeRecording(name: set.exercise, placement: set.placement, reps: reps))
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

/// Always on screen. The rest takes the place of the duration while it runs.
private struct WorkoutStats: View {
    @Binding var log: WorkoutLog
    let bpm: Int?

    var body: some View {
        TimelineView(.periodic(from: log.startedAt, by: 1)) { context in
            HStack(alignment: .top) {
                if let end = log.restEndsAt, end > context.date {
                    Menu {
                        Button("Skip rest", systemImage: "forward.end") { log.restEndsAt = nil }
                        Button("Add 30 seconds", systemImage: "goforward.30") { log.restEndsAt = end.addingTimeInterval(30) }
                    } label: {
                        Stat(title: "Rest", value: Text(clock(end.timeIntervalSince(context.date))), color: .plate)
                    }
                    .buttonStyle(.plain)
                } else {
                    Stat(title: "Duration", value: Text(clock(context.date.timeIntervalSince(log.startedAt))))
                }
                Stat(title: "Volume", value: Text(log.volumeKg.kilograms))
                Stat(title: "Sets", value: Text("\(log.doneSets) of \(log.totalSets)"))
                if let bpm { Stat(title: "Heart rate", value: Text(String(bpm))) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.screen)
    }
}
