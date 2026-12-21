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
    let all = ServerUpload.unsent(days: days, places: store.placeChanges, sent: [:])
    #expect(all.map(\.name) == ["commitment-2026-12-17.json", "commitment-2026-12-16.json", "place-1800000000500.json"])
    #expect(all.map(\.key) == ["2026-12-17", "2026-12-16", "place-1800000000500.json"])
    #expect(try JSONDecoder().decode(CommitmentDay.self, from: all[0].body) == left)
    let sent = Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0.body) })
    #expect(ServerUpload.unsent(days: days, places: store.placeChanges, sent: sent).isEmpty)
    var changed = days
    changed["2026-12-16"]?.proof = .atGym
    #expect(ServerUpload.unsent(days: changed, places: store.placeChanges, sent: sent).map(\.key) == ["2026-12-16"])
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
