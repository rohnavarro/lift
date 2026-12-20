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
    /// How complete each rep of the last finished set was, compared to its first.
    @ObservationIgnored private(set) var sizes: [Double] = []
    @ObservationIgnored private let sensors: Sensors
    @ObservationIgnored private var detector: SetDetector?

    init(sensors: Sensors) {
        self.sensors = sensors
    }

    func start(_ parameters: DetectorParameters) async {
        var parameters = parameters
        // Reaching for the watch is not a pause, and resting between two reps is not the end: wait for the pattern to break.
        parameters.maxBreak = 2.5
        parameters.maxPause = 6
        detector = SetDetector(parameters: parameters, rate: Sensors.sampleRate)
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
        sensors.stop()
    }

    /// Stops and recounts a set that has not ended yet. nil when no set was in progress.
    func finishSet() -> Int? {
        defer { stop() }
        guard case .ended(let reps) = detector?.end(), reps > 0 else { return nil }
        sizes = detector?.movement?.sizes ?? []
        return reps
    }

    private func append(_ sample: MotionSample) {
        switch detector?.append(sample) {
        case .started: phase = .counting(0)
        case .rep(let count): phase = .counting(count)
        // Fidgeting can look like a set without reps.
        case .ended(let reps):
            sizes = detector?.movement?.sizes ?? []
            phase = reps > 0 ? .done(reps) : .waiting
        case nil: break
        }
    }
}
