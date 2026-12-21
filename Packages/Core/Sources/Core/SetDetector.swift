import Foundation

/// Streams motion samples and reports sets and reps as they happen.
///
/// Samples are resampled by their timestamps onto a grid of at most 25 Hz. Everything else runs on that grid:
/// a one-second activity level finds the set, and about twice a second the set so far is analysed the way
/// analysis/reps.py analyses a whole recording, so a live count can also drop. `ended` recounts the finished set once, so it is the number to trust.
public struct SetDetector: Sendable {
    public enum Event: Equatable, Sendable { case started, rep(Int), ended(reps: Int) }

    /// What the detector sees: the movement as a single curve, and where it found each rep.
    public struct Movement: Codable, Equatable, Sendable {
        public var curve: [Double]
        public var samplesPerSecond: Double
        /// Indexes into `curve`.
        public var reps: [Int]
        /// How far the device turned in each rep, as a share of the first one. Empty when the first barely turned.
        public var sizes: [Double]
        /// How far each rep went up and down. Only for a finished set, and nil when it can't be measured.
        public var ranges: [RepRange]?

        /// Whether the device is now nearer to where the reps are marked than to where they turn back.
        /// nil before there is a whole rep to compare with.
        public var isFar: Bool? {
            guard reps.count > 0, let last = curve.last else { return nil }
            let recent = curve.suffix(Int(8 * samplesPerSecond))
            guard let low = recent.min(), let high = recent.max(), high > low else { return nil }
            return last > (low + high) / 2
        }

        /// A third of the samples, rounded: enough to draw movements this slow, and small enough to send twice a second.
        public var compact: Movement {
            Movement(
                curve: stride(from: 0, to: curve.count, by: 3).map { (curve[$0] * 1000).rounded() / 1000 },
                samplesPerSecond: samplesPerSecond / 3,
                reps: reps.map { min($0 / 3, (curve.count - 1) / 3) }, sizes: sizes)
        }
    }

    /// The set in progress, refreshed about twice a second; after `ended`, the finished set.
    public private(set) var movement: Movement?

    /// A set that ended by itself with fewer may have been just fidgeting.
    public static let fewestReps = 3

    /// Off for calibration, which only needs the final counts.
    var live = true

    private let p: DetectorParameters
    private let rate: Double
    private let preroll: Int
    private var previous: MotionSample?
    private var nextGrid = 0.0
    private var window: [Double]
    private var windowSum = 0.0
    private var head = 0
    private var buffer: [Double] = []  // 9 channels per grid row; only the preroll while idle
    /// Acceleration as x, y, z with z along gravity, per grid row: the mean of all its samples, as `repRanges` needs little noise.
    private var world: [Double] = []
    private var worldSum = [0.0, 0.0, 0.0]
    private var worldCount = 0.0
    private var active = false
    private var started = false
    private var lastActive = 0
    private var untilAnalysis = 0
    private var reported = 0
    private var ignored = 0
    /// The peak before the first rep. Remembered because the rep in progress can make it look like a rep again.
    private var setup: Int?
    private var queue: [Event] = []

    private static let maxSetSeconds = 300.0
    private static let maxGapSeconds = 10.0
    private static let longestSetupSeconds = 8
    private static let longestFirstPause = 2.0
    private static let leftPostureSeconds = 1.0
    private static let leftPostureMargin = 0.15

    public init(parameters: DetectorParameters, rate: Double = 100) {
        p = parameters
        self.rate = min(25, max(rate, 1))
        preroll = Int(self.rate / 2)  // the activity window looks back; reps.py's looks both ways
        window = [Double](repeating: 0, count: Int(self.rate))
    }

    /// Samples that are out of order, repeated, non-finite or short of the nine motion channels are ignored.
    /// A burst of events (after a gap, say) is delivered one per call.
    public mutating func append(_ sample: MotionSample) -> Event? {
        if sample.values.count >= 9, sample.t.isFinite, sample.values.prefix(9).allSatisfy(\.isFinite),
           sample.t > (previous?.t ?? -.infinity) {
            resample(sample)
        }
        return queue.isEmpty ? nil : queue.removeFirst()
    }

    /// Ends a set in progress, for a recording that stops before the pause that would end it.
    public mutating func end() -> Event? {
        queue.removeAll { if case .rep = $0 { true } else { false } }
        finish()
        return queue.isEmpty ? nil : queue.removeFirst()
    }

    private mutating func resample(_ sample: MotionSample) {
        let step = 1 / rate
        for (i, value) in worldAcceleration(sample.values).enumerated() { worldSum[i] += value }
        worldCount += 1
        guard let a = previous, sample.t - a.t <= Self.maxGapSeconds else {
            finish()  // a gap this long loses the set
            previous = sample
            nextGrid = sample.t + step
            advance(Array(sample.values.prefix(9)))
            return
        }
        while nextGrid <= sample.t {
            let f = (nextGrid - a.t) / (sample.t - a.t)
            advance((0..<9).map { a.values[$0] + f * (sample.values[$0] - a.values[$0]) })
            nextGrid += step
        }
        previous = sample
    }

    private mutating func advance(_ row: [Double]) {
        let power = row[0] * row[0] + row[1] * row[1] + row[2] * row[2]
            + 0.01 * (row[3] * row[3] + row[4] * row[4] + row[5] * row[5])
        windowSum += power - window[head]
        window[head] = power
        head = (head + 1) % window.count
        let level = (max(windowSum, 0) / Double(window.count)).squareRoot()

        buffer += row
        world += worldCount > 0 ? worldSum.map { $0 / worldCount } : world.isEmpty ? [0, 0, 0] : Array(world.suffix(3))
        (worldSum, worldCount) = ([0, 0, 0], 0)
        let rows = buffer.count / 9
        if !active {
            guard level > p.enter else {
                buffer.removeFirst(max(0, rows - preroll - 1) * 9)
                world.removeFirst(max(0, rows - preroll - 1) * 3)
                return
            }
            active = true
            lastActive = rows - 1
        } else if level > p.exit {
            lastActive = rows - 1
        }
        if !started, lastActive >= preroll + Int(p.minSet * rate) {
            started = true
            movement = nil
            untilAnalysis = 0
            queue.append(.started)
        }
        if rows - 1 - lastActive > Int(p.maxPause * rate) || Double(rows) >= Self.maxSetSeconds * rate {
            finish()
        } else if started && live {
            untilAnalysis -= 1
            if untilAnalysis <= 0 {
                untilAnalysis = Int(rate / 2)
                confirmReps(rows: rows)
            }
        }
    }

    /// The peaks, without the first when it was only the weight getting to where the set starts.
    private mutating func reps(in set: [Double]) -> (peaks: [Int], period: Int, curve: [Double], ignored: Int, ranges: [RepRange]?, all: [Int])? {
        guard var found = repPeaks(set, rate: rate, p) else { return nil }
        let all = found.peaks
        // Grabbing the weight, when no rep followed it for the time of two.
        while found.peaks.count >= 4, Double(found.peaks[1] - found.peaks[0]) > Self.longestFirstPause * Double(found.period) {
            found.peaks.removeFirst()
            found.ignored += 1
        }
        var ranges = repRanges(Array(world.prefix(set.count / 3)), rate: rate, period: found.period, count: found.peaks.count)
        let rows = set.count / 9
        var setupAllowed = true
        if let moves = ranges, found.peaks.count >= 4, let whole = RepRange.wholeReps(moves.map(\.range)), found.peaks.count - whole == 1 {
            // A rep's top at either end of the set can peak once more as the set starts or stops, while the position
            // goes out and back one time less: the mark nearer the edge of the set is the extra one.
            // A mark at the very end can also be the next rep just starting, as when the set stopped on a rep's top.
            // A half rep at the end, short both ways, is the extra one however long the user then stood still,
            // and getting the weight into place can still be left out at the start.
            let toEnd = rows - 1 - found.peaks[found.peaks.count - 1]
            let halfAtEnd = whole < moves.count && moves[moves.count - 1].range.out < 0.6 * percentile(moves.map(\.range.out), 0.5)
            setupAllowed = halfAtEnd
            if !halfAtEnd, found.peaks[0] < toEnd {
                found.peaks.removeFirst()
                found.ignored += 1
            } else if Double(toEnd) >= 0.1 * Double(found.period) {
                found.peaks.removeLast()
                found.ignored += 1
            }
        }
        if setupAllowed, let moves = ranges, found.peaks.count >= 4, RepRange.startWithSetup(moves.map(\.range)),
           2 * abs(found.peaks[0] - moves[0].turn) < found.period, startsIrregularly(found.peaks, period: found.period) {
            setup = found.peaks[0]
            ranges?.removeFirst()
        }
        if let setup, let first = found.peaks.first, 2 * abs(first - setup) < found.period {
            found.peaks.removeFirst()
            found.ignored += 1
        }
        return (found.peaks, found.period, found.curve, found.ignored, ranges?.map(\.range), all)
    }

    /// Whether the first rep came at another pace than the others: getting into position isn't paced like a rep.
    private func startsIrregularly(_ peaks: [Int], period: Int) -> Bool {
        let gaps = zip(peaks, peaks.dropFirst()).map { Double($1 - $0) }
        let usual = percentile(gaps, 0.5)
        return abs(gaps[0] - usual) > 0.15 * usual
    }

    /// A peak is only trusted once the signal has been falling for a quarter period.
    private mutating func confirmReps(rows: Int) {
        // Like finish(), leave out the stillness after the last movement.
        let set = lastActive < rows - 1 ? Array(buffer.prefix(max(1, lastActive + 1 - preroll) * 9)) : buffer
        guard let found = reps(in: set) else { return }
        let confirmed = found.peaks.filter { $0 < rows - found.period / 4 }
        movement = Movement(
            curve: found.curve, samplesPerSecond: rate, reps: confirmed,
            sizes: repSizes(set, rate: rate, peaks: confirmed, period: found.period, p))
        // The count only drops for a mark that turned out not to be a rep, not when the estimates waver.
        let corrected = max(confirmed.count, reported - max(0, found.ignored - ignored))
        ignored = found.ignored
        if corrected < reported {
            reported = corrected
            queue.append(.rep(reported))
        }
        while reported < confirmed.count {
            reported += 1
            queue.append(.rep(reported))
        }
        if let maxBreak = p.maxBreak, found.all.count >= 4, let last = found.all.last,
           Double(rows - 1 - last) > maxBreak * Double(found.period) || hasLeftPosture(reps: found.all) {
            if !hasLeftPosture(reps: found.all), forgetSetup(maxBreak: maxBreak) { return }
            finish()
        }
    }

    /// Picking up the weight can be strong enough to hide the reps after it, which looks like the end of the set.
    /// Leaves it out when the reps go on without it. Only the first seconds, so that a set which did end still ends.
    private mutating func forgetSetup(maxBreak: Double) -> Bool {
        let rows = buffer.count / 9
        for seconds in 1...Self.longestSetupSeconds {
            let cut = Int(Double(seconds) * rate)
            guard rows - cut > Int(2 * p.minSet * rate), lastActive > cut else { return false }
            guard let found = repPeaks(Array(buffer.dropFirst(cut * 9)), rate: rate, p), found.peaks.count >= 2,
                  let last = found.peaks.last, Double(rows - cut - 1 - last) <= maxBreak / 2 * Double(found.period) else { continue }
            buffer.removeFirst(cut * 9)
            world.removeFirst(cut * 3)
            lastActive -= cut
            setup = nil
            ignored = 0
            reported = min(reported, found.peaks.count)
            return true
        }
        return false
    }

    /// The arm came down, or reached for the watch: for a while now, it has been held unlike at any moment of the reps.
    private func hasLeftPosture(reps: [Int]) -> Bool {
        let rows = buffer.count / 9, recent = rows - Int(Self.leftPostureSeconds * rate)
        guard let first = reps.first, let last = reps.last, last < recent else { return false }
        let typical: [Double] = (6..<9).map { c in percentile(reps.map { buffer[$0 * 9 + c] }, 0.5) }
        func distance(_ row: Int) -> Double {
            let gravity = buffer[(row * 9 + 6)..<(row * 9 + 9)]
            return zip(gravity, typical).reduce(0.0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }.squareRoot()
        }
        let usual = (first...last).map(distance).max() ?? 0
        return (recent..<rows).allSatisfy { distance($0) > usual + Self.leftPostureMargin }
    }

    private mutating func finish() {
        if started {
            setup = nil  // judged anew with the whole set
            let set = Array(buffer.prefix(max(1, lastActive + 1 - preroll) * 9))
            let found = reps(in: set)
            movement = found.map {
                Movement(
                    curve: $0.curve, samplesPerSecond: rate, reps: $0.peaks,
                    sizes: repSizes(set, rate: rate, peaks: $0.peaks, period: $0.period, p),
                    ranges: $0.ranges)
            }
            queue.append(.ended(reps: found?.peaks.count ?? 0))
        }
        buffer.removeFirst(max(0, buffer.count / 9 - preroll - 1) * 9)
        world.removeFirst(max(0, world.count / 3 - preroll - 1) * 3)
        active = false
        started = false
        reported = 0
        ignored = 0
        setup = nil
    }
}

/// Level x and y come from the attitude, whose quaternion turns the device into the world; without one they are zero.
private func worldAcceleration(_ v: [Double]) -> [Double] {
    let vertical = v[0] * v[6] + v[1] * v[7] + v[2] * v[8]
    guard v.count >= 13, v[9...12].allSatisfy(\.isFinite) else { return [0, 0, vertical] }
    let (w, x, y, z) = (v[9], v[10], v[11], v[12])
    let level0 = (1 - 2 * (y * y + z * z)) * v[0] + 2 * (x * y - w * z) * v[1] + 2 * (x * z + w * y) * v[2]
    let level1 = 2 * (x * y + w * z) * v[0] + (1 - 2 * (x * x + z * z)) * v[1] + 2 * (y * z - w * x) * v[2]
    return [level0, level1, vertical]
}

/// Peak rows of the clearest view of the movement in `x` (9 channels per row), how many rows one rep takes,
/// that view, and how many peaks were not reps.
///
/// Lifting and lowering can look alike to one sensor, which would count a rep twice. A rep is over when every
/// sensor repeats at once: halfway through, the rotation has the opposite sign.
func repPeaks(_ x: [Double], rate: Double, _ p: DetectorParameters) -> (peaks: [Int], period: Int, curve: [Double], ignored: Int)? {
    let n = x.count / 9
    let low = max(1, Int(p.minRep * rate)), high = min(Int(p.maxRep * rate), n * 3 / 5)
    guard low < high else { return nil }

    var groups: [(isGravity: Bool, columns: [[Double]])] = []
    var auto = [Double](repeating: 0, count: high + 1)
    // Acceleration, rotation, gravity; below these levels a sensor is mostly noise.
    for (group, quietest) in [(0, 0.02), (3, 0.1), (6, 0.03)] {
        let columns = (0..<3).map { c -> [Double] in
            let y = lowpass(stride(from: group + c, to: x.count, by: 9).map { x[$0] }, rate: rate, cutoff: p.cutoffHz)
            let mean = y.reduce(0, +) / Double(n)
            return y.map { $0 - mean }
        }
        let energy = columns.reduce(0) { $0 + correlation($1, lag: 0) }
        guard (energy / Double(n)).squareRoot() >= quietest else { continue }
        groups.append((group == 6, columns))
        // The overlap shrinks with the lag, which rightly favors one rep over two.
        for lag in (low - 1)...high {
            auto[lag] += columns.reduce(0) { $0 + correlation($1, lag: lag) } / energy
        }
    }
    let peaks = (low..<high).filter { auto[$0 - 1] < auto[$0] && auto[$0] >= auto[$0 + 1] }
    // The first strong peak is one rep; later ones are multiples of it.
    guard let top = peaks.map({ auto[$0] }).max(), top > 0,
          let period = peaks.first(where: { auto[$0] >= 0.7 * top }) else { return nil }

    var signal: [Double] = []
    var regularity = -Double.infinity
    for (_, held) in groups {
        // Raising the arm or slowly tilting it can outweigh the reps, so only what changes within a rep counts here.
        let columns = held.map { withoutDrift($0, width: period * 3 / 2) }
        let axis = dominantAxis(columns)
        let candidate = (0..<n).map { axis[0] * columns[0][$0] + axis[1] * columns[1][$0] + axis[2] * columns[2][$0] }
        let score = correlation(candidate, lag: period) / correlation(candidate, lag: 0)
        if score > regularity { (signal, regularity) = (candidate, score) }
    }

    // The axis sign is arbitrary; use the side with the higher peaks, not counting the odd extreme one.
    if -percentile(signal, 0.02) > percentile(signal, 0.98) { signal = signal.map { -$0 } }
    let height = p.peakHeight * percentile(signal, 0.98)
    let distance = p.peakDistance * Double(period)
    var kept: [Int] = []
    let candidates = (1..<(n - 1)).filter { signal[$0 - 1] < signal[$0] && signal[$0] >= signal[$0 + 1] && signal[$0] > height }
    for i in candidates.sorted(by: { signal[$0] > signal[$1] }) where kept.allSatisfy({ Double(abs(i - $0)) >= distance }) {
        kept.append(i)
    }
    let held = dropMovesAroundTheSet(x, peaks: kept.sorted(), period: period)
    let reps = dropSetupAndRelease(groups, peaks: held, period: period, maxSetup: p.maxSetup)
    return (reps, period, signal, kept.count - reps.count)
}

/// Getting into position and putting the weight down peak too, but with the device held unlike in the other reps.
private func dropMovesAroundTheSet(_ x: [Double], peaks: [Int], period: Int) -> [Int] {
    guard peaks.count >= 4 else { return peaks }  // too few to tell what is typical
    let n = x.count / 9, reach = max(1, period / 8)
    let postures = peaks.map { peak -> [Double] in
        let rows = max(0, peak - reach)...min(n - 1, peak + reach)
        return (6..<9).map { c in rows.reduce(0) { $0 + x[$1 * 9 + c] } / Double(rows.count) }
    }
    let typical = (0..<3).map { c in percentile(postures.map { $0[c] }, 0.5) }
    let isRep = postures.map { p in zip(p, typical).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }.squareRoot() <= 0.8 }
    guard let first = isRep.firstIndex(of: true), let last = isRep.lastIndex(of: true) else { return peaks }
    return Array(peaks[first...last])
}

/// Letting go of the weight peaks too, about when the next rep would, but nothing before that peak is like a rep.
///
/// Grabbing it is ambiguous: the first peak can end the setup or be the first rep, so only calibration sets `maxSetup`.
private func dropSetupAndRelease(
    _ groups: [(isGravity: Bool, columns: [[Double]])], peaks: [Int], period: Int, maxSetup: Double?
) -> [Int] {
    guard peaks.count >= 4 else { return peaks }
    // How much the half rep before each peak differs from the typical one, relative to the size of the movement.
    var odd = [Double](repeating: 0, count: peaks.count)
    for (isGravity, columns) in groups {
        var difference = odd.map { _ in 0.0 }, size = 0.0
        for column in columns {
            var moves = peaks.map { peak in Array(column[max(0, peak - period / 2)...peak]) }
            if isGravity {  // how the device is held drifts during a set
                moves = moves.map { move in move.map { [mean = move.reduce(0, +) / Double(move.count)] in $0 - mean } }
            }
            // Aligned at the peak: the first move may start before the recording does.
            let typical = (0...(period / 2)).map { back in
                percentile(moves.compactMap { back < $0.count ? $0[$0.count - 1 - back] : nil }, 0.5)
            }
            let mean = typical.reduce(0, +) / Double(typical.count)
            size += typical.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(typical.count)
            for (i, move) in moves.enumerated() {
                difference[i] += zip(move.reversed(), typical).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) } / Double(move.count)
            }
        }
        for i in odd.indices { odd[i] += difference[i] / max(size, 1e-9) / Double(groups.count) }
    }
    // When every rep is a bit different, being different doesn't make the last one a release.
    let limit = max(2.5, 2.5 * percentile(odd, 0.5))
    var reps = peaks[...]
    while reps.count > 3, odd[reps.endIndex - 1] > limit { reps.removeLast() }
    if let maxSetup, reps.count > 3, odd[0] > maxSetup { reps.removeFirst() }
    return Array(reps)
}

/// Angle covered around each peak, relative to the first. A peak can be anywhere in its rep, even at the bottom:
/// this window always reaches the top of one rep and stays out of most of the next.
///
/// Without rotation there is no reliable way to tell the distance travelled: integrating acceleration twice was
/// typically off by 11 points even in simulated sets.
private func repSizes(_ x: [Double], rate: Double, peaks: [Int], period: Int, _ p: DetectorParameters) -> [Double] {
    let n = x.count / 9
    let delay = Int(rate * 2.0.squareRoot() / (2 * Double.pi * p.cutoffHz))  // the marks come from the filtered signal
    let angles = (3..<6).map { c -> [Double] in
        let mean = stride(from: c, to: x.count, by: 9).reduce(0) { $0 + x[$1] } / Double(n)
        var angle = 0.0
        let y = stride(from: c, to: x.count, by: 9).map { i -> Double in
            angle += (x[i] - mean) / rate
            return angle
        }
        let center = y.reduce(0, +) / Double(n)
        return y.map { $0 - center }
    }
    let axis = dominantAxis(angles)
    let ranges = peaks.map { peak -> Double in
        let middle = max(0, peak - delay)
        let turn = (max(0, middle - period / 4)...min(n - 1, middle + period / 2)).map {
            axis[0] * angles[0][$0] + axis[1] * angles[1][$0] + axis[2] * angles[2][$0]
        }
        return turn.max()! - turn.min()!
    }
    guard let first = ranges.first, first >= 0.35 else { return [] }
    return ranges.map { $0 / first }
}

private func correlation(_ x: [Double], lag: Int) -> Double {
    var sum = 0.0
    for i in 0..<(x.count - lag) { sum += x[i] * x[i + lag] }
    return sum
}

/// Subtracts the average of the `width` rows around each one, or of those that exist near the ends.
private func withoutDrift(_ x: [Double], width: Int) -> [Double] {
    var sums = [0.0]
    for value in x { sums.append(sums.last! + value) }
    return x.indices.map { i in
        let from = max(0, i - width / 2), to = min(x.count, i + width / 2 + 1)
        return x[i] - (sums[to] - sums[from]) / Double(to - from)
    }
}

/// Second-order Butterworth, causal, starting settled so there is no step transient.
func lowpass(_ x: [Double], rate: Double, cutoff: Double) -> [Double] {
    let k = tan(Double.pi * cutoff / rate), s = 2.0.squareRoot()
    let norm = 1 / (1 + s * k + k * k)
    let b = k * k * norm, a1 = 2 * (k * k - 1) * norm, a2 = (1 - s * k + k * k) * norm
    var y = x
    var (x1, x2, y1, y2) = (x[0], x[0], x[0], x[0])
    for i in x.indices {
        y[i] = b * (x[i] + 2 * x1 + x2) - a1 * y1 - a2 * y2
        (x1, x2, y1, y2) = (x[i], x1, y[i], y1)
    }
    return y
}

/// Principal axis of three columns, by power iteration on their covariance.
func dominantAxis(_ c: [[Double]]) -> [Double] {
    let cov = (0..<3).map { a in (0..<3).map { b in zip(c[a], c[b]).reduce(0) { $0 + $1.0 * $1.1 } } }
    var v = [1, 0.5, 0.25]
    for _ in 0..<100 {
        let w = (0..<3).map { a in (0..<3).reduce(0) { $0 + cov[a][$1] * v[$1] } }
        let norm = w.reduce(0) { $0 + $1 * $1 }.squareRoot()
        if norm == 0 { break }
        v = w.map { $0 / norm }
    }
    return v
}

func percentile(_ x: [Double], _ q: Double) -> Double {
    let sorted = x.sorted()
    let position = q * Double(sorted.count - 1)
    let i = Int(position)
    return i + 1 < sorted.count ? sorted[i] + (position - Double(i)) * (sorted[i + 1] - sorted[i]) : sorted[i]
}
