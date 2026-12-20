import Core
import Observation
import WatchConnectivity

/// Receives plans and live reps from the iPhone, and delivers recordings and workouts to it.
@MainActor
@Observable
final class WatchLink: NSObject {
    private(set) var payload = WatchPayload.load()
    /// The workout led by the iPhone, while there is one.
    private(set) var workout: RemoteWorkout?
    @ObservationIgnored var onWorkoutEnded: ((_ save: Bool) -> Void)?
    @ObservationIgnored var onPhoneReps: ((_ reps: Int, _ done: Bool) -> Void)?

    override init() {
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
        #if targetEnvironment(simulator)
        if CommandLine.arguments.contains("-demoFollow") { workout = .demo }
        #endif
    }

    /// Queued while the iPhone is out of reach: a counted set must not get lost.
    func send(_ result: SetResult) {
        guard let data = try? JSONEncoder().encode(result) else { return }
        let message = ["result": data]
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        // A correction must not overtake the count it corrects, still waiting in the queue.
        guard session.isReachable, session.outstandingUserInfoTransfers.isEmpty else {
            session.transferUserInfo(message)
            return
        }
        session.sendMessage(message, replyHandler: nil) { _ in WCSession.default.transferUserInfo(["result": data]) }
    }

    /// Only worth something right now.
    func sendLive(reps: Int) { sendLive(["reps": reps]) }
    func sendLive(bpm: Double) { sendLive(["bpm": bpm]) }

    private func sendLive(_ message: [String: Any]) {
        guard workout != nil, WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(message, replyHandler: nil)
    }

    private func follow(_ new: RemoteWorkout) {
        guard new.status == .active else {
            if workout != nil { onWorkoutEnded?(new.status == .saved) }
            workout = nil
            return
        }
        if new != workout { workout = new }
    }

    private nonisolated func receiveWorkout(in message: [String: Any]) {
        guard let data = message["workout"] as? Data,
              let new = try? JSONDecoder().decode(RemoteWorkout.self, from: data) else { return }
        Task { @MainActor in self.follow(new) }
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
        receiveWorkout(in: session.receivedApplicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receiveWorkout(in: applicationContext)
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
        receiveWorkout(in: message)
        guard let reps = message["reps"] as? Int, let done = message["done"] as? Bool else { return }
        Task { @MainActor in self.onPhoneReps?(reps, done) }
    }
}

#if targetEnvironment(simulator)
private extension RemoteWorkout {
    /// For the UI tests, where no iPhone is paired.
    static let demo = WorkoutLog(title: "Demo", exercises: [LoggedExercise(
        name: "Supino reto (barra)", pattern: .push, placement: .wrist, hevyTemplateID: nil,
        sets: [LoggedSet(weightKg: 62.5, reps: 10), LoggedSet(weightKg: 62.5, reps: 10)]
    )]).remote
}
#endif
