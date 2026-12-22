import Foundation
import Testing
@testable import Core

private let zone = TimeZone(identifier: "America/Sao_Paulo")!

private func at(_ day: String, _ hour: Int, _ minute: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let p = day.split(separator: "-").map { Int($0)! }
    return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: hour, minute: minute))!
}

private func segment(_ start: Date, minutes: Double, _ stage: SleepStage, _ source: String = "watch") -> SleepSegment {
    SleepSegment(start: start, end: start.addingTimeInterval(minutes * 60), stage: stage, source: source)
}

/// A watch night: in bed 23:00, asleep 23:15 to 07:00 with a 10-minute awakening at 03:00.
private func watchNight(_ evening: String, bedHour: Int = 23, bedMinute: Int = 15) -> [SleepSegment] {
    let morning = Days.adding(1, to: evening)
    let start = at(evening, bedHour, bedMinute)
    let woke = at(morning, 3)
    return [
        segment(at(evening, 23), minutes: 8 * 60 + 10, .inBed, "iphone"),
        segment(start, minutes: woke.timeIntervalSince(start) / 60 / 2, .core),
        segment(start.addingTimeInterval(woke.timeIntervalSince(start) / 2), minutes: woke.timeIntervalSince(start) / 60 / 2, .deep),
        segment(woke, minutes: 10, .awake),
        segment(woke.addingTimeInterval(600), minutes: 120, .rem),
        segment(woke.addingTimeInterval(600 + 7200), minutes: 110, .core),
    ]
}

@Test func aWatchNightHasItsStagesAndAwakening() {
    let nights = Sleep.nights(from: watchNight("2026-12-20"), in: zone)
    #expect(nights.count == 1)
    let night = nights[0]
    #expect(night.day == "2026-12-21")
    #expect(night.bedtime == at("2026-12-20", 23, 15))
    #expect(night.wake == at("2026-12-21", 7))
    #expect(night.asleep == (7 * 60 + 35) * 60)
    #expect(night.awake == 10 * 60)
    #expect(night.awakenings == 1)
    #expect(night.hasStages)
    #expect(night.rem == 120 * 60)
    #expect(night.fallingAsleep == TimeInterval(15 * 60))
}

@Test func theIPhonesCopyOfTheNightIsNotAddedToTheWatchs() {
    let iphone = segment(at("2026-12-20", 23, 30), minutes: 7 * 60, .asleep, "iphone")
    let night = Sleep.nights(from: watchNight("2026-12-20") + [iphone], in: zone)[0]
    #expect(night.hasStages)
    #expect(night.asleep == (7 * 60 + 35) * 60)
}

@Test func aNapIsNotTheNight() {
    let nap = segment(at("2026-12-21", 14), minutes: 40, .asleep)
    let nights = Sleep.nights(from: watchNight("2026-12-20") + [nap], in: zone)
    #expect(nights.count == 1)
    #expect(nights[0].bedtime == at("2026-12-20", 23, 15))
}

@Test func shortGapsAreNotAwakenings() {
    let night = Sleep.nights(from: [
        segment(at("2026-12-20", 23), minutes: 60, .asleep),
        segment(at("2026-12-21", 0, 1), minutes: 60, .asleep),
        segment(at("2026-12-21", 1, 20), minutes: 60, .asleep),
    ], in: zone)[0]
    #expect(night.awakenings == 1)
    #expect(!night.hasStages)
    #expect(night.fallingAsleep == nil)
}

@Test func aFullRegularNightScoresHigh() {
    let history = (13...19).flatMap { watchNight("2026-12-\($0)") }
    let nights = Sleep.nights(from: history + watchNight("2026-12-20"), in: zone)
    let score = SleepScore(nights.last!, previous: nights, in: zone)
    #expect(score.duration == 50)
    #expect(score.bedtime == 30)
    #expect(score.interruptions == 17)
    #expect(score.total == 97)
    #expect(score.label == .excellent)
}

@Test func aLateShortNightScoresLow() {
    let history = Sleep.nights(from: (13...19).flatMap { watchNight("2026-12-\($0)") }, in: zone)
    let late = Sleep.nights(from: [segment(at("2026-12-21", 2), minutes: 4 * 60, .core)], in: zone)[0]
    let score = SleepScore(late, previous: history, in: zone)
    #expect(score.duration == 11)
    #expect(score.bedtime == 0)
    #expect(score.interruptions == 20)
    #expect(score.label == .poor)
}

@Test func withoutHistoryTheScoreIsScaledFromDurationAndInterruptions() {
    let night = Sleep.nights(from: watchNight("2026-12-20"), in: zone)[0]
    let score = SleepScore(night, previous: [], in: zone)
    #expect(score.bedtime == nil)
    #expect(score.total == 96)
}

@Test func bedtimesAroundMidnightAreCloseTogether() {
    #expect(Sleep.minutesAfterNoon(at("2026-12-20", 23, 30), in: zone) == 690)
    #expect(Sleep.minutesAfterNoon(at("2026-12-21", 0, 30), in: zone) == 750)
}

@Test func debtAddsWhatIsMissingFromTheTarget() {
    var nights = Sleep.nights(from: (14...20).flatMap { watchNight("2026-12-\($0)") }, in: zone)
    nights[0].asleep = 6 * 3600
    // The others sleep 7 h 35, past the 7 h 30 target, and a night over it doesn't pay for another.
    #expect(Sleep.debt(nights, until: "2026-12-21") == 90 * 60)
    #expect(Sleep.debt(nights, until: "2026-12-22", days: 1) == 0)
}

@Test func vitalsOffTheirUsualGetANote() {
    var nights = Sleep.nights(from: (13...20).flatMap { watchNight("2026-12-\($0)") }, in: zone)
    for i in nights.indices { nights[i].vitals = NightVitals(heartRate: 52, hrv: 60, respiratoryRate: 14, wristTemperature: 34.5, oxygen: 0.97) }
    var last = nights.removeLast()
    #expect(VitalNote.notes(for: last, previous: nights).isEmpty)
    last.vitals = NightVitals(heartRate: 58, hrv: 45, respiratoryRate: 14.5, wristTemperature: 35.2, oxygen: 0.9)
    let notes = VitalNote.notes(for: last, previous: nights)
    #expect(notes.map(\.kind) == [.heartRate, .hrv, .wristTemperature, .oxygen])
    #expect(notes[0].usual == 52)
    #expect(VitalNote.advice(notes) == .rest)
    #expect(VitalNote.advice([notes[0]]) == .watch)
    #expect(VitalNote.advice([]) == .good)
}

@Test func trainingAfterShortNightsIsComparedWithTheSameRoutine() {
    func workout(_ day: String, _ title: String, kg: Double) -> CompletedWorkout {
        CompletedWorkout(title: title, startedAt: at(day, 10), endedAt: at(day, 11), exercises: [
            CompletedExercise(name: "Press", hevyTemplateID: nil, sets: [CompletedSet(reps: 10, weightKg: kg)]),
        ])
    }
    var nights = Sleep.nights(from: (13...20).flatMap { watchNight("2026-12-\($0)") }, in: zone)
    // Nights ending on the 15th and 17th were short.
    for i in nights.indices where ["2026-12-15", "2026-12-17"].contains(nights[i].day) { nights[i].asleep = 5 * 3600 }
    let workouts = [
        workout("2026-12-14", "A", kg: 110), workout("2026-12-15", "A", kg: 90),
        workout("2026-12-16", "B", kg: 220), workout("2026-12-17", "B", kg: 180),
        workout("2026-12-18", "C", kg: 50),
    ]
    let result = SleepAndTraining.compare(nights: nights, workouts: workouts, in: zone)!
    #expect(result.fullCount == 2)
    #expect(result.shortCount == 2)
    #expect(abs(result.afterFull - 1.1) < 0.001)
    #expect(abs(result.afterShort - 0.9) < 0.001)
    #expect(SleepAndTraining.compare(nights: nights, workouts: Array(workouts.prefix(2)), in: zone) == nil)
}

@Test func aTimeInAGapPicksTheNearestSegment() {
    func at(_ minute: Double) -> Date { Date(timeIntervalSinceReferenceDate: minute * 60) }
    let segments = [(0.0, 10.0, SleepStage.core), (20, 30, .rem)].map {
        SleepSegment(start: at($0.0), end: at($0.1), stage: $0.2, source: "watch")
    }
    #expect(segments.nearest(to: at(5))?.stage == .core)
    #expect(segments.nearest(to: at(13))?.stage == .core)
    #expect(segments.nearest(to: at(17))?.stage == .rem)
    #expect(segments.nearest(to: at(99))?.stage == .rem)
    #expect([SleepSegment]().nearest(to: at(0)) == nil)
}
