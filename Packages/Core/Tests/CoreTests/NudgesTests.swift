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
    #expect(planned == [PlannedNudge(kind: .morning, hour: 10, minute: 0), PlannedNudge(kind: .lastCall, hour: 14, minute: 0), PlannedNudge(kind: .checkIn, hour: 15, minute: 0), PlannedNudge(kind: .eve, hour: 21, minute: 30)])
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

private func dataNudges(
    _ day: String, _ proofs: [String: Proof], delivered: [PlannedNudge] = [], after: Int = -1, _ edit: (inout DayFacts) -> Void
) -> [NudgeKind] {
    var facts = DayFacts(day: day, rules: CommitmentRules(), proofs: proofs)
    edit(&facts)
    return rules.nudges(on: day, proofs: proofs, facts: facts, delivered: delivered, after: after).map(\.kind)
}

private func everythingWrong(_ facts: inout DayFacts) {
    facts.proteinGoal = 160
    facts.daysSinceWeighing = 9
    facts.lastNight = LastNight(bedtime: 120, hours: 5)
}

private let done: [String: Proof] = ["2026-12-14": .workout, "2026-12-15": .workout, "2026-12-16": .workout]
private let atHome: [String: Proof] = ["2026-12-14": .leftHome, "2026-12-15": .leftHome]

@Test func remindersCloserThanTwoHoursKeepTheMoreImportantOne() {
    // Wednesday done: protein at 19h30 is too close to the 18h water.
    #expect(dataNudges("2026-12-16", done, everythingWrong) == [.weighIn, .water, .lunch, .waterLate, .bedtime])
    // With the water in, protein gets its place.
    let watered = dataNudges("2026-12-16", done) {
        everythingWrong(&$0)
        $0.waterHours = [8, 11]
    }
    #expect(watered == [.weighIn, .lunch, .protein, .bedtime])
}

@Test func theCommitmentSilencesRemindersNextToIt() {
    // The morning push takes the scale's hour and the check-in takes lunch's.
    #expect(dataNudges("2026-12-16", atHome, everythingWrong) == [.morning, .lastCall, .checkIn, .waterLate, .eve, .bedtime])
}

@Test func theCommitmentIsNeverDroppedForData() {
    let proofs: [String: Proof] = ["2026-12-14": .leftHome, "2026-12-15": .leftHome, "2026-12-16": .none, "2026-12-17": .none]
    #expect(dataNudges("2026-12-18", proofs, everythingWrong) == [.penalty, .morning, .mustGo, .lastCall, .checkIn, .eve])
}

@Test func loggedOrTrackedNothingMeansNoNudge() {
    #expect(dataNudges("2026-12-17", [:]) { $0.daysSinceWeighing = 6 } == dataNudges("2026-12-17", [:]) { _ in })
    let logged = dataNudges("2026-12-16", done) {
        $0.proteinGoal = 160
        $0.proteinEaten = 150
        $0.lunchLogged = true
        $0.waterHours = [9, 11]
    }
    #expect(logged.isEmpty)
    #expect(dataNudges("2026-12-30", [:], everythingWrong).isEmpty)
}

@Test func aFiredNudgeStillCountsAfterItLeavesThePlan() {
    // Six already fired, none of them planned any more: nothing else today.
    let six = [NudgeKind.morning, .mustGo, .lastCall, .checkIn, .leftHome, .weighIn].map { PlannedNudge(kind: $0, hour: 8, minute: 0) }
    #expect(dataNudges("2026-12-16", done, delivered: six, after: 12 * 60, everythingWrong).isEmpty)
    #expect(dataNudges("2026-12-16", done, delivered: Array(six.prefix(5)), after: 12 * 60, everythingWrong) == [.water])
}

@Test func whatFiredIsNotSentAgainAndSilencesWhatIsNextToIt() {
    let water = [PlannedNudge(kind: .water, hour: 13, minute: 0)]
    let left = [PlannedNudge(kind: .leftHome, hour: 12, minute: 30)]
    let plan = { (delivered: [PlannedNudge]) in dataNudges("2026-12-16", done, delivered: delivered, after: 13 * 60) { $0.proteinGoal = 160 } }
    #expect(plan(water) == [.lunch, .waterLate])
    // Sent the moment it happened, it silences nothing, and 13h is already past.
    #expect(plan(left) == [.lunch, .waterLate])
}

@Test func whatIsPastIsNotPlannedAndSilencesNothing() {
    // At 17h30 the 13h water never went out, so it can't be in the way of anything.
    #expect(dataNudges("2026-12-16", atHome, after: 17 * 60 + 30, everythingWrong) == [.waterLate, .eve, .bedtime])
}

@Test func theLogKeepsWhatFiredToday() {
    var log = NudgeLog()
    log.add(.morning, on: "2026-12-16", minute: 10 * 60)
    log.add(.eve, on: "2026-12-16", minute: 21 * 60 + 30)
    log.add(.morning, on: "2026-12-17", minute: 10 * 60)
    log.keepFired(today: "2026-12-16", minute: 10 * 60)
    #expect(log.nudges(on: "2026-12-16") == [PlannedNudge(kind: .morning, hour: 10, minute: 0)])
    #expect(log.nudges(on: "2026-12-17").isEmpty)
    // What was planned yesterday for today has fired once its time passed.
    log.add(.water, on: "2026-12-17", minute: 13 * 60)
    log.keepFired(today: "2026-12-17", minute: 14 * 60)
    #expect(log.nudges(on: "2026-12-17") == [PlannedNudge(kind: .water, hour: 13, minute: 0)])
    #expect(log.nudges(on: "2026-12-16").isEmpty)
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
    let reported = { (day: String) in
        dataNudges(day, proofs) {
            $0.reported = true
            $0.waterHours = [8, 11]
        }
    }
    #expect(reported("2026-12-16") == [.eve])
    // The same on a penalty day.
    #expect(reported("2026-12-18") == [.eve])
}

@Test func aFiledReportKeepsTheDataReminders() {
    let planned = dataNudges("2026-12-16", atHome) {
        everythingWrong(&$0)
        $0.reported = true
    }
    #expect(planned == [.weighIn, .water, .lunch, .waterLate, .eve, .bedtime])
}
