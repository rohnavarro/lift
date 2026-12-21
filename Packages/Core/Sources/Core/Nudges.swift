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

    /// Posted the moment it happens, so it takes a place in the day but silences nothing around it.
    var isImmediate: Bool { self == .leftHome || self == .workoutDone }

    /// Says a number or a fact of the app, so it is written by the app, never by Claude.
    public var isData: Bool { [.lunch, .protein, .weighIn, .bedtime, .water, .waterLate].contains(self) }
}

public struct PlannedNudge: Equatable, Sendable {
    public let kind: NudgeKind
    public let hour: Int
    public let minute: Int

    /// After midnight.
    var time: Int { hour * 60 + minute }
}

/// What was set to fire, so that a nudge which fired still counts after it leaves the plan.
public struct NudgeLog: Codable, Equatable, Sendable {
    /// Day, then kind, to minutes after midnight.
    private var days: [String: [String: Int]] = [:]

    public init() {}

    /// Before planning again: the pending ones are cancelled, so only what fired today stays.
    public mutating func keepFired(today: String, minute: Int) {
        days = [today: (days[today] ?? [:]).filter { $0.value <= minute }]
    }

    public mutating func add(_ kind: NudgeKind, on day: String, minute: Int) { days[day, default: [:]][kind.rawValue] = minute }

    public func nudges(on day: String) -> [PlannedNudge] {
        (days[day] ?? [:]).compactMap { raw, time in
            NudgeKind(rawValue: raw).map { PlannedNudge(kind: $0, hour: time / 60, minute: time % 60) }
        }
    }
}

extension CommitmentRules {
    /// A safety net on the notifications of a day. The commitment's own are never dropped.
    public static let nudgeCeiling = 6
    /// Two reminders closer than this, in minutes, are one too many.
    public static let nudgeSpacing = 120

    /// The nudges of `day` still to send, in time order, given what counts for each day (as in `status`) and what the app
    /// holds about it. `delivered` already fired that day and `after` is the time now, in minutes after midnight, so what
    /// is past is not planned.
    /// Leaving happens in the morning, so the pushes all come before `checkInHour`, the strongest before noon.
    public func nudges(
        on day: String, proofs: [String: Proof], facts: DayFacts? = nil, delivered: [PlannedNudge] = [], after now: Int = -1
    ) -> [PlannedNudge] {
        let status = status(today: day, proofs: proofs)
        // A filed report makes the day a miss: nothing pushes to leave anymore. The data reminders below still go
        // out, since water, food, weight and sleep matter on a missed day too.
        let reported = facts?.reported == true
        var nudges: [PlannedNudge] = []
        // A filed report makes the day a miss: nothing pushes to leave anymore.
        if !reported && !status.penalty.isEmpty && !status.unlockedToday { nudges.append(PlannedNudge(kind: .penalty, hour: 9, minute: 0)) }
        // A rest day is never pushed, unless it cannot be skipped. On a penalty day leaving home doesn't end the push: the gym is still due.
        if !reported && !status.unlockedToday && !status.isVacation && (status.plannedToday || status.mustGoToday || status.gymDue) {
            nudges.append(PlannedNudge(kind: .morning, hour: 10, minute: 0))
            if status.mustGoToday || status.gymDue {
                nudges.append(PlannedNudge(kind: .mustGo, hour: 11, minute: 0))
                nudges.append(PlannedNudge(kind: .lastCall, hour: checkInHour - 1, minute: 0))
            }
            if status.plannedToday && !status.doneToday { nudges.append(PlannedNudge(kind: .checkIn, hour: checkInHour, minute: 0)) }
        }
        // Tomorrow's best time only matters when tomorrow is for training, a must or a penalty day, judged with today's
        // proofs as final: a change before the push plans it again.
        let tomorrow = self.status(today: Days.adding(1, to: day), proofs: proofs)
        if !tomorrow.isVacation && (tomorrow.plannedToday || tomorrow.mustGoToday || !tomorrow.penalty.isEmpty) {
            nudges.append(PlannedNudge(kind: .eve, hour: 21, minute: 30))
        }
        let sent = Set(delivered.map(\.kind))
        let open = { (nudge: PlannedNudge) in nudge.time > now && !sent.contains(nudge.kind) }
        nudges = nudges.filter(open)
        if let facts, !status.isVacation {
            // Most important first: water and meals, then the scale, then bed.
            var data = Self.waterNudges(hours: facts.waterHours)
            if facts.proteinGoal != nil && !facts.lunchLogged { data.append(PlannedNudge(kind: .lunch, hour: 15, minute: 0)) }
            if facts.proteinShort != nil { data.append(PlannedNudge(kind: .protein, hour: 19, minute: 30)) }
            if let days = facts.daysSinceWeighing, days >= 7 { data.append(PlannedNudge(kind: .weighIn, hour: 9, minute: 30)) }
            if facts.lastNight?.isLate == true { data.append(PlannedNudge(kind: .bedtime, hour: 23, minute: 30)) }
            let spoken = delivered.filter { !$0.kind.isImmediate }
            for nudge in data.filter(open) where nudges.count + delivered.count < Self.nudgeCeiling
                && !(nudges + spoken).contains(where: { abs($0.time - nudge.time) < Self.nudgeSpacing }) {
                nudges.append(nudge)
            }
        }
        return nudges.sorted { $0.time < $1.time }
    }
}
