import Foundation
import Testing
@testable import Core

private let rules = EmergencyRules()
private func record(_ day: String, _ reason: String = "x", approved: Bool) -> Emergency {
    Emergency(reason: reason, approved: approved, at: Date(timeIntervalSince1970: 0).addingTimeInterval(
        {
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"; f.timeZone = TimeZone(identifier: "UTC"); f.locale = Locale(identifier: "en_US_POSIX")
            return f.date(from: day + " 12:00")!.timeIntervalSince1970
        }()))
}
private let long = Array(repeating: "word", count: 25).joined(separator: " ")
// 2026-12-20 is a Sunday, 2026-12-21 the next Monday.

@Test func wordsAreRunsOfLettersAndDigits() {
    #expect(EmergencyRules.wordCount("não-sei, 3 dias") == 4)
    #expect(EmergencyRules.wordCount("  ...  ") == 0)
    #expect(EmergencyRules.wordCount("coração, ação!") == 2)
}

@Test func refusalsComeInOrder() {
    let today = [record("2026-12-20", "x", approved: true)]
    #expect(rules.refusal(today: "2026-12-20", reason: "short", history: today) == .alreadyAskedToday)
    let used = [record("2026-12-15", "x", approved: true)]
    #expect(rules.refusal(today: "2026-12-20", reason: "short", history: used) == .weekUsed)
    #expect(rules.refusal(today: "2026-12-20", reason: "one two three", history: []) == .tooShort(missing: 22))
    #expect(rules.refusal(today: "2026-12-20", reason: long, history: []) == nil)
}

@Test func deniedRequestsDoNotUseTheWeek() {
    let denied = [record("2026-12-15", "x", approved: false)]
    #expect(rules.refusal(today: "2026-12-20", reason: long, history: denied) == nil)
}

@Test func theWeekEndsOnSunday() {
    let sunday = [record("2026-12-20", "x", approved: true)]
    #expect(rules.refusal(today: "2026-12-21", reason: long, history: sunday) == nil)
}

@Test func verdictReadsPlainFencedAndWrappedJSON() {
    let plain = EmergencyJudge.verdict(from: #"{"approved": true, "answer": "Ok."}"#)
    #expect(plain?.approved == true)
    #expect(plain?.answer == "Ok.")
    #expect(EmergencyJudge.verdict(from: "```json\n{\"approved\": false, \"answer\": \"Não.\"}\n```")?.approved == false)
    let prose = EmergencyJudge.verdict(from: #"Here you go: {"approved": false, "answer": "No."} Thanks!"#)
    #expect(prose?.answer == "No.")
}

@Test func verdictRejectsGarbage() {
    #expect(EmergencyJudge.verdict(from: "approved") == nil)
    #expect(EmergencyJudge.verdict(from: "{not json}") == nil)
    #expect(EmergencyJudge.verdict(from: #"{"approved": "yes"}"#) == nil)
    #expect(EmergencyJudge.verdict(from: "} {") == nil)
}

@Test func messageListsOnlyRecentHistory() {
    let history = [
        record("2026-12-01", "recent flu", approved: true),
        record("2026-09-01", "ancient excuse", approved: false),
    ]
    let status = CommitmentRules().status(today: "2026-12-20", proofs: [:])
    let text = EmergencyJudge.message(reason: "my new reason", today: "2026-12-20", status: status, history: history, rules: rules)
    #expect(text.contains("2026-12-01 approved: recent flu"))
    #expect(!text.contains("ancient excuse"))
    #expect(text.contains("my new reason"))
    #expect(text.contains("2026-12-20"))
    #expect(EmergencyJudge.system(rules: rules).contains("\"approved\""))
}
