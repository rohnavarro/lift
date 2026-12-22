import Foundation
import Testing
@testable import Core

private func planned(_ id: String, _ sets: [PlannedSet], rest: Int = 60) -> PlannedExercise {
    PlannedExercise(id: id, name: id, pattern: nil, placement: .wrist, hevyTemplateID: "T-\(id)", restSeconds: rest, sets: sets)
}

private func day(_ n: Double) -> Date { Date(timeIntervalSince1970: n * 86400) }

private func plan(updatedAt: Date? = nil) -> Plan {
    Plan(id: "p", name: "Day", exercises: [
        planned("bench", [
            PlannedSet(reps: 12, weightKg: 20, type: .warmup), PlannedSet(reps: 8, weightKg: 60), PlannedSet(reps: nil, weightKg: 60),
        ]),
        planned("row", [PlannedSet(reps: 10, weightKg: 40)], rest: 0),
    ], updatedAt: updatedAt)
}

private func workout(on date: Date, bench sets: [CompletedSet]) -> CompletedWorkout {
    CompletedWorkout(title: "Day", startedAt: date, endedAt: date, exercises: [
        CompletedExercise(name: "Renamed in Hevy", hevyTemplateID: "T-bench", sets: sets),
    ])
}

private let history = [
    workout(on: day(1), bench: [CompletedSet(reps: 5, weightKg: 50)]),
    // No warm-up: the working sets must not shift.
    workout(on: day(3), bench: [CompletedSet(reps: 9, weightKg: 62.5), CompletedSet(reps: 7, weightKg: 65)]),
]

@Test func startsWithTheLoadsOfTheLastTime() {
    let sets = WorkoutLog(plan: plan(updatedAt: day(2)), history: history).exercises[0].sets
    #expect(sets.map(\.weightKg) == [20, 62.5, 65])
    #expect(sets.map(\.reps) == [12, 8, 7])
}

@Test func aRoutineChangedLaterWins() {
    let log = WorkoutLog(plan: plan(updatedAt: day(4)), history: history)
    #expect(log.exercises[0].sets.map(\.weightKg) == [20, 60, 60])
    let last = history.lastTime(log.exercises[0])
    #expect(log.exercises[0].previous(0, in: last?.sets ?? []) == nil)
    #expect(log.exercises[0].previous(1, in: last?.sets ?? [])?.weightKg == 62.5)
    #expect(history.lastTime(log.exercises[1]) == nil)
}

@Test func checkingASetStartsTheRestAndMovesOn() throws {
    var log = WorkoutLog(plan: plan(), startedAt: day(5))
    let row = log.exercises[1].sets[0].id, bench = log.exercises[0].sets.map(\.id)
    #expect(log.upcoming.map(\.id) == bench + [row])

    log.setDone(bench[1], true, at: day(5))
    #expect(log.restEndsAt == day(5).addingTimeInterval(60))
    #expect(log.upcoming.map(\.number) == [1, 3, 1])
    #expect((log.doneSets, log.totalSets, log.volumeKg) == (1, 4, 480))

    // No reps yet, so it can't be done.
    log.setDone(bench[2], true)
    #expect(log.doneSets == 1)

    log.focus = log.exercises[1].id
    #expect(log.upcoming.map(\.id) == [row, bench[0], bench[2]])
    log.setDone(row, true)
    #expect(log.restEndsAt == nil, "this exercise has no rest")

    log = try JSONDecoder().decode(WorkoutLog.self, from: JSONEncoder().encode(log))
    let done = try #require(log.finished(at: day(6)))
    #expect(done.exercises.map(\.name) == ["bench", "row"])
    #expect(done.exercises[0].sets == [CompletedSet(reps: 8, weightKg: 60, id: bench[1])])
    #expect((done.setCount, done.volumeKg) == (2, 880))
    #expect(WorkoutLog(plan: plan()).finished() == nil)
}

@Test func setsCountedByTheWatchCanBeCorrected() {
    var log = WorkoutLog(plan: plan())
    let set = log.exercises[0].sets[0].id, other = log.exercises[0].sets[1].id
    log.apply(SetResult(setID: set, reps: 11, sizes: [1, 0.7], endedAt: day(1)), at: day(2))
    #expect(log.exercises[0].sets[0].reps == 11)
    #expect(log.restEndsAt == day(1).addingTimeInterval(60), "counted from the end of the set")

    log.apply(SetResult(setID: set, reps: 12, sizes: [], confirmed: true))
    #expect(log.exercises[0].sets[0].reps == 12)
    #expect(log.exercises[0].sets[0].repSizes == [1, 0.7])
    #expect((log.exercises[0].sets[0].counted, log.exercises[0].sets[0].confirmed) == (11, true), "both numbers are kept")
    #expect(log.finished()?.exercises[0].sets[0].counted == 11)
    #expect(log.restEndsAt == day(1).addingTimeInterval(60), "a correction does not restart the rest")

    log.apply(SetResult(setID: set, reps: 0, sizes: []))
    #expect(log.doneSets == 0)
    #expect(log.exercises[0].sets[0].counted == nil, "not a set")

    // Checked by hand before the watch's count arrived.
    log.setDone(other, true)
    log.apply(SetResult(setID: other, reps: 3, sizes: []))
    #expect(log.exercises[0].sets[1].reps == 8)
    log.confirm(other)
    #expect(log.exercises[0].sets[1].confirmed == nil, "nothing was counted to confirm")
    log.apply(SetResult(setID: UUID(), reps: 3, sizes: []))
    #expect(log.doneSets == 1)

    // Done on the watch with nothing detected.
    let third = log.exercises[0].sets[2].id
    log.apply(SetResult(setID: third, reps: 8, sizes: [], confirmed: true))
    #expect(log.exercises[0].sets[2].isDone)
    #expect(log.exercises[0].sets[2].counted == nil)
}

@Test func addsExercisesAndSets() {
    let bench = CatalogExercise(title: "Bench", pattern: .push, hevyTemplateID: "T-bench")
    var exercise = LoggedExercise(bench, history: history)
    #expect(exercise.sets.map(\.weightKg) == [62.5, 65])
    exercise.addSet()
    #expect(exercise.sets.last?.weightKg == 65)
    #expect(exercise.sets.last?.reps == 7)
    let new = LoggedExercise(CatalogExercise(title: "Squat", pattern: .squat), history: history)
    #expect(new.sets.count == 1)
    #expect(new.placement == .phonePocket)
}

@Test func editsARoutine() {
    let original = plan()
    var draft = WorkoutLog(plan: original)
    draft.title = "New"
    draft.exercises.swapAt(0, 1)
    let edited = draft.plan(id: original.id, unsupported: ["Treadmill"], updatedAt: day(9))
    #expect(edited.name == "New")
    #expect(edited.exercises.map(\.name) == ["row", "bench"])
    #expect(edited.exercises[1].sets == original.exercises[0].sets)
    #expect(edited.unsupported == ["Treadmill"])
    #expect(edited.updatedAt == day(9))
}

@Test func warmupsHaveTheirOwnRest() throws {
    var log = WorkoutLog(plan: plan(), startedAt: day(5))
    log.exercises[0].restSeconds = 180
    let sets = log.exercises[0].sets.map(\.id)
    #expect(log.upcoming.map(\.restSeconds) == [60, 180, 180, 0], "a minute until another is chosen")

    log.exercises[0].warmupRestSeconds = 30
    log.setDone(sets[0], true, at: day(5))
    #expect(log.restEndsAt == day(5).addingTimeInterval(30))
    log.setDone(sets[1], true, at: day(5))
    #expect(log.restEndsAt == day(5).addingTimeInterval(180))

    let saved = log.plan(id: "p", unsupported: nil)
    #expect(WorkoutLog(plan: saved).exercises[0].warmupRestSeconds == 30)
    #expect(plan().keepingLocalSettings(of: saved).exercises.map(\.warmupRestSeconds) == [30, nil])
    #expect(plan().keepingLocalSettings(of: nil) == plan())
}

@Test func devicesWithDifferentVersionsStillUnderstandEachOther() throws {
    var log = WorkoutLog(plan: plan(), startedAt: day(5))
    log.setDone(log.exercises[0].sets[0].id, true, at: day(5))
    #expect(log.remote().doneSets == 1)
    var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(log.remote())) as? [String: Any])
    json["doneSets"] = nil  // build 11 did not send it
    let old = try JSONDecoder().decode(RemoteWorkout.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(old.doneSets == nil && old.sets == log.remote().sets)
}

@Test func knowsTheCurrentExerciseAndWhenItIsSettled() {
    var log = WorkoutLog(title: "Day", exercises: ["a", "b"].map {
        LoggedExercise(name: $0, pattern: nil, placement: .wrist, hevyTemplateID: nil, sets: [LoggedSet(reps: 10)])
    })
    let (a, b) = (log.exercises[0], log.exercises[1])
    #expect(log.current() == a.id)
    #expect(log.current(live: b.sets[0].id) == b.id)

    log.apply(SetResult(setID: a.sets[0].id, reps: 8, sizes: [], ranges: []))
    #expect(log.exercises[0].isDone && !log.exercises[0].isSettled)
    #expect(log.current() == b.id)
    log.confirm(a.sets[0].id)
    #expect(log.exercises[0].isSettled)

    log.setDone(b.sets[0].id, true)
    #expect(log.exercises[1].isSettled)
    #expect(log.current() == nil)
}

@Test func theIPhoneWritesToHealthOnlyWhatTheWatchDoesNot() throws {
    var log = WorkoutLog(plan: plan())
    log.setDone(log.exercises[0].sets[0].id, true)
    #expect(log.finished()?.writesHealth == true)
    log.watchRecords = true
    // Survives the app closing in the middle of the workout.
    log = try JSONDecoder().decode(WorkoutLog.self, from: JSONEncoder().encode(log))
    #expect(try #require(log.finished()).writesHealth == nil)
    // Nor a workout done only on the watch.
    var run = WorkoutRun(plan: plan())
    run.complete(reps: 8, weightKg: nil)
    #expect(try #require(run.finished()).writesHealth == nil)
}

/// Ten reps that slow down, enough for the slowdown to be measured.
private let slowing = (0..<10).map { RepRange(out: 40, back: 40, outSpeed: 60 - Double($0), backSpeed: 50 - Double($0)) }

private func effortLog(_ types: [SetType?]) -> WorkoutLog {
    WorkoutLog(title: "Day", exercises: [LoggedExercise(
        name: "Press", pattern: .push, placement: .wrist, hevyTemplateID: nil,
        sets: types.map { LoggedSet(type: $0, weightKg: 20, reps: 10) })])
}

@Test func answeringConfirmsTheCountAndSurvivesLaterNews() throws {
    var log = effortLog([nil])
    let id = log.exercises[0].sets[0].id
    let count = SetResult(setID: id, reps: 10, sizes: [], ranges: slowing)
    log.apply(count)
    log.apply(SetResult(setID: id, reps: 10, sizes: [], confirmed: true, reserve: 2))
    #expect(log.exercises[0].isSettled)
    log.apply(count)  // the count again, late
    log.apply(SetResult(setID: id, reps: 11, sizes: [], confirmed: true))  // then a correction
    let done = try #require(log.finished()?.exercises[0].sets[0])
    #expect((done.reps, done.counted, done.confirmed, done.reserve) == (11, 10, true, 2))

    log.setDone(id, false)
    #expect(log.exercises[0].sets[0].reserve == nil)
    log.answer(id, reserve: 1)
    #expect(log.exercises[0].sets[0].reserve == nil, "nothing counted")
    log.apply(count)
    log.answer(id, reserve: 4)
    #expect((log.exercises[0].sets[0].confirmed, log.exercises[0].sets[0].reserve) == (true, 4))
}

@Test func effortFieldsAreOptionalInWhatOlderVersionsWrote() throws {
    func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }
    let id = "00000000-0000-0000-0000-000000000001"
    #expect(try decode(SetResult.self, #"{"setID":"\#(id)","reps":8,"sizes":[],"endedAt":0}"#).reserve == nil)
    #expect(try decode(LoggedSet.self, #"{"id":"\#(id)","isDone":true}"#).reserve == nil)
    #expect(try decode(CompletedSet.self, #"{"reps":8}"#).reserve == nil)
    let next = #"{"id":"\#(id)","exercise":"a","placement":"wrist","number":1,"count":1,"restSeconds":0}"#
    #expect(try decode(RemoteWorkout.NextSet.self, next).asksReserve == nil)
}

@Test func asksAfterTheFirstAndLastNormalSetWhileLearning() {
    let log = effortLog([.warmup, nil, .normal, nil, .dropset, .failure])
    #expect(log.remote().sets.map { $0.asksReserve == true } == [false, true, false, true, false, false])
    #expect(effortLog([nil]).remote().sets.map(\.asksReserve) == [true])
}

@Test func asksRarelyOnceTwentyAnswersTeach() {
    let exercise = effortLog([nil, nil, nil]).exercises[0]
    let plain = CompletedSet(reps: 10, weightKg: 20, ranges: slowing, counted: 10, confirmed: true)
    var answered = plain, failed = plain
    answered.reserve = 2
    failed.type = .failure
    func time(_ n: Double, _ sets: [CompletedSet]) -> CompletedWorkout {
        CompletedWorkout(title: "Day", startedAt: day(n), endedAt: day(n), exercises: [
            CompletedExercise(name: "Press", hevyTemplateID: nil, sets: sets),
        ])
    }
    func asked(_ history: [CompletedWorkout]) -> [Bool] { (0..<3).map { history.asksReserve($0, of: exercise) } }

    let taught = time(1, Array(repeating: answered, count: 19))
    #expect(asked([taught]) == [true, false, true], "19 are not enough")
    var corrected = answered
    corrected.reps = 11
    #expect(asked([taught, time(2, [corrected])]) == [true, false, true], "a corrected set teaches nothing")

    // The twentieth is a set to failure, which counts as an answer.
    var history = [taught, time(2, [failed])]
    #expect(asked(history) == [false, false, false])
    history += [time(3, [plain]), time(4, [plain])]
    #expect(asked(history) == [false, false, false], "answered two times ago")
    history.append(time(5, [plain]))
    #expect(asked(history) == [false, false, true])
}

@Test func aLoadCarriesToTheNextSetsThatHadTheSameOne() {
    var log = WorkoutLog(title: "Day", exercises: [LoggedExercise(
        name: "Press", pattern: nil, placement: .wrist, hevyTemplateID: nil,
        sets: [(SetType?.some(.warmup), 20.0), (nil, 60), (nil, 60), (.normal, 60), (nil, 65), (nil, 60)].map {
            LoggedSet(type: $0.0, weightKg: $0.1, reps: 8)
        })])
    let ids = log.exercises[0].sets.map(\.id)
    var weights: [Double?] { log.exercises[0].sets.map(\.weightKg) }
    log.setDone(ids[2], true)
    log.setWeight(ids[1], to: 62.5)
    // Not the set already done, nor past the one with a load of its own.
    #expect(weights == [20, 62.5, 60, 62.5, 65, 60])
    log.setWeight(ids[0], to: 25)
    #expect(weights == [25, 62.5, 60, 62.5, 65, 60])
    #expect(log.exercises[0].followers(of: UUID()).isEmpty)
}

@Test func theWatchSetsTheLoadOfTheSetItCounted() {
    var log = WorkoutLog(title: "Day", exercises: [LoggedExercise(
        name: "Press", pattern: nil, placement: .wrist, hevyTemplateID: nil, sets: [LoggedSet(), LoggedSet(), LoggedSet()])])
    let id = log.exercises[0].sets[0].id
    log.apply(SetResult(setID: id, reps: 8, sizes: [1]))
    log.apply(SetResult(setID: id, reps: 8, sizes: [], confirmed: true, weightKg: 40))
    #expect(log.exercises[0].sets.map(\.weightKg) == [40, 40, 40])
    // A later correction of the reps says nothing about the load.
    log.apply(SetResult(setID: id, reps: 9, sizes: [], confirmed: true))
    #expect(log.exercises[0].sets[0].weightKg == 40)
}

@Test func aWorkoutLeftOpenEndsAtItsLastSet() throws {
    var log = WorkoutLog(plan: plan(), startedAt: day(5))
    let last = day(5).addingTimeInterval(3000)
    log.setDone(log.exercises[0].sets[0].id, true, at: last)
    #expect(log.finished(at: last.addingTimeInterval(600))?.endedAt == last.addingTimeInterval(600))
    log = try JSONDecoder().decode(WorkoutLog.self, from: JSONEncoder().encode(log))
    #expect(log.finished(at: day(6))?.endedAt == last)

    var run = WorkoutRun(plan: plan(), startedAt: day(5))
    run.complete(reps: 8, weightKg: 20, at: last)
    #expect(run.finished(at: day(6))?.endedAt == last)
}
