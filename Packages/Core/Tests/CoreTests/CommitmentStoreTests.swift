import Foundation
import Testing
@testable import Core

private func temporaryStore() -> CommitmentStore {
    CommitmentStore(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/commitment.json"))
}

@Test func keepsTheBestProofAndTheFirstTimeYouLeft() {
    let store = temporaryStore()
    let morning = Date(timeIntervalSince1970: 1_000), noon = Date(timeIntervalSince1970: 5_000)
    store.record(.atGym, on: "2026-12-14", at: noon)
    store.record(.leftHome, on: "2026-12-14", at: morning)
    store.record(.workout, on: "2026-12-14", at: noon.addingTimeInterval(3_600))
    #expect(store.proof(on: "2026-12-14") == .workout)
    #expect(store.days["2026-12-14"]?.leftHomeAt == morning)
    #expect(store.proof(on: "2026-12-15") == .none)
}

@Test func onlyAWorkoutWithThreeSensorCountedSetsProvesItsDay() {
    let store = temporaryStore()
    let at = Date(timeIntervalSince1970: 1_800_000_000)
    func workout(_ counted: [Int?]) -> CompletedWorkout {
        let sets = counted.map { CompletedSet(reps: 10, weightKg: 20, counted: $0) }
        return CompletedWorkout(
            title: "A", startedAt: at, endedAt: at.addingTimeInterval(3_600),
            exercises: [CompletedExercise(name: "Curl", hevyTemplateID: nil, sets: sets)])
    }
    // By hand, too few counted sets, and sets too short to be more than fidgeting.
    for counted in [[nil, nil, nil, nil], [10, 10, nil], [10, 10, 2]] as [[Int?]] { store.record(workout(counted)) }
    #expect(store.proof(on: Days.key(at)) == .none)
    // A real workout at home, before leaving, doesn't count: it strengthens a day that already got out.
    store.record(workout([10, nil, 3, 8]))
    #expect(store.proof(on: Days.key(at)) == .none)
    store.record(.leftHome, on: Days.key(at), at: at)
    store.record(workout([10, nil, 3, 8]))
    #expect(store.proof(on: Days.key(at)) == .workout)
}

@Test func anApprovedEmergencyMakesTheDayAMiss() {
    let store = temporaryStore()
    let at = Date(timeIntervalSince1970: 1_800_000_000)
    let day = Days.key(at)
    store.record(.leftHome, on: day, at: at)
    store.recordEmergency(reason: "denied", approved: false, at: at)
    #expect(store.proof(on: day) == .leftHome)
    store.recordEmergency(reason: "approved", approved: true, at: at)
    #expect(store.proof(on: day) == .none)
    #expect(store.days[day]?.emergencies.count == 2)
    #expect(!store.status(today: day).doneToday)
}

private final class Counter: @unchecked Sendable { var value = 0 }

@Test func anotherProcessSeesTheChangesAndIsTold() {
    let writer = temporaryStore()
    let reader = CommitmentStore(url: writer.url)
    let notified = Counter()
    let observer = NotificationCenter.default.addObserver(forName: CommitmentStore.didChange, object: nil, queue: nil) {
        if $0.object as? CommitmentStore === reader { notified.value += 1 }
    }
    defer { NotificationCenter.default.removeObserver(observer) }
    writer.record(.leftHome, on: "2026-12-14", at: Date())
    reader.reload()
    reader.reload()
    #expect(reader.proof(on: "2026-12-14") == .leftHome)
    #expect(notified.value == 1)
    // A write from the reader keeps what the writer saved.
    reader.record(.atGym, on: "2026-12-15", at: Date())
    #expect(CommitmentStore(url: writer.url).days.count == 2)
    #expect(reader.status(today: "2026-12-15").done == 2)
}

@Test func keepsHomeAndGym() {
    let store = temporaryStore()
    #expect(store.home == nil)
    #expect(store.gym == .redFitVilaMatilde)
    store.setHome(Place(latitude: -23.5, longitude: -46.5))
    store.record(.leftHome, on: "2026-12-14", at: Date())
    #expect(CommitmentStore(url: store.url).home?.latitude == -23.5)
}

@Test func aFileThatCannotBeReadIsNotOverwritten() throws {
    let store = temporaryStore()
    store.record(.leftHome, on: "2026-12-14", at: Date())
    try Data("not json".utf8).write(to: store.url)
    store.record(.atGym, on: "2026-12-15", at: Date())
    #expect(try String(contentsOf: store.url, encoding: .utf8) == "not json")
}

private let saoPaulo: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
    return calendar
}()
private func at(_ day: String, _ hour: Int) -> Date {
    let p = day.split(separator: "-").map { Int($0)! }
    return saoPaulo.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: hour))!
}

@Test func theCoachChecksInAt15OnATrainingDayStillAtHome() {
    let store = temporaryStore()
    #expect(!store.checkInDue(at: at("2026-12-15", 14), calendar: saoPaulo))
    #expect(store.checkInDue(at: at("2026-12-15", 15), calendar: saoPaulo))
    #expect(!store.checkInDue(at: at("2026-12-17", 16), calendar: saoPaulo))
    // Leaving late still counts.
    store.record(.leftHome, on: "2026-12-15", at: at("2026-12-15", 17))
    #expect(store.proof(on: "2026-12-15") == .leftHome)
    #expect(!store.checkInDue(at: at("2026-12-15", 18), calendar: saoPaulo))
}

@Test func aMissNeedsItsReviewTheNextDay() {
    let store = temporaryStore()
    let morning = at("2026-12-14", 9)
    store.record(.leftHome, on: "2026-12-14", at: morning)
    #expect(store.reviewDue(at: at("2026-12-15", 20), calendar: saoPaulo) == nil)
    #expect(store.reviewDue(at: at("2026-12-16", 9), calendar: saoPaulo) == "2026-12-15")
    store.recordReview(MissReview(triggers: "phone in bed", whatHappened: "slept at 4", plan: "phone charges in the kitchen", at: morning), on: "2026-12-15")
    #expect(store.reviewDue(at: at("2026-12-16", 9), calendar: saoPaulo) == nil)
    // Wednesday was missed too; Thursday is a rest day, so only Wednesday's review is due.
    #expect(store.reviewDue(at: at("2026-12-17", 16), calendar: saoPaulo) == "2026-12-16")
    #expect(store.lastPlan(before: "2026-12-16") == "phone charges in the kitchen")
    #expect(store.lastPlan(before: "2026-12-15") == nil)
}

@Test func countsPlannedDaysMissedInTheLastWeeks() {
    let store = temporaryStore()
    let at = Date(timeIntervalSince1970: 1_000)
    // Weeks of 2026-11-30, 12-07 and 12-14; tracking starts on 2026-12-07.
    store.record(.leftHome, on: "2026-12-07", at: at)
    store.record(.leftHome, on: "2026-12-10", at: at) // Thursday, a rest day: doesn't make up a planned one.
    store.record(.leftHome, on: "2026-12-14", at: at)
    // Missed planned days: 08, 09, 11, 12 and 15, 16, 18, 19.
    #expect(store.routineMisses(today: "2026-12-21") == 8)
    #expect(store.routineMisses(today: "2026-12-14") == 4)
}

@Test func aGymVisitCountsOnlyAfterTwentyMinutes() {
    let zone = TimeZone(identifier: "America/Sao_Paulo")!
    // 23:50 local on 2026-12-14.
    let entered = Date(timeIntervalSince1970: 1_797_303_000)
    let visit = GymVisit(enteredAt: entered)
    #expect(Days.key(entered, in: zone) == "2026-12-14")
    #expect(visit.countedDay(at: entered.addingTimeInterval(19 * 60), in: zone) == nil)
    // Past midnight, it still counts for the day you arrived.
    #expect(visit.countedDay(at: entered.addingTimeInterval(20 * 60), in: zone) == "2026-12-14")
}
