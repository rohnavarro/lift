import Foundation

/// One Monday to Sunday of training.
public struct TrainingWeek: Equatable, Identifiable, Sendable {
    /// The Monday, as a day key.
    public var day: String
    public var workouts = 0
    /// Working sets: warm-ups are left out.
    public var sets = 0
    public var duration: TimeInterval = 0
    public var id: String { day }
}

/// How much a muscle was trained, on average per week.
public struct MuscleVolume: Equatable, Sendable {
    public var muscle: Muscle
    public var sets: Double
    /// A big muscle under `weeklyGoal` sets a week.
    public var isLow: Bool

    public static let weeklyGoal = 10.0
    static let big: [Muscle] = [
        .chest, .lats, .upperBack, .shoulders, .biceps, .triceps, .quadriceps, .hamstrings, .glutes, .calves, .abdominals,
    ]
}

extension [CompletedWorkout] {
    /// The last `count` weeks up to the one `today` is in, oldest first, empty ones included.
    public func weeks(_ count: Int = 12, today: String, in zone: TimeZone = .current) -> [TrainingWeek] {
        let monday = Days.week(of: today)[0]
        var weeks = (0..<count).reversed().map { TrainingWeek(day: Days.adding(-7 * $0, to: monday)) }
        for workout in self {
            let start = Days.week(of: Days.key(workout.startedAt, in: zone))[0]
            guard let i = weeks.firstIndex(where: { $0.day == start }) else { continue }
            weeks[i].workouts += 1
            weeks[i].sets += workout.exercises.reduce(0) { $0 + $1.workingSets.count }
            weeks[i].duration += workout.endedAt.timeIntervalSince(workout.startedAt)
        }
        return weeks
    }

    /// Working sets per muscle. A set counts half for a muscle it only helps.
    public func setsPerMuscle(catalog: [CatalogExercise] = []) -> [Muscle: Double] {
        var sets: [Muscle: Double] = [:]
        for exercise in flatMap(\.exercises) {
            let count = Double(exercise.workingSets.count)
            guard count > 0 else { continue }
            let muscles = Muscles.of(name: exercise.name, hevyTemplateID: exercise.hevyTemplateID, catalog: catalog)
            for muscle in muscles.primaryMuscles { sets[muscle, default: 0] += count }
            for muscle in muscles.secondaryMuscles { sets[muscle, default: 0] += count / 2 }
        }
        return sets
    }

    /// The last 4 weeks, most trained first. Big muscles are listed even when not trained at all.
    /// With less than 4 weeks recorded, the average is over what there is, never less than one week.
    public func weeklyMuscleVolume(
        today: String, catalog: [CatalogExercise] = [], in zone: TimeZone = .current
    ) -> [MuscleVolume] {
        let from = Days.adding(-27, to: today)
        let days = map { Days.key($0.startedAt, in: zone) }
        let recent = zip(self, days).filter { $0.1 >= from && $0.1 <= today }.map(\.0)
        let first = Swift.max(days.min() ?? today, from)
        let elapsed = Days.noon(today, in: zone).timeIntervalSince(Days.noon(first, in: zone)) / 86400
        let weeks = Swift.max((elapsed.rounded() + 1) / 7, 1)
        let sets = recent.setsPerMuscle(catalog: catalog)
        return Muscle.allCases
            .filter { sets[$0] != nil || MuscleVolume.big.contains($0) }
            .map {
                let average = (sets[$0] ?? 0) / weeks
                return MuscleVolume(
                    muscle: $0, sets: average, isLow: MuscleVolume.big.contains($0) && average < MuscleVolume.weeklyGoal)
            }
            .enumerated()
            .sorted { ($1.element.sets, $0.offset) < ($0.element.sets, $1.offset) }
            .map(\.element)
    }
}
