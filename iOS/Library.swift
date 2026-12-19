import Core
import Foundation
import Observation
import WatchConnectivity

/// Everything stored on the iPhone, and its link to the watch.
@MainActor
@Observable
final class Library: NSObject {
    struct Item: Identifiable {
        let url: URL
        let info: SetRecording.Info
        var id: URL { url }
    }

    private(set) var recordings: [Item] = []
    private(set) var workouts: [CompletedWorkout] = []
    private(set) var payload = WatchPayload.load()
    private(set) var sentToHevy = Set(UserDefaults.standard.stringArray(forKey: "sentToHevy") ?? [])
    var failedToReceive = false
    var failedToSave = false

    override init() {
        super.init()
        reload()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func reload() {
        recordings = LocalFiles.all("csv")
            .compactMap { url in (try? SetRecording.info(ofFileAt: url)).map { Item(url: url, info: $0) } }
            .sorted { $0.info.startedAt > $1.info.startedAt }
        workouts = LocalFiles.all("json")
            .compactMap { try? JSONDecoder().decode(CompletedWorkout.self, from: Data(contentsOf: $0)) }
            .sorted { $0.startedAt > $1.startedAt }
    }

    func deleteRecordings(at offsets: IndexSet) {
        for index in offsets { try? FileManager.default.removeItem(at: recordings[index].url) }
        reload()
    }

    func delete(_ workout: CompletedWorkout) {
        try? FileManager.default.removeItem(at: LocalFiles.directory.appending(path: "\(workout.id.uuidString).json"))
        reload()
    }

    func markSentToHevy(_ workout: CompletedWorkout) {
        sentToHevy.insert(workout.id.uuidString)
        UserDefaults.standard.set(Array(sentToHevy), forKey: "sentToHevy")
    }

    // MARK: Plans

    /// Replaces plans with the same id and keeps the others.
    func add(_ plans: [Plan]) {
        let ids = Set(plans.map(\.id))
        update { $0.plans = $0.plans.filter { !ids.contains($0.id) } + plans }
    }

    func deletePlans(at offsets: IndexSet) {
        update { $0.plans.remove(atOffsets: offsets) }
    }

    /// Returns how many movement patterns improved.
    func calibrate() async -> Int {
        let urls = recordings.map(\.url)
        let parameters = await Task.detached {
            let all = urls.compactMap { try? SetRecording(csv: String(contentsOf: $0, encoding: .utf8)) }
            var result: [MovementPattern: DetectorParameters] = [:]
            for (pattern, recordings) in Dictionary(grouping: all, by: \.info.exercise.pattern) {
                let defaults = DetectorParameters.defaults(for: pattern)
                let calibrated = defaults.calibrated(with: recordings)
                if calibrated != defaults { result[pattern] = calibrated }
            }
            return result
        }.value
        update { $0.parameters = parameters }
        return parameters.count
    }

    private func update(_ change: (inout WatchPayload) -> Void) {
        var new = payload
        change(&new)
        do {
            try new.save()
            payload = new
            sendPayload()
        } catch {
            failedToSave = true
        }
    }

    private func sendPayload() {
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated, session.isWatchAppInstalled,
              let url = try? payload.save() else { return }
        // Only the newest plans matter.
        session.outstandingFileTransfers.forEach { $0.cancel() }
        session.transferFile(url, metadata: nil)
    }

    /// Live count for the watch. Dropped when the watch is unreachable; the user can still confirm there by hand.
    func sendReps(_ reps: Int, done: Bool) {
        guard WCSession.isSupported(), WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(["reps": reps, "done": done], replyHandler: nil)
    }
}

extension Library: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // The system deletes the incoming file when this method returns, so move it right here.
        let target = LocalFiles.directory.appending(path: file.fileURL.lastPathComponent)
        var failed = false
        do {
            let files = FileManager.default
            try files.createDirectory(at: LocalFiles.directory, withIntermediateDirectories: true)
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
    ) {
        Task { @MainActor in self.sendPayload() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.sendPayload() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
