import Foundation

/// What goes to the user's server (server/README.md) and what its answers mean.
public enum ServerUpload {
    /// The password is the path. Without https, iOS would refuse every request.
    public static func isUsable(address: String) -> Bool {
        guard let url = URL(string: address) else { return false }
        return url.scheme == "https" && url.host() != nil && url.path().count > 1
    }

    public struct Record: Equatable, Sendable {
        /// What the body last sent is remembered under.
        public var key: String
        public var name: String
        public var body: Data
        /// A change of training days or vacations: files an older server doesn't know.
        public var isRuleChange: Bool { name.hasPrefix("rules-") }
    }

    /// The days and changes not sent as they are now, days first and the newest day before the others.
    /// Each day is `commitment-yyyy-MM-dd.json`, each change of home or gym `place-<milliseconds>.json` and each change of
    /// training days or vacations `rules-<milliseconds>.json`, the way the server reads them (server/lift_server.py).
    /// One file per change, so none is ever overwritten.
    public static func unsent(days: [String: CommitmentDay], places: [PlaceChange], rules: [RuleChange], sent: [String: Data]) -> [Record] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let dayRecords = days.sorted { $0.key > $1.key }.compactMap { key, day in
            (try? encoder.encode(day)).map { Record(key: key, name: "commitment-\(key).json", body: $0) }
        }
        let placeRecords = places.compactMap { change in
            let name = "place-\(Int(change.at.timeIntervalSince1970 * 1000)).json"
            return (try? encoder.encode(change)).map { Record(key: name, name: name, body: $0) }
        }
        let ruleRecords = rules.compactMap { change in
            let name = "rules-\(Int(change.at.timeIntervalSince1970 * 1000)).json"
            return (try? encoder.encode(change)).map { Record(key: name, name: name, body: $0) }
        }
        return (dayRecords + placeRecords + ruleRecords).filter { sent[$0.key] != $0.body }
    }

    /// What the iPhone signs, so the password alone can't forge a day: server/README.md, "Signed requests".
    /// The server rebuilds the same bytes (`signed_bytes` in server/lift_server.py).
    public static func signedBytes(name: String, signedAt milliseconds: Int64, body: Data) -> Data {
        Data("lift-signed-v1\n\(name)\n\(milliseconds)\n".utf8) + body
    }

    public enum Answer: Equatable, Sendable {
        case stored
        /// Only this file is refused; the others still go.
        case refused
        /// The server is older than this file: the others still go, and nothing is wrong.
        case skipped
        /// The server or the network failed: stop until the next sync.
        case failed
    }

    /// nil when there was no response. `isRuleChange`: a server that doesn't know the file may say so with 404, 405, 415 or 501,
    /// and that must not stop the days behind it. `isChat`: `coach.json` is a list, which a server from before it refuses
    /// with 422 until it is redeployed.
    public static func answer(status: Int?, isRuleChange: Bool = false, isChat: Bool = false) -> Answer {
        if isChat && status == 422 { return .skipped }
        if isRuleChange, let status, [404, 405, 415, 501].contains(status) { return .refused }
        return switch status {
        case .some(200..<300): .stored
        // 403: a day without a signature the server takes. 409: the server holds another iPhone's key.
        case 400, 403, 409, 413, 422: .refused
        default: .failed
        }
    }

    /// `my-foods.json` is fetched at most daily.
    public static func foodsDue(fetched: Date?, now: Date) -> Bool {
        fetched.map { now.timeIntervalSince($0) >= 86_400 } ?? true
    }
}
