import Foundation
import Testing
@testable import Core

// The server runs the same cases (server/test_commitment.py); change both together.
private struct Case: Decodable {
    struct Expect: Decodable {
        let done, goal: Int
        let isVacation, missedYesterday, mustGoToday, doneToday: Bool
    }
    let name, today: String
    let proofs: [String: Proof]
    let expect: Expect
}

private let cases = try! JSONDecoder().decode(
    [Case].self,
    from: Data(contentsOf: Bundle.module.url(forResource: "fixtures", withExtension: nil)!
        .appending(path: "commitment-cases.json")))

@Test func commitmentCasesAreThere() {
    #expect(cases.count >= 15)
}

@Test(arguments: cases.map(\.name)) func sharedCommitmentCase(name: String) {
    let c = cases.first { $0.name == name }!
    let s = CommitmentRules().status(today: c.today, proofs: c.proofs)
    #expect(s.done == c.expect.done, "\(name): done")
    #expect(s.goal == c.expect.goal, "\(name): goal")
    #expect(s.isVacation == c.expect.isVacation, "\(name): isVacation")
    #expect(s.missedYesterday == c.expect.missedYesterday, "\(name): missedYesterday")
    #expect(s.mustGoToday == c.expect.mustGoToday, "\(name): mustGoToday")
    #expect(s.doneToday == c.expect.doneToday, "\(name): doneToday")
}
