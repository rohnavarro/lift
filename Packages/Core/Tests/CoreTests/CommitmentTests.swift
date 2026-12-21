import Foundation
import Testing
@testable import Core

// 2026-12-14 is a Monday.
private let rules = CommitmentRules()

@Test func weeksStartOnMonday() {
    #expect(Days.week(of: "2026-12-20") == (14...20).map { "2026-12-\($0)" })
    #expect(Days.adding(1, to: "2026-12-31") == "2027-01-01")
}

@Test func countsDaysWithEnoughProof() {
    let status = rules.status(today: "2026-12-17", proofs: [
        "2026-12-14": .leftHome, "2026-12-15": .workout, "2026-12-16": .none,
    ])
    #expect(status.done == 2)
    #expect(status.goal == 5)
    #expect(status.missedYesterday)
    #expect(status.mustGoToday)
}

@Test func aRestDayIsFineWhenTheWeekCanStillBeMet() {
    let status = rules.status(today: "2026-12-16", proofs: ["2026-12-14": .leftHome, "2026-12-15": .atGym])
    #expect(!status.missedYesterday)
    #expect(!status.mustGoToday)
}

@Test func theFirstDayIsNotAMiss() {
    #expect(!rules.status(today: "2026-12-16", proofs: [:]).missedYesterday)
    #expect(!rules.status(today: "2026-12-16", proofs: ["2026-12-16": .none]).missedYesterday)
}

@Test func theWeekNeedsEveryDayLeft() {
    // Thursday with one day done: four needed, four left.
    let status = rules.status(today: "2026-12-17", proofs: ["2026-12-16": .leftHome])
    #expect(!status.missedYesterday)
    #expect(status.mustGoToday)
    #expect(!rules.status(today: "2026-12-17", proofs: ["2026-12-15": .leftHome, "2026-12-16": .leftHome]).mustGoToday)
}

@Test func vacationsLowerTheGoalAndNeverFail() {
    // Week of 2026-12-28: only Monday is open.
    let status = rules.status(today: "2026-12-30", proofs: ["2026-12-28": .none, "2026-12-29": .none])
    #expect(status.goal == 1)
    #expect(status.isVacation)
    #expect(!status.missedYesterday)
    #expect(!status.mustGoToday)
    // Back on Sunday 2027-01-10: the vacation day before it is not a miss.
    #expect(!rules.status(today: "2027-01-10", proofs: ["2027-01-09": .none]).missedYesterday)
}

@Test func theWeekIsCompleteOnceTheGoalIsMet() {
    var proofs = Dictionary(uniqueKeysWithValues: [14, 15, 16, 18].map { ("2026-12-\($0)", Proof.leftHome) })
    #expect(!rules.status(today: "2026-12-19", proofs: proofs).isWeekComplete)
    // Saturday, planned, is skipped and Sunday, a rest day, makes the fifth: any day counts.
    proofs["2026-12-20"] = .leftHome
    #expect(rules.status(today: "2026-12-20", proofs: proofs).isWeekComplete)
    // All vacation: the goal is zero.
    #expect(!rules.status(today: "2027-01-06", proofs: [:]).isWeekComplete)
    // Only Monday is open: the goal drops to one.
    #expect(rules.status(today: "2026-12-28", proofs: ["2026-12-28": .leftHome]).isWeekComplete)
}

@Test func theWeekIsNotCheeredWhileTheGymIsDue() {
    // Only Tuesday trains, so the goal is one.
    let rules = rulesTraining([2])
    // Tuesday and Wednesday missed, so leaving home on Thursday meets the goal but still owes the gym.
    let proofs: [String: Proof] = ["2026-12-13": .leftHome, "2026-12-17": .leftHome]
    #expect(!rules.status(today: "2026-12-17", proofs: proofs).isWeekComplete)
    #expect(rules.status(today: "2026-12-17", proofs: proofs.merging(["2026-12-17": .atGym]) { _, b in b }).isWeekComplete)
}
