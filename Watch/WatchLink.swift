import Core
import Observation
import WatchConnectivity

/// Receives plans and live reps from the iPhone, and delivers recordings and workouts to it.
@MainActor
@Observable
final class WatchLink: NSObject {
    private(set) var payload = WatchPayload.load()
    @ObservationIgnored var onPhoneReps: ((_ reps: Int, _ done: Bool) -> Void)?

    override init() {
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    nonisolated func sendPending() {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let queued = Set(session.outstandingFileTransfers.map(\.file.fileURL.lastPathComponent))
        for url in LocalFiles.all() where !queued.contains(url.lastPathComponent) {
            session.transferFile(url, metadata: nil)
        }
    }
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?
    ) {
        sendPending()
    }

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        // On failure the file stays and is sent again after the next set or launch.
        if error == nil { try? FileManager.default.removeItem(at: fileTransfer.file.fileURL) }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let data = try? Data(contentsOf: file.fileURL),
              let payload = try? JSONDecoder().decode(WatchPayload.self, from: data)
        else { return }
        Task { @MainActor in
            self.payload = payload
            _ = try? payload.save()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let reps = message["reps"] as? Int, let done = message["done"] as? Bool else { return }
        Task { @MainActor in self.onPhoneReps?(reps, done) }
    }
}
