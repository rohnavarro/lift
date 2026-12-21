import Foundation

/// One minute of the night as the watch felt it, during the smart alarm's window.
public struct WakeEpoch: Codable, Equatable, Sendable {
    public var start: Date
    /// Seconds of the minute with the wrist moving (`WakeTuning.moving`).
    public var movingSeconds: Int
    /// Average heart rate of the minute, when the watch measured it.
    public var heartRate: Double?

    public init(start: Date, movingSeconds: Int, heartRate: Double? = nil) {
        self.start = start
        self.movingSeconds = movingSeconds
        self.heartRate = heartRate
    }
}

/// Thresholds for the wrist, all in g. Estimates until real mornings calibrate them (docs/sono.md).
public enum WakeTuning {
    /// A second whose acceleration varies more than this is a moving wrist: turning over, reaching, walking.
    public static let moving = 0.01
    /// Below this for two minutes the watch is lying on a table: a wrist always trembles a little with pulse and breath.
    public static let offWrist = 0.0015
}

public enum Motion {
    /// How much the acceleration varied during one second of samples, in g: the standard deviation of its magnitude.
    public static func variation(_ samples: [(x: Double, y: Double, z: Double)]) -> Double {
        guard samples.count > 1 else { return 0 }
        let magnitudes = samples.map { ($0.x * $0.x + $0.y * $0.y + $0.z * $0.z).squareRoot() }
        let mean = magnitudes.reduce(0, +) / Double(magnitudes.count)
        return (magnitudes.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(magnitudes.count)).squareRoot()
    }
}

/// The alarm that rings early when the watch feels light sleep: moving, with the heart speeding up. Watching starts
/// `window` before the alarm, which is the latest it rings. The Apple Watch's own sleep stages only reach Health after
/// the night, so they can't be read here (docs/sono.md).
public struct SmartWake: Codable, Equatable, Sendable {
    public enum Reason: String, Codable, Sendable {
        /// Moving, with the heart faster than earlier in the window.
        case heartRate
        /// Moving for two minutes in a row, or a lot in one.
        case movement
        /// The window ended without light sleep.
        case deadline
    }

    /// The latest it rings.
    public var alarm: Date
    /// 30 minutes is the longest a watch app may run for a smart alarm.
    public var window: TimeInterval

    public static let longestWindow: TimeInterval = 30 * 60

    public init(alarm: Date, window: TimeInterval = SmartWake.longestWindow) {
        self.alarm = alarm
        self.window = min(window, Self.longestWindow)
    }

    public var start: Date { alarm.addingTimeInterval(-window) }

    /// Why to ring now, or nil to keep waiting. `epochs` are finished minutes, oldest first.
    public func decide(_ epochs: [WakeEpoch], now: Date) -> Reason? {
        if now >= alarm { return .deadline }
        let inside = epochs.filter { $0.start >= start.addingTimeInterval(-1) && $0.start < now }
        guard let last = inside.last, last.movingSeconds >= 6 else { return nil }
        let earlier = inside.dropLast().compactMap(\.heartRate)
        if let bpm = last.heartRate, earlier.count >= 3, let usual = Sleep.median(earlier), bpm >= usual + 3 { return .heartRate }
        if last.movingSeconds >= 20 { return .movement }
        if inside.count >= 2, inside[inside.count - 2].movingSeconds >= 3 { return .movement }
        return nil
    }
}

/// After the alarm: proof that the user got up and stayed up, and not that the watch got shaken or left on the table.
/// All three must hold together: steps, a heart that rose from its sleeping rate, and a watch on the wrist.
public struct WakeCheck: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable {
        case waiting
        /// Got up: walked, heart awake, watch on.
        case up
        /// The watch seems to be off the wrist.
        case offWrist
        /// Got up, then lay still again with a sleeping heart.
        case dozing
    }

    public struct Reading: Codable, Equatable, Sendable {
        public var at: Date
        public var value: Double
    }

    public static let stepsNeeded = 30
    /// bpm above the sleeping rate. Standing up alone adds about 10.
    public static let heartRise = 8.0
    /// After getting up, how long the watch keeps checking for a return to bed.
    public static let staysUp: TimeInterval = 15 * 60
    static let dozingFor: TimeInterval = 4 * 60

    public var startedAt: Date
    /// From the night (the smart alarm's window, or Health). nil: the heart isn't checked.
    public var sleepingHeartRate: Double?
    public private(set) var upAt: Date?
    /// Each time the user went back to bed after getting up.
    public private(set) var dozed: [Date] = []
    public private(set) var wasOffWrist = false
    /// Total steps since the check began, with when.
    private var steps: [Reading] = []
    private var heart: [Reading] = []
    /// One per second: how much the wrist moved (`Motion.variation`).
    private var motion: [Reading] = []
    /// Steps already counted when the last return to bed began, so getting up again takes new ones.
    private var stepsBefore = 0

    public init(startedAt: Date, sleepingHeartRate: Double?) {
        self.startedAt = startedAt
        self.sleepingHeartRate = sleepingHeartRate
    }

    public var stepCount: Int { max(0, Int(steps.last?.value ?? 0) - stepsBefore) }
    public var lastHeartRate: Double? { heart.last?.value }

    /// `total` counts from the start of the check.
    public mutating func add(steps total: Int, at date: Date) {
        steps.append(Reading(at: date, value: Double(total)))
        prune(date)
    }

    public mutating func add(heartRate bpm: Double, at date: Date) {
        heart.append(Reading(at: date, value: bpm))
        prune(date)
    }

    public mutating func add(motion variation: Double, at date: Date) {
        motion.append(Reading(at: date, value: variation))
        prune(date)
    }

    private mutating func prune(_ now: Date) {
        let oldest = now.addingTimeInterval(-10 * 60)
        // The newest step total before the cut stays: it is the base for "no new steps".
        if let keep = steps.lastIndex(where: { $0.at < oldest }) { steps.removeFirst(keep) }
        heart.removeAll { $0.at < oldest }
        motion.removeAll { $0.at < oldest }
    }

    public var heartIsAwake: Bool { heartAwake(at: heart.last?.at ?? startedAt) ?? true }

    /// nil when it can't tell: no sleeping rate, or no reading in the last 3 minutes.
    private func heartAwake(at now: Date) -> Bool? {
        guard let sleepingHeartRate else { return nil }
        let recent = heart.filter { $0.at > now.addingTimeInterval(-3 * 60) }.map(\.value)
        guard let highest = recent.max() else { return nil }
        return highest >= sleepingHeartRate + Self.heartRise
    }

    public func isOffWrist(at now: Date) -> Bool {
        let recent = motion.filter { $0.at > now.addingTimeInterval(-120) }
        // Two minutes of seconds, nearly all there, every one of them dead still.
        return recent.count >= 100 && recent.allSatisfy { $0.value < WakeTuning.offWrist }
    }

    /// Call after adding readings; moves the state on and returns it.
    public mutating func update(at now: Date) -> State {
        let offWrist = isOffWrist(at: now)
        if offWrist { wasOffWrist = true }
        guard let upAt else {
            if offWrist { return .offWrist }
            guard stepCount >= Self.stepsNeeded else { return .waiting }
            switch heartAwake(at: now) {
            case true?: break
            case false?: return .waiting
            // Without a heart rate for long, steps alone do it, but twice as many.
            case nil: guard sleepingHeartRate == nil || (stepCount >= 2 * Self.stepsNeeded && now.timeIntervalSince(startedAt) >= 5 * 60) else { return .waiting }
            }
            self.upAt = now
            return .up
        }
        guard now.timeIntervalSince(upAt) < Self.staysUp, now.timeIntervalSince(upAt) >= Self.dozingFor else { return .up }
        let since = now.addingTimeInterval(-Self.dozingFor)
        let stepsThen = steps.last { $0.at <= since }?.value ?? steps.first?.value ?? 0
        let walked = (steps.last?.value ?? 0) > stepsThen
        let moving = motion.filter { $0.at > since && $0.value >= WakeTuning.moving }.count
        let heartAsleep = heartAwake(at: now).map { !$0 } ?? true
        let lowHeart = sleepingHeartRate.map { sleeping in heart.filter { $0.at > since }.allSatisfy { $0.value <= sleeping + 4 } } ?? true
        if !walked, moving < 10, heartAsleep, lowHeart, !offWrist {
            dozed.append(now)
            self.upAt = nil
            stepsBefore = Int(steps.last?.value ?? 0)
            return .dozing
        }
        return .up
    }
}

/// What the watch saw on one morning, sent to the iPhone and on to the server to tune the alarm.
public struct WakeRecord: Codable, Equatable, Sendable {
    /// "yyyy-MM-dd" of the morning.
    public var day: String
    /// The latest the alarm could ring, as planned on the iPhone.
    public var alarm: Date
    public var windowStart: Date?
    public var rangAt: Date?
    public var reason: SmartWake.Reason?
    /// The user stopped the vibration.
    public var stoppedAt: Date?
    public var upAt: Date?
    public var dozed: [Date] = []
    public var offWrist = false
    public var sleepingHeartRate: Double?
    public var epochs: [WakeEpoch] = []

    public init(day: String, alarm: Date) {
        self.day = day
        self.alarm = alarm
    }

    public var fileName: String { "wake-\(day).json" }
    public static func isFile(_ name: String) -> Bool { name.hasPrefix("wake-") && name.hasSuffix(".json") }

    /// The middle of the window's heart rates: the sleeping rate the check compares with.
    public static func sleepingHeartRate(_ epochs: [WakeEpoch]) -> Double? { Sleep.median(epochs.compactMap(\.heartRate)) }
}

/// What the iPhone tells the watch about the next morning.
public struct WakePlan: Codable, Equatable, Sendable {
    public var alarm: Date
    /// The smart alarm's window; 0 rings only at `alarm`.
    public var window: TimeInterval
    /// Ask for proof of getting up after the alarm.
    public var checks: Bool
    /// The usual sleeping heart rate from Health, for when the window measured none.
    public var sleepingHeartRate: Double?

    public init(alarm: Date, window: TimeInterval = SmartWake.longestWindow, checks: Bool = true, sleepingHeartRate: Double? = nil) {
        self.alarm = alarm
        self.window = window
        self.checks = checks
        self.sleepingHeartRate = sleepingHeartRate
    }
}

/// What the watch tells the iPhone when the user got up.
public struct WakeNews: Codable, Equatable, Sendable {
    public var day: String
    public var rangAt: Date?
    public var upAt: Date?

    public init(day: String, rangAt: Date?, upAt: Date?) {
        self.day = day
        self.rangAt = rangAt
        self.upAt = upAt
    }
}
