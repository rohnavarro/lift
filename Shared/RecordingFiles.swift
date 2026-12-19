import Core
import Foundation

enum RecordingFiles {
    static let directory = URL.documentsDirectory.appending(path: "recordings", directoryHint: .isDirectory)

    static func write(_ recording: SetRecording) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: recording.fileName)
        try Data(recording.csv().utf8).write(to: url, options: .atomic)
    }

    static func all() -> [URL] {
        let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        return (files ?? []).filter { $0.pathExtension == "csv" }
    }
}
