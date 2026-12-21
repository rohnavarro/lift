import Testing
@testable import Core

// 2026-12-14 is a Monday; vacations are 2026-12-29...2027-01-09.
private let rules = CommitmentRules()

private func nudges(_ day: String, _ proofs: [String: Proof]) -> [NudgeKind] {
    rules.nudges(on: day, status: rules.status(today: day, proofs: proofs)).map(\.kind)
}

@Test func aNormalDayHasMorningCheckInAndEve() {
    let proofs: [String: Proof] = ["2026-12-14": .leftHome, "2026-12-15": .leftHome]
    let planned = rules.nudges(on: "2026-12-16", status: rules.status(today: "2026-12-16", proofs: proofs))
    #expect(planned == [PlannedNudge(kind: .morning, hour: 10, minute: 0), PlannedNudge(kind: .checkIn, hour: 15, minute: 0), PlannedNudge(kind: .eve, hour: 21, minute: 30)])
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

/// Thursday is a rest day, but Wednesday was missed; a rest day is no miss, so no check-in.
@Test func aMustGoDayAddsTheTwoLateOnes() {
    let planned = rules.nudges(on: "2026-12-17", status: rules.status(today: "2026-12-17", proofs: ["2026-12-15": .workout, "2026-12-16": .none]))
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
    // Saturday 2027-01-09 ends the vacations, and Sunday is a rest day.
    #expect(nudges("2027-01-09", [:]).isEmpty)
    #expect(nudges("2027-01-10", ["2027-01-10": .leftHome]) == [.eve])
}

@Test func aPenaltyDayStartsWithWhy() {
    // Wednesday missed, then Thursday, which had become a must: Friday is a penalty day.
    let proofs: [String: Proof] = ["2026-12-14": .leftHome, "2026-12-15": .leftHome, "2026-12-16": .none, "2026-12-17": .none]
    #expect(nudges("2026-12-18", proofs) == [.penalty, .morning, .mustGo, .lastCall, .checkIn, .eve])
    #expect(rules.nudges(on: "2026-12-18", status: rules.status(today: "2026-12-18", proofs: proofs)).first?.hour == 9)
}

private func dataNudges(_ day: String, _ proofs: [String: Proof], _ edit: (inout DayFacts) -> Void) -> [NudgeKind] {
    var facts = DayFacts(day: day, proofs: proofs)
    edit(&facts)
    return rules.nudges(on: day, status: facts.status, facts: facts).map(\.kind)
}

private func everythingWrong(_ facts: inout DayFacts) {
    facts.proteinGoal = 160
    facts.daysSinceWeighing = 9
    facts.lastNight = LastNight(bedtime: 120, hours: 5)
}

@Test func dataNudgesFillTheDayUpToTheCap() {
    // Wednesday done: nothing from the commitment before the eve, which a Thursday rest has none of.
    #expect(dataNudges("2026-12-16", ["2026-12-16": .workout], everythingWrong) == [.water, .lunch, .waterLate, .protein])
    // A normal training day has three of its own, so only the most pressing fits.
    #expect(dataNudges("2026-12-16", ["2026-12-14": .leftHome, "2026-12-15": .leftHome], everythingWrong) == [.morning, .water, .checkIn, .eve])
}

@Test func withTheWaterInTheOtherDataNudgesGetTheSlots() {
    let done = dataNudges("2026-12-16", ["2026-12-16": .workout]) {
        everythingWrong(&$0)
        $0.waterHours = [8, 11]
    }
    #expect(done == [.weighIn, .lunch, .protein, .bedtime])
}

@Test func theCommitmentIsNeverDroppedForData() {
    let proofs: [String: Proof] = ["2026-12-14": .leftHome, "2026-12-15": .leftHome, "2026-12-16": .none, "2026-12-17": .none]
    #expect(dataNudges("2026-12-18", proofs, everythingWrong) == [.penalty, .morning, .mustGo, .lastCall, .checkIn, .eve])
}

@Test func loggedOrTrackedNothingMeansNoNudge() {
    #expect(dataNudges("2026-12-17", [:]) { $0.daysSinceWeighing = 6 } == dataNudges("2026-12-17", [:]) { _ in })
    let logged = dataNudges("2026-12-16", ["2026-12-16": .workout]) {
        $0.proteinGoal = 160
        $0.proteinEaten = 150
        $0.lunchLogged = true
        $0.waterHours = [9, 11]
    }
    #expect(logged.isEmpty)
    #expect(dataNudges("2026-12-30", [:], everythingWrong).isEmpty)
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
