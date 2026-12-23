import Foundation
import Testing
@testable import Core

// 2026-12-14 is a Monday; the routine rests on Thursday and Sunday.
private let zone = TimeZone.current

private func date(_ day: String, _ hour: Int, _ minute: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let parts = day.split(separator: "-").map { Int($0)! }
    return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: hour, minute: minute))!
}

private func plan(_ name: String) -> Plan { Plan(id: name, name: name, exercises: []) }

private func workout(_ title: String, _ day: String) -> CompletedWorkout {
    CompletedWorkout(title: title, startedAt: date(day, 9), endedAt: date(day, 10), exercises: [])
}

private func food(protein: Double, meal: Meal = .lunch, day: String, goal: Double? = 160) -> FoodLog {
    var log = FoodLog()
    if let goal { log.goal = NutritionGoal(daily: Nutrients(kcal: 2500, protein: goal, carbs: 300, fat: 70)) }
    let food = Food(id: "x", name: "x", source: .estimate, per100g: Nutrients(kcal: 100, protein: protein, carbs: 0, fat: 0))
    log.log(FoodEntry(food: food, grams: 100, meal: meal, at: date(day, 12)))
    return log
}

private let plans = [plan("Push"), plan("Pull"), plan("Legs")]
private let goodWeek: [String: Proof] = ["2026-12-14": .workout, "2026-12-15": .workout]

@Test func theRotationFollowsTheWorkouts() {
    #expect(DayFacts.nextPlan(plans, after: [], day: "2026-12-16") == "Push")
    let done = [workout("Push", "2026-12-07"), workout("Pull", "2026-12-08"), workout("Legs", "2026-12-09"), workout("Push", "2026-12-14")]
    #expect(DayFacts.nextPlan(plans, after: done, day: "2026-12-16") == "Pull")
    #expect(DayFacts.nextPlan([], after: done, day: "2026-12-16") == nil)
}

@Test func aTrainingDayNamesThePlanAndTheCount() {
    let word = DayFacts(day: "2026-12-16", rules: CommitmentRules(), proofs: goodWeek, plans: plans).word(hour: 9)
    #expect(word == KiloWord(mood: .normal, lines: [.training(done: 2, toGo: 3)], plan: "Push"))
}

@Test func aFiledReportMakesTheDayAMissInTheWidget() {
    // Two misses in a row: a penalty day.
    let penalty = DayFacts(day: "2026-12-16", rules: CommitmentRules(), proofs: ["2026-12-14": .none, "2026-12-15": .none]).status
    #expect(penalty.todayLine(reported: false) == .penalty)
    #expect(penalty.todayLine(reported: true) == .missed)
    // Left home on it: the gym is still due, unless the report is filed.
    let left = DayFacts(day: "2026-12-16", rules: CommitmentRules(), proofs: ["2026-12-14": .none, "2026-12-15": .none, "2026-12-16": .leftHome]).status
    #expect(left.todayLine(reported: false) == .gymDue)
    #expect(left.todayLine(reported: true) == .missed)
    // A day already unlocked stays done.
    let done = DayFacts(day: "2026-12-16", rules: CommitmentRules(), proofs: ["2026-12-16": .atGym]).status
    #expect(done.todayLine(reported: true) == .done)
}

@Test func aSkippedYesterdayComesFirst() {
    let facts = DayFacts(day: "2026-12-16", rules: CommitmentRules(), proofs: ["2026-12-14": .workout, "2026-12-15": .none], plans: plans, reviewDue: true)
    #expect(facts.word(hour: 9) == KiloWord(mood: .angry, lines: [.missedYesterday], plan: "Push"))
    #expect(facts.openings(hour: 9) == [.missedYesterday, .reviewDue])
}

@Test func aWeekWithoutRoomIsAtRisk() {
    // Thursday with 3 done and 4 days for the other 2: room to spare.
    let easy = DayFacts(day: "2026-12-17", rules: CommitmentRules(), proofs: ["2026-12-14": .workout, "2026-12-15": .workout, "2026-12-16": .workout])
    #expect(easy.status.done == 3 && !easy.weekAtRisk)
    // Thursday, a rest day, with 2 done and 4 days for 3.
    let tight = DayFacts(day: "2026-12-17", rules: CommitmentRules(), proofs: ["2026-12-14": .none, "2026-12-15": .workout, "2026-12-16": .workout])
    #expect(tight.weekAtRisk)
    #expect(tight.word(hour: 9).lines == [.weekAtRisk(toGo: 3, spare: true)])
    #expect(tight.openings(hour: 9) == [.weekAtRisk(toGo: 3, spare: true)])
}

@Test func aPenaltyDayIsNotRepeatedInTheOpening() {
    let facts = DayFacts(day: "2026-12-18", rules: CommitmentRules(), proofs: ["2026-12-15": .leftHome, "2026-12-16": .none, "2026-12-17": .none])
    #expect(facts.word(hour: 9).lines.first == .penalty)
    #expect(facts.openings(hour: 9).isEmpty)
}

@Test func leavingHomeOnAPenaltyDayDoesNotReadAsDone() {
    let facts = DayFacts(day: "2026-12-18", rules: CommitmentRules(), proofs: ["2026-12-15": .leftHome, "2026-12-16": .none, "2026-12-17": .none, "2026-12-18": .leftHome])
    #expect(facts.status.gymDue)
    #expect(facts.word(hour: 9).mood == .angry && facts.word(hour: 9).lines.first == .penalty)
}

@Test func doneIsHappyAndProteinIsForDinner() {
    let facts = DayFacts(day: "2026-12-16", rules: CommitmentRules(), proofs: ["2026-12-14": .workout, "2026-12-15": .workout, "2026-12-16": .workout], food: food(protein: 100, day: "2026-12-16"))
    #expect(facts.word(hour: 9) == KiloWord(mood: .happy, lines: [.done(done: 3, toGo: 2), .streak(days: 3)], plan: nil))
    #expect(facts.word(hour: 18).lines == [.done(done: 3, toGo: 2), .proteinShort(grams: 60)])
    #expect(facts.openings(hour: 9).isEmpty)
    #expect(facts.openings(hour: 18) == [.proteinShort(grams: 60)])
    #expect(KiloWord.Line.proteinShort(grams: 60).situation == "proteinShort")
    #expect(KiloWord.Line.reviewDue.situation == "reviewDue")
}

@Test func aSmallProteinGapAndNoGoalSayNothing() {
    #expect(DayFacts(day: "2026-12-16", rules: CommitmentRules(), food: food(protein: 130, day: "2026-12-16")).proteinShort == nil)
    #expect(DayFacts(day: "2026-12-16", rules: CommitmentRules(), food: food(protein: 10, day: "2026-12-16", goal: nil)).proteinShort == nil)
}

@Test func vacationsOnlyRest() {
    let facts = DayFacts(day: "2026-12-30", rules: CommitmentRules(), reviewDue: true)
    #expect(facts.word(hour: 20) == KiloWord(mood: .waiting, lines: [.vacation], plan: nil))
    #expect(facts.openings(hour: 20).isEmpty)
}

@Test func aShortNightIsMentioned() {
    let night = LastNight(bedtime: 90, hours: 5)
    let word = DayFacts(day: "2026-12-16", rules: CommitmentRules(), proofs: goodWeek, lastNight: night).word(hour: 9)
    #expect(word.lines == [.training(done: 2, toGo: 3), .shortSleep(hours: 5)])
}

@Test func lastNightIsTheNightTheSleepTabShows() {
    func segment(_ start: Date, _ end: Date, _ source: String = "watch") -> SleepSegment {
        SleepSegment(start: start, end: end, stage: .core, source: source)
    }
    let nights = Sleep.nights(from: [
        segment(date("2026-12-15", 14), date("2026-12-15", 15)),  // a nap
        segment(date("2026-12-16", 1, 30), date("2026-12-16", 5)),
        segment(date("2026-12-16", 2), date("2026-12-16", 4), "phone"),  // the phone, inside the watch's
        segment(date("2026-12-16", 5, 30), date("2026-12-16", 7)),
    ], in: zone)
    let night = LastNight(nights, today: "2026-12-16", zone: zone)
    #expect(night == LastNight(bedtime: 90, hours: 5))
    #expect(night?.isLate == true && night?.isShort == true)
    #expect(LastNight(bedtime: 23 * 60, hours: 8).isLate == false)
    #expect(LastNight(bedtime: 30, hours: 8).isLate == false)
    #expect(LastNight(nights, today: "2026-12-17", zone: zone) == nil)
}

@Test func daysSinceTheLastWeighing() {
    let weighing = Weighing(date: date("2026-12-09", 8), weightKg: 80, impedances: [], composition: nil)
    #expect(DayFacts(day: "2026-12-16", rules: CommitmentRules(), weighings: [weighing]).daysSinceWeighing == 7)
    #expect(DayFacts(day: "2026-12-09", rules: CommitmentRules(), weighings: [weighing]).daysSinceWeighing == 0)
    #expect(DayFacts(day: "2026-12-16", rules: CommitmentRules()).daysSinceWeighing == nil)
}

private func plan(_ name: String, on weekdays: Set<Int>) -> Plan { Plan(id: name, name: name, exercises: [], weekdays: weekdays) }

private let weekly = [plan("Upper 1", on: [1]), plan("Lower 1", on: [2]), plan("Upper 2", on: [4]), plan("Lower 2", on: [5])]

@Test func todaysPlanFollowsTheWeekdays() {
    #expect(DayFacts.todaysPlan(plans: weekly, day: "2026-12-14", rules: CommitmentRules())?.name == "Upper 1")
    #expect(DayFacts.todaysPlan(plans: weekly, day: "2026-12-18", rules: CommitmentRules())?.name == "Lower 2")
    // Thursday rests, even with a routine marked for it, and so does Sunday and a vacation Monday.
    #expect(DayFacts.todaysPlan(plans: weekly, day: "2026-12-17", rules: CommitmentRules()) == nil)
    #expect(DayFacts.todaysPlan(plans: weekly, day: "2026-12-20", rules: CommitmentRules()) == nil)
    #expect(DayFacts.todaysPlan(plans: weekly, day: "2027-01-04", rules: CommitmentRules()) == nil)
}

@Test func aTrainingDayWithoutARoutineTakesTheNextOfTheRotation() {
    // Wednesday and Saturday have none marked: the one trained longest ago.
    let trained = [("Lower 1", "2026-12-08"), ("Upper 1", "2026-12-14"), ("Upper 2", "2026-12-10"), ("Lower 2", "2026-12-11")]
        .map { workout($0.0, $0.1) }
    #expect(DayFacts.todaysPlan(plans: weekly, day: "2026-12-16", rules: CommitmentRules(), after: trained)?.name == "Lower 1")
    // Training it doesn't change the answer of that day.
    let after = trained + [workout("Lower 1", "2026-12-16")]
    #expect(DayFacts.todaysPlan(plans: weekly, day: "2026-12-16", rules: CommitmentRules(), after: after)?.name == "Lower 1")
    #expect(DayFacts.todaysPlan(plans: weekly, day: "2026-12-19", rules: CommitmentRules(), after: after)?.name == "Upper 2")
    // No routine with days: the rotation alone, and still none on a rest day.
    #expect(DayFacts.todaysPlan(plans: plans, day: "2026-12-16", rules: CommitmentRules())?.name == "Push")
    #expect(DayFacts.todaysPlan(plans: plans, day: "2026-12-17", rules: CommitmentRules()) == nil)
}

@Test func theWordAnnouncesNoRoutineOnARestDay() {
    // Thursday with a routine marked: rest, like the Kilo tab.
    let facts = DayFacts(day: "2026-12-17", rules: CommitmentRules(), proofs: goodWeek.merging(["2026-12-16": .workout]) { $1 }, plans: weekly)
    let word = facts.word(hour: 9)
    #expect(word.lines.first == .rest(done: 3, toGo: 2))
    #expect(word.plan == nil)
}

@Test func plansSavedBeforeWeekdaysStillDecode() throws {
    let old = Data(#"{"id":"p","name":"Push","exercises":[]}"#.utf8)
    #expect(try JSONDecoder().decode(Plan.self, from: old).weekdays == nil)
    let saved = plan("Push", on: [1, 4])
    #expect(try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(saved)) == saved)
}

@Test func importingAgainKeepsTheWeekdays() {
    #expect(plan("Push").keepingLocalSettings(of: plan("Push", on: [2])).weekdays == [2])
}

@Test func aFiledReportStopsKiloAskingToLeave() {
    let facts = DayFacts(day: "2026-12-16", rules: CommitmentRules(), proofs: ["2026-12-14": .workout, "2026-12-15": .none], reviewDue: true, reported: true)
    #expect(facts.word(hour: 9) == KiloWord(mood: .waiting, lines: [.missedToday]))
    #expect(facts.openings(hour: 9) == [.reviewDue])
}

@Test func kiloHeatsUpAsATrainingDayGoesBy() {
    let day = DayFacts(day: "2026-12-16", rules: CommitmentRules(), proofs: goodWeek, plans: plans)
    #expect([9, 11, 14].map(day.heat) == [.calm, .warm, .hot])
    #expect([9, 11, 14].map { day.word(hour: $0).lines[0] } == [.training(done: 2, toGo: 3), .stillHome, .lastCall(streak: 2)])
    let missed = DayFacts(day: "2026-12-16", rules: CommitmentRules(), proofs: ["2026-12-14": .workout, "2026-12-15": .none])
    #expect(missed.heat(hour: 9) == .warm)
    #expect(missed.word(hour: 14).lines[0] == .twoInARow)
    let done = DayFacts(day: "2026-12-16", rules: CommitmentRules(), proofs: ["2026-12-16": .leftHome])
    #expect(done.heat(hour: 20) == .done)
    // Rest, vacation and a filed report never heat up; a penalty day starts hot.
    #expect(DayFacts(day: "2026-12-17", rules: CommitmentRules(), proofs: goodWeek.merging(["2026-12-16": .workout]) { $1 }).heat(hour: 15) == .calm)
    #expect(DayFacts(day: "2026-12-30", rules: CommitmentRules()).heat(hour: 15) == .calm)
    #expect(DayFacts(day: "2026-12-16", rules: CommitmentRules(), proofs: goodWeek, reported: true).heat(hour: 15) == .calm)
    #expect(DayFacts(day: "2026-12-16", rules: CommitmentRules(), proofs: ["2026-12-14": .none, "2026-12-15": .none]).heat(hour: 8) == .hot)
}

@Test func aRoutineWithoutADayStaysOutOfAWeekThatHasThem() {
    let day = DayFacts.todaysPlan(plans: [plan("Old test")] + weekly, day: "2026-12-16", rules: CommitmentRules())
    #expect(day?.name == "Upper 1")
}
