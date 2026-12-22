import Foundation
import Testing
@testable import Core

private func day(_ n: Int) -> Date { Date(timeIntervalSince1970: 1_700_000_000 + Double(n) * 86400) }

private func workout(_ n: Int, _ sets: [(Double?, Int)], name: String = "Bench") -> CompletedWorkout {
    CompletedWorkout(title: "x", startedAt: day(n), endedAt: day(n), exercises: [
        CompletedExercise(name: name, hevyTemplateID: nil, sets: sets.map { CompletedSet(reps: $0.1, weightKg: $0.0) }),
    ])
}

private func progress(_ workouts: [CompletedWorkout], name: String = "Bench", records: RecordBook? = nil) -> ExerciseProgress? {
    ExerciseProgress(name: name, hevyTemplateID: nil, workouts: workouts, records: records)
}

@Test func tellsWhetherAnExerciseIsMoving() throws {
    #expect(progress([]) == nil)
    guard case .first = progress([workout(0, [(50, 10)])])?.trend else { Issue.record("the first time"); return }

    // Newest first, as the library keeps them.
    var done = [workout(7, [(50, 9)]), workout(0, [(50, 10)])]
    guard case .early(let best) = progress(done)?.trend else { Issue.record("no better set yet"); return }
    #expect(best.date == day(0))

    done.append(workout(14, [(55, 8), (52.5, 8)]))
    guard case .up(let from, let to) = progress(done)?.trend else { Issue.record("a better set"); return }
    #expect((from.date, to.date, to.best.weightKg) == (day(0), day(14), 55))

    done += [workout(21, [(55, 8)]), workout(28, [(55, 7)])]
    guard case .up = progress(done)?.trend else { Issue.record("two workouts are not standing still"); return }
    done.append(workout(35, [(50, 10)]))
    guard case .stalled(let workouts, let best) = progress(done)?.trend else { Issue.record("three are"); return }
    #expect((workouts, best.date) == (3, day(14)))
}

@Test func comparesFromAtMostThreeMonthsBefore() {
    let done = [workout(0, [(40, 10)]), workout(300, [(50, 10)]), workout(330, [(55, 10)])]
    guard case .up(let from, _) = progress(done)?.trend else { Issue.record("a better set"); return }
    #expect(from.date == day(300))
    guard case .up(let from, _) = progress([done[0], done[2]])?.trend else { Issue.record("a better set"); return }
    #expect(from.date == day(0), "nothing closer")
}

@Test func daysWithoutALoadWaitForIt() throws {
    let mixed = try #require(progress([workout(0, [(50, 10)]), workout(7, [(nil, 12)])]))
    #expect(mixed.sessions.count == 2)
    #expect(mixed.compared.map(\.date) == [day(0)])
    #expect(mixed.change(on: day(7)) == nil)
    // With no load anywhere, the reps tell.
    let bare = try #require(progress([workout(0, [(nil, 10), (nil, 8)]), workout(7, [(nil, 12)])]))
    #expect(bare.change(on: day(7)) == .moreReps(2))
    guard case .up = bare.trend else { Issue.record("more reps"); return }
    #expect(progress([workout(0, [(20, 8)], name: "Assisted Dip"), workout(7, [(10, 8)], name: "Assisted Dip")], name: "Assisted Dip")?.trend == nil)
}

@Test func recordsFromHevyComeBeforeTheWorkoutsHere() throws {
    let here = workout(100, [(60, 10)])
    // The copy of a workout sent to Hevy is not another day.
    let book = RecordBook([workout(0, [(40, 10), (50, 5)]), here])
    let all = try #require(progress([here], records: book))
    #expect(all.sessions.map(\.date) == [day(0), day(100)])
    #expect(all.sessions.map { $0.workoutID == here.id } == [false, true])
    #expect(all.sessions[0].sets.count == 1)
}

@Test func setsAreComparedByLoadThenReps() {
    func change(_ now: (Double?, Int), _ last: (Double?, Int)) -> SetChange? {
        SetChange(weightKg: now.0, reps: now.1, lastWeightKg: last.0, lastReps: last.1)
    }
    #expect(change((62.5, 8), (60, 10)) == .heavier(2.5))
    #expect(change((60, 10), (62.5, 8)) == .lighter(2.5))
    #expect(change((60, 10), (60, 8)) == .moreReps(2))
    #expect(change((nil, 8), (0, 10)) == .fewerReps(2))
    #expect(change((60, 8), (60, 8)) == .same)
    #expect(change((60, 8), (nil, 8)) == nil)
}

@Test func aLoadPutInAfterwardsReachesTheNextSets() {
    var exercise = CompletedExercise(name: "Row", hevyTemplateID: nil, sets: [
        CompletedSet(reps: 12, weightKg: nil, type: .warmup), CompletedSet(reps: 10, weightKg: nil),
        CompletedSet(reps: 10, weightKg: nil), CompletedSet(reps: 8, weightKg: 45), CompletedSet(reps: 8, weightKg: nil),
    ])
    exercise.setWeight(1, to: 40)
    #expect(exercise.sets.map(\.weightKg) == [nil, 40, 40, 45, nil])
    exercise.setWeight(9, to: 40)
    #expect(exercise.sets.map(\.weightKg) == [nil, 40, 40, 45, nil])
}

@Test func listsEachExerciseOnceLatestFirst() {
    let done = [workout(0, [(50, 10)]), workout(7, [(20, 10)], name: "Curl"), workout(3, [(55, 10)])]
    #expect(done.exercisesDone.map(\.name) == ["Curl", "Bench"])
}

@Test func theWatchHearsAboutTheSameSetOfTheLastTime() {
    let log = WorkoutLog(title: "x", exercises: [LoggedExercise(
        name: "Bench", pattern: nil, placement: .wrist, hevyTemplateID: nil, sets: [LoggedSet(), LoggedSet(), LoggedSet()])])
    let sets = log.remote(history: [workout(0, [(60, 10), (62.5, 8)])]).sets
    #expect(sets.map(\.lastReps) == [10, 8, nil])
    #expect(sets.map(\.lastWeightKg) == [60, 62.5, nil])
}
