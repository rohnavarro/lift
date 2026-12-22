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
    /// Version of Lift on the iPhone, when it isn't the one on the watch.
    private(set) var otherVersion: String?
    @ObservationIgnored private var finishedHere: Date?
    @ObservationIgnored var onWorkoutEnded: ((_ save: Bool) -> Void)?
    @ObservationIgnored var onPhoneReps: ((_ reps: Int, _ done: Bool) -> Void)?

    override init() {
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
        SmartAlarm.shared.link = self
        #if targetEnvironment(simulator)
        if CommandLine.arguments.contains("-demoFollow") { workout = .demo }
        #endif
    }

    /// Queued while the iPhone is out of reach: a counted set must not get lost.
    func send(_ result: SetResult) {
        guard let data = try? JSONEncoder().encode(result) else { return }
        send(["result": data])
    }

    /// This watch's workout session will write the iPhone's workout to Apple Health, so the iPhone must not. Queued like a set.
    /// shortcut: a session discarded or lost afterwards leaves Health without the workout; report that too if it happens.
    func sendRecords(_ startedAt: Date) { send(["records": startedAt]) }

    /// The iPhone saves it, after the sets that are still on their way.
    func finishWorkout() {
        guard let workout else { return }
        send(["finish": workout.startedAt])
        finishedHere = workout.startedAt
        self.workout = nil
        onWorkoutEnded?(true)
    }

    /// The iPhone also sends every change by itself, but only to a watch it can find at that moment.
    func askForWorkout() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage(["ask": true], replyHandler: { @Sendable reply in
            self.receiveWorkout(in: reply)
            let version = reply["version"] as? String, hasWorkout = reply["workout"] != nil
            Task { @MainActor in
                self.otherVersion = version == Bundle.main.version ? nil : version
                if !hasWorkout, self.workout != nil {  // it ended while the watch was out of reach
                    self.workout = nil
                    self.onWorkoutEnded?(true)
                }
            }
        }, errorHandler: { @Sendable _ in })  // asked again the next time the iPhone is in reach
    }

    private func send(_ message: [String: Any]) {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        // A correction must not overtake the count it corrects, still waiting in the queue.
        guard session.isReachable, session.outstandingUserInfoTransfers.isEmpty else {
            session.transferUserInfo(message)
            return
        }
        session.sendMessage(message, replyHandler: nil) { _ in WCSession.default.transferUserInfo(message) }
    }

    /// Queued when the iPhone is out of reach: it calls off the iPhone's alarm and starts the morning there.
    func sendWake(_ news: WakeNews) {
        guard let data = try? JSONEncoder().encode(news) else { return }
        send(["wakeUp": data])
    }

    func sendArmed(_ alarm: Date) { send(["armed": alarm]) }

    /// The morning's plan rides in the application context, next to the workout. Empty data means no alarm.
    private nonisolated func receiveWake(in context: [String: Any]) {
        guard let data = context["wake"] as? Data else { return }
        let plan = try? JSONDecoder().decode(WakePlan.self, from: data)
        Task { @MainActor in SmartAlarm.shared.update(plan) }
    }

    /// Only worth something right now.
    func sendLive(reps: Int) { sendLive(["reps": reps]) }
    func sendLive(_ movement: SetDetector.Movement) {
        guard let data = try? JSONEncoder().encode(movement.compact) else { return }
        sendLive(["movement": data])
    }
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
        // Sent before the iPhone heard that it was finished here.
        if new != workout, new.startedAt != finishedHere { workout = new }
    }

    private nonisolated func receiveWorkout(in message: [String: Any]) {
        guard let data = message["workout"] as? Data,
              let new = try? JSONDecoder().decode(RemoteWorkout.self, from: data) else { return }
        Task { @MainActor in self.follow(new) }
    }

    /// Without space for it only the recording is lost: the reps were already sent.
    func deliver(_ recording: SetRecording?) {
        guard let recording else { return }
        Task.detached {  // long enough to make the screen stutter
            try? LocalFiles.write(recording)
            self.sendPending()
        }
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
        receiveWake(in: session.receivedApplicationContext)
        Task { @MainActor in self.askForWorkout() }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.askForWorkout() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receiveWorkout(in: applicationContext)
        receiveWake(in: applicationContext)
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
    )]).remote(history: [CompletedWorkout(title: "Demo", startedAt: .distantPast, endedAt: .distantPast, exercises: [CompletedExercise(
        name: "Supino reto (barra)", hevyTemplateID: nil,
        sets: [CompletedSet(reps: 3, weightKg: 62.5), CompletedSet(reps: 3, weightKg: 62.5)]
    )])])
}
#endif
