import Foundation

/// What the Live Activity of a workout shows. It goes to the system whole on every change, which takes at most 4 KB.
public struct WorkoutActivityState: Codable, Hashable, Sendable {
    public var title: String
    public var startedAt: Date
    /// The next set to do; nil when none is left, as are the exercise and its numbers.
    public var setID: UUID?
    public var exercise: String?
    public var number = 0
    public var count = 0
    /// The sets of that exercise, true for those done.
    public var pips: [Bool] = []
    public var weightKg: Double?
    public var reps: Int?
    public var doneSets: Int
    public var totalSets: Int
    public var restEndsAt: Date?
    /// Reps of the set being counted on the watch.
    public var liveReps: Int?

    public init(_ log: WorkoutLog, liveReps: Int? = nil, now: Date = Date()) {
        title = String(log.title.prefix(60))
        startedAt = log.startedAt
        doneSets = log.doneSets
        totalSets = log.totalSets
        restEndsAt = log.restEndsAt.flatMap { $0 > now ? $0 : nil }
        guard let next = log.upcoming.first else { return }
        setID = next.id
        exercise = String(next.exercise.prefix(60))
        (number, count) = (next.number, next.count)
        pips = log.exercises.first { $0.sets.contains { $0.id == next.id } }?.sets.map(\.isDone) ?? []
        (weightKg, reps) = (next.weightKg, next.reps)
        self.liveReps = liveReps
    }
}
