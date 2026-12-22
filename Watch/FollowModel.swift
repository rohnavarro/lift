import Core
import Observation
import SwiftUI
import WatchKit

/// Counts the sets of a workout led by the iPhone. It knows every set left, so it goes on while the iPhone is out of reach.
@MainActor
@Observable
final class FollowModel {
    enum Step: Equatable {
        case lifting
        case resting(until: Date)
        case allDone
    }

    private(set) var step = Step.lifting
    private(set) var liveReps: Int?
    /// The set just counted, which can still be corrected. `lift` is what Lift counted.
    private(set) var counted: (
        set: RemoteWorkout.NextSet, reps: Int, lift: Int, confirmed: Bool, slowdown: RepRange.Slowdown?, reserve: Int?
    )?
    private(set) var sets: [RemoteWorkout.NextSet] = []
    /// The set just counted, beside the same one of the last time.
    var change: SetChange? {
        guard let counted, let reps = counted.set.lastReps else { return nil }
        return SetChange(weightKg: counted.set.weightKg, reps: counted.reps, lastWeightKg: counted.set.lastWeightKg, lastReps: reps)
    }

    @ObservationIgnored private let counter: LiveCounter
    @ObservationIgnored private let link: WatchLink
    @ObservationIgnored private var finished: Set<UUID> = []
    @ObservationIgnored private var restTimer: Task<Void, Never>?

    var current: RemoteWorkout.NextSet? { sets.first }

    init(counter: LiveCounter, link: WatchLink) {
        self.counter = counter
        self.link = link
    }

    func begin() async {
        guard let workout = link.workout else { return }
        counter.onPhase = { [weak self] in self?.counterChanged($0) }
        sets = workout.sets.filter { !finished.contains($0.id) }
        if let end = workout.restEndsAt, end > .now { rest(until: end) } else { await lift() }
    }

    /// Called when the screen goes away. Opening it again goes on from what the iPhone knows.
    func pause() {
        restTimer?.cancel()
        counter.stop()
        link.sendLive(reps: 0)
    }

    func workoutChanged(_ workout: RemoteWorkout) async {
        let counting = current?.id
        let knowsCounted = counted.map { last in !workout.sets.contains { $0.id == last.set.id } } ?? true
        // Sent before the iPhone heard about the last sets counted here.
        sets = workout.sets.filter { !finished.contains($0.id) }
        // The iPhone has the others. If one is unchecked there, it is to be done again.
        finished.formIntersection(workout.sets.map(\.id))
        if let end = workout.restEndsAt, end > .now {
            // A set checked by hand on the iPhone, or a longer rest.
            if step != .resting(until: end), liveReps == nil { rest(until: end) }
        } else if case .resting = step {
            if knowsCounted { await lift() }
        } else if current?.id != counting || step == .allDone {
            await lift()
        }
    }

    func counterChanged(_ phase: LiveCounter.Phase) {
        guard step == .lifting else { return }
        switch phase {
        case .counting(let reps): show(reps)
        case .done(let reps): complete(reps)
        case .off, .waiting:
            if liveReps != nil {
                liveReps = nil
                link.sendLive(reps: 0)
            }
        }
    }

    /// Reps counted by the iPhone on the machine: the iPhone logs them itself.
    var iPhoneCounts: Bool { current.map { $0.placement != .wrist } ?? false }

    /// When detection missed the end of the set.
    func done() {
        guard step == .lifting, let set = current else { return }
        let sensed = counter.finishSet() ?? (liveReps == 0 ? nil : liveReps)
        complete(sensed ?? set.reps ?? 1, byHand: sensed == nil)
    }

    func correct(by change: Int) {
        guard let counted else { return }
        let reps = min(max(counted.reps + change, 1), 100)
        self.counted?.reps = reps
        self.counted?.confirmed = true
        link.send(SetResult(setID: counted.set.id, reps: reps, sizes: [], confirmed: true))
    }

    /// The load of a set counted here, which the next ones of the exercise take too, as on the iPhone.
    func setWeight(_ weightKg: Double, of set: RemoteWorkout.NextSet, reps: Int) {
        for i in sets.indices where sets[i].exercise == set.exercise && sets[i].weightKg == set.weightKg {
            sets[i].weightKg = weightKg
        }
        if counted?.set.id == set.id { counted?.set.weightKg = weightKg }
        link.send(SetResult(setID: set.id, reps: reps, sizes: [], weightKg: weightKg))
    }

    func confirm() {
        guard let counted, !counted.confirmed else { return }
        self.counted?.confirmed = true
        link.send(SetResult(setID: counted.set.id, reps: counted.reps, sizes: [], confirmed: true))
    }

    /// How many reps were left, which also confirms the count.
    func answer(_ reserve: Int) {
        guard let counted else { return }
        self.counted?.confirmed = true
        self.counted?.reserve = reserve
        link.send(SetResult(setID: counted.set.id, reps: counted.reps, sizes: [], confirmed: true, reserve: reserve))
    }

    func notASet() async {
        guard let counted else { return }
        link.send(SetResult(setID: counted.set.id, reps: 0, sizes: []))
        finished.remove(counted.set.id)
        sets.insert(counted.set, at: 0)
        self.counted = nil
        await lift()
    }

    func endRest() async {
        guard case .resting = step else { return }
        await lift()
    }

    private func show(_ reps: Int) {
        if reps > (liveReps ?? 0) { WKInterfaceDevice.current().play(.click) }
        guard reps != liveReps else { return }
        liveReps = reps
        link.sendLive(reps: reps)
    }

    private func complete(_ reps: Int, byHand: Bool = false) {
        guard let set = current else { return }
        let sizes = counter.sizes.count == reps ? counter.sizes : []
        counter.stop()
        WKInterfaceDevice.current().play(.stop)
        link.send(SetResult(setID: set.id, reps: reps, sizes: sizes, ranges: counter.ranges, confirmed: byHand ? true : nil))
        if set.placement == .wrist {
            link.deliver(counter.takeRecording(
                name: set.exercise, pattern: set.pattern, placement: .wrist, reps: reps, setID: set.id))
        }
        finished.insert(set.id)
        sets.removeFirst()
        counted = (set, reps, reps, false, byHand ? nil : RepRange.slowdown(counter.ranges, reps: reps), nil)
        liveReps = nil
        rest(until: Date(timeIntervalSinceNow: Double(sets.isEmpty ? 0 : set.restSeconds)))
    }

    private func rest(until end: Date) {
        counter.stop()
        restTimer?.cancel()
        guard !sets.isEmpty else {
            step = .allDone
            return
        }
        step = .resting(until: end)
        restTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            if self?.iPhoneCounts == true { WKInterfaceDevice.current().play(.notification) }
            await self?.lift()
        }
    }

    private func lift() async {
        restTimer?.cancel()
        counter.stop()
        liveReps = nil
        guard let set = current else {
            step = .allDone
            return
        }
        step = .lifting
        counted = nil
        guard !iPhoneCounts else { return }
        await counter.start(link.payload.parameters(for: set.pattern))
        // Only now is a set counted, so this is the sign to start.
        if counter.phase == .waiting { WKInterfaceDevice.current().play(.notification) }
    }
}
