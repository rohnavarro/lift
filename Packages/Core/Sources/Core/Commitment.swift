import Foundation

/// How sure we are that a day counts, from weakest to strongest.
public enum Proof: Int, Codable, Comparable, Sendable {
    case none, leftHome, atGym, workout
    public static func < (a: Proof, b: Proof) -> Bool { a.rawValue < b.rawValue }
}

/// A change of the training days or of the vacations. It is recorded when asked and counts from `day`, never earlier,
/// so no change can excuse today or rewrite a day that went by. Every day is judged with the rules in force for it.
public struct RuleChange: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case trainingDays, vacations }
    public var kind: Kind
    /// When it was asked.
    public var at: Date
    /// The local day it counts from: the next Monday for training days, tomorrow at the earliest for vacations.
    public var day: String
    /// Drops a pending change by going back to what was in force.
    public var cancel: Bool
    /// The whole list from `day` on (1 for Monday through 7 for Sunday), for `.trainingDays`.
    public var trainingDays: [Int]?
    /// The whole list from `day` on, both ends included, for `.vacations`.
    public var vacations: [ClosedRange<String>]?

    public init(kind: Kind, at: Date, day: String, cancel: Bool = false, trainingDays: [Int]? = nil, vacations: [ClosedRange<String>]? = nil) {
        self.kind = kind
        self.at = at
        self.day = day
        self.cancel = cancel
        self.trainingDays = trainingDays
        self.vacations = vacations
    }
}

/// The rules of the commitment to go to the gym. Days are local calendar days written as "yyyy-MM-dd".
/// The training days and the vacations depend on the day: ask with `trainingDays(on:)`, `weeklyGoal(on:)` and `isVacation(_:)`.
public struct CommitmentRules: Codable, Equatable, Sendable {
    /// The weakest proof that still makes a day count.
    public var minimumProof = Proof.leftHome
    /// Leaving this far from home counts as leaving.
    public var homeRadiusMeters = 200.0
    /// Leaving usually happens before noon and never after this hour, so from it the coach knows you stayed home
    /// and starts talking. Leaving later still counts, unless the day's miss report is already filed.
    public var checkInHour = 15
    /// The alarm rings inside this window, in minutes after midnight: the same time every day, set in the app.
    public var wakeWindow = 8 * 60...8 * 60 + 30
    /// What the user set, oldest first. Without any, `startingTrainingDays` and `startingVacations` rule every day.
    public var changes: [RuleChange] = []

    /// The planned gym days before any change, 1 for Monday through 7 for Sunday. The goal is their number, but it counts any day;
    /// a planned day skipped is a miss.
    public static let startingTrainingDays: Set<Int> = [1, 2, 3, 5, 6]
    /// Days that neither count nor fail, both ends included.
    public static let startingVacations: [ClosedRange<String>] = [("2026-12-29"..."2027-01-09")]

    /// Through this day the commitment is only a test: days and penalties are judged as ever, but nothing locks and the app
    /// says what would. A miss of the test brings no penalty after it either.
    public static let testUntil = "2027-01-10"

    public static func isTest(_ day: String) -> Bool { day <= testUntil }

    public init() {}

    /// The last change of `kind` counting from `day` or before; a later one of the same day wins.
    private func latest(_ kind: RuleChange.Kind, on day: String) -> RuleChange? {
        var best: RuleChange?
        for change in changes where change.kind == kind && change.day <= day && change.day >= best?.day ?? "" { best = change }
        return best
    }

    public func trainingDays(on day: String) -> Set<Int> {
        latest(.trainingDays, on: day)?.trainingDays.map(Set.init) ?? Self.startingTrainingDays
    }

    /// The number of training days: what a week asks.
    public func weeklyGoal(on day: String) -> Int { trainingDays(on: day).count }

    public func vacations(on day: String) -> [ClosedRange<String>] { latest(.vacations, on: day)?.vacations ?? Self.startingVacations }

    public func isVacation(_ day: String) -> Bool { vacations(on: day).contains { $0.contains(day) } }

    public func isTrainingDay(_ day: String) -> Bool { !isVacation(day) && trainingDays(on: day).contains(Days.weekday(day)) }

    /// The Monday a change of training days asked on `today` counts from.
    public static func nextMonday(after today: String) -> String { Days.adding(8 - Days.weekday(today), to: today) }

    /// The training days from the next Monday on, when they differ from today's.
    public func pendingTrainingDays(today: String) -> (from: String, days: Set<Int>)? {
        let monday = Self.nextMonday(after: today), days = trainingDays(on: monday)
        return days == trainingDays(on: today) ? nil : (monday, days)
    }

    /// The vacations from tomorrow on, when they differ from today's.
    public func pendingVacations(today: String) -> [ClosedRange<String>]? {
        let list = vacations(on: Days.adding(1, to: today))
        return list == vacations(on: today) ? nil : list
    }

    /// Whether `list` can replace today's vacations: today and the days before stay as they are, so a vacation starts
    /// tomorrow at the earliest, a running one only has its end moved to today or later, and a past one is untouched.
    public func allowsVacations(_ list: [ClosedRange<String>], today: String) -> Bool {
        let past = { (list: [ClosedRange<String>]) in Self.merged(list.filter { $0.lowerBound <= today }.map { $0.lowerBound...min($0.upperBound, today) }) }
        return past(list) == past(vacations(on: today))
    }

    static func merged(_ ranges: [ClosedRange<String>]) -> [ClosedRange<String>] {
        var result: [ClosedRange<String>] = []
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = result.last, range.lowerBound <= Days.adding(1, to: last.upperBound) {
                result[result.count - 1] = last.lowerBound...max(last.upperBound, range.upperBound)
            } else {
                result.append(range)
            }
        }
        return result
    }
}

/// Why today is a penalty day.
public enum PenaltyReason: String, Codable, Sendable {
    /// Yesterday and the day before were both missed: a training day, then the day that had become a must.
    case twoInARow
    /// Yesterday the week's goal became out of reach.
    case weekLost
}

public struct WeekStatus: Equatable, Sendable {
    /// Days done this week, Monday first, today included.
    public let done: Int
    /// Fewer than the weekly goal when the week has vacation days.
    public let goal: Int
    public let isVacation: Bool
    /// Yesterday was a planned day and was not done. Missing two days in a row is not allowed.
    public let missedYesterday: Bool
    /// Today cannot be skipped: yesterday was missed, or the week needs every day left.
    public let mustGoToday: Bool
    public let doneToday: Bool
    public let plannedToday: Bool
    /// Empty on a normal day. On a penalty day only the gym counts and the review no longer unlocks anything.
    public let penalty: [PenaltyReason]
    /// Today's proof already lifts the lock: leaving home, or only the gym on a penalty day.
    public let unlockedToday: Bool
    /// Left home on a penalty day: the day counts, but only the gym unlocks it.
    public var gymDue: Bool { doneToday && !unlockedToday }
    /// The week's goal is met: any day counts toward it, planned or not. A week that is all vacation has no goal to meet,
    /// and while the gym is still due there is nothing to cheer.
    public var isWeekComplete: Bool { goal > 0 && done >= goal && !gymDue }

    /// What the widget says about today. `reported`: today's miss report is filed, so nothing asks to leave anymore.
    public func todayLine(reported: Bool) -> TodayLine {
        if isVacation { .vacation }
        else if reported && !unlockedToday { .missed }
        else if gymDue { .gymDue }
        else if doneToday { .done }
        else if !penalty.isEmpty { .penalty }
        else if mustGoToday { .must }
        else { plannedToday ? .training : .rest }
    }
}

public enum TodayLine: Sendable {
    case vacation, missed, gymDue, done, penalty, must, training, rest
}

extension CommitmentRules {
    /// `proofs` holds the best proof of each day; a day missing from it had none.
    /// Days before the first one in `proofs` are not counted as missed.
    public func status(today: String, proofs: [String: Proof]) -> WeekStatus {
        let counts = { (day: String) in (proofs[day] ?? .none) >= minimumProof }
        let started = { (day: String) in proofs.keys.min().map { day >= $0 } ?? false }
        let open = { (day: String) in Days.week(of: day).filter { !self.isVacation($0) } }
        let goal = { (day: String) in Int((Double(self.weeklyGoal(on: Days.week(of: day)[0]) * open(day).count) / 7).rounded(.up)) }
        let done = { (day: String) in open(day).filter { $0 <= day && counts($0) }.count }
        /// As of the end of `day`, the days left in its week cannot reach the goal.
        let lost = { (day: String) in goal(day) - done(day) > open(day).filter { $0 > day }.count }
        let yesterday = Days.adding(-1, to: today), before = Days.adding(-2, to: today)
        let missed = started(yesterday) && isTrainingDay(yesterday) && !counts(yesterday)
        let left = open(today).filter { $0 >= today }.count
        let vacation = isVacation(today)
        let doneToday = counts(today)
        var penalty: [PenaltyReason] = []
        // A missed training day makes the next day a must, rest day or not.
        if started(before) && isTrainingDay(before) && !counts(before) && !isVacation(yesterday) && !counts(yesterday) {
            penalty.append(.twoInARow)
        }
        if started(yesterday) && lost(yesterday) && !(Days.week(of: before) == Days.week(of: yesterday) && lost(before)) {
            penalty.append(.weekLost)
        }
        let active = vacation || Self.isTest(before) && !Self.isTest(today) ? [] : penalty
        return WeekStatus(
            done: done(today), goal: goal(today), isVacation: vacation, missedYesterday: missed,
            mustGoToday: !vacation && !doneToday && (missed || goal(today) - done(today) >= left),
            doneToday: doneToday, plannedToday: isTrainingDay(today), penalty: active,
            unlockedToday: (proofs[today] ?? .none) >= Wake.unlockingProof(penalty: active, rules: self)
        )
    }
}

/// Calendar arithmetic on "yyyy-MM-dd" keys, done in UTC so it never depends on the device's time zone.
public enum Days {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        return calendar
    }()

    /// By hand and not with a DateFormatter: screens ask for hundreds of days each time they draw, and a formatter takes far longer.
    private static func write(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let padded = { (value: Int, width: Int) in
            let digits = String(value)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }
        return "\(padded(parts.year!, 4))-\(padded(parts.month!, 2))-\(padded(parts.day!, 2))"
    }

    private static func read(_ day: String, _ calendar: Calendar) -> Date {
        let parts = day.split(separator: "-").map { Int($0)! }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))!
    }

    private static func local(_ zone: TimeZone) -> Calendar {
        var local = calendar
        local.timeZone = zone
        return local
    }

    /// The local day of `date`.
    public static func key(_ date: Date, in zone: TimeZone = .current) -> String { write(date, local(zone)) }

    /// Noon of that local day, to show it or to ask for what happened in it.
    public static func noon(_ day: String, in zone: TimeZone = .current) -> Date {
        read(day, local(zone)).addingTimeInterval(12 * 3600)
    }

    public static func adding(_ days: Int, to day: String) -> String {
        write(calendar.date(byAdding: .day, value: days, to: read(day, calendar))!, calendar)
    }

    /// 1 for Monday through 7 for Sunday.
    public static func weekday(_ day: String) -> Int {
        (calendar.component(.weekday, from: read(day, calendar)) + 5) % 7 + 1
    }

    /// Monday to Sunday.
    public static func week(of day: String) -> [String] {
        let monday = 1 - weekday(day)
        return (0..<7).map { adding(monday + $0, to: day) }
    }
}
