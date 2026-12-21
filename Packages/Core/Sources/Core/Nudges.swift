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
}

public struct PlannedNudge: Equatable, Sendable {
    public let kind: NudgeKind
    public let hour: Int
    public let minute: Int
}

extension CommitmentRules {
    /// The nudges of `day`, in time order, given its status. Leaving happens in the morning, so the pushes all come before `checkInHour`, the strongest before noon.
    public func nudges(on day: String, status: WeekStatus) -> [PlannedNudge] {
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
        return nudges
    }
}
