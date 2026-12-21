public enum NudgeKind: String, Codable, CaseIterable, Sendable {
    /// A "let's go" in the middle of the day.
    case midday
    /// Today cannot be skipped.
    case mustGo, lastCall
    /// Sent right away when it happens, never planned.
    case leftHome, workoutDone
    /// The evening before: tomorrow's best time to train.
    case eve
}

public struct PlannedNudge: Equatable, Sendable {
    public let kind: NudgeKind
    public let hour: Int
    public let minute: Int
}

extension CommitmentRules {
    /// The nudges of `day`, in time order, given its status.
    public func nudges(on day: String, status: WeekStatus) -> [PlannedNudge] {
        var nudges: [PlannedNudge] = []
        if !status.doneToday && !status.isVacation {
            nudges.append(PlannedNudge(kind: .midday, hour: 12, minute: 30))
            if status.mustGoToday {
                nudges.append(PlannedNudge(kind: .mustGo, hour: 17, minute: 0))
                nudges.append(PlannedNudge(kind: .lastCall, hour: 20, minute: 30))
            }
        }
        if !isVacation(Days.adding(1, to: day)) { nudges.append(PlannedNudge(kind: .eve, hour: 21, minute: 30)) }
        return nudges
    }
}
