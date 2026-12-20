import Foundation

/// How far the device went up and came back down in one rep, in centimeters.
public struct RepRange: Codable, Equatable, Sendable {
    public var up: Double
    public var down: Double

    public init(up: Double, down: Double) {
        self.up = up
        self.down = down
    }

    /// Below this share of the full movement a rep was cut short. In simulated sets it finds 84% of the reps cut to
    /// 25-75%, and blames 3% of the full ones.
    public static let short = 0.75

    /// The full movement, from every rep known: near the longest, but not one that was measured too long.
    /// nil with too few reps to tell.
    public static func full(_ reps: [RepRange]) -> RepRange? {
        guard reps.count >= 5 else { return nil }
        return RepRange(up: percentile(reps.map(\.up), 0.8), down: percentile(reps.map(\.down), 0.8))
    }

    public func share(of full: RepRange) -> RepRange {
        RepRange(up: min(up / max(full.up, 1), 1), down: min(down / max(full.down, 1), 1))
    }
}

extension [CompletedWorkout] {
    /// Every rep measured the last ten times this exercise was done.
    public func ranges(of exercise: String, hevyTemplateID: String?) -> [RepRange] {
        let done = sorted { $0.startedAt > $1.startedAt }.compactMap { workout in
            workout.exercises.first {
                if let id = $0.hevyTemplateID, let hevyTemplateID { id == hevyTemplateID } else { $0.name == exercise }
            }
        }
        return done.prefix(10).flatMap { $0.sets.flatMap { $0.ranges ?? [] } }
    }
}

/// One range per rep of a set, or nil when the movement is not mostly up and down,
/// such as a seated row: nothing on the watch measures the other directions well enough.
///
/// Acceleration integrated twice drifts, but the arm stands still at the top and the bottom of every rep, so each
/// half is integrated alone and corrected to start and end at rest. Averaged with the filtered height, which is wrong
/// in other ways: together they varied less in real sets than either one.
///
/// `lift` is the acceleration along gravity, in g. The marks that gave `count` can include one before or after the
/// set, so there can be one range more or less.
func repRanges(_ lift: [Double], rate: Double, period: Int, count: Int) -> [RepRange]? {
    let n = lift.count
    guard count > 0, n > period, period >= 4 else { return nil }
    let mean = lift.reduce(0, +) / Double(n)
    let lift = lift.map { ($0 - mean) * 981 }

    // The zeros around it let the filter settle.
    let padding = [Double](repeating: 0, count: 3 * period)
    func withoutSlowDrift(_ y: [Double]) -> [Double] {
        let once = highpass(y, rate: rate, cutoff: 0.35 * rate / Double(period))
        return highpass(once.reversed(), rate: rate, cutoff: 0.35 * rate / Double(period)).reversed()
    }
    let allSpeed = withoutSlowDrift(integral(padding + lift + padding, rate: rate))
    let allHeight = withoutSlowDrift(integral(allSpeed, rate: rate))
    let inside = padding.count..<(padding.count + n)
    let speed = Array(allSpeed[inside]), height = Array(allHeight[inside])
    let amplitude = percentile(height, 0.9) - percentile(height, 0.1)

    func quietest(near i: Int) -> Int {
        let reach = max(1, period / 20)
        let nearby = max(0, i - reach)...min(n - 1, i + reach)
        return nearby.min { (a: Int, b: Int) -> Bool in abs(speed[a]) < abs(speed[b]) } ?? i
    }
    func distance(_ from: Int, _ to: Int) -> Double {
        guard to - from >= 3 else { return 0 }
        let v: [Double] = integral(Array(lift[from...to]), rate: rate)
        let slope = (v[v.count - 1] - v[0]) / Double(v.count - 1)
        var sum = 0.0
        for (i, speed) in v.enumerated() { sum += speed - v[0] - slope * Double(i) }
        return abs(sum / rate)
    }
    // A press turns at the top first, a pulldown at the bottom. Either way there is one far point per rep.
    var best: (first: Int, ranges: [RepRange])?
    for sign in [1.0, -1.0] {
        let s: [Double] = height.map { $0 * sign }
        let floor = percentile(s, 0.5) + 0.1 * amplitude
        var far: [Int] = []
        let candidates = (1..<(n - 1)).filter { (i: Int) -> Bool in s[i - 1] < s[i] && s[i] >= s[i + 1] && s[i] > floor }
        for i in candidates.sorted(by: { s[$0] > s[$1] }) where far.allSatisfy({ 5 * abs(i - $0) >= 3 * period }) { far.append(i) }
        // Standing still before the first rep is not a turning point.
        far = far.sorted().filter { i in s[i] - s[max(0, i - period)...i].min()! > 0.3 * amplitude }
        guard !far.isEmpty, abs(far.count - count) <= 1, best == nil || far[0] < best!.first else { continue }
        let ranges = far.indices.map { k -> RepRange in
            let from = k > 0 ? far[k - 1] : max(0, far[k] - period)
            let to = k + 1 < far.count ? far[k + 1] : min(n - 1, far[k] + period)
            let start = (from...far[k]).min { s[$0] < s[$1] }!, end = (far[k]...to).min { s[$0] < s[$1] }!
            let turn = quietest(near: far[k])
            // The filter takes about 6% off the height.
            let out = (distance(quietest(near: start), turn) + 1.06 * (s[far[k]] - s[start])) / 2
            let back = (distance(turn, quietest(near: end)) + 1.06 * (s[far[k]] - s[end])) / 2
            return sign > 0 ? RepRange(up: out, down: back) : RepRange(up: back, down: out)
        }
        best = (far[0], ranges)
    }
    guard let ranges = best?.ranges, percentile(ranges.map { max($0.up, $0.down) }, 0.5) >= 15 else { return nil }
    return ranges
}

private func integral(_ x: [Double], rate: Double) -> [Double] {
    var sum = 0.0
    return x.map { value in
        sum += value / rate
        return sum
    }
}

/// Second-order Butterworth.
private func highpass(_ x: [Double], rate: Double, cutoff: Double) -> [Double] {
    let k = tan(Double.pi * cutoff / rate), s = 2.0.squareRoot()
    let norm = 1 / (1 + s * k + k * k)
    let a1 = 2 * (k * k - 1) * norm, a2 = (1 - s * k + k * k) * norm
    var (x1, x2, y1, y2) = (0.0, 0.0, 0.0, 0.0)
    return x.map { value in
        let y = norm * (value - 2 * x1 + x2) - a1 * y1 - a2 * y2
        (x2, x1, y2, y1) = (x1, value, y1, y)
        return y
    }
}
