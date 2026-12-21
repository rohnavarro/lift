import Core
import Foundation
import Observation

/// Feeds the sensors into the detector, set after set, until stopped.
@MainActor
@Observable
final class LiveCounter {
    enum Phase: Equatable {
        case off, waiting
        case counting(Int)
        case done(Int)
    }

    private(set) var phase = Phase.off
    /// The set in progress, refreshed twice a second. nil between sets.
    private(set) var movement: SetDetector.Movement?
    @ObservationIgnored private var samples = 0
    /// The set in progress or just finished, with a few seconds before it.
    @ObservationIgnored private var motion: [MotionSample] = []
    /// How complete each rep of the last finished set was, compared to its first.
    @ObservationIgnored private(set) var sizes: [Double] = []
    /// How far each of its reps went. nil when that can't be measured.
    @ObservationIgnored private(set) var ranges: [RepRange]?
    @ObservationIgnored private let sensors: Sensors
    @ObservationIgnored private var detector: SetDetector?
    /// Told of every change as it happens. Views miss changes while the screen is off,
    /// and the end of a set must not be overwritten by the next movement before anyone sees it.
    @ObservationIgnored var onPhase: ((Phase) -> Void)?

    init(sensors: Sensors) {
        self.sensors = sensors
    }

    func start(_ parameters: DetectorParameters) async {
        guard detector == nil else { return }  // tapped twice while the sensors start
        detector = SetDetector(parameters: parameters.endingByPattern, rate: Sensors.sampleRate)
        motion = []
        (sizes, ranges) = ([], nil)  // or a set whose end is missed gets the last one's
        guard await sensors.start(onMotion: { [weak self] in self?.append($0) }) else {
            stop()
            return
        }
        // stop() may have been called while the workout session was starting.
        if detector == nil { sensors.stop() } else if phase == .off { phase = .waiting }
    }

    func stop() {
        guard detector != nil else { return }
        detector = nil
        phase = .off
        movement = nil
        sensors.stop()
    }

    /// Stops and recounts a set that has not ended yet. nil when no set was in progress.
    func finishSet() -> Int? {
        defer { stop() }
        guard case .ended(let reps) = detector?.end(), reps > 0 else { return nil }
        (sizes, ranges) = (detector?.movement?.sizes ?? [], detector?.movement?.ranges)
        return reps
    }

    /// The movement of the set just finished, to be looked at later. Only once for each set.
    func takeRecording(
        name: String, pattern: MovementPattern?, placement: Placement, reps: Int, setID: UUID? = nil, confirmed: Bool? = nil
    ) -> SetRecording? {
        guard let first = motion.first?.t else { return nil }
        defer { motion = [] }
        // Motion timestamps count from boot.
        let startedAt = Date(timeIntervalSinceNow: first - ProcessInfo.processInfo.systemUptime)
        var info = SetRecording.Info.here(name: name, reps: reps, placement: placement, startedAt: startedAt)
        (info.pattern, info.setID, info.confirmed) = (pattern, setID, confirmed)
        return SetRecording(
            info: info,
            motion: motion.map { MotionSample(t: $0.t - first, values: $0.values) }, heartRate: [])
    }

    private func append(_ sample: MotionSample) {
        if phase == .off || phase == .waiting, motion.count >= 2000 { motion.removeFirst(1000) }
        if motion.count < 60_000 { motion.append(sample) }  // ten minutes
        let event = detector?.append(sample)
        switch event {
        case .started: phase = .counting(0)
        case .rep(let count): phase = .counting(count)
        // Fidgeting can look like a rep or two, so a set that short is finished by hand.
        case .ended(let reps):
            (sizes, ranges) = (detector?.movement?.sizes ?? [], detector?.movement?.ranges)
            phase = reps >= SetDetector.fewestReps ? .done(reps) : .waiting
        case nil: break
        }
        if event != nil { onPhase?(phase) }
        samples += 1
        if samples % 50 == 0, let detector {
            if case .counting = phase { movement = detector.movement } else { movement = nil }
        }
    }
}
