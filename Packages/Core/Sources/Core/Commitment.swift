import Foundation

/// How sure we are that a day counts, from weakest to strongest.
public enum Proof: Int, Codable, Comparable, Sendable {
    case none, leftHome, atGym, workout
    public static func < (a: Proof, b: Proof) -> Bool { a.rawValue < b.rawValue }
}

/// The rules of the commitment to go to the gym. Days are local calendar days written as "yyyy-MM-dd".
public struct CommitmentRules: Codable, Equatable, Sendable {
    public var weeklyGoal = 5
    /// The weakest proof that still makes a day count.
    public var minimumProof = Proof.leftHome
    /// Leaving this far from home counts as leaving.
    public var homeRadiusMeters = 200.0
    /// The planned gym days, 1 for Monday through 7 for Sunday. The goal still counts any day; a planned day skipped is a miss.
    public var trainingDays: Set<Int> = [1, 2, 3, 5, 6]
    /// Leaving usually happens before noon and never after this hour, so from it the coach knows you stayed home
    /// and starts talking. Leaving later still counts, unless the day's miss report is already filed.
    public var checkInHour = 15
    /// The alarm rings inside this window, in minutes after midnight: the same time every day, set in the app.
    public var wakeWindow = 8 * 60...8 * 60 + 30
    /// Days that neither count nor fail, both ends included.
    public var vacations: [ClosedRange<String>] = [("2026-12-29"..."2027-01-09")]

    public init() {}

    public func isVacation(_ day: String) -> Bool { vacations.contains { $0.contains(day) } }

    public func isTrainingDay(_ day: String) -> Bool { !isVacation(day) && trainingDays.contains(Days.weekday(day)) }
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
    /// Fewer than `weeklyGoal` when the week has vacation days.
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
        let goal = { (day: String) in Int((Double(self.weeklyGoal * open(day).count) / 7).rounded(.up)) }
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
        let active = vacation ? [] : penalty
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

    private static func formatter(_ zone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    /// The local day of `date`.
    public static func key(_ date: Date, in zone: TimeZone = .current) -> String { formatter(zone).string(from: date) }

    /// Noon of that local day, to show it or to ask for what happened in it.
    public static func noon(_ day: String, in zone: TimeZone = .current) -> Date {
        formatter(zone).date(from: day)!.addingTimeInterval(12 * 3600)
    }

    public static func adding(_ days: Int, to day: String) -> String {
        let utc = formatter(calendar.timeZone)
        return utc.string(from: calendar.date(byAdding: .day, value: days, to: utc.date(from: day)!)!)
    }

    /// 1 for Monday through 7 for Sunday.
    public static func weekday(_ day: String) -> Int {
        (calendar.component(.weekday, from: formatter(calendar.timeZone).date(from: day)!) + 5) % 7 + 1
    }

    /// Monday to Sunday.
    public static func week(of day: String) -> [String] {
        let date = formatter(calendar.timeZone).date(from: day)!
        let monday = calendar.dateInterval(of: .weekOfYear, for: date)!.start
        return (0..<7).map { adding($0, to: key(monday, in: calendar.timeZone)) }
    }
}
