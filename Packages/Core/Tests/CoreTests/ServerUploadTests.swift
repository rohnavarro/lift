import Foundation
import Testing
@testable import Core

@Test func theAddressNeedsHttpsAndAPassword() {
    #expect(ServerUpload.isUsable(address: "https://example.com/secret"))
    for bad in ["http://example.com/secret", "https://example.com", "https://example.com/", "example.com/secret", ""] {
        #expect(!ServerUpload.isUsable(address: bad), "\(bad)")
    }
}

@Test func onlyChangedDaysAndPlacesAreSentNewestDayFirst() throws {
    var left = CommitmentDay()
    left.proof = .leftHome
    let days = ["2026-12-16": CommitmentDay(), "2026-12-17": left]
    let store = CommitmentStore(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/commitment.json"))
    store.setHome(Place(latitude: 1, longitude: 2), at: Date(timeIntervalSince1970: 1_800_000_000.5))
    let all = ServerUpload.unsent(days: days, places: store.placeChanges, rules: [], sent: [:])
    #expect(all.map(\.name) == ["commitment-2026-12-17.json", "commitment-2026-12-16.json", "place-1800000000500.json"])
    #expect(all.map(\.key) == ["2026-12-17", "2026-12-16", "place-1800000000500.json"])
    #expect(try JSONDecoder().decode(CommitmentDay.self, from: all[0].body) == left)
    let sent = Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0.body) })
    #expect(ServerUpload.unsent(days: days, places: store.placeChanges, rules: [], sent: sent).isEmpty)
    var changed = days
    changed["2026-12-16"]?.proof = .atGym
    #expect(ServerUpload.unsent(days: changed, places: store.placeChanges, rules: [], sent: sent).map(\.key) == ["2026-12-16"])
}

@Test func ruleChangesAreSentAsFilesAnOlderServerMayRefuse() {
    let store = CommitmentStore(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/commitment.json"))
    store.setTrainingDays([1, 3], at: Date(timeIntervalSince1970: 1_800_000_000.5))
    let all = ServerUpload.unsent(days: ["2026-12-16": CommitmentDay()], places: [], rules: store.ruleChanges, sent: [:])
    #expect(all.map(\.name) == ["commitment-2026-12-16.json", "rules-1800000000500.json"])
    #expect(all.map(\.isRuleChange) == [false, true])
    let body = String(decoding: all[1].body, as: UTF8.self)
    #expect(body.contains(#""kind":"trainingDays""#) && body.contains(#""trainingDays":[1,3]"#) && body.contains(#""cancel":false"#))
    #expect(ServerUpload.answer(status: 404) == .failed)
    for status in [404, 405, 415, 501] { #expect(ServerUpload.answer(status: status, isRuleChange: true) == .refused) }
    #expect(ServerUpload.answer(status: 500, isRuleChange: true) == .failed)
}

@Test func answersTellWhetherToGoOn() {
    #expect(ServerUpload.answer(status: 204) == .stored)
    for status in [400, 403, 409, 413, 422] { #expect(ServerUpload.answer(status: status) == .refused) }
    for status in [nil, 301, 401, 404, 500] as [Int?] { #expect(ServerUpload.answer(status: status) == .failed) }
}

@Test func theSignedBytesAreThoseTheServerChecks() {
    // The same vector as server/test_lift_server.py.
    let bytes = ServerUpload.signedBytes(
        name: "commitment-2026-12-21.json", signedAt: 1_797_818_400_000, body: Data(#"{"proof":1}"#.utf8))
    #expect(bytes == Data("lift-signed-v1\ncommitment-2026-12-21.json\n1797818400000\n{\"proof\":1}".utf8))
}

@Test func foodsAreFetchedAtMostDaily() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    #expect(ServerUpload.foodsDue(fetched: nil, now: now))
    #expect(!ServerUpload.foodsDue(fetched: now - 86_399, now: now))
    #expect(ServerUpload.foodsDue(fetched: now - 86_400, now: now))
}

@Test func anOlderServerRefusingTheChatIsNotAFailure() {
    #expect(ServerUpload.answer(status: 422, isChat: true) == .skipped)
    #expect(ServerUpload.answer(status: 204, isChat: true) == .stored)
    #expect(ServerUpload.answer(status: 500, isChat: true) == .failed)
}
