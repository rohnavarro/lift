import Foundation

/// Streams motion samples and reports sets and reps as they happen.
///
/// Samples are resampled by their timestamps onto a grid of at most 25 Hz. Everything else runs on that grid:
/// a one-second activity level finds the set, and about twice a second the set so far is analysed the way
/// analysis/reps.py analyses a whole recording. `ended` recounts the finished set once, so it is the number to trust.
public struct SetDetector: Sendable {
    public enum Event: Equatable, Sendable { case started, rep(Int), ended(reps: Int) }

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
    private var active = false
    private var started = false
    private var lastActive = 0
    private var untilAnalysis = 0
    private var reported = 0
    private var queue: [Event] = []

    private static let maxSetSeconds = 300.0
    private static let maxGapSeconds = 10.0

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
        let rows = buffer.count / 9
        if !active {
            guard level > p.enter else {
                buffer.removeFirst(max(0, rows - preroll - 1) * 9)
                return
            }
            active = true
            lastActive = rows - 1
        } else if level > p.exit {
            lastActive = rows - 1
        }
        if !started, lastActive >= preroll + Int(p.minSet * rate) {
            started = true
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

    /// A peak is only trusted once the signal has been falling for a quarter period.
    private mutating func confirmReps(rows: Int) {
        guard let found = repPeaks(buffer, rate: rate, p) else { return }
        let confirmed = found.peaks.filter { $0 < rows - found.period / 4 }.count
        while reported < confirmed {
            reported += 1
            queue.append(.rep(reported))
        }
    }

    private mutating func finish() {
        if started {
            let set = Array(buffer.prefix(max(1, lastActive + 1 - preroll) * 9))
            queue.append(.ended(reps: repPeaks(set, rate: rate, p)?.peaks.count ?? 0))
        }
        buffer.removeFirst(max(0, buffer.count / 9 - preroll - 1) * 9)
        active = false
        started = false
        reported = 0
    }
}

/// Peak rows of the most periodic view of the movement in `x` (9 channels per row), and its period in rows.
func repPeaks(_ x: [Double], rate: Double, _ p: DetectorParameters) -> (peaks: [Int], period: Int)? {
    let n = x.count / 9
    let low = max(1, Int(p.minRep * rate)), high = min(Int(p.maxRep * rate), n * 3 / 5)
    guard low < high else { return nil }

    var best: (score: Double, signal: [Double], period: Int)?
    for group in stride(from: 0, to: 9, by: 3) {  // acceleration, rotation, gravity
        let columns = (0..<3).map { c -> [Double] in
            let y = lowpass(stride(from: group + c, to: x.count, by: 9).map { x[$0] }, rate: rate, cutoff: p.cutoffHz)
            let mean = y.reduce(0, +) / Double(n)
            return y.map { $0 - mean }
        }
        let axis = dominantAxis(columns)
        let signal = (0..<n).map { axis[0] * columns[0][$0] + axis[1] * columns[1][$0] + axis[2] * columns[2][$0] }
        let energy = signal.reduce(0) { $0 + $1 * $1 }
        if energy < 1e-9 { continue }
        // The overlap shrinks with the lag, which rightly favors one rep over two.
        var auto = [Double](repeating: 0, count: high + 1)
        for lag in (low - 1)...high {
            var sum = 0.0
            for i in 0..<(n - lag) { sum += signal[i] * signal[i + lag] }
            auto[lag] = sum / energy
        }
        let peaks = (low..<high).filter { auto[$0 - 1] < auto[$0] && auto[$0] >= auto[$0 + 1] }
        guard let top = peaks.map({ auto[$0] }).max() else { continue }
        // The first strong peak is one rep; later ones are multiples of it.
        guard let period = peaks.first(where: { auto[$0] >= 0.8 * top }) else { continue }
        if best == nil || auto[period] > best!.score { best = (auto[period], signal, period) }
    }
    guard let best else { return nil }
    var signal = best.signal

    // The axis sign is arbitrary; use the side with the sharper, higher peaks.
    if -signal.min()! > signal.max()! { signal = signal.map { -$0 } }
    let height = p.peakHeight * percentile(signal, 0.98)
    let distance = p.peakDistance * Double(best.period)
    var kept: [Int] = []
    let candidates = (1..<(n - 1)).filter { signal[$0 - 1] < signal[$0] && signal[$0] >= signal[$0 + 1] && signal[$0] > height }
    for i in candidates.sorted(by: { signal[$0] > signal[$1] }) where kept.allSatisfy({ Double(abs(i - $0)) >= distance }) {
        kept.append(i)
    }
    return (kept.sorted(), best.period)
}

/// Second-order Butterworth, causal, starting settled so there is no step transient.
private func lowpass(_ x: [Double], rate: Double, cutoff: Double) -> [Double] {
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
private func dominantAxis(_ c: [[Double]]) -> [Double] {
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

private func percentile(_ x: [Double], _ q: Double) -> Double {
    let sorted = x.sorted()
    let position = q * Double(sorted.count - 1)
    let i = Int(position)
    return i + 1 < sorted.count ? sorted[i] + (position - Double(i)) * (sorted[i + 1] - sorted[i]) : sorted[i]
}
