import Testing
@testable import Core

// 2026-12-14 is a Monday; vacations are 2026-12-29...2027-01-09.
private let rules = CommitmentRules()

private func nudges(_ day: String, _ proofs: [String: Proof]) -> [NudgeKind] {
    rules.nudges(on: day, status: rules.status(today: day, proofs: proofs)).map(\.kind)
}

@Test func aNormalDayHasMiddayReviewAndEve() {
    let proofs: [String: Proof] = ["2026-12-14": .leftHome, "2026-12-15": .leftHome]
    let planned = rules.nudges(on: "2026-12-16", status: rules.status(today: "2026-12-16", proofs: proofs))
    #expect(planned == [PlannedNudge(kind: .midday, hour: 12, minute: 30), PlannedNudge(kind: .review, hour: 21, minute: 0), PlannedNudge(kind: .eve, hour: 21, minute: 30)])
}

@Test func aDoneDayKeepsOnlyTheEve() {
    #expect(nudges("2026-12-15", ["2026-12-15": .workout]) == [.eve])
    // Thursday is a rest day, so there is no best time to suggest for it.
    #expect(nudges("2026-12-16", ["2026-12-16": .workout]).isEmpty)
}

@Test func aRestDayIsNotPushed() {
    // Thursday, with Monday to Wednesday done: only the eve of Friday's training.
    #expect(nudges("2026-12-17", ["2026-12-14": .leftHome, "2026-12-15": .leftHome, "2026-12-16": .leftHome]) == [.eve])
}

/// Thursday is a rest day, but Wednesday was missed; a rest day is no miss, so no review.
@Test func aMustGoDayAddsTheTwoLateOnes() {
    let planned = rules.nudges(on: "2026-12-17", status: rules.status(today: "2026-12-17", proofs: ["2026-12-15": .workout, "2026-12-16": .none]))
    #expect(planned.map(\.kind) == [.midday, .mustGo, .lastCall, .eve])
    #expect(planned.map(\.hour) == [12, 17, 20, 21])
}

@Test func theDayBeforeVacationsHasNoEve() {
    #expect(nudges("2026-12-28", [:]) == [.midday, .mustGo, .lastCall, .review])
}

@Test func aVacationDayHasNothing() {
    #expect(nudges("2026-12-30", [:]).isEmpty)
}

@Test func theEveOnlyComesBeforeTraining() {
    // Saturday 2027-01-09 ends the vacations, and Sunday is a rest day.
    #expect(nudges("2027-01-09", [:]).isEmpty)
    #expect(nudges("2027-01-10", ["2027-01-10": .leftHome]) == [.eve])
}
