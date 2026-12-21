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
    }

    /// The days and place changes not sent as they are now, days first and the newest day before the others.
    /// Each day is `commitment-yyyy-MM-dd.json` and each change of home or gym `place-<milliseconds>.json`,
    /// the way the server reads them (server/lift_server.py). One file per change, so none is ever overwritten.
    public static func unsent(days: [String: CommitmentDay], places: [PlaceChange], sent: [String: Data]) -> [Record] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let dayRecords = days.sorted { $0.key > $1.key }.compactMap { key, day in
            (try? encoder.encode(day)).map { Record(key: key, name: "commitment-\(key).json", body: $0) }
        }
        let placeRecords = places.compactMap { change in
            let name = "place-\(Int(change.at.timeIntervalSince1970 * 1000)).json"
            return (try? encoder.encode(change)).map { Record(key: name, name: name, body: $0) }
        }
        return (dayRecords + placeRecords).filter { sent[$0.key] != $0.body }
    }

    public enum Answer: Equatable, Sendable {
        case stored
        /// Only this file is refused; the others still go.
        case refused
        /// The server or the network failed: stop until the next sync.
        case failed
    }

    /// nil when there was no response.
    public static func answer(status: Int?) -> Answer {
        switch status {
        case .some(200..<300): .stored
        case 400, 413, 422: .refused
        default: .failed
        }
    }

    /// `my-foods.json` is fetched at most daily.
    public static func foodsDue(fetched: Date?, now: Date) -> Bool {
        fetched.map { now.timeIntervalSince($0) >= 86_400 } ?? true
    }
}
