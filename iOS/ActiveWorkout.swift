import ActivityKit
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
    private(set) var liveReps: Int? {
        didSet {
            if liveReps == nil { movement = nil }
            if liveReps != oldValue { showActivity() }
        }
    }
    private(set) var movement: SetDetector.Movement?
    private(set) var bpm: Int?
    /// Why a workout finished on the watch did not reach Hevy.
    var message: LocalizedStringKey?
    /// The workout just saved on the finish screen, whose summary shows once that screen is closed.
    var summary: CompletedWorkout?
    /// The workout screen is up, so a tap on the Live Activity has nothing to open.
    @ObservationIgnored var isOnScreen = false

    @ObservationIgnored private let library: Library
    private static let file = URL.documentsDirectory.appending(path: "active-log.json")

    init(library: Library) {
        self.library = library
        log = try? JSONDecoder().decode(WorkoutLog.self, from: Data(contentsOf: Self.file))
        if let log { library.send(log.remote(history: library.workouts)) }
        library.onWatchNews = { [weak self] in self?.receive($0) }
        // An intent may have launched the app: it reaches this one, the only one that writes the file.
        if WorkoutButtonIntent.handler == nil { WorkoutButtonIntent.handler = { await self.press($0, set: $1) } }
        showActivity(starting: true)
    }

    func start(_ new: WorkoutLog) {
        guard log == nil else { return }
        change(to: new)
        showActivity(starting: true)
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
        showActivity()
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
        showActivity()
    }

    private func showActivity(starting: Bool = false) {
        WorkoutLiveActivity.show(log.map { WorkoutActivityState($0, liveReps: liveReps) }, starting: starting)
    }

    /// A button of the Live Activity. Ignored when the workout has moved past the set it showed.
    private func press(_ button: WorkoutButton, set: UUID) async {
        if var log, log.upcoming.first?.id == set {
            switch button {
            case .done: if liveReps == nil { log.setDone(set, true) }
            case .addRest: if let end = log.restEndsAt, end > .now { log.restEndsAt = end.addingTimeInterval(30) }
            case .skipRest: log.restEndsAt = nil
            }
            change(to: log)
        } else {
            showActivity()
        }
        // The app may be suspended again as soon as the intent returns.
        await WorkoutLiveActivity.pending?.value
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

/// The Live Activity of the workout in progress. AlarmKit's activities are of another type and are left alone.
@MainActor
private enum WorkoutLiveActivity {
    /// Updates run one after the other, so an older one never lands last.
    static var pending: Task<Void, Never>?

    /// nil ends it. A new one is only asked for when `starting`, so one the user swiped away stays away.
    static func show(_ state: WorkoutActivityState?, starting: Bool) {
        let previous = pending
        pending = Task {
            await previous?.value
            var current: Activity<WorkoutAttributes>?
            for activity in Activity<WorkoutAttributes>.activities {
                let isLive = activity.activityState == .active || activity.activityState == .stale
                if current == nil, isLive, activity.attributes.startedAt == state?.startedAt {
                    current = activity
                } else {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
            guard let state else { return }
            // Stale at the end of the rest: the activity then shows the next set by itself.
            let content = ActivityContent(state: state, staleDate: state.restEndsAt)
            if let current {
                if current.content.state != state { await current.update(content) }
            } else if starting {
                // Fails when Live Activities are off, or in the background: the workout goes on without one.
                _ = try? Activity.request(attributes: WorkoutAttributes(startedAt: state.startedAt), content: content)
            }
        }
    }
}
