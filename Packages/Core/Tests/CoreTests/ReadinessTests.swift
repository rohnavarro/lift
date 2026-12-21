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

/// Two weeks of nights from 23:30, ending on the morning of 2026-12-21; the last one lasts `last` hours.
private func nights(last: Double, others: Double = 8, vitals: NightVitals? = nil, lastVitals: NightVitals? = nil) -> [Night] {
    let segments = (0..<14).map { i -> SleepSegment in
        let evening = Days.adding(-14 + i, to: "2026-12-21")
        let hours = i == 13 ? last : others
        return SleepSegment(start: at(evening, 23, 30), end: at(evening, 23, 30).addingTimeInterval(hours * 3600), stage: .asleep)
    }
    return Sleep.nights(from: segments, in: zone).map { night in
        var night = night
        night.vitals = night.day == "2026-12-21" ? lastVitals : vitals
        return night
    }
}

private func workout(_ day: String) -> CompletedWorkout {
    CompletedWorkout(title: "Legs", startedAt: at(day, 9), endedAt: at(day, 10), exercises: [])
}

private func readiness(_ nights: [Night], workouts: [CompletedWorkout] = []) -> Readiness? {
    Readiness.of(day: "2026-12-21", nights: nights, workouts: workouts, in: zone)
}

@Test func aGoodNightMeansPush() {
    #expect(readiness(nights(last: 8)) == Readiness(level: .push, reasons: []))
}

@Test func noNightNoVerdict() {
    #expect(Readiness.of(day: "2026-12-22", nights: nights(last: 8), workouts: [], in: zone) == nil)
}

@Test func aShortNightMeansNormalAndAVeryShortOneEasy() {
    #expect(readiness(nights(last: 6))?.level == .normal)
    let bad = readiness(nights(last: 4))
    #expect(bad?.level == .easy)
    #expect(bad?.reasons.first == .slept(4 * 3600))
}

@Test func aWarmWristMeansEasy() {
    let usual = NightVitals(wristTemperature: 0)
    let warm = readiness(nights(last: 8, vitals: usual, lastVitals: NightVitals(wristTemperature: 0.8)))
    #expect(warm == Readiness(level: .easy, reasons: [.vitals([.wristTemperature])]))
}

@Test func daysInARowWearYouDown() {
    let days = (1...4).map { workout(Days.adding(-$0, to: "2026-12-21")) }
    #expect(readiness(nights(last: 8), workouts: Array(days.prefix(3)))?.level == .normal)
    #expect(readiness(nights(last: 8), workouts: days)?.reasons == [.trainedInARow(4)])
    // A rest day yesterday breaks the run.
    #expect(readiness(nights(last: 8), workouts: Array(days.dropFirst()))?.level == .push)
}

@Test func debtAddsUp() {
    let tired = readiness(nights(last: 7, others: 7.1))
    #expect(tired?.level == .normal)
    #expect(tired?.reasons.contains { if case .debt = $0 { true } else { false } } == true)
}
