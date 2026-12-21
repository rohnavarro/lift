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
    /// The nudges of `day`, in time order. `proofs` is what counts for each day, as in `status`; `reported` is `day`'s miss report already filed.
    /// Leaving happens in the morning, so the pushes all come before `checkInHour`, the strongest before noon.
    public func nudges(on day: String, proofs: [String: Proof], reported: Bool = false) -> [PlannedNudge] {
        let status = status(today: day, proofs: proofs)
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
        return nudges
    }
}
