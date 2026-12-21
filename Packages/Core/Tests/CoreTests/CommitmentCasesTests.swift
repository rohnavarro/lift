import Foundation
import Testing
@testable import Core

// The server runs the same cases (server/test_commitment.py); change both together.
private struct Case: Decodable {
    struct Expect: Decodable {
        let done, goal: Int
        let isVacation, missedYesterday, mustGoToday, doneToday, plannedToday: Bool
        let penalty: [String]
    }
    let name, today: String
    let proofs: [String: Proof]
    /// Only the day and what changes: the time it was asked doesn't matter to the rules.
    struct Change: Decodable {
        let kind: RuleChange.Kind
        let day: String
        let trainingDays: [Int]?
        let vacations: [ClosedRange<String>]?
    }
    let rules: [Change]?
    let expect: Expect
}

private let cases = try! JSONDecoder().decode(
    [Case].self,
    from: Data(contentsOf: Bundle.module.url(forResource: "fixtures", withExtension: nil)!
        .appending(path: "commitment-cases.json")))

@Test func commitmentCasesAreThere() {
    #expect(cases.count >= 37)
}

@Test(arguments: cases.map(\.name)) func sharedCommitmentCase(name: String) {
    let c = cases.first { $0.name == name }!
    var rules = CommitmentRules()
    rules.changes = (c.rules ?? []).map {
        RuleChange(kind: $0.kind, at: .distantPast, day: $0.day, trainingDays: $0.trainingDays, vacations: $0.vacations)
    }
    let s = rules.status(today: c.today, proofs: c.proofs)
    #expect(s.done == c.expect.done, "\(name): done")
    #expect(s.goal == c.expect.goal, "\(name): goal")
    #expect(s.isVacation == c.expect.isVacation, "\(name): isVacation")
    #expect(s.missedYesterday == c.expect.missedYesterday, "\(name): missedYesterday")
    #expect(s.mustGoToday == c.expect.mustGoToday, "\(name): mustGoToday")
    #expect(s.doneToday == c.expect.doneToday, "\(name): doneToday")
    #expect(s.plannedToday == c.expect.plannedToday, "\(name): plannedToday")
    #expect(s.penalty.map(\.rawValue) == c.expect.penalty, "\(name): penalty")
}

// The app sends each day like this (iOS/ServerSync.swift); server/test_lift_server.py stores the same file.
@Test func commitmentDayIsSentAsTheServerReadsIt() throws {
    var day = CommitmentDay()
    day.proof = .atGym
    day.leftHomeAt = Date(timeIntervalSinceReferenceDate: 819_000_000)
    day.emergencies = [Emergency(reason: "sick", approved: true, at: Date(timeIntervalSinceReferenceDate: 819_000_100))]
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let expected = try Data(contentsOf: Bundle.module.url(forResource: "fixtures", withExtension: nil)!
        .appending(path: "commitment-day.json"))
    #expect(String(decoding: try encoder.encode(day), as: UTF8.self) == String(decoding: expected, as: UTF8.self))
}
