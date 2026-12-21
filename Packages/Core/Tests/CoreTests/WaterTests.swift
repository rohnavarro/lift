import Foundation
import Testing
@testable import Core

private func kinds(_ hours: [Int], goal: Int = 2) -> [NudgeKind] {
    CommitmentRules.waterNudges(hours: hours, goal: goal).map(\.kind)
}

private func noon(_ day: String) -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd HH"
    return formatter.date(from: "\(day) 12")!
}

@Test func waterNudgesAt13And18UntilTheBottlesAreIn() {
    #expect(CommitmentRules.waterNudges(hours: []) == [PlannedNudge(kind: .water, hour: 13, minute: 0), PlannedNudge(kind: .waterLate, hour: 18, minute: 0)])
    #expect(kinds([9]) == [.water, .waterLate])
    #expect(kinds([9, 12]).isEmpty)
    // A bigger goal keeps the evening one after the two of midday.
    #expect(kinds([9, 12], goal: 3) == [.waterLate])
}

@Test func onlyBottlesDrunkBeforeItsHourCallANudgeOff() {
    // Drunk after 13h: the midday one already fired, only the evening one is called off.
    #expect(kinds([14, 15]) == [.water])
    #expect(kinds([19, 20]) == [.water, .waterLate])
}

@Test func bottlesAreLoggedAndTakenBackPerDay() throws {
    var log = FoodLog()
    let first = WaterBottle(at: noon("2026-12-16")), second = WaterBottle(at: noon("2026-12-16").addingTimeInterval(3600))
    log.drink(first)
    log.drink(second)
    log.drink(WaterBottle(at: noon("2026-12-17")))
    #expect(DayFacts(day: "2026-12-16", rules: CommitmentRules(), food: log).waterHours == [12, 13])
    #expect(log.removeLastBottle(on: "2026-12-16") == second.id)
    #expect(log.bottles(on: "2026-12-16") == [first])
    #expect(log.removeLastBottle(on: "2026-12-18") == nil)
    #expect(try JSONDecoder().decode(FoodLog.self, from: JSONEncoder().encode(log)) == log)
}

@Test func aLogSavedBeforeWaterStillOpens() throws {
    let old = Data(#"{"entries":[],"myFoods":[]}"#.utf8)
    #expect(try JSONDecoder().decode(FoodLog.self, from: old).bottles(on: "2026-12-16").isEmpty)
}

@Test func kiloBringsUpWaterFromMiddayWhenBehind() {
    var facts = DayFacts(day: "2026-12-16", rules: CommitmentRules())
    #expect(!facts.word(hour: 12).lines.contains(.water(bottles: 0, goal: 2)))
    #expect(facts.word(hour: 13).lines.contains(.water(bottles: 0, goal: 2)))
    facts.waterHours = [9, 10]
    #expect(!facts.word(hour: 20).lines.contains { $0.situation == "water" })
}
