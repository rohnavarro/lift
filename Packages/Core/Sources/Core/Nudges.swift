public enum NudgeKind: String, Codable, CaseIterable, Sendable {
    /// A "let's go" in the morning.
    case morning
    /// Today cannot be skipped.
    case mustGo, lastCall
    /// Sent right away when it happens, never planned.
    case leftHome, workoutDone
    /// The evening before: tomorrow's best time to train.
    case eve
    /// A training day still at home at `checkInHour`: Kilo starts the talk.
    case checkIn
    /// The morning of a penalty day: why, and that only the gym unlocks.
    case penalty
    /// From what the app holds: lunch not logged, protein far behind, a week without weighing, a late night before.
    case lunch, protein, weighIn, bedtime
    /// Behind on water at midday, and again in the evening.
    case water, waterLate

    /// Says a number or a fact of the app, so it is written by the app, never by Claude.
    public var isData: Bool { [.lunch, .protein, .weighIn, .bedtime, .water, .waterLate].contains(self) }
}

public struct PlannedNudge: Equatable, Sendable {
    public let kind: NudgeKind
    public let hour: Int
    public let minute: Int
}

extension CommitmentRules {
    /// Data nudges only fill the day up to this many; the commitment's own are never dropped.
    public static let nudgeCap = 4

    /// The nudges of `day`, in time order, given its status and what the app holds about it. Leaving happens in the morning, so the pushes all come before `checkInHour`, the strongest before noon.
    public func nudges(on day: String, status: WeekStatus, facts: DayFacts? = nil) -> [PlannedNudge] {
        var nudges: [PlannedNudge] = []
        if !status.penalty.isEmpty && !status.unlockedToday { nudges.append(PlannedNudge(kind: .penalty, hour: 9, minute: 0)) }
        // A rest day is never pushed, unless it cannot be skipped. On a penalty day leaving home doesn't end the push: the gym is still due.
        if !status.unlockedToday && !status.isVacation && (status.plannedToday || status.mustGoToday || status.gymDue) {
            nudges.append(PlannedNudge(kind: .morning, hour: 10, minute: 0))
            if status.mustGoToday || status.gymDue {
                nudges.append(PlannedNudge(kind: .mustGo, hour: 11, minute: 0))
                nudges.append(PlannedNudge(kind: .lastCall, hour: checkInHour - 1, minute: 0))
            }
            if status.plannedToday && !status.doneToday { nudges.append(PlannedNudge(kind: .checkIn, hour: checkInHour, minute: 0)) }
        }
        // Tomorrow's best time only matters when tomorrow is for training, or a must after missing today.
        let tomorrow = Days.adding(1, to: day)
        if !isVacation(tomorrow) && (isTrainingDay(tomorrow) || (status.plannedToday && !status.doneToday)) {
            nudges.append(PlannedNudge(kind: .eve, hour: 21, minute: 30))
        }
        guard let facts, !status.isVacation else { return nudges }
        // Most pressing first.
        let water = Self.waterNudges(hours: facts.waterHours)
        var data = water.filter { $0.kind == .water }
        if facts.proteinShort != nil { data.append(PlannedNudge(kind: .protein, hour: 20, minute: 0)) }
        data += water.filter { $0.kind == .waterLate }
        if facts.proteinGoal != nil && !facts.lunchLogged { data.append(PlannedNudge(kind: .lunch, hour: 14, minute: 0)) }
        if let days = facts.daysSinceWeighing, days >= 7 { data.append(PlannedNudge(kind: .weighIn, hour: 9, minute: 30)) }
        if facts.lastNight?.isLate == true { data.append(PlannedNudge(kind: .bedtime, hour: 23, minute: 30)) }
        nudges += data.prefix(max(0, Self.nudgeCap - nudges.count))
        return nudges.sorted { ($0.hour, $0.minute) < ($1.hour, $1.minute) }
    }
}
