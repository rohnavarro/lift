import Core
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
    /// How complete each rep of the last finished set was, compared to its first.
    @ObservationIgnored private(set) var sizes: [Double] = []
    /// How far each of its reps went. nil when that can't be measured.
    @ObservationIgnored private(set) var ranges: [RepRange]?
    @ObservationIgnored private let sensors: Sensors
    @ObservationIgnored private var detector: SetDetector?

    init(sensors: Sensors) {
        self.sensors = sensors
    }

    func start(_ parameters: DetectorParameters) async {
        detector = SetDetector(parameters: parameters.endingByPattern, rate: Sensors.sampleRate)
        phase = .waiting
        guard await sensors.start(onMotion: { [weak self] in self?.append($0) }) else {
            stop()
            return
        }
        // stop() may have been called while the workout session was starting.
        if detector == nil { sensors.stop() }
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

    private func append(_ sample: MotionSample) {
        switch detector?.append(sample) {
        case .started: phase = .counting(0)
        case .rep(let count): phase = .counting(count)
        // Fidgeting can look like a rep or two, so a set that short is finished by hand.
        case .ended(let reps):
            (sizes, ranges) = (detector?.movement?.sizes ?? [], detector?.movement?.ranges)
            phase = reps >= SetDetector.fewestReps ? .done(reps) : .waiting
        case nil: break
        }
        samples += 1
        if samples % 50 == 0, let detector {
            if case .counting = phase { movement = detector.movement } else { movement = nil }
        }
    }
}
