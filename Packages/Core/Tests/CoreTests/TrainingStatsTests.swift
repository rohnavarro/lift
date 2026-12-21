import Foundation
import Testing
@testable import Core

private let zone = TimeZone(identifier: "UTC")!

private func workout(_ day: String, sets: Int, name: String = "Bench Press", warmups: Int = 0) -> CompletedWorkout {
    let at = Days.noon(day, in: zone)
    let done = Array(repeating: CompletedSet(reps: 8, weightKg: 50, type: .warmup), count: warmups)
        + Array(repeating: CompletedSet(reps: 8, weightKg: 50), count: sets)
    return CompletedWorkout(title: "x", startedAt: at, endedAt: at.addingTimeInterval(1800), exercises: [
        CompletedExercise(name: name, hevyTemplateID: nil, sets: done),
    ])
}

// 2026-12-21 is a Monday.
@Test func countsEachWeekFromMondayIncludingEmptyOnes() {
    let weeks = [
        workout("2026-12-21", sets: 3, warmups: 2), workout("2026-12-13", sets: 4), workout("2026-12-07", sets: 5),
        workout("2026-01-05", sets: 9),
    ].weeks(3, today: "2026-12-23", in: zone)
    #expect(weeks.map(\.day) == ["2026-12-07", "2026-12-14", "2026-12-21"])
    #expect(weeks.map(\.workouts) == [2, 0, 1])
    #expect(weeks.map(\.sets) == [9, 0, 3])
    #expect(weeks[0].duration == 3600)
}

@Test func aSecondaryMuscleCountsHalfASet() {
    let sets = [workout("2026-12-21", sets: 4, warmups: 1)].setsPerMuscle()
    #expect(sets == [.chest: 4, .triceps: 2, .shoulders: 2])
}

@Test func averagesTheLastFourWeeksAndFlagsBigMusclesUnderTen() {
    let volume = [
        workout("2026-12-20", sets: 48), workout("2026-11-24", sets: 4), workout("2026-09-01", sets: 100),
        workout("2026-12-19", sets: 4, name: "Wrist Curl"),
    ].weeklyMuscleVolume(today: "2026-12-21", in: zone)
    #expect(volume.first == MuscleVolume(muscle: .chest, sets: 13, isLow: false))
    #expect(volume.first { $0.muscle == .triceps } == MuscleVolume(muscle: .triceps, sets: 6.5, isLow: true))
    #expect(volume.first { $0.muscle == .quadriceps } == MuscleVolume(muscle: .quadriceps, sets: 0, isLow: true))
    // Small muscles are never flagged, and show only when trained.
    #expect(volume.first { $0.muscle == .forearms } == MuscleVolume(muscle: .forearms, sets: 1, isLow: false))
    #expect(!volume.contains { $0.muscle == .neck })
}

@Test func aShortHistoryIsNotAveragedOverFourWeeks() {
    let chest = { (day: String) in
        [workout(day, sets: 12)].weeklyMuscleVolume(today: "2026-12-21", in: zone).first { $0.muscle == .chest }?.sets
    }
    #expect(chest("2026-12-21") == 12)
    #expect(chest("2026-12-08") == 6)
}
