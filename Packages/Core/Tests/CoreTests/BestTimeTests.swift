import Testing
@testable import Core

private let rules = CommitmentRules()

private func day(rain: [Int: Double] = [:]) -> [HourForecast] {
    (0..<24).map { HourForecast(hour: $0, precipitationChance: rain[$0] ?? 0, temperatureC: 20) }
}

@Test func dryWeekdayPicksTheFirstCandidate() {
    let best = rules.bestTime(forecast: day(), weekday: 3, streak: 4, mustGo: false, usualBedtime: nil)
    #expect(best.trainingHour == 9)
    #expect(best.change == .same)
}

@Test func morningRainMovesTrainingToTheAfternoon() {
    let rain = Dictionary(uniqueKeysWithValues: (9...12).map { ($0, 0.8) })
    let best = rules.bestTime(forecast: day(rain: rain), weekday: 3, streak: 4, mustGo: false, usualBedtime: nil)
    #expect(best.trainingHour == 13)
    #expect(best.wake == 13 * 60 - 90)
}

@Test func theWeekendPrefersTen() {
    #expect(rules.bestTime(forecast: day(), weekday: 6, streak: 4, mustGo: false, usualBedtime: nil).trainingHour == 10)
}

@Test func mustGoStillPicksTheMorningWithLightRain() {
    let rain = Dictionary(uniqueKeysWithValues: (9...11).map { ($0, 0.2) })
    #expect(rules.bestTime(forecast: day(rain: rain), weekday: 3, streak: 4, mustGo: false, usualBedtime: nil).trainingHour == 12)
    #expect(rules.bestTime(forecast: day(rain: rain), weekday: 3, streak: 4, mustGo: true, usualBedtime: nil).trainingHour == 9)
}

@Test func wakeStaysInsideTheWindow() {
    #expect(rules.bestTime(forecast: day(), weekday: 3, streak: 4, mustGo: false, usualBedtime: nil).wake == 8 * 60)
    let late = rules.bestTime(forecast: day(rain: Dictionary(uniqueKeysWithValues: (9...17).map { ($0, 1.0) })), weekday: 3, streak: 4, mustGo: false, usualBedtime: nil)
    #expect(late.trainingHour == 18)
    #expect(late.wake == 12 * 60)
}

@Test func bedtimeWrapsPastMidnight() {
    let best = rules.bestTime(forecast: day(), weekday: 3, streak: 4, mustGo: false, usualBedtime: nil)
    #expect(best.wake == 480)
    #expect(best.bedtime == 15)
}

@Test func comparesWithTheUsualBedtime() {
    func change(_ usual: Int?) -> BestTime.Bedtime {
        rules.bestTime(forecast: day(), weekday: 3, streak: 4, mustGo: false, usualBedtime: usual).change
    }
    // Suggested 0:15.
    #expect(change(90) == .earlier)
    #expect(change(30) == .same)
    #expect(change(23 * 60 + 15) == .later)
    #expect(change(nil) == .same)
}
