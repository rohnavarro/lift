import Foundation
import Testing
@testable import Core
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private let day: TimeInterval = 86400
private let start = Date(timeIntervalSince1970: 1_723_636_800)

private func workout(
    _ offset: Int, _ sets: [(Double?, Int)], name: String = "Bench", id: String? = "T1", type: SetType? = nil
) -> CompletedWorkout {
    let at = start.addingTimeInterval(Double(offset) * day)
    return CompletedWorkout(title: "x", startedAt: at, endedAt: at.addingTimeInterval(3600), exercises: [
        CompletedExercise(name: name, hevyTemplateID: id, sets: sets.map { CompletedSet(reps: $0.1, weightKg: $0.0, type: type) }),
    ])
}

private func kinds(_ records: [PersonalRecord]) -> [PersonalRecord.Kind] { records.map(\.kind) }

@Test func epley() {
    #expect(estimatedOneRepMax(weightKg: 100, reps: 1) == 100)
    #expect(estimatedOneRepMax(weightKg: 60, reps: 10) == 80)
}

@Test func aHeavierSetIsARecordOfWeightOneRepMaxAndVolume() {
    let book = RecordBook([workout(0, [(60, 10)])])
    let records = book.records(in: workout(1, [(62.5, 10)]))
    #expect(kinds(records) == [.weight, .oneRepMax, .setVolume])
    #expect(records[0] == PersonalRecord(exercise: "Bench", kind: .weight, value: 62.5, previous: 60, weightKg: 62.5))
    #expect(records[2].value == 625)
    #expect(records[2].previous == 600)
}

@Test func moreRepsAtALoadIsARecordOnlyWhenNoHeavierSetDidAsMany() {
    let book = RecordBook([workout(0, [(100, 5), (60, 8)]), workout(1, [(50, 12)])])
    #expect(kinds(book.records(in: workout(2, [(60, 9)]))) == [.reps])
    #expect(book.records(in: workout(2, [(60, 9)]))[0].previous == 8)
    // 50 kg was already done 12 times, and 12 is still the most at 40.
    #expect(book.records(in: workout(2, [(40, 12)])).isEmpty)
}

@Test func equalsFirstTimesAndWarmUpsAreNotRecords() {
    let book = RecordBook([workout(0, [(60, 10)])])
    #expect(book.records(in: workout(1, [(60, 10)])).isEmpty)
    #expect(book.records(in: workout(1, [(80, 10)], name: "Squat", id: "T2")).isEmpty)
    #expect(book.records(in: workout(1, [(80, 10)], type: .warmup)).isEmpty)
    #expect(RecordBook([workout(0, [(90, 10)], type: .warmup)]).records(in: workout(1, [(60, 10)])).isEmpty)
    #expect(RecordBook().records(in: workout(1, [(60, 10)])).isEmpty)
}

@Test func bodyweightHasOnlyRepRecords() {
    let book = RecordBook([workout(0, [(nil, 8)])])
    let records = book.records(in: workout(1, [(nil, 9), (nil, 11)]))
    #expect(kinds(records) == [.reps])
    #expect(records[0].value == 11)
}

@Test func assistedExercisesHaveNoRecords() {
    let book = RecordBook([workout(0, [(20, 8)], name: "Pull Up (Assisted)")])
    #expect(book.records(in: workout(1, [(40, 12)], name: "Pull Up (Assisted)")).isEmpty)
}

@Test func matchesByTemplateIDElseByName() {
    let book = RecordBook([workout(0, [(60, 10)], name: "Bench Press (Barbell)")])
    #expect(!book.records(in: workout(1, [(70, 10)], name: "Supino")).isEmpty)
    #expect(!book.records(in: workout(1, [(70, 10)], name: "Bench Press (Barbell)", id: nil)).isEmpty)
    #expect(book.records(in: workout(1, [(70, 10)], name: "Bench Press (Barbell)", id: "T9")).isEmpty)
}

@Test func comparesOnlyWithWhatCameBeforeIt() {
    // Added out of order, as the history is added to an import.
    var book = RecordBook([workout(2, [(100, 10)])])
    book.add([workout(0, [(60, 10)]), workout(1, [(70, 10)])])
    #expect(book.records(in: workout(1, [(70, 10)])).first?.previous == 60)
    // Its own copy in Hevy, which drops the fraction of the second, is not something to beat.
    var same = workout(3, [(120, 10)])
    book.add([same])
    same.startedAt += 0.7
    #expect(book.records(in: same).first?.previous == 100)
}

@Test func theSameExerciseTwiceInAWorkoutGivesOneRecord() {
    var twice = workout(1, [(62.5, 10)])
    twice.exercises.append(workout(1, [(65, 8)]).exercises[0])
    let records = RecordBook([workout(0, [(60, 10)])]).records(in: twice)
    #expect(records.filter { $0.kind == .weight }.map(\.value) == [65])
}

@Test func survivesBeingSaved() throws {
    let book = RecordBook([workout(0, [(60, 10), (70, 5)])])
    #expect(try JSONDecoder().decode(RecordBook.self, from: JSONEncoder().encode(book)) == book)
}

@Test func importsPastWorkoutsFromHevy() async throws {
    let url = try #require(Bundle.module.url(forResource: "hevy-workouts", withExtension: "json", subdirectory: "fixtures"))
    let body = try Data(contentsOf: url)
    let client = HevyClient(apiKey: "key") { request in
        #expect(request.url?.absoluteString == "https://api.hevyapp.com/v1/workouts?page=1&pageSize=10")
        return (body, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    let workouts = try await client.workouts()

    #expect(workouts.count == 1)
    #expect(workouts[0].startedAt == Date(timeIntervalSince1970: 1_723_636_800))
    #expect(workouts[0].endedAt == Date(timeIntervalSince1970: 1_723_638_600))
    #expect(workouts[0].exercises[0].hevyTemplateID == "79D0BB3A")
    #expect(workouts[0].exercises[0].sets.map(\.type) == [.warmup, .normal, .failure])
    #expect(workouts[0].exercises[1].sets.isEmpty)
    let records = RecordBook(workouts).records(in: workout(1, [(72.5, 5)], name: "Bench Press (Barbell)", id: "79D0BB3A"))
    #expect(records.first == PersonalRecord(
        exercise: "Bench Press (Barbell)", kind: .weight, value: 72.5, previous: 70, weightKg: 72.5))
}

@Test func importStopsAtARateLimit() async {
    let client = HevyClient(apiKey: "key") { request in
        (Data(), HTTPURLResponse(url: request.url!, statusCode: 429, httpVersion: nil, headerFields: nil)!)
    }
    await #expect(throws: HevyError.rateLimited) { try await client.workouts() }
}

@Test func marksEachSetThatBeatsAllBefore() {
    let book = RecordBook([workout(0, [(60, 10)])])
    var log = WorkoutLog(title: "x", startedAt: start.addingTimeInterval(day), exercises: [LoggedExercise(
        name: "Bench", pattern: nil, placement: .wrist, hevyTemplateID: "T1",
        sets: [(SetType?.some(.warmup), 80.0, 10), (nil, 60, 10), (nil, 62.5, 10), (nil, 62.5, 10), (nil, 65, 10), (nil, 70, 10)].map {
            LoggedSet(type: $0.0, weightKg: $0.1, reps: $0.2)
        })])
    let ids = log.exercises[0].sets.map(\.id)
    #expect(book.recordSets(in: log).isEmpty)
    for id in ids.dropLast() { log.setDone(id, true) }
    // Neither the warm-up, nor the same as last time, nor the same record twice, nor a set still to do.
    #expect(book.recordSets(in: log) == [ids[2], ids[4]])
    #expect(RecordBook().recordSets(in: log).isEmpty, "the first time has nothing to beat")
}
