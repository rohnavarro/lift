import Foundation

/// When the morning alarm rings and when it starts blocking the phone.
public enum Wake {
    public static let cycle: TimeInterval = 90 * 60
    public static let fallingAsleep: TimeInterval = 15 * 60
    public static let fullCycles = 5

    private static func date(_ day: String, hour: Int, in zone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = day.split(separator: "-").map { Int($0)! }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: hour))!
    }

    /// The start of `day`'s wake window.
    public static func windowStart(on day: String, rules: CommitmentRules, in zone: TimeZone = .current) -> Date {
        date(day, hour: 0, in: zone).addingTimeInterval(TimeInterval(rules.wakeWindow.lowerBound * 60))
    }

    /// When the alarm rings on `day` ("yyyy-MM-dd" local day): on planned days, and on a rest day only when it is a must. nil otherwise.
    /// Inside the window, at the end of a sleep cycle when one lands there; otherwise at the window's end, and the watch wakes earlier in light sleep.
    public static func alarm(on day: String, rules: CommitmentRules, mustGo: Bool = false, asleepAt: Date?, in zone: TimeZone = .current) -> Date? {
        if rules.isVacation(day) || !(rules.isTrainingDay(day) || mustGo) { return nil }
        let start = windowStart(on: day, rules: rules, in: zone)
        let end = start.addingTimeInterval(TimeInterval((rules.wakeWindow.upperBound - rules.wakeWindow.lowerBound) * 60))
        guard let asleepAt else { return end }
        let first = asleepAt.addingTimeInterval(fallingAsleep + cycle)
        if first > end { return end }
        let candidates = (1...64).map { (k: $0, at: first.addingTimeInterval(Double($0 - 1) * cycle)) }
        let inside = candidates.filter { $0.at >= start && $0.at <= end }
        return inside.first { $0.k >= fullCycles }?.at ?? inside.last?.at ?? end
    }

    /// Tonight's expected sleep start from recent nights' sleep starts: the median of their times of day, placed on the night before `day`. nil when `recent` is empty.
    public static func expectedSleep(before day: String, recent: [Date], in zone: TimeZone = .current) -> Date? {
        guard !recent.isEmpty else { return nil }
        // Seconds since noon of the evening the night belongs to, so 23:30 and 00:30 sit an hour apart.
        let offsets = recent.map { sleep -> TimeInterval in
            let local = Days.key(sleep, in: zone)
            let noon = date(local, hour: 12, in: zone)
            return sleep >= noon ? sleep.timeIntervalSince(noon) : sleep.timeIntervalSince(date(Days.adding(-1, to: local), hour: 12, in: zone))
        }.sorted()
        let mid = offsets.count / 2
        let median = offsets.count % 2 == 1 ? offsets[mid] : (offsets[mid - 1] + offsets[mid]) / 2
        return date(Days.adding(-1, to: day), hour: 12, in: zone).addingTimeInterval(median)
    }

    /// The proof that lifts the block: on a penalty day only the gym, otherwise the rules' minimum.
    public static func unlockingProof(penalty: [PenaltyReason], rules: CommitmentRules) -> Proof {
        penalty.isEmpty ? rules.minimumProof : .atGym
    }

    public static func shouldBlock(now: Date, alarm: Date?, doneToday: Bool, isVacation: Bool, released: Bool) -> Bool {
        guard let alarm else { return false }
        return now >= alarm && !doneToday && !isVacation && !released
    }
}
