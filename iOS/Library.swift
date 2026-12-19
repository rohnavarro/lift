import Core
import Foundation
import Observation
import WatchConnectivity

/// Recordings stored on the iPhone, including the ones received from the watch.
@MainActor
@Observable
final class Library: NSObject {
    struct Item: Identifiable {
        let url: URL
        let info: SetRecording.Info
        var id: URL { url }
    }

    private(set) var items: [Item] = []
    var failedToReceive = false

    override init() {
        super.init()
        reload()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func reload() {
        items = RecordingFiles.all()
            .compactMap { url in (try? SetRecording.info(ofFileAt: url)).map { Item(url: url, info: $0) } }
            .sorted { $0.info.startedAt > $1.info.startedAt }
    }

    func delete(at offsets: IndexSet) {
        for index in offsets { try? FileManager.default.removeItem(at: items[index].url) }
        reload()
    }
}

extension Library: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // The system deletes the incoming file when this method returns, so move it right here.
        let target = RecordingFiles.directory.appending(path: file.fileURL.lastPathComponent)
        var failed = false
        do {
            let files = FileManager.default
            try files.createDirectory(at: RecordingFiles.directory, withIntermediateDirectories: true)
            if files.fileExists(atPath: target.path) { try files.removeItem(at: target) }
            try files.moveItem(at: file.fileURL, to: target)
        } catch {
            failed = true
        }
        Task { @MainActor [failed] in
            if failed { self.failedToReceive = true }
            self.reload()
        }
    }

    nonisolated func session(
        _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?
    ) {}

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
