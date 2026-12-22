import XCTest
@testable import Core

final class WorkoutActivityTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func log(title: String = "A", name: String = "Bench") -> WorkoutLog {
        let sets = [LoggedSet(weightKg: 60, reps: 10), LoggedSet(weightKg: 60, reps: 8)]
        return WorkoutLog(title: title, startedAt: start, exercises: [
            LoggedExercise(name: name, pattern: nil, placement: .wrist, hevyTemplateID: nil, sets: sets),
        ])
    }

    func testFollowsTheWorkout() {
        var log = log()
        var state = WorkoutActivityState(log, liveReps: 3, now: start)
        XCTAssertEqual([state.number, state.count, state.doneSets, state.totalSets], [1, 2, 0, 2])
        XCTAssertEqual(state.liveReps, 3)
        XCTAssertNil(state.restEndsAt)

        log.setDone(state.setID!, true, at: start)
        state = WorkoutActivityState(log, now: start)
        XCTAssertEqual(state.number, 2)
        XCTAssertEqual(state.pips, [true, false])
        XCTAssertEqual(state.restEndsAt, start.addingTimeInterval(90))
        XCTAssertNil(WorkoutActivityState(log, now: start.addingTimeInterval(91)).restEndsAt, "a rest that ended")

        log.setDone(state.setID!, true, at: start)
        state = WorkoutActivityState(log, liveReps: 3, now: start)
        XCTAssertNil(state.setID)
        XCTAssertNil(state.liveReps)
        XCTAssertEqual(state.doneSets, 2)
    }

    func testStaysSmall() throws {
        let long = String(repeating: "é", count: 1000)
        XCTAssertLessThan(try JSONEncoder().encode(WorkoutActivityState(log(title: long, name: long))).count, 1000)
    }

    func testNextTraining() {
        var rules = CommitmentRules()
        let plans = [Plan(id: "a", name: "A", exercises: []), Plan(id: "b", name: "B", exercises: [])]
        let today = Days.key(start)
        rules.changes = [RuleChange(
            kind: .trainingDays, at: .distantPast, day: "0000-01-01", trainingDays: Array(1...7))]
        XCTAssertEqual(WidgetFacts(plans: plans).nextTraining(today: today, rules: rules)?.daysAhead, 0)
        let done = CompletedWorkout(title: "A", startedAt: start, endedAt: start, exercises: [])
        let next = WidgetFacts(plans: plans, workouts: [done]).nextTraining(today: today, rules: rules)
        XCTAssertEqual(next?.daysAhead, 1)
        XCTAssertEqual(next?.routine, "A", "the only one trained in the last weeks comes back")
    }
}
