import Foundation
import Testing
@testable import Core

private func exercise(_ id: String, _ sets: [PlannedSet]) -> PlannedExercise {
    PlannedExercise(id: id, name: id, pattern: nil, placement: .wrist, hevyTemplateID: "T-\(id)", restSeconds: 60, sets: sets)
}

private let plan = Plan(id: "p", name: "Day", exercises: [
    exercise("empty", []),
    exercise("bench", [PlannedSet(reps: 12, weightKg: 20, type: .warmup), PlannedSet(reps: 8, weightKg: nil)]),
    exercise("row", [PlannedSet(reps: 10, weightKg: 40)]),
    exercise("curl", [PlannedSet(reps: 10, weightKg: nil)]),
])

@Test func walksThroughThePlan() throws {
    var run = WorkoutRun(plan: plan, startedAt: Date(timeIntervalSince1970: 0))
    #expect(run.exercise?.id == "bench")
    #expect(run.finished() == nil)

    run.complete(reps: 11, weightKg: 22.5)
    #expect(run.setIndex == 1)
    #expect(run.suggestedWeightKg == 22.5)
    run = try JSONDecoder().decode(WorkoutRun.self, from: JSONEncoder().encode(run))
    run.complete(reps: 8, weightKg: 60)
    #expect(run.exercise?.id == "row")

    run.skipExercise()
    #expect(run.exercise?.id == "curl")
    #expect(run.suggestedWeightKg == nil)
    run.complete(reps: 10, weightKg: nil)
    #expect(run.exercise == nil)
    #expect(run.plannedSet == nil)
    run.complete(reps: 1, weightKg: nil)
    run.skipExercise()

    let workout = try #require(run.finished(at: Date(timeIntervalSince1970: 60)))
    #expect(workout.exercises == [
        CompletedExercise(name: "bench", hevyTemplateID: "T-bench", sets: [
            CompletedSet(reps: 11, weightKg: 22.5, type: .warmup), CompletedSet(reps: 8, weightKg: 60),
        ]),
        CompletedExercise(name: "curl", hevyTemplateID: "T-curl", sets: [CompletedSet(reps: 10, weightKg: nil)]),
    ])
}
