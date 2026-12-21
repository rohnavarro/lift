/// How a day looks on the Training tab's week strip.
public enum DayState: Equatable, Sendable {
    case trained
    /// A planned training day that passed without training.
    case missed
    /// A penalty day without the gym yet, or never.
    case penalty
    /// Not a training day, vacations included.
    case rest
    /// A planned training day still to come, or one from before anything was recorded.
    case planned
}

extension CommitmentRules {
    /// `proofs` as in `status`; `worked` holds the days with a finished workout, which show as trained even when
    /// the commitment does not count them.
    public func state(of day: String, today: String, proofs: [String: Proof], worked: Set<String>) -> DayState {
        let penalty = day <= today ? status(today: day, proofs: proofs).penalty : []
        if day <= today, worked.contains(day) || (proofs[day] ?? .none) >= Wake.unlockingProof(penalty: penalty, rules: self) {
            return .trained
        }
        if !penalty.isEmpty { return .penalty }
        if !isTrainingDay(day) { return .rest }
        let started = (Array(proofs.keys) + worked).min().map { day >= $0 } ?? false
        return day < today && started ? .missed : .planned
    }

    /// Days trained in a row up to today. Rest days don't break it, a missed day does, and today still open doesn't.
    public func streak(today: String, proofs: [String: Proof], worked: Set<String>) -> Int {
        guard let first = (Array(proofs.keys) + worked).min() else { return 0 }
        var count = 0
        var day = today
        while day >= first {
            switch state(of: day, today: today, proofs: proofs, worked: worked) {
            case .trained: count += 1
            case .missed: return count
            case .penalty where day < today: return count
            case .penalty, .rest, .planned: break
            }
            day = Days.adding(-1, to: day)
        }
        return count
    }
}
