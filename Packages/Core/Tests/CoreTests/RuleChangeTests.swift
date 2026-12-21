import Foundation
import Testing
@testable import Core

/// The default rules with these training days from a Monday long ago.
func rulesTraining(_ days: [Int], from day: String = "2000-01-03") -> CommitmentRules {
    var rules = CommitmentRules()
    rules.changes = [RuleChange(kind: .trainingDays, at: .distantPast, day: day, trainingDays: days)]
    return rules
}

private func temporaryStore() -> CommitmentStore {
    CommitmentStore(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/commitment.json"))
}

// 2026-12-21 is a Monday; the starting vacation is 12-29 to 01-09.
private let monday = Days.noon("2026-12-21")
private let builtIn = CommitmentRules.startingVacations

@Test func withoutChangesTheStartingRulesHold() {
    let rules = CommitmentRules()
    #expect(rules.trainingDays(on: "2026-12-21") == [1, 2, 3, 5, 6])
    #expect(rules.weeklyGoal(on: "2026-12-21") == 5)
    #expect(rules.isVacation("2026-12-29") && rules.isVacation("2027-01-09"))
    #expect(!rules.isVacation("2026-12-28") && !rules.isVacation("2027-01-10"))
}

@Test func trainingDaysCountFromTheNextMonday() {
    let store = temporaryStore()
    #expect(CommitmentRules.nextMonday(after: "2026-12-21") == "2026-12-28")
    #expect(CommitmentRules.nextMonday(after: "2026-12-27") == "2026-12-28")
    #expect(CommitmentRules.nextMonday(after: "2026-12-23") == "2026-12-28")
    #expect(store.setTrainingDays([1, 3], at: monday))
    let rules = store.rules
    // Today and the days before keep their rules; the goal is the number of days.
    #expect(rules.trainingDays(on: "2026-12-27") == [1, 2, 3, 5, 6])
    #expect(rules.weeklyGoal(on: "2026-12-27") == 5)
    #expect(rules.trainingDays(on: "2026-12-28") == [1, 3])
    #expect(rules.weeklyGoal(on: "2027-02-01") == 2)
    #expect(rules.isTrainingDay("2026-12-26") && !rules.isTrainingDay("2027-01-12") && rules.isTrainingDay("2027-01-13"))
    #expect(rules.pendingTrainingDays(today: "2026-12-21")?.from == "2026-12-28")
    #expect(rules.pendingTrainingDays(today: "2026-12-28") == nil)
    #expect(store.ruleChanges.first?.day == "2026-12-28")
}

@Test func atLeastOneTrainingDayStaysAndOnlyWeekdaysCount() {
    let store = temporaryStore()
    #expect(!store.setTrainingDays([], at: monday))
    #expect(!store.setTrainingDays([0, 1], at: monday))
    #expect(!store.setTrainingDays([8], at: monday))
    #expect(store.ruleChanges.isEmpty)
}

@Test func aPendingTrainingChangeCanBeCancelledAndNothingIsLoggedTwice() {
    let store = temporaryStore()
    store.setTrainingDays([1], at: monday)
    store.setTrainingDays([1], at: monday)
    store.setTrainingDays([1, 2, 3, 5, 6], at: monday)
    store.setTrainingDays([1, 2, 3, 5, 6], at: monday)
    #expect(store.rules.pendingTrainingDays(today: "2026-12-21") == nil)
    #expect(store.rules.weeklyGoal(on: "2026-12-28") == 5)
    // The history keeps the change and its cancellation, once each.
    #expect(store.ruleChanges.map(\.cancel) == [false, true])
    // A change made on Sunday still waits for the Monday after it.
    store.setTrainingDays([4], at: Days.noon("2026-12-27"))
    #expect(store.rules.trainingDays(on: "2026-12-28") == [4])
}

@Test func vacationsAreAllowedOnlyFromTomorrow() {
    let rules = CommitmentRules()
    let future = "2027-02-01"..."2027-02-03"
    // Before the starting vacation: it can be added to, shortened, or removed.
    #expect(rules.allowsVacations(builtIn + [future], today: "2026-12-21"))
    #expect(rules.allowsVacations(["2026-12-29"..."2027-01-02"], today: "2026-12-21"))
    #expect(rules.allowsVacations([], today: "2026-12-21"))
    #expect(rules.allowsVacations(builtIn + ["2026-12-22"..."2026-12-23"], today: "2026-12-21"))
    // Not today or a day gone by.
    #expect(!rules.allowsVacations(builtIn + ["2026-12-21"..."2026-12-23"], today: "2026-12-21"))
    #expect(!rules.allowsVacations(builtIn + ["2026-12-19"..."2026-12-19"], today: "2026-12-21"))
    #expect(!rules.allowsVacations(builtIn + ["2026-12-21"..."2026-12-21"], today: "2026-12-21"))
}

@Test func aRunningVacationCanOnlyHaveItsEndMoved() {
    let rules = CommitmentRules()
    let today = "2027-01-02"
    #expect(rules.allowsVacations(["2026-12-29"..."2027-01-02"], today: today))
    #expect(rules.allowsVacations(["2026-12-29"..."2027-01-20"], today: today))
    #expect(rules.allowsVacations(builtIn, today: today))
    // Ending it yesterday would make today a normal day; moving its start or removing it rewrites days gone by.
    #expect(!rules.allowsVacations(["2026-12-29"..."2027-01-01"], today: today))
    #expect(!rules.allowsVacations(["2026-12-30"..."2027-01-09"], today: today))
    #expect(!rules.allowsVacations(["2026-12-28"..."2027-01-09"], today: today))
    #expect(!rules.allowsVacations([], today: today))
    // Splitting it so that a past day is out is also a change of the past.
    #expect(!rules.allowsVacations(["2026-12-29"..."2026-12-31", "2027-01-02"..."2027-01-09"], today: today))
}

@Test func aPastVacationIsUntouchable() {
    let rules = CommitmentRules()
    let today = "2027-02-01"
    #expect(rules.allowsVacations(builtIn, today: today))
    #expect(rules.allowsVacations(builtIn + ["2027-02-02"..."2027-02-05"], today: today))
    #expect(!rules.allowsVacations([], today: today))
    #expect(!rules.allowsVacations(["2026-12-29"..."2027-01-05"], today: today))
    #expect(!rules.allowsVacations(["2026-12-29"..."2027-01-10"], today: today))
    // It may be joined by one that starts the day after it ends.
    #expect(rules.allowsVacations(["2026-12-29"..."2027-01-12"], today: "2027-01-09"))
}

@Test func vacationChangesCountFromTomorrowAndNeverRewriteThePast() {
    let store = temporaryStore()
    let running = Days.noon("2027-01-02")
    #expect(!store.setVacations([], at: running))
    #expect(store.ruleChanges.isEmpty)
    #expect(store.setVacations(["2026-12-29"..."2027-01-02"], at: running))
    let rules = store.rules
    #expect(rules.isVacation("2027-01-02"))
    #expect(!rules.isVacation("2027-01-03"))
    #expect(rules.isVacation("2026-12-31"))
    #expect(rules.pendingVacations(today: "2027-01-02") == ["2026-12-29"..."2027-01-02"])
    #expect(rules.pendingVacations(today: "2027-01-03") == nil)
    // Taking back what was in force today cancels it.
    #expect(store.setVacations(builtIn, at: running))
    #expect(store.rules.pendingVacations(today: "2027-01-02") == nil)
    #expect(store.rules.isVacation("2027-01-03"))
    #expect(store.ruleChanges.map(\.cancel) == [false, true])
    #expect(store.ruleChanges.allSatisfy { $0.day == "2027-01-03" })
}

@Test func overlappingVacationsAreKeptAsOne() {
    let store = temporaryStore()
    #expect(store.setVacations(builtIn + ["2027-01-05"..."2027-01-20", "2027-01-21"..."2027-01-22"], at: monday))
    #expect(store.rules.vacations(on: "2027-01-01") == ["2026-12-29"..."2027-01-22"])
}

@Test func rulesFollowTheFileWhenAnotherProcessWrites() {
    let writer = temporaryStore()
    writer.setTrainingDays([2], at: monday)
    let reader = CommitmentStore(url: writer.url)
    #expect(reader.rules.trainingDays(on: "2026-12-28") == [2])
    writer.setVacations([], at: monday)
    #expect(reader.rules.vacations(on: "2027-01-05") == builtIn)
    reader.reload()
    #expect(reader.rules.vacations(on: "2027-01-05").isEmpty)
    #expect(reader.ruleChanges.count == 2)
}

@Test func aFileWithoutRuleChangesStillLoads() throws {
    let store = temporaryStore()
    try FileManager.default.createDirectory(at: store.url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(#"{"days":{"2026-12-14":{"proof":1,"emergencies":[]}}}"#.utf8).write(to: store.url)
    store.reload()
    #expect(store.ruleChanges.isEmpty)
    #expect(store.rules == CommitmentRules())
}

@Test func theStoreJudgesRoutineMissesWithTheRulesOfEachDay() {
    let store = temporaryStore()
    store.record(.leftHome, on: "2026-11-30", at: Days.noon("2026-11-30"))
    // Three full weeks before Monday 12-21: 11-30 to 12-20. Nothing trained: Mon, Tue, Wed, Fri, Sat each, minus 11-30's.
    let before = store.routineMisses(today: "2026-12-21")
    #expect(before == 14)
    store.setTrainingDays([1], at: Days.noon("2026-12-14"))  // counts from 12-21: the past stays judged by five days a week
    #expect(store.routineMisses(today: "2026-12-21") == before)
}

@Test func theCoachStatesTheRulesAndWhatWaits() {
    var rules = CommitmentRules()
    rules.changes = [
        RuleChange(kind: .trainingDays, at: .distantPast, day: "2026-12-28", trainingDays: [1, 4]),
        RuleChange(kind: .vacations, at: .distantPast, day: "2026-12-22", vacations: ["2027-02-01"..."2027-02-03"]),
    ]
    let brief = CoachBrief(today: "2026-12-21", time: "09:00", language: "en", rules: rules, proofs: [:], emergencies: [:], oath: nil)
    #expect(brief.system.contains("Weekly goal: 5 days. Vacations (days that neither count nor fail): 2026-12-29 to 2027-01-09."))
    #expect(brief.system.contains("From Monday 2026-12-28 the training days change to Mon, Thu (goal 2)."))
    #expect(brief.system.contains("From tomorrow the vacations change to: 2027-02-01 to 2027-02-03."))
    #expect(brief.system.contains("leave home and train on 5 days"))
}
