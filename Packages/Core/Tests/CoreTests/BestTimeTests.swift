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

@Test func rainMovesTrainingLaterButNeverPastTheMorning() {
    let rain = Dictionary(uniqueKeysWithValues: (9...10).map { ($0, 0.8) })
    let best = rules.bestTime(forecast: day(rain: rain), weekday: 3, streak: 4, mustGo: false, usualBedtime: nil)
    #expect(best.trainingHour == 11)
    #expect(best.wake == 11 * 60 - 90)
    // Rain all morning: still the morning, the driest hour.
    let wet = Dictionary(uniqueKeysWithValues: (0...23).map { ($0, $0 == 10 ? 0.6 : 0.9) })
    #expect(rules.bestTime(forecast: day(rain: wet), weekday: 3, streak: 4, mustGo: false, usualBedtime: nil).trainingHour == 10)
}

@Test func theWeekendPrefersTen() {
    #expect(rules.bestTime(forecast: day(), weekday: 6, streak: 4, mustGo: false, usualBedtime: nil).trainingHour == 10)
}

@Test func mustGoStillPicksTheMorningWithLightRain() {
    let rain = [9: 0.08]
    #expect(rules.bestTime(forecast: day(rain: rain), weekday: 3, streak: 4, mustGo: false, usualBedtime: nil).trainingHour == 10)
    #expect(rules.bestTime(forecast: day(rain: rain), weekday: 3, streak: 4, mustGo: true, usualBedtime: nil).trainingHour == 9)
}

@Test func wakeStaysInsideTheWindow() {
    #expect(rules.bestTime(forecast: day(), weekday: 3, streak: 4, mustGo: false, usualBedtime: nil).wake == 8 * 60)
    let late = rules.bestTime(forecast: day(rain: Dictionary(uniqueKeysWithValues: (9...10).map { ($0, 1.0) })), weekday: 3, streak: 4, mustGo: false, usualBedtime: nil)
    #expect(late.trainingHour == 11)
    #expect(late.wake == 11 * 60 - 90)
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
