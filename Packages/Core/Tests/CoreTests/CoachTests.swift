import Foundation
import Testing
@testable import Core

// 2026-12-17 is a Thursday.
private let rules = CommitmentRules()
private let proofs: [String: Proof] = [
    "2026-12-13": .none, "2026-12-14": .leftHome, "2026-12-15": .workout, "2026-12-16": .none,
]

private func brief(today: String = "2026-12-17", proofs: [String: Proof] = proofs, emergencies: [String: String] = [:], oath: String? = nil) -> CoachBrief {
    CoachBrief(today: today, time: "14:05", language: "pt-BR", proofs: proofs, emergencies: emergencies, oath: oath)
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
    #expect(system.hasPrefix("You are Kilo, the coach inside Lift"))
    #expect(system.contains("on 5 days of every Monday-to-Sunday week"))
    #expect(system.contains("(more than 200 m)"))
    #expect(system.contains("Reply in pt-BR."))
    #expect(system.contains("## Data\nNow: 2026-12-17 (Thursday) 14:05\n"))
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
