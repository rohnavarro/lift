import Foundation
import Testing
@testable import Core

private let alarm = Date(timeIntervalSinceReferenceDate: 800_000_000)
private let smart = SmartWake(alarm: alarm)

/// Minutes of the window, from its start; `moving` and `bpm` per minute.
private func epochs(_ moving: [Int], bpm: [Double?]? = nil) -> [WakeEpoch] {
    moving.enumerated().map { i, seconds in
        WakeEpoch(start: smart.start.addingTimeInterval(Double(i) * 60), movingSeconds: seconds, heartRate: bpm?[i] ?? 50)
    }
}

private func minute(_ n: Int) -> Date { smart.start.addingTimeInterval(Double(n) * 60) }

@Test func theWindowIsAtMostThirtyMinutes() {
    #expect(SmartWake(alarm: alarm, window: 3600).window == 30 * 60)
    #expect(smart.start == alarm.addingTimeInterval(-30 * 60))
}

@Test func stillSleepWaitsUntilTheAlarm() {
    let still = epochs(Array(repeating: 0, count: 29))
    #expect(smart.decide(still, now: minute(29)) == nil)
    #expect(smart.decide(still, now: alarm) == .deadline)
}

@Test func oneSmallTwitchIsNotLightSleep() {
    #expect(smart.decide(epochs([0, 0, 0, 0, 8]), now: minute(5)) == nil)
}

@Test func movingTwoMinutesInARowRings() {
    #expect(smart.decide(epochs([0, 0, 0, 4, 8]), now: minute(5)) == .movement)
}

@Test func aBigMoveRings() {
    #expect(smart.decide(epochs([0, 0, 25]), now: minute(3)) == .movement)
}

@Test func movingWithAFasterHeartRings() {
    #expect(smart.decide(epochs([0, 0, 0, 0, 8], bpm: [50, 51, 49, 50, 55]), now: minute(5)) == .heartRate)
}

@Test func minutesBeforeTheWindowDontCount() {
    let before = WakeEpoch(start: minute(-1), movingSeconds: 30, heartRate: 50)
    #expect(smart.decide([before] + epochs([8]), now: minute(1)) == nil)
}

@Test func wristVariationIsTheSpreadOfTheMagnitude() {
    #expect(Motion.variation([(0, 0, 1), (0, 0, 1), (0, 0, 1)]) == 0)
    #expect(abs(Motion.variation([(0, 0, 1.1), (0, 0, 0.9)]) - 0.1) < 1e-9)
    #expect(Motion.variation([(0, 0, 1)]) == 0)
}

private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
private func second(_ n: Double) -> Date { start.addingTimeInterval(n) }

/// Walks `steps` by `at` seconds, with the heart at `bpm` and a moving wrist every second until then.
private func walk(_ check: inout WakeCheck, steps: Int, bpm: Double?, until end: Double, from begin: Double = 0) {
    var t = begin
    while t <= end {
        check.add(motion: 0.05, at: second(t))
        if let bpm, Int(t) % 5 == 0 { check.add(heartRate: bpm, at: second(t)) }
        t += 1
    }
    check.add(steps: steps, at: second(end))
}

@Test func gettingUpTakesStepsAndAnAwakeHeart() {
    var check = WakeCheck(startedAt: start, sleepingHeartRate: 50)
    walk(&check, steps: 20, bpm: 64, until: 30)
    #expect(check.update(at: second(30)) == .waiting)
    walk(&check, steps: 40, bpm: 64, until: 60, from: 31)
    #expect(check.update(at: second(60)) == .up)
    #expect(check.upAt == second(60))
}

@Test func shakingTheWatchInBedIsNotGettingUp() {
    var check = WakeCheck(startedAt: start, sleepingHeartRate: 50)
    walk(&check, steps: 80, bpm: 53, until: 60)
    #expect(check.update(at: second(60)) == .waiting)
}

@Test func aWatchOnTheTableIsOffTheWrist() {
    var check = WakeCheck(startedAt: start, sleepingHeartRate: 50)
    for t in 0...130 { check.add(motion: 0.0004, at: second(Double(t))) }
    check.add(steps: 100, at: second(130))
    check.add(heartRate: 70, at: second(130))
    #expect(check.update(at: second(130)) == .offWrist)
    #expect(check.wasOffWrist)
    // Back on the wrist and walking, it counts.
    walk(&check, steps: 140, bpm: 70, until: 260, from: 131)
    #expect(check.update(at: second(260)) == .up)
}

@Test func withoutHeartRateItTakesTwiceTheStepsAndFiveMinutes() {
    var check = WakeCheck(startedAt: start, sleepingHeartRate: 50)
    walk(&check, steps: 70, bpm: nil, until: 120)
    #expect(check.update(at: second(120)) == .waiting)
    walk(&check, steps: 70, bpm: nil, until: 300, from: 121)
    #expect(check.update(at: second(300)) == .up)
}

@Test func withoutASleepingRateStepsAreEnough() {
    var check = WakeCheck(startedAt: start, sleepingHeartRate: nil)
    walk(&check, steps: 30, bpm: nil, until: 30)
    #expect(check.update(at: second(30)) == .up)
}

@Test func goingBackToBedIsCaughtAndNeedsNewSteps() {
    var check = WakeCheck(startedAt: start, sleepingHeartRate: 50)
    walk(&check, steps: 40, bpm: 66, until: 60)
    #expect(check.update(at: second(60)) == .up)
    // Lies still from 1 to 6 minutes, the heart back to 52.
    for t in 61...360 {
        check.add(motion: 0.003, at: second(Double(t)))
        if t % 5 == 0 { check.add(heartRate: 52, at: second(Double(t))) }
    }
    check.add(steps: 40, at: second(360))
    #expect(check.update(at: second(200)) == .up)
    #expect(check.update(at: second(360)) == .dozing)
    #expect(check.dozed == [second(360)])
    #expect(check.stepCount == 0)
    walk(&check, steps: 75, bpm: 70, until: 420, from: 361)
    #expect(check.update(at: second(420)) == .up)
}

@Test func standingStillButAwakeIsStillUp() {
    var check = WakeCheck(startedAt: start, sleepingHeartRate: 50)
    walk(&check, steps: 40, bpm: 66, until: 60)
    _ = check.update(at: second(60))
    for t in 61...360 {
        check.add(motion: 0.003, at: second(Double(t)))
        if t % 5 == 0 { check.add(heartRate: 68, at: second(Double(t))) }
    }
    #expect(check.update(at: second(360)) == .up)
}

@Test func aWakeRecordRoundTrips() throws {
    var record = WakeRecord(day: "2026-12-22", alarm: alarm)
    record.epochs = epochs([0, 3, 8], bpm: [50, 52, 56])
    record.reason = .movement
    let data = try JSONEncoder().encode(record)
    #expect(try JSONDecoder().decode(WakeRecord.self, from: data) == record)
    #expect(record.fileName == "wake-2026-12-22.json")
    #expect(WakeRecord.isFile(record.fileName))
    #expect(!WakeRecord.isFile("A.json"))
    #expect(WakeRecord.sleepingHeartRate(record.epochs) == 52)
}
