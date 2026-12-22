import Foundation

/// Progress through a plan. Saved after every set, so a crash loses nothing.
public struct WorkoutRun: Codable, Equatable, Sendable {
    public let plan: Plan
    public let startedAt: Date
    public private(set) var exerciseIndex = 0
    /// Completed sets, parallel to `plan.exercises`.
    public private(set) var completed: [[CompletedSet]]
    private var lastSetAt: Date?

    public init(plan: Plan, startedAt: Date = Date()) {
        self.plan = plan
        self.startedAt = startedAt
        completed = plan.exercises.map { _ in [] }
        skipFinishedExercises()
    }

    /// nil when the plan is finished.
    public var exercise: PlannedExercise? {
        plan.exercises.indices.contains(exerciseIndex) ? plan.exercises[exerciseIndex] : nil
    }

    public var setIndex: Int { exercise == nil ? 0 : completed[exerciseIndex].count }
    public var plannedSet: PlannedSet? { exercise?.sets[setIndex] }
    public var hasCompletedSets: Bool { completed.contains { !$0.isEmpty } }

    /// The plan's load, or what was lifted in the previous set when the plan has none.
    public var suggestedWeightKg: Double? {
        guard exercise != nil else { return nil }
        return plannedSet?.weightKg ?? completed[exerciseIndex].last?.weightKg
    }

    /// `counted` is what a sensor counted, nil when none did.
    public mutating func complete(reps: Int, weightKg: Double?, counted: Int? = nil, at now: Date = Date()) {
        guard let plannedSet else { return }
        lastSetAt = now
        completed[exerciseIndex].append(CompletedSet(reps: reps, weightKg: weightKg, type: plannedSet.type, counted: counted))
        skipFinishedExercises()
    }

    public mutating func skipExercise() {
        guard exercise != nil else { return }
        exerciseIndex += 1
        skipFinishedExercises()
    }

    /// nil when no set was completed. Exercises without completed sets are left out.
    public func finished(at date: Date = Date()) -> CompletedWorkout? {
        guard hasCompletedSets else { return nil }
        return CompletedWorkout(
            title: plan.name, startedAt: startedAt, endedAt: workoutEnd(at: date, lastSetAt: lastSetAt),
            exercises: zip(plan.exercises, completed).filter { !$1.isEmpty }.map { exercise, sets in
                CompletedExercise(name: exercise.name, hevyTemplateID: exercise.hevyTemplateID, sets: sets)
            }
        )
    }

    private mutating func skipFinishedExercises() {
        while let exercise, completed[exerciseIndex].count >= exercise.sets.count { exerciseIndex += 1 }
    }
}
