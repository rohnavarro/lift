import Foundation

/// How far the device went and came back in one rep, in centimeters, along the main direction of the exercise:
/// up and down in an overhead press, forward and back in a seated one.
public struct RepRange: Codable, Equatable, Sendable {
    public var out: Double
    /// nil when the last rep can't be told from putting the weight down.
    public var back: Double?
    /// Peak speed on each way in cm/s, which a pause at either end doesn't change. nil in older workouts.
    public var outSpeed: Double?
    public var backSpeed: Double?

    public init(out: Double, back: Double?, outSpeed: Double? = nil, backSpeed: Double? = nil) {
        self.out = out
        self.back = back
        self.outSpeed = outSpeed
        self.backSpeed = backSpeed
    }

    /// How much slower the last reps of a set were than its first ones, each way: 0.5 is half as fast.
    public struct Slowdown: Equatable, Sendable {
        public var out: Double
        public var back: Double
    }

    /// nil unless the ranges match the reps and at least five speeds are known each way.
    public static func slowdown(_ ranges: [RepRange]?, reps: Int) -> Slowdown? {
        func drop(_ speeds: [Double]) -> Double? {
            guard speeds.count >= 5 else { return nil }
            let start = percentile(Array(speeds.prefix(3)), 0.5)
            return start > 0 ? 1 - speeds.suffix(2).reduce(0, +) / 2 / start : nil
        }
        guard let kept = ranges.flatMap({ fitted($0, to: reps) }),
              let out = drop(kept.compactMap(\.outSpeed)), let back = drop(kept.compactMap(\.backSpeed)) else { return nil }
        return Slowdown(out: out, back: back)
    }

    /// Below this share of the full movement a rep was cut short. In simulated vertical sets it finds 84% of the reps
    /// cut to 25-75%, and blames 3% of the full ones.
    public static let short = 0.75

    /// The full movement, from every rep known: near the longest, but not one that was measured too long.
    /// nil with too few reps to tell.
    public static func full(_ reps: [RepRange]) -> RepRange? {
        let backs = reps.compactMap(\.back)
        guard reps.count >= 5, !backs.isEmpty else { return nil }
        return RepRange(out: percentile(reps.map(\.out), 0.8), back: percentile(backs, 0.8))
    }

    public func share(of full: RepRange) -> RepRange {
        RepRange(out: min(out / max(full.out, 1), 1), back: back.map { min($0 / max(full.back ?? 1, 1), 1) })
    }

    /// How many are whole reps. Putting the weight down goes out and barely comes back, so the last ones are left out
    /// when their way back was far shorter than usual. nil for short movements, which aren't measured well enough.
    static func wholeReps(_ ranges: [RepRange]) -> Int? {
        guard percentile(ranges.map(\.out), 0.5) >= 20 else { return nil }
        let usual = percentile(ranges.map { $0.back ?? 0 }, 0.5)
        var count = ranges.count
        while count > ranges.count - 2, count > 0, (ranges[count - 1].back ?? 0) < 0.6 * usual { count -= 1 }
        return count
    }

    /// Whether the first one is only the weight getting to where the set starts: its way out was far shorter than usual.
    /// Short movements, like curls, aren't measured well enough to tell.
    static func startWithSetup(_ ranges: [RepRange]) -> Bool {
        guard ranges.count >= 4 else { return false }
        let usual = percentile(ranges.map(\.out), 0.5)
        return usual >= 30 && ranges[0].out < 0.4 * usual
    }

    /// Raising the arm and putting the weight down look like a short rep at either end. Once the number of reps is
    /// known, those are left out. nil when the two numbers are too far apart to match.
    public static func fitted(_ ranges: [RepRange], to reps: Int) -> [RepRange]? {
        guard reps > 0, ranges.count >= reps, ranges.count - reps <= 2 else { return nil }
        func size(_ range: RepRange) -> Double { min(range.out, range.back ?? 0) }
        var kept = ranges[...]
        while kept.count > reps {
            if size(kept.first!) < size(kept.last!) { kept.removeFirst() } else { kept.removeLast() }
        }
        if let last = kept.last, let back = last.back, let full = full(Array(kept)), back < short * (full.back ?? 0) {
            kept[kept.endIndex - 1].back = nil
            kept[kept.endIndex - 1].backSpeed = nil
        }
        return Array(kept)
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
        return done.prefix(10).flatMap { $0.sets.flatMap { set in set.ranges.flatMap { RepRange.fitted($0, to: set.reps) } ?? [] } }
    }
}

/// One range per rep of a set with the row where it turned back, or nil when the device barely moved from its place.
///
/// Acceleration integrated twice drifts, but the arm stands still at both ends of every rep, so each half is
/// integrated alone and corrected to start and end at rest. Averaged with the filtered position, which is wrong in
/// other ways: together they varied less in real sets than either one.
///
/// `world` has the acceleration of each row in g as x, y, z, with z along gravity and x and y level. The marks that
/// gave `count` can include a move before or after the set, and so can these.
func repRanges(_ world: [Double], rate: Double, period: Int, count: Int) -> [(turn: Int, range: RepRange)]? {
    let n = world.count / 3
    guard count > 0, n > period, period >= 4 else { return nil }
    let beat = rate / Double(period)  // reps per second
    let columns = (0..<3).map { c -> [Double] in
        let values = stride(from: c, to: n * 3, by: 3).map { world[$0] * 981 }
        let mean = values.reduce(0, +) / Double(n)
        return values.map { $0 - mean }
    }
    // Shaking is faster than the reps, and leaning slower.
    let steady = columns.map { lowpass(highpass($0, rate: rate, cutoff: 0.5 * beat), rate: rate, cutoff: min(2.5 * beat, rate / 4)) }
    let still = [Double](repeating: 0, count: n)
    let forward = dominantAxis([steady[0], steady[1], still])
    func along(_ c: [[Double]]) -> [Double] { (0..<n).map { forward[0] * c[0][$0] + forward[1] * c[1][$0] } }
    func energy(_ x: [Double]) -> Double { x.reduce(0) { $0 + $1 * $1 } }
    // Gravity makes up and down the more precise one, so it wins a draw.
    let isLevel = energy(along(steady)) > energy(steady[2])
    let line = isLevel ? along(columns) : columns[2]

    // The zeros around it let the filter settle.
    let padding = [Double](repeating: 0, count: 3 * period)
    func withoutSlowDrift(_ y: [Double]) -> [Double] {
        let once = highpass(y, rate: rate, cutoff: 0.35 * beat)
        return highpass(once.reversed(), rate: rate, cutoff: 0.35 * beat).reversed()
    }
    let allSpeed = withoutSlowDrift(integral(padding + line + padding, rate: rate))
    let allPositions = withoutSlowDrift(integral(allSpeed, rate: rate))
    let inside = padding.count..<(padding.count + n)
    let speed = Array(allSpeed[inside]), position = Array(allPositions[inside])
    let amplitude = percentile(position, 0.9) - percentile(position, 0.1)

    func quietest(near i: Int) -> Int {
        let reach = max(1, period / 20)
        let nearby = max(0, i - reach)...min(n - 1, i + reach)
        return nearby.min { (a: Int, b: Int) -> Bool in abs(speed[a]) < abs(speed[b]) } ?? i
    }
    func peakSpeed(_ from: Int, _ to: Int) -> Double {
        speed[min(from, to)...max(from, to)].reduce(0) { max($0, abs($1)) }
    }
    func distance(_ from: Int, _ to: Int) -> Double {
        guard to - from >= 3 else { return 0 }
        let v: [Double] = integral(Array(line[from...to]), rate: rate)
        let slope = (v[v.count - 1] - v[0]) / Double(v.count - 1)
        var sum = 0.0
        for (i, speed) in v.enumerated() { sum += speed - v[0] - slope * Double(i) }
        return abs(sum / rate)
    }
    // Each rep goes to a far point and back. Which side is far depends on the exercise: it is the one reached first.
    var best: [(turn: Int, range: RepRange)]?
    for sign in [1.0, -1.0] {
        let s: [Double] = position.map { $0 * sign }
        let floor = percentile(s, 0.5) + 0.1 * amplitude
        var far: [Int] = []
        let candidates = (1..<(n - 1)).filter { (i: Int) -> Bool in s[i - 1] < s[i] && s[i] >= s[i + 1] && s[i] > floor }
        for i in candidates.sorted(by: { s[$0] > s[$1] }) where far.allSatisfy({ 5 * abs(i - $0) >= 3 * period }) { far.append(i) }
        // Standing still before the first rep is not a turning point.
        far = far.sorted().filter { i in s[i] - s[max(0, i - period)...i].min()! > 0.3 * amplitude }
        guard !far.isEmpty, abs(far.count - count) <= 2, best == nil || far[0] < best![0].turn else { continue }
        best = far.indices.map { k in
            let from = k > 0 ? far[k - 1] : max(0, far[k] - period)
            let to = k + 1 < far.count ? far[k + 1] : min(n - 1, far[k] + period)
            let start = (from...far[k]).min { s[$0] < s[$1] }!, end = (far[k]...to).min { s[$0] < s[$1] }!
            let turn = quietest(near: far[k])
            let first = quietest(near: start), last = quietest(near: end)
            // The filter takes about 6% off the distance.
            return (far[k], RepRange(
                out: (distance(first, turn) + 1.06 * (s[far[k]] - s[start])) / 2,
                back: (distance(turn, last) + 1.06 * (s[far[k]] - s[end])) / 2,
                outSpeed: peakSpeed(first, turn), backSpeed: peakSpeed(turn, last)))
        }
    }
    guard let best, percentile(best.map { max($0.range.out, $0.range.back ?? 0) }, 0.5) >= 15 else { return nil }
    return best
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
