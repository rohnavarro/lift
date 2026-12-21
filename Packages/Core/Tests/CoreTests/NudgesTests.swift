import Testing
@testable import Core

// 2026-12-14 is a Monday; vacations are 2026-12-29...2027-01-09.
private let rules = CommitmentRules()

private func nudges(_ day: String, _ proofs: [String: Proof]) -> [NudgeKind] {
    rules.nudges(on: day, proofs: proofs).map(\.kind)
}

@Test func aNormalDayHasMorningCheckInAndEve() {
    let proofs: [String: Proof] = ["2026-12-14": .leftHome, "2026-12-15": .leftHome]
    let planned = rules.nudges(on: "2026-12-16", proofs: proofs)
    #expect(planned == [PlannedNudge(kind: .morning, hour: 10, minute: 0), PlannedNudge(kind: .checkIn, hour: 15, minute: 0), PlannedNudge(kind: .eve, hour: 21, minute: 30)])
}

@Test func aDoneDayKeepsOnlyTheEve() {
    #expect(nudges("2026-12-15", ["2026-12-15": .workout]) == [.eve])
    // Thursday is a rest day, so there is no best time to suggest for it.
    #expect(nudges("2026-12-16", ["2026-12-14": .leftHome, "2026-12-15": .leftHome, "2026-12-16": .workout]).isEmpty)
}

@Test func aRestDayIsNotPushed() {
    // Thursday, with Monday to Wednesday done: only the eve of Friday's training.
    #expect(nudges("2026-12-17", ["2026-12-14": .leftHome, "2026-12-15": .leftHome, "2026-12-16": .leftHome]) == [.eve])
}

/// Thursday is a rest day, but Wednesday was missed; a rest day is no miss, so no check-in.
@Test func aMustGoDayAddsTheTwoLateOnes() {
    let planned = rules.nudges(on: "2026-12-17", proofs: ["2026-12-15": .workout, "2026-12-16": .none])
    #expect(planned.map(\.kind) == [.morning, .mustGo, .lastCall, .eve])
    // Everything that pushes comes before 15h, the strongest before noon.
    #expect(planned.map(\.hour) == [10, 11, 14, 21])
}

@Test func theDayBeforeVacationsHasNoEve() {
    #expect(nudges("2026-12-28", [:]) == [.morning, .mustGo, .lastCall, .checkIn])
}

@Test func aVacationDayHasNothing() {
    #expect(nudges("2026-12-30", [:]).isEmpty)
}

@Test func theEveOnlyComesBeforeTraining() {
    // Saturday 2027-01-09 ends the vacations. Sunday is a rest day, but the only one left of its week, so a must.
    #expect(nudges("2027-01-09", [:]) == [.eve])
    #expect(nudges("2027-01-10", ["2027-01-10": .leftHome]) == [.eve])
}

@Test func aPenaltyDayStartsWithWhy() {
    // Wednesday missed, then Thursday, which had become a must: Friday is a penalty day.
    let proofs: [String: Proof] = ["2026-12-14": .leftHome, "2026-12-15": .leftHome, "2026-12-16": .none, "2026-12-17": .none]
    #expect(nudges("2026-12-18", proofs) == [.penalty, .morning, .mustGo, .lastCall, .checkIn, .eve])
    #expect(rules.nudges(on: "2026-12-18", proofs: proofs).first?.hour == 9)
}

@Test func leavingHomeKeepsPushingToTheGymOnAPenaltyDay() {
    var proofs: [String: Proof] = ["2026-12-14": .leftHome, "2026-12-15": .leftHome, "2026-12-16": .none, "2026-12-17": .none, "2026-12-18": .leftHome]
    let status = rules.status(today: "2026-12-18", proofs: proofs)
    #expect(status.doneToday && status.gymDue && !status.unlockedToday)
    // No check-in: they are out of the house.
    #expect(nudges("2026-12-18", proofs) == [.penalty, .morning, .mustGo, .lastCall, .eve])
    proofs["2026-12-18"] = .atGym
    #expect(rules.status(today: "2026-12-18", proofs: proofs).unlockedToday)
    #expect(nudges("2026-12-18", proofs) == [.eve])
    // A rest day can be a penalty day too: Tuesday and Wednesday missed, Thursday left home.
    #expect(nudges("2026-12-17", ["2026-12-14": .leftHome, "2026-12-17": .leftHome]) == [.penalty, .morning, .mustGo, .lastCall, .eve])
}

@Test func theEveComesWhenTheWeekMakesARestDayAMust() {
    // Four of five done by Saturday, which was left: Sunday is a rest day, but the week needs it.
    let proofs: [String: Proof] = ["2026-12-14": .leftHome, "2026-12-15": .leftHome, "2026-12-16": .leftHome, "2026-12-19": .leftHome]
    #expect(nudges("2026-12-19", proofs) == [.eve])
}

@Test func theEveComesBeforeAPenaltyDay() {
    // Wednesday, then Thursday, a must by then, both left undone: Friday is a penalty day.
    let proofs: [String: Proof] = ["2026-12-14": .leftHome, "2026-12-15": .leftHome]
    #expect(rules.status(today: "2026-12-18", proofs: proofs).penalty == [.twoInARow])
    #expect(nudges("2026-12-17", proofs).last == .eve)
}

@Test func aFiledReportLeavesOnlyTheEve() {
    // Wednesday, a training day still at home: the report ends the morning and 15h pushes, and Thursday is now a must.
    let proofs: [String: Proof] = ["2026-12-14": .leftHome, "2026-12-15": .leftHome]
    #expect(rules.nudges(on: "2026-12-16", proofs: proofs, reported: true).map(\.kind) == [.eve])
    // The same on a penalty day.
    #expect(rules.nudges(on: "2026-12-18", proofs: proofs, reported: true).map(\.kind) == [.eve])
}
