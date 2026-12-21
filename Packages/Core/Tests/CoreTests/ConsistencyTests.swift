import Foundation
import Testing
@testable import Core

// 2026-12-14 is a Monday. Training days are Monday, Tuesday, Wednesday, Friday and Saturday.
private let rules = CommitmentRules()

private func state(_ day: String, today: String, _ proofs: [String: Proof], worked: Set<String> = []) -> DayState {
    rules.state(of: day, today: today, proofs: proofs, worked: worked)
}

@Test func eachDayOfTheWeekHasAState() {
    let proofs: [String: Proof] = ["2026-12-14": .leftHome, "2026-12-15": .none]
    #expect(state("2026-12-14", today: "2026-12-18", proofs) == .trained)
    #expect(state("2026-12-15", today: "2026-12-18", proofs) == .missed)
    // The day after a miss is not yet a penalty; the day after two misses is, rest day or not.
    #expect(state("2026-12-16", today: "2026-12-18", proofs) == .missed)
    #expect(state("2026-12-17", today: "2026-12-18", proofs) == .penalty)
    #expect(state("2026-12-19", today: "2026-12-18", proofs) == .planned)
    #expect(state("2026-12-20", today: "2026-12-18", proofs) == .rest)
}

@Test func leavingHomeDoesNotCloseAPenaltyDay() {
    let proofs: [String: Proof] = ["2026-12-14": .none, "2026-12-15": .none, "2026-12-16": .leftHome]
    #expect(state("2026-12-16", today: "2026-12-16", proofs) == .penalty)
    #expect(state("2026-12-16", today: "2026-12-16", proofs.merging(["2026-12-16": .atGym]) { $1 }) == .trained)
}

@Test func aLoggedWorkoutCountsAsTrainedOnTheStrip() {
    #expect(state("2026-12-17", today: "2026-12-18", [:], worked: ["2026-12-17"]) == .trained)
}

@Test func daysBeforeAnythingWasRecordedAreNotMisses() {
    #expect(state("2026-12-14", today: "2026-12-18", [:]) == .planned)
    #expect(state("2026-12-14", today: "2026-12-18", ["2026-12-16": .leftHome]) == .planned)
}

@Test func theStreakSkipsRestDaysAndEndsAtAMiss() {
    let proofs: [String: Proof] = [
        "2026-12-11": .leftHome, "2026-12-12": .leftHome, "2026-12-14": .leftHome,
        "2026-12-15": .leftHome,
    ]
    // Friday, Saturday, (Sunday rests), Monday, Tuesday; Wednesday is today and still open.
    #expect(rules.streak(today: "2026-12-16", proofs: proofs, worked: []) == 4)
    #expect(rules.streak(today: "2026-12-16", proofs: proofs, worked: ["2026-12-16"]) == 5)
    // Wednesday passed without training.
    #expect(rules.streak(today: "2026-12-17", proofs: proofs, worked: []) == 0)
    #expect(rules.streak(today: "2026-12-16", proofs: [:], worked: []) == 0)
}

@Test func noonStaysOnTheSameDay() throws {
    for zone in ["America/Sao_Paulo", "Pacific/Auckland", "Pacific/Honolulu"] {
        let zone = try #require(TimeZone(identifier: zone))
        #expect(Days.key(Days.noon("2026-12-31", in: zone), in: zone) == "2026-12-31")
    }
}
