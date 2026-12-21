import Core
import Observation
import SwiftUI
import WatchKit

/// Drives one workout: detect the set, confirm, rest, next.
@MainActor
@Observable
final class WorkoutModel {
    enum Step: Equatable {
        case lifting, confirming
        case resting(until: Date)
        case finished
    }

    private(set) var run: WorkoutRun
    private(set) var step = Step.lifting
    private(set) var liveReps: Int?
    var reps = 0
    var weightKg = 0.0
    /// What a sensor counted in the set being confirmed. nil when none did.
    @ObservationIgnored private var counted: Int?

    @ObservationIgnored private let counter: LiveCounter
    @ObservationIgnored private let link: WatchLink
    @ObservationIgnored private var restTimer: Task<Void, Never>?

    private static let file = URL.documentsDirectory.appending(path: "active-workout.json")

    static func saved() -> WorkoutRun? {
        try? JSONDecoder().decode(WorkoutRun.self, from: Data(contentsOf: file))
    }

    init(run: WorkoutRun, counter: LiveCounter, link: WatchLink) {
        self.run = run
        self.counter = counter
        self.link = link
    }

    func begin() async {
        counter.onPhase = { [weak self] in self?.counterChanged($0) }
        link.onPhoneReps = { [weak self] reps, done in
            guard self?.run.exercise?.placement != .wrist else { return }
            self?.detected(reps, done: done)
        }
        // An empty plan, or a resumed workout that only needs saving.
        if run.exercise == nil { finish() } else { await lift() }
    }

    /// Called when the screen goes away; the saved run can be resumed.
    func pause() {
        restTimer?.cancel()
        counter.stop()
        link.onPhoneReps = nil
    }

    func counterChanged(_ phase: LiveCounter.Phase) {
        switch phase {
        case .counting(let count): detected(count, done: false)
        case .done(let count): detected(count, done: true)
        case .off, .waiting: if step == .lifting { liveReps = nil }
        }
    }

    private func detected(_ count: Int, done: Bool) {
        guard step == .lifting else { return }
        if count > (liveReps ?? 0), !done { WKInterfaceDevice.current().play(.click) }
        liveReps = count
        if done, count > 0 { confirm() }
    }

    /// Also reached by tapping Done, when detection missed the end of the set.
    func confirm() {
        guard step == .lifting else { return }
        counted = counter.finishSet() ?? (liveReps == 0 ? nil : liveReps)
        reps = counted ?? run.plannedSet?.reps ?? 1
        weightKg = run.suggestedWeightKg ?? 0
        step = .confirming
        WKInterfaceDevice.current().play(.stop)
    }

    func retry() async {
        guard step == .confirming else { return }
        await lift()
    }

    func accept() {
        guard step == .confirming, let exercise = run.exercise else { return }
        let rest = exercise.rest(after: run.plannedSet?.type)
        if exercise.placement == .wrist {
            // OK was tapped with these reps on screen.
            link.deliver(counter.takeRecording(
                name: exercise.name, pattern: exercise.pattern, placement: .wrist, reps: reps, confirmed: true))
        }
        run.complete(reps: reps, weightKg: weightKg > 0 ? weightKg : nil, counted: counted)
        persist()
        guard run.exercise != nil else {
            finish()
            return
        }
        step = .resting(until: Date(timeIntervalSinceNow: Double(rest)))
        restTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(rest))
            guard !Task.isCancelled else { return }
            if self?.run.exercise?.placement != .wrist { WKInterfaceDevice.current().play(.notification) }
            await self?.lift()
        }
    }

    func endRest() async {
        guard case .resting = step else { return }
        restTimer?.cancel()
        await lift()
    }

    func skipExercise() async {
        restTimer?.cancel()
        run.skipExercise()
        persist()
        if run.exercise == nil { finish() } else { await lift() }
    }

    func finish() {
        restTimer?.cancel()
        counter.stop()
        step = .finished
    }

    /// Returns false when the workout could not be stored; nothing is discarded in that case.
    func save() -> Bool {
        if let workout = run.finished() {
            do { try LocalFiles.write(workout) } catch { return false }
            link.sendPending()
        }
        Self.deleteSaved()
        return true
    }

    static func deleteSaved() {
        try? FileManager.default.removeItem(at: file)
    }

    private func lift() async {
        step = .lifting
        liveReps = nil
        counter.stop()
        // On the machine or in the pocket, the iPhone counts and sends the reps here.
        guard let exercise = run.exercise, exercise.placement == .wrist else { return }
        await counter.start(link.payload.parameters(for: exercise.pattern))
        // Only now is a set counted, so this is the sign to start.
        if counter.phase == .waiting { WKInterfaceDevice.current().play(.notification) }
    }

    private func persist() {
        try? JSONEncoder().encode(run).write(to: Self.file, options: .atomic)
    }
}
