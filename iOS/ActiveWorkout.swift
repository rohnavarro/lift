import Core
import HealthKit
import Observation
import SwiftUI

/// The workout in progress on the iPhone. Saved after every change, and followed by the watch.
@MainActor
@Observable
final class ActiveWorkout {
    private(set) var log: WorkoutLog?
    /// Reps of the set being counted on the watch.
    private(set) var liveReps: Int? { didSet { if liveReps == nil { movement = nil } } }
    private(set) var movement: SetDetector.Movement?
    private(set) var bpm: Int?
    /// Why a workout finished on the watch did not reach Hevy.
    var message: LocalizedStringKey?
    /// The workout just saved on the finish screen, whose summary shows once that screen is closed.
    var summary: CompletedWorkout?

    @ObservationIgnored private let library: Library
    private static let file = URL.documentsDirectory.appending(path: "active-log.json")

    init(library: Library) {
        self.library = library
        log = try? JSONDecoder().decode(WorkoutLog.self, from: Data(contentsOf: Self.file))
        if let log { library.send(log.remote(history: library.workouts)) }
        library.onWatchNews = { [weak self] in self?.receive($0) }
    }

    func start(_ new: WorkoutLog) {
        guard log == nil else { return }
        change(to: new)
        Task { await openWatchApp() }
    }

    /// For the screens that edit the workout. Ignored once it has ended.
    func change(to new: WorkoutLog) {
        guard log == nil || log?.startedAt == new.startedAt else { return }
        let oldRemote = log?.remote(history: library.workouts)
        log = new
        do { try JSONEncoder().encode(new).write(to: Self.file, options: .atomic) } catch { library.failedToSave = true }
        let remote = new.remote(history: library.workouts)
        if remote != oldRemote { library.send(remote) }
    }

    /// Once the workout is stored.
    func finish() { end(.saved) }

    func discard() { end(.discarded) }

    private func end(_ status: RemoteWorkout.Status) {
        guard let log else { return }
        library.send(RemoteWorkout(startedAt: log.startedAt, status: status))
        self.log = nil
        liveReps = nil
        bpm = nil
        try? FileManager.default.removeItem(at: Self.file)
    }

    private func receive(_ news: WatchNews) {
        if let start = news.records { library.watchRecorded(start) }
        guard var log else { return }
        if news.records == log.startedAt {
            log.watchRecords = true
            change(to: log)
        }
        if let bpm = news.bpm { self.bpm = Int(bpm) }
        if let reps = news.reps { liveReps = reps > 0 ? reps : nil }
        if let movement = news.movement, liveReps != nil { self.movement = movement }
        if let result = news.result {
            liveReps = nil
            log.apply(result)
            change(to: log)
        }
        if news.finish == log.startedAt { finishFromWatch(log) }
    }

    /// The same as saving on the iPhone with its usual choices.
    private func finishFromWatch(_ log: WorkoutLog) {
        guard let workout = log.finished(), library.save(workout) else { return }
        finish()
        guard Keychain.read() != nil else { return }
        // The message may have woken the app in the background, which gives it little time.
        let task = UIApplication.shared.beginBackgroundTask()
        Task {
            message = await library.sendToHevy(workout)
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    /// The watch counts from its own workout session, which the iPhone can ask it to start.
    private func openWatchApp() async {
        guard library.hasWatchApp else { return }
        let store = HKHealthStore()
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        // Opening Lift on the watch by hand does the same, so a failure here needs no message.
        try? await store.requestAuthorization(toShare: [HKQuantityType.workoutType()], read: [HKQuantityType(.heartRate)])
        try? await store.startWatchApp(toHandle: configuration)
    }
}
