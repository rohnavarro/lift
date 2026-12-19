/// Mirrors the constants of analysis/reps.py.
public struct DetectorParameters: Codable, Equatable, Sendable {
    /// Reps are slower than this (Hz).
    public var cutoffHz = 1.2
    /// Activity level (mixed g and rad/s) that starts / ends a set.
    public var enter = 0.045
    public var exit = 0.03
    /// A longer pause (s) ends the set.
    public var maxPause = 3.0
    public var minSet = 3.0
    public var minRep = 1.0
    public var maxRep = 8.0
    /// A rep peak must exceed this share of the signal's 98th percentile, and be this share of a period from the next.
    public var peakHeight = 0.35
    public var peakDistance = 0.7

    /// There are no recordings from this app yet, so no evidence that the patterns need different values: they share one set.
    public static func defaults(for pattern: MovementPattern) -> DetectorParameters {
        DetectorParameters()
    }

    /// Personal calibration from labeled recordings; returns the input unchanged when they don't improve it.
    public func calibrated(with recordings: [SetRecording]) -> DetectorParameters {
        func error(_ p: DetectorParameters) -> Int {
            recordings.reduce(0) { $0 + abs(p.repCount(in: $1) - $1.info.reps) }
        }
        let grid: [(WritableKeyPath<DetectorParameters, Double>, [Double])] = [
            (\.peakHeight, [0.15, 0.25, 0.35, 0.5, 0.65]),
            (\.peakDistance, [0.5, 0.6, 0.7, 0.8]),
            (\.cutoffHz, [0.8, 1.2, 1.6, 2.0]),
        ]
        var best = self
        var lowest = error(self)
        for (key, values) in grid {
            for value in values {
                var candidate = best
                candidate[keyPath: key] = value
                let e = error(candidate)
                if e < lowest { (best, lowest) = (candidate, e) }
            }
        }
        return best
    }

    /// Reps found in the whole recording, without the live counting.
    func repCount(in recording: SetRecording) -> Int {
        guard let first = recording.motion.first, let last = recording.motion.last, last.t > first.t else { return 0 }
        var detector = SetDetector(parameters: self, rate: Double(recording.motion.count - 1) / (last.t - first.t))
        detector.live = false
        var total = 0
        for sample in recording.motion {
            if case .ended(let reps)? = detector.append(sample) { total += reps }
        }
        if case .ended(let reps)? = detector.end() { total += reps }
        return total
    }
}
