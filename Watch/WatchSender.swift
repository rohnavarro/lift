import WatchConnectivity

/// Sends every local recording to the iPhone and deletes it only after delivery.
final class WatchSender: NSObject, WCSessionDelegate {
    override init() {
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func sendPending() {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let queued = Set(session.outstandingFileTransfers.map(\.file.fileURL.lastPathComponent))
        for url in RecordingFiles.all() where !queued.contains(url.lastPathComponent) {
            session.transferFile(url, metadata: nil)
        }
    }

    func session(
        _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?
    ) {
        sendPending()
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        // On failure the file stays and is sent again after the next set or launch.
        if error == nil { try? FileManager.default.removeItem(at: fileTransfer.file.fileURL) }
    }
}
