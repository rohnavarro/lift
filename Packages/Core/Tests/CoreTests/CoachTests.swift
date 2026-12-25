import Foundation
import Testing
@testable import Core

// 2026-12-17 is a Thursday.
private let rules = CommitmentRules()
private let proofs: [String: Proof] = [
    "2026-12-13": .none, "2026-12-14": .leftHome, "2026-12-15": .workout, "2026-12-16": .none,
]

private func brief(today: String = "2026-12-17", proofs: [String: Proof] = proofs, emergencies: [String: String] = [:], oath: String? = nil) -> CoachBrief {
    CoachBrief(today: today, time: "14:05", language: "pt-BR", rules: CommitmentRules(), proofs: proofs, emergencies: emergencies, oath: oath)
}

@Test func streakSkipsVacationsAndStopsAtAMiss() {
    var days = ["2026-12-26": Proof.none, "2026-12-27": .leftHome, "2026-12-28": .atGym, "2027-01-10": .workout, "2027-01-11": .leftHome]
    // Vacation 12-29 to 01-09 in the middle, neither counted nor breaking.
    #expect(rules.streak(today: "2027-01-11", proofs: days) == 4)
    // Today not done yet: the streak ends yesterday.
    days["2027-01-11"] = Proof.none
    #expect(rules.streak(today: "2027-01-11", proofs: days) == 3)
    #expect(rules.streak(today: "2026-12-17", proofs: proofs) == 0)
    #expect(rules.streak(today: "2026-12-17", proofs: [:]) == 0)
    // Thursday is a rest day: not going neither counts nor breaks it.
    #expect(rules.streak(today: "2026-12-18", proofs: ["2026-12-16": .leftHome, "2026-12-17": .none, "2026-12-18": .leftHome]) == 2)
}

@Test func systemHasThePersonaAndTheData() {
    let system = brief().system
    #expect(system.hasPrefix("You are Kilo, the coach inside the Kilo iPhone app"))
    #expect(system.contains("on 5 days of every Monday-to-Sunday week"))
    #expect(system.contains("(more than 200 m)"))
    #expect(system.contains("when they have not written yet, in pt-BR."))
    #expect(system.contains("## Data\nToday: 2026-12-17 (Thursday). The time comes after this prompt.\n"))
    // The time changes every message, so it stays out of the cached prompt.
    #expect(!system.contains("14:05"))
    #expect(brief().now == "Now: 2026-12-17 (Thursday) 14:05\nEaten today: nothing logged.\nWater today: 0 of 2 bottles of 2 L.")
    #expect(system.contains("This week: 2 of 5 done. Today: not done yet. Today cannot be skipped: yes (missed yesterday)."))
    #expect(system.contains("Streak: 0 days."))
    #expect(system.contains("Routine: training on Mon, Tue, Wed, Fri, Sat; rest on Thu, Sun. Today is a rest day."))
    #expect(system.contains("- 2026-12-17 Thu: today, rest day"))
    #expect(system.contains("- 2026-12-13 Sun: rest\n"))
    #expect(system.contains("- 2026-12-16 Wed: missed\n"))
    #expect(system.contains("- 2026-12-15 Tue: trained (workout recorded)"))
    #expect(system.contains("- 2026-12-14 Mon: left home"))
    #expect(system.hasSuffix("Oath: none yet"))
}

@Test func whatChangesDuringTheDayGoesWithTheTime() {
    let at = ISO8601DateFormatter().date(from: "2026-12-17T12:00:00Z")!
    var brief = brief()
    let before = brief.system
    brief.food.log(FoodEntry(
        food: Food(id: "1", name: "Arroz", source: .table, per100g: Nutrients(kcal: 130, protein: 2.5, carbs: 28, fat: 0.2)), grams: 200, meal: .lunch, at: at))
    brief.food.drink(WaterBottle(at: at))
    brief.weighings = [Weighing(date: at, weightKg: 82.3, impedances: [], composition: nil)]
    var workout = WorkoutLog(title: "Push", exercises: [
        LoggedExercise(name: "Supino", pattern: .push, placement: .wrist, hevyTemplateID: nil, restSeconds: 90, sets: [
            LoggedSet(weightKg: 60, reps: 8), LoggedSet(weightKg: 62.5, reps: 6),
        ]),
    ])
    workout.setDone(workout.exercises[0].sets[0].id, true)
    brief.workout = workout
    #expect(brief.now.contains("Eaten today: 260 kcal, protein 5 g.\nWater today: 1 of 2 bottles of 2 L.\nLast weighing: 82.3"))
    #expect(brief.now.hasSuffix("Workout in progress in the app: Push, started 0 min ago, 1 of 2 sets done. Next: Supino, set 2 of 2, 6 reps, 62.5 kg."))
    // None of it is in the cached prompt.
    #expect(brief.system == before)
}

@Test func emergenciesShowTheirReason() {
    let system = brief(emergencies: ["2026-12-16": "flu, fever"]).system
    #expect(system.contains("- 2026-12-16 Wed: missed, emergency: \"flu, fever\""))
}

@Test func daysBeforeTheFirstProofAreNotListed() {
    let system = brief().system
    #expect(!system.contains("2026-12-12"))
}

@Test func vacationAndOathAndWorkouts() {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let workout = CompletedWorkout(
        title: "Push", startedAt: start, endedAt: start.addingTimeInterval(52 * 60),
        exercises: [CompletedExercise(name: "Bench", hevyTemplateID: nil, sets: [CompletedSet(reps: 10, weightKg: 100)])]
    )
    var coach = brief(today: "2026-12-30", proofs: ["2026-12-28": .leftHome], oath: "I show up.")
    coach.workouts = [workout]
    let system = coach.system
    #expect(system.contains("Today: vacation."))
    #expect(system.contains("- 2026-12-29 Tue: vacation"))
    #expect(system.contains("\(Days.key(start)) Push: 1 sets, 1000 kg, 52 min"))
    #expect(system.hasSuffix("Oath:\nI show up."))
}

@Test func findsTheOathInAReply() {
    let reply = "Here it is:\n<oath>\nI show up.\nEvery day.\n</oath>\nWhat would you change?"
    #expect(Coach.oath(in: reply) == "I show up.\nEvery day.")
    #expect(Coach.shown(reply) == "Here it is:\n\nI show up.\nEvery day.\n\nWhat would you change?")
    #expect(Coach.oath(in: "No oath here.") == nil)
    #expect(Coach.shown(" Just text. ") == "Just text.")
}

@Test func oathRequestCarriesNotesAndTheCurrentOath() {
    let request = Coach.oathRequest(notes: "I fear getting old.", current: "I show up.")
    #expect(request.contains("Notes from the user's other assistant:\nI fear getting old."))
    #expect(request.contains("I show up."))
    #expect(request.contains("renewed version"))
    #expect(!Coach.oathRequest(notes: nil, current: nil).contains("Notes from"))
}

@Test func nudgeRequestNamesTheKindAndDetail() {
    let request = Coach.nudgeRequest("eve", detail: "Best time: 10:00.")
    #expect(request.hasPrefix("Write the \"eve\" notification now"))
    #expect(request.hasSuffix("Best time: 10:00."))
}

@Test func checkInPointsToTheFormAndReportsAreReadBack() {
    let checkIn = Coach.checkInRequest()
    #expect(checkIn.contains("not out yet, what's going on?"))
    #expect(checkIn.contains("only way to unlock the apps without leaving home"))
    #expect(checkIn.contains("Don't write the report with me here."))
    let report = Coach.reportRequest(day: "2026-12-16", review: MissReview(triggers: "late meeting", whatHappened: "couch", plan: "leave at 07:00", at: Date(timeIntervalSince1970: 0)))
    #expect(report.hasPrefix("I just wrote the miss report for 2026-12-16."))
    #expect(report.contains("which ones repeat"))
    #expect(report.hasSuffix("Triggers: late meeting\nWhat happened: couch\nPlan: leave at 07:00"))
}

@Test func pastReviewsAndTheDueOneAreInTheData() {
    var coach = brief()
    let at = Date(timeIntervalSince1970: 1_800_000_000)
    coach.reviews = [
        "2026-12-09": MissReview(triggers: "rain", whatHappened: "stayed in", plan: "umbrella by the door", at: at),
        "2026-12-16": MissReview(triggers: "late meeting", whatHappened: "too tired", plan: "leave at 07:00", at: at),
    ]
    coach.reviewDue = "2026-12-16"
    let system = coach.system
    #expect(system.contains("The miss report for 2026-12-16 is not written yet."))
    #expect(system.contains("Past miss reports, newest first:\n- 2026-12-16: triggers: late meeting; what happened: too tired; plan: leave at 07:00\n- 2026-12-09: triggers: rain"))
}

@Test func theMorningPenaltiesAndRoutineMissesAreInTheSystem() {
    var coach = brief(today: "2026-12-18", proofs: proofs.merging(["2026-12-17": .none]) { $1 })
    coach.routineMisses = 4
    let system = coach.system
    #expect(system.contains("never after 15:00, and never trains in the afternoon or evening"))
    #expect(system.contains("Today is a penalty day (two misses in a row): only reaching the gym unlocks"))
    #expect(system.contains("Training days missed in the last 3 full weeks: 4 (from 4 on"))
    #expect(system.contains("you may only propose, and the user decides"))
    #expect(!brief().system.contains("penalty day"))
}

@Test func leavingHomeOnAPenaltyDayIsNotCalledDone() {
    let brief = CoachBrief(today: "2026-12-17", time: "09:00", language: "en", rules: CommitmentRules(), proofs: ["2026-12-14": .leftHome, "2026-12-17": .leftHome])
    #expect(brief.system.contains("Today: left home, so it counts, but still locked until the gym."))
    #expect(Coach.nudgeRequest("leftHome", gymOnly: true).contains("only the gym does"))
}

@Test func penaltyAndRoutineRequests() {
    #expect(Coach.penaltyRequest().contains("without shaming me and without softening it"))
    #expect(Coach.penaltyRequest().contains("only the gym unlocks"))
    #expect(Coach.routineRequest().contains("triggers that repeat in my reports"))
    #expect(Coach.routineRequest().contains("you change nothing yourself, I decide"))
}

@Test func memoryOfOldChatGoesInTheBriefAndIsFoldedByARequest() {
    var withMemory = brief()
    withMemory.memory = "Said Mondays are hard."
    #expect(withMemory.system.hasSuffix("Oath: none yet\nWhat you remember of our earlier chat:\nSaid Mondays are hard."))

    let request = Coach.summaryRequest(previous: "Said Mondays are hard.", lines: [.init(.user, "Vou amanhã cedo."), .init(.assistant, "Fechado, 9h.")])
    #expect(request.contains("Your memory so far:\nSaid Mondays are hard."))
    #expect(request.hasSuffix("Chat to fold in:\nMe: Vou amanhã cedo.\nYou: Fechado, 9h."))
    #expect(!Coach.summaryRequest(previous: nil, lines: []).contains("memory so far"))
}

@Test func afterTodaysReportTheBriefSaysItIsAMiss() {
    // Wednesday, missed yesterday, so a must until the report was filed.
    var brief = CoachBrief(today: "2026-12-16", time: "10:00", language: "en", rules: CommitmentRules(), proofs: ["2026-12-14": .leftHome])
    #expect(brief.system.contains("Today cannot be skipped: yes"))
    brief.reviews = ["2026-12-16": MissReview(triggers: "phone", whatHappened: "bed", plan: "up at 8", at: Date(timeIntervalSince1970: 0))]
    #expect(brief.system.contains("Today: missed: the miss report is filed"))
    #expect(brief.system.contains("Today cannot be skipped: no."))
    #expect(brief.system.contains("today, missed (report filed)"))
}

@Test func lastNightsSleepIsInTheData() {
    var coach = brief()
    let wake = Date(timeIntervalSince1970: 1_800_000_000)
    let night = Sleep.nights(from: [
        SleepSegment(start: wake.addingTimeInterval(-6 * 3600), end: wake.addingTimeInterval(-3 * 3600), stage: .core),
        SleepSegment(start: wake.addingTimeInterval(-3 * 3600 + 600), end: wake, stage: .rem),
    ])
    coach.nights = night
    let system = coach.system
    #expect(system.contains("Sleep, newest first (target 7 h 30 min):\n- night ending \(night[0].day): 5 h 50 min asleep, score "))
    #expect(system.contains(", 1 awakenings\nSleep debt over 7 nights: 1 h 40 min."))
    #expect(!brief().system.contains("Sleep, newest first"))
}

@Test func knowsTheWorkoutPlansAndTodaysOne() {
    func plan(_ name: String, _ days: Set<Int>?) -> Plan { Plan(id: name, name: name, exercises: [], weekdays: days) }
    var data = brief(today: "2026-12-18")
    #expect(!data.system.contains("Workout plans:"))
    data.plans = [plan("Push", [5, 1]), plan("Pull", nil)]
    #expect(data.system.contains("Workout plans: Push (id Push, Mon, Fri); Pull (id Pull, no fixed day).\nToday's workout: Push.\n"))
    data.today = "2026-12-17"
    #expect(!data.system.contains("Today's workout"), "a rest day")
}

@Test func theTestPeriodOnlyWarnsAndEnds() {
    #expect(CommitmentRules.isTest("2026-12-22") && CommitmentRules.isTest("2027-01-10") && !CommitmentRules.isTest("2027-01-11"))
    let system = { (day: String) in CoachBrief(today: day, time: "09:00", language: "pt-BR", rules: CommitmentRules()).system }
    #expect(system("2027-01-10").contains("TEST PERIOD through 2027-01-10"))
    #expect(!system("2027-01-11").contains("TEST PERIOD"))
}

@Test func aNudgeIsUpToThreeMessages() {
    #expect(Coach.bubbles("11h\n\n  still there, huh \nthe streak of 12 goes to zero\nfourth") == ["11h", "still there, huh", "the streak of 12 goes to zero"])
    #expect(Coach.bubbles(" \n").isEmpty)
}
