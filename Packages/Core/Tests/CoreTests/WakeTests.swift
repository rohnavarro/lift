import Foundation
import Testing
@testable import Core

private let zone = TimeZone(identifier: "America/Sao_Paulo")!
private let rules = CommitmentRules()
// 2026-12-17 is a Thursday.
private func at(_ day: String, _ hour: Int, _ minute: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let p = day.split(separator: "-").map { Int($0)! }
    return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: hour, minute: minute))!
}
// A rest day, so these pass `mustGo`.
private func alarm(asleep: Date? = nil, suggested: Date? = nil, day: String = "2026-12-17") -> Date? {
    Wake.alarm(on: day, rules: rules, mustGo: true, asleepAt: asleep, suggested: suggested, in: zone)
}

@Test func restDaysRingOnlyWhenTheyAreAMust() {
    #expect(Wake.alarm(on: "2026-12-17", rules: rules, asleepAt: nil, suggested: nil, in: zone) == nil)
    #expect(Wake.alarm(on: "2026-12-18", rules: rules, asleepAt: nil, suggested: nil, in: zone) == at("2026-12-18", 8))
}

@Test func sleepAt23RingsAtTheFirstSixthCycle() {
    #expect(alarm(asleep: at("2026-12-16", 23)) == at("2026-12-17", 8, 15))
}

@Test func lateSleepNeedsFiveCycles() {
    #expect(alarm(asleep: at("2026-12-17", 3)) == at("2026-12-17", 10, 45))
}

@Test func sleepingPastTheWindowTakesTheLastCycleInIt() {
    #expect(alarm(asleep: at("2026-12-17", 8)) == at("2026-12-17", 11, 15))
    #expect(alarm(asleep: at("2026-12-17", 11)) == at("2026-12-17", 12))
}

@Test func suggestionIsClampedToTheWindow() {
    #expect(alarm(suggested: at("2026-12-17", 9, 30)) == at("2026-12-17", 9, 30))
    #expect(alarm(suggested: at("2026-12-17", 6)) == at("2026-12-17", 8))
    #expect(alarm(suggested: at("2026-12-17", 15)) == at("2026-12-17", 12))
    #expect(alarm(suggested: at("2026-12-18", 10)) == at("2026-12-17", 8))
}

@Test func noDataRingsAtTheWindowStart() {
    #expect(alarm() == at("2026-12-17", 8))
}

@Test func vacationNeverRings() {
    #expect(alarm(asleep: at("2026-12-29", 1), day: "2026-12-30") == nil)
}

@Test func expectedSleepAveragesAcrossMidnight() {
    let recent = [at("2026-12-15", 23, 30), at("2026-12-16", 0, 30)]
    #expect(Wake.expectedSleep(before: "2026-12-17", recent: recent, in: zone) == at("2026-12-17", 0))
    #expect(Wake.expectedSleep(before: "2026-12-17", recent: [at("2026-12-16", 22, 45)], in: zone) == at("2026-12-16", 22, 45))
    #expect(Wake.expectedSleep(before: "2026-12-17", recent: [], in: zone) == nil)
}

@Test func expectedSleepIsAMedian() {
    let recent = [at("2026-12-14", 22), at("2026-12-15", 23), at("2026-12-16", 3)]
    #expect(Wake.expectedSleep(before: "2026-12-17", recent: recent, in: zone) == at("2026-12-16", 23))
}

@Test func onlyTheGymUnlocksAPenaltyDay() {
    let rules = CommitmentRules()
    // Started Monday, then Tuesday and Wednesday missed: Thursday is a penalty day.
    let penalty = rules.status(today: "2026-12-17", proofs: ["2026-12-14": .workout]).penalty
    #expect(penalty == [.twoInARow])
    #expect(Wake.unlockingProof(penalty: penalty, rules: rules) == .atGym)
    #expect(Wake.unlockingProof(penalty: [], rules: rules) == .leftHome)
}

@Test func blocksFromTheAlarmUntilReleased() {
    let ring = at("2026-12-17", 8)
    func block(_ now: Date, alarm: Date? = ring, done: Bool = false, vacation: Bool = false, released: String? = nil) -> Bool {
        Wake.shouldBlock(now: now, alarm: alarm, doneToday: done, isVacation: vacation, releasedDay: released, in: zone)
    }
    #expect(!block(at("2026-12-17", 7, 59)))
    #expect(block(ring))
    #expect(!block(ring, alarm: nil))
    #expect(!block(ring, done: true))
    #expect(!block(ring, vacation: true))
    #expect(!block(ring, released: "2026-12-17"))
    // Yesterday's release says nothing about today.
    #expect(block(ring, released: "2026-12-16"))
}

@Test func anAlarmCountsOnlyOnItsOwnDay() {
    let ring = at("2026-12-17", 8)
    #expect(!Wake.rang(ring, by: ring - 1, in: zone))
    #expect(Wake.rang(ring, by: ring, in: zone))
    #expect(Wake.rang(ring, by: at("2026-12-17", 23, 59), in: zone))
    #expect(!Wake.rang(ring, by: at("2026-12-18", 0), in: zone))
    #expect(!Wake.rang(nil, by: ring, in: zone))
}

@Test func theOathIsDueOnceTheAlarmRangUntilRead() {
    let ring = at("2026-12-17", 8)
    func due(_ now: Date = ring, read: String? = nil, vacation: Bool = false, done: Bool = false) -> Bool {
        Wake.oathDue(now: now, alarm: ring, oathDay: read, isVacation: vacation, doneToday: done, in: zone)
    }
    #expect(due())
    #expect(due(read: "2026-12-16"))
    #expect(!due(read: "2026-12-17"))
    #expect(!due(vacation: true))
    #expect(!due(done: true))
    #expect(!due(ring - 1))
    #expect(!due(at("2026-12-18", 0)))
}
