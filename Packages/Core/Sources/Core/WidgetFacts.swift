import Foundation

/// What the Home Screen widget needs beyond the commitment file: the routines' names and days, and when each was trained.
public struct WidgetFacts: Codable, Equatable, Sendable {
    public var plans: [Plan]
    /// Newest first, without their exercises.
    public var workouts: [CompletedWorkout]

    public init(plans: [Plan] = [], workouts: [CompletedWorkout] = []) {
        self.plans = plans.map { Plan(id: $0.id, name: $0.name, exercises: [], weekdays: $0.weekdays) }
        self.workouts = workouts.sorted { $0.startedAt > $1.startedAt }.map {
            CompletedWorkout(id: $0.id, title: $0.title, startedAt: $0.startedAt, endedAt: $0.endedAt, exercises: [])
        }
    }

    /// The days with a workout.
    public var worked: Set<String> { Set(workouts.map { Days.key($0.startedAt) }) }

    /// Today if it is a training day with no workout yet, else the next training day, with its routine.
    public func nextTraining(today: String, rules: CommitmentRules) -> (daysAhead: Int, routine: String?)? {
        for ahead in (worked.contains(today) ? 1 : 0)...14 {
            let day = Days.adding(ahead, to: today)
            guard rules.isTrainingDay(day) else { continue }
            return (ahead, DayFacts.todaysPlan(plans: plans, day: day, rules: rules, after: workouts)?.name)
        }
        return nil
    }
}
