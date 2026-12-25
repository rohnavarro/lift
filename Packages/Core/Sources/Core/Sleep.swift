import Foundation

/// What Apple Health says about a stretch of the night. `asleep` is sleep without a stage (an iPhone, an old watch).
public enum SleepStage: String, Codable, Sendable, CaseIterable {
    case inBed, awake, asleep, core, deep, rem

    public var isAsleep: Bool { self == .asleep || self == .core || self == .deep || self == .rem }
}

public struct SleepSegment: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var stage: SleepStage
    /// The app or device that wrote it, so two of them on the same night aren't added up.
    public var source: String

    public init(start: Date, end: Date, stage: SleepStage, source: String = "") {
        self.start = start
        self.end = end
        self.stage = stage
        self.source = source
    }

    var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

/// The body during the night, from Apple Health. Each is nil when the watch didn't measure it.
public struct NightVitals: Codable, Equatable, Sendable {
    /// Average and lowest heart rate while asleep, in bpm.
    public var heartRate: Double?
    public var lowestHeartRate: Double?
    /// Heart rate variability (SDNN), in ms.
    public var hrv: Double?
    /// Breaths per minute.
    public var respiratoryRate: Double?
    /// Wrist temperature while asleep, in °C.
    public var wristTemperature: Double?
    /// Blood oxygen, 0...1.
    public var oxygen: Double?

    public init(heartRate: Double? = nil, lowestHeartRate: Double? = nil, hrv: Double? = nil, respiratoryRate: Double? = nil,
                wristTemperature: Double? = nil, oxygen: Double? = nil) {
        self.heartRate = heartRate
        self.lowestHeartRate = lowestHeartRate
        self.hrv = hrv
        self.respiratoryRate = respiratoryRate
        self.wristTemperature = wristTemperature
        self.oxygen = oxygen
    }
}

/// One main sleep, named after the morning it ended on.
public struct Night: Codable, Equatable, Sendable, Identifiable {
    /// "yyyy-MM-dd" of the wake-up.
    public var day: String
    /// First and last minute asleep.
    public var bedtime: Date
    public var wake: Date
    /// When the iPhone or the watch saw the user go to bed, if before falling asleep.
    public var inBed: Date?
    public var asleep: TimeInterval
    public var core: TimeInterval
    public var deep: TimeInterval
    public var rem: TimeInterval
    /// Awake time between falling asleep and waking up.
    public var awake: TimeInterval
    /// Times awake for 3 minutes or more.
    public var awakenings: Int
    /// The source has stages (an Apple Watch); otherwise only asleep or not.
    public var hasStages: Bool
    public var segments: [SleepSegment]
    public var vitals: NightVitals?

    public var id: String { day }
    /// From going to bed to falling asleep, when the bed time is known and makes sense.
    public var fallingAsleep: TimeInterval? {
        guard let inBed else { return nil }
        let wait = bedtime.timeIntervalSince(inBed)
        return wait > 0 && wait < 3 * 3600 ? wait : nil
    }
}

public extension Sequence where Element == SleepSegment {
    /// The segment at `date`, or in a gap the nearest one.
    func nearest(to date: Date) -> SleepSegment? {
        func distance(_ segment: SleepSegment) -> TimeInterval {
            Swift.max(0, segment.start.timeIntervalSince(date), date.timeIntervalSince(segment.end))
        }
        return self.min { distance($0) < distance($1) }
    }
}

public enum Sleep {
    /// Five 90-minute cycles, as the alarm plans (`Wake.fullCycles`).
    public static let target: TimeInterval = Double(Wake.fullCycles) * Wake.cycle
    /// Sleep split by a longer gap is a different sleep (a nap, or getting up for good).
    static let gap: TimeInterval = 2 * 3600
    static let shortestAwakening: TimeInterval = 3 * 60

    /// The main sleep of each morning, oldest first. Naps are left out: only the longest sleep that ends on a day counts.
    public static func nights(from segments: [SleepSegment], in zone: TimeZone = .current) -> [Night] {
        let sleep = segments.filter { $0.stage != .inBed && $0.duration > 0 }.sorted { $0.start < $1.start }
        var clusters: [[SleepSegment]] = []
        var end = Date.distantPast
        for segment in sleep {
            if clusters.isEmpty || segment.start.timeIntervalSince(end) > gap {
                clusters.append([segment])
            } else {
                clusters[clusters.count - 1].append(segment)
            }
            end = max(end, segment.end)
        }
        let beds = segments.filter { $0.stage == .inBed }
        var byDay: [String: Night] = [:]
        for cluster in clusters {
            guard let night = night(from: cluster, beds: beds, in: zone) else { continue }
            if let other = byDay[night.day], other.asleep >= night.asleep { continue }
            byDay[night.day] = night
        }
        return byDay.values.sorted { $0.day < $1.day }
    }

    private static func night(from cluster: [SleepSegment], beds: [SleepSegment], in zone: TimeZone) -> Night? {
        // Two sources on one night (the iPhone and the watch) would count it twice: keep the one with stages, then the longest.
        let bySource = Dictionary(grouping: cluster, by: \.source)
        let chosen = bySource.values.max { a, b in
            let stagesA = a.contains { $0.stage == .core || $0.stage == .deep || $0.stage == .rem }
            let stagesB = b.contains { $0.stage == .core || $0.stage == .deep || $0.stage == .rem }
            if stagesA != stagesB { return !stagesA }
            return asleepTime(a) < asleepTime(b)
        }!
        let asleepParts = merged(chosen.filter(\.stage.isAsleep))
        guard let bedtime = asleepParts.first?.start, let wake = asleepParts.last?.end else { return nil }
        let asleep = asleepParts.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
        var gaps = zip(asleepParts, asleepParts.dropFirst()).map { $1.start.timeIntervalSince($0.end) }
        gaps = gaps.filter { $0 >= shortestAwakening }
        func total(_ stage: SleepStage) -> TimeInterval { chosen.filter { $0.stage == stage }.reduce(0) { $0 + $1.duration } }
        let inBed = beds.filter { $0.start < wake && $0.end > bedtime.addingTimeInterval(-3 * 3600) }.map(\.start).min()
        return Night(
            day: Days.key(wake, in: zone), bedtime: bedtime, wake: wake, inBed: inBed.flatMap { $0 < bedtime ? $0 : nil },
            asleep: asleep, core: total(.core), deep: total(.deep), rem: total(.rem),
            awake: max(0, wake.timeIntervalSince(bedtime) - asleep), awakenings: gaps.count,
            hasStages: chosen.contains { $0.stage == .core || $0.stage == .deep || $0.stage == .rem },
            segments: chosen.sorted { $0.start < $1.start }, vitals: nil)
    }

    private static func asleepTime(_ segments: [SleepSegment]) -> TimeInterval {
        merged(segments.filter(\.stage.isAsleep)).reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
    }

    /// Overlapping or touching stretches joined, oldest first.
    static func merged(_ segments: [SleepSegment]) -> [(start: Date, end: Date)] {
        var parts: [(start: Date, end: Date)] = []
        for segment in segments.sorted(by: { $0.start < $1.start }) {
            if let last = parts.last, segment.start <= last.end {
                parts[parts.count - 1].end = max(last.end, segment.end)
            } else {
                parts.append((segment.start, segment.end))
            }
        }
        return parts
    }

    /// Minutes after noon of the evening before, so 23:30 and 00:30 are an hour apart and can be averaged.
    static func minutesAfterNoon(_ date: Date, in zone: TimeZone) -> Double {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minutes = Double(parts.hour! * 60 + parts.minute!)
        return minutes < 12 * 60 ? minutes + 12 * 60 : minutes - 12 * 60
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }

    /// Sleep missing from the target over the last `days` nights before and including `day`, in seconds.
    public static func debt(_ nights: [Night], until day: String, days: Int = 7) -> TimeInterval {
        let first = Days.adding(-(days - 1), to: day)
        return nights.filter { $0.day >= first && $0.day <= day }.reduce(0) { $0 + max(0, target - $1.asleep) }
    }
}

/// A score out of 100 in the spirit of the Apple Watch's: 50 for duration, 30 for a regular bedtime, 20 for few interruptions.
public struct SleepScore: Equatable, Sendable {
    public var total: Int
    public var duration: Int
    /// nil before there are three earlier nights to compare with; the total is then scaled from the other two.
    public var bedtime: Int?
    public var interruptions: Int

    public enum Label: Sendable { case excellent, good, fair, poor }

    public var label: Label {
        switch total {
        case 85...: .excellent
        case 70..<85: .good
        case 50..<70: .fair
        default: .poor
        }
    }

    /// `previous` are earlier nights; the 14 newest before this one set the usual bedtime.
    public init(_ night: Night, previous: [Night], in zone: TimeZone = .current) {
        let hours = night.asleep / 3600
        let low = 3.0, full = Sleep.target / 3600
        duration = Int((50 * min(1, max(0, (hours - low) / (full - low)))).rounded())

        let usual = previous.filter { $0.day < night.day }.sorted { $0.day < $1.day }.suffix(14)
        if usual.count >= 3, let median = Sleep.median(usual.map { Sleep.minutesAfterNoon($0.bedtime, in: zone) }) {
            let off = abs(Sleep.minutesAfterNoon(night.bedtime, in: zone) - median)
            bedtime = Int((30 * min(1, max(0, (120 - off) / 90))).rounded())
        } else {
            bedtime = nil
        }

        let awakeMinutes = night.awake / 60
        let lost = awakeMinutes / 3 + Double(max(0, night.awakenings - 1)) * 2
        interruptions = Int(max(0, 20 - lost).rounded())

        if let bedtime {
            total = duration + bedtime + interruptions
        } else {
            total = Int((Double(duration + interruptions) * 100 / 70).rounded())
        }
    }
}

/// A sign the body is off tonight, against the user's own last two weeks.
public struct VitalNote: Equatable, Sendable {
    public enum Kind: String, Sendable { case heartRate, hrv, respiratoryRate, wristTemperature, oxygen }
    public var kind: Kind
    public var value: Double
    public var usual: Double

    /// Recovery from the notes: none is fine; two or more, or a warm wrist, mean an easy day.
    public static func advice(_ notes: [VitalNote]) -> Recovery {
        if notes.isEmpty { return .good }
        if notes.count >= 2 || notes.contains(where: { $0.kind == .wristTemperature }) { return .rest }
        return .watch
    }

    public enum Recovery: String, Sendable { case good, watch, rest }

    /// Needs 5 earlier nights with the same measure.
    public static func notes(for night: Night, previous: [Night]) -> [VitalNote] {
        guard let vitals = night.vitals else { return [] }
        let usual = previous.filter { $0.day < night.day }.sorted { $0.day < $1.day }.suffix(14).compactMap(\.vitals)
        var notes: [VitalNote] = []
        func check(_ kind: Kind, _ value: KeyPath<NightVitals, Double?>, off: (Double, Double) -> Bool) {
            let history = usual.compactMap { $0[keyPath: value] }
            guard history.count >= 5, let now = vitals[keyPath: value], let normal = Sleep.median(history), off(now, normal) else { return }
            notes.append(VitalNote(kind: kind, value: now, usual: normal))
        }
        check(.heartRate, \.heartRate) { $0 >= $1 + 5 }
        check(.hrv, \.hrv) { $0 <= $1 * 0.8 }
        check(.respiratoryRate, \.respiratoryRate) { $0 >= $1 + 1.5 }
        check(.wristTemperature, \.wristTemperature) { $0 >= $1 + 0.5 }
        if let oxygen = vitals.oxygen, oxygen < 0.93 {
            notes.append(VitalNote(kind: .oxygen, value: oxygen, usual: Sleep.median(usual.compactMap(\.oxygen)) ?? 0.97))
        }
        return notes
    }
}

/// How the user trains after a full night compared with a short one: what only Kilo can tell.
public struct SleepAndTraining: Equatable, Sendable {
    /// Volume after nights of 7 h or more and under 6 h, each as a share of that routine's own average (1 = average).
    public var afterFull: Double
    public var afterShort: Double
    public var fullCount: Int
    public var shortCount: Int

    /// nil until there are two workouts after each kind of night. Workouts are compared with others of the same title,
    /// since a leg day and an arm day move very different weights.
    public static func compare(nights: [Night], workouts: [CompletedWorkout], in zone: TimeZone = .current) -> SleepAndTraining? {
        let byTitle = Dictionary(grouping: workouts.filter { $0.volumeKg > 0 }, by: \.title)
        let average = byTitle.compactMapValues { list in list.count >= 2 ? list.reduce(0) { $0 + $1.volumeKg } / Double(list.count) : nil }
        let night = Dictionary(nights.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        var full: [Double] = [], short: [Double] = []
        for workout in workouts {
            guard let mean = average[workout.title], mean > 0, let slept = night[Days.key(workout.startedAt, in: zone)]?.asleep else { continue }
            let share = workout.volumeKg / mean
            if slept >= 7 * 3600 { full.append(share) } else if slept < 6 * 3600 { short.append(share) }
        }
        guard full.count >= 2, short.count >= 2 else { return nil }
        return SleepAndTraining(
            afterFull: full.reduce(0, +) / Double(full.count), afterShort: short.reduce(0, +) / Double(short.count),
            fullCount: full.count, shortCount: short.count)
    }
}
