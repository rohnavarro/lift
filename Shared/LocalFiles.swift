import Core
import Foundation

/// Finished data. On the watch, everything here is waiting to be delivered to the iPhone.
enum LocalFiles {
    static let directory = URL.documentsDirectory.appending(path: "recordings", directoryHint: .isDirectory)

    static func write(_ data: Data, name: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appending(path: name), options: .atomic)
    }

    static func write(_ workout: CompletedWorkout) throws {
        try write(JSONEncoder().encode(workout), name: "\(workout.id.uuidString).json")
    }

    static func write(_ recording: SetRecording) throws {
        try write(Data(recording.csv().utf8), name: recording.fileName)
    }

    /// Recordings are `csv`; completed workouts are `json`.
    static func all(_ type: String? = nil) -> [URL] {
        let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        return (files ?? []).filter { type == nil ? ["csv", "json"].contains($0.pathExtension) : $0.pathExtension == type }
    }
}

/// What the iPhone sends to the watch, as a file because routines can exceed the application context limit.
struct WatchPayload: Codable {
    var plans: [Plan] = []
    var parameters: [MovementPattern: DetectorParameters] = [:]

    private static let url = URL.documentsDirectory.appending(path: "payload.json")

    static func load() -> WatchPayload {
        (try? JSONDecoder().decode(WatchPayload.self, from: Data(contentsOf: url))) ?? WatchPayload()
    }

    @discardableResult
    func save() throws -> URL {
        try JSONEncoder().encode(self).write(to: Self.url, options: .atomic)
        return Self.url
    }

    func parameters(for pattern: MovementPattern?) -> DetectorParameters {
        // Unknown movements use the defaults, which are the same for every pattern today.
        let pattern = pattern ?? .push
        return parameters[pattern] ?? .defaults(for: pattern)
    }
}
