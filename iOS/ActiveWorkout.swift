import ActivityKit
import Core
import HealthKit
import Observation
import SwiftUI
import UserNotifications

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
    /// The sets of this workout that beat everything before them.
    private(set) var records: Set<UUID> = []
    /// Why a workout finished on the watch did not reach Hevy.
    var message: LocalizedStringKey?
    /// The workout just saved, whose summary shows once its screen is closed.
    /// shortcut: only in memory, so iOS closing the app before it is opened loses the summary; save it if that happens.
    var summary: CompletedWorkout?
    /// The workout screen is up, so a tap on the Live Activity has nothing to open.
    @ObservationIgnored var isOnScreen = false

    @ObservationIgnored private let library: Library
    @ObservationIgnored private var notices: [WorkoutNotice]?
    /// Read once per workout: nothing older changes while it runs, and building it goes over the whole history.
    @ObservationIgnored private var book: RecordBook?
    @ObservationIgnored private var lastDone: UUID?
    /// What the watch last got, so that it is not rebuilt to tell whether it changed.
    @ObservationIgnored private var sent: RemoteWorkout?
    private static let file = URL.documentsDirectory.appending(path: "active-log.json")

    init(library: Library) {
        self.library = library
        log = try? JSONDecoder().decode(WorkoutLog.self, from: Data(contentsOf: Self.file))
        if let log {
            send(log)
            findRecords(in: log)
        }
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
        let before = Set(Self.done(log))
        if let id = Self.done(new).first(where: { !before.contains($0) }) { lastDone = id }
        log = new
        findRecords(in: new)
        do { try JSONEncoder().encode(new).write(to: Self.file, options: .atomic) } catch { library.failedToSave = true }
        send(new)
        showActivity()
        plan(WorkoutNotice.all(for: new))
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
        (records, book, lastDone, sent) = ([], nil, nil, nil)
        try? FileManager.default.removeItem(at: Self.file)
        showActivity()
        plan([])
    }

    private func send(_ log: WorkoutLog) {
        let remote = log.remote(history: library.workouts)
        guard remote != sent else { return }
        sent = remote
        library.send(remote)
    }

    private static func done(_ log: WorkoutLog?) -> [UUID] {
        log?.exercises.flatMap(\.sets).filter(\.isDone).map(\.id) ?? []
    }

    private func findRecords(in log: WorkoutLog) {
        let book = book ?? library.recordBook
        self.book = book
        records = book.recordSets(in: log)
    }

    /// Takes the place of the notices planned before.
    private func plan(_ new: [WorkoutNotice]) {
        guard new != notices else { return }
        notices = new
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: WorkoutNotice.Kind.allCases.map(\.rawValue))
        center.removeDeliveredNotifications(withIdentifiers: WorkoutNotice.Kind.allCases.map(\.rawValue))
        for notice in new { center.add(notice.request) }
    }

    private func showActivity(starting: Bool = false) {
        let content = log.map { log in
            WorkoutContent(
                workout: WorkoutActivityState(log, liveReps: liveReps), restStartedAt: log.lastSetAt,
                record: lastDone.map(records.contains) ?? false)
        }
        WorkoutLiveActivity.show(content, starting: starting)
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
        summary = workout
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

/// What the workout says when the app is not on screen; iOS shows none of these over the app itself.
private struct WorkoutNotice: Equatable {
    enum Kind: String, CaseIterable { case rest = "workout.rest", open = "workout.open" }

    let kind: Kind
    let date: Date
    var next: RemoteWorkout.NextSet?

    static func all(for log: WorkoutLog) -> [WorkoutNotice] {
        var notices: [WorkoutNotice] = []
        // While the watch leads, it taps the wrist itself.
        if log.watchRecords != true, let end = log.restEndsAt, let next = log.upcoming.first {
            notices.append(WorkoutNotice(kind: .rest, date: end, next: next))
        }
        if log.doneSets > 0, let last = log.lastSetAt {
            notices.append(WorkoutNotice(kind: .open, date: last.addingTimeInterval(WorkoutLog.forgottenAfter)))
        }
        return notices.filter { $0.date > .now }
    }

    var request: UNNotificationRequest {
        let content = UNMutableNotificationContent()
        switch kind {
        case .rest:
            content.title = String(localized: "Rest is over")
            if let next {
                let set = String(localized: "Set \(next.number) of \(next.count)")
                content.body = [next.exercise, set, next.weightKg?.kilograms].compactMap(\.self).joined(separator: " · ")
            }
        case .open:
            content.title = String(localized: "Your workout is still open")
            content.body = String(localized: "If you are done, tap Finish to save it.")
        }
        content.sound = .default
        return UNNotificationRequest(
            identifier: kind.rawValue, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false))
    }
}

/// The Live Activity of the workout in progress. AlarmKit's activities are of another type and are left alone.
@MainActor
private enum WorkoutLiveActivity {
    /// Updates run one after the other, so an older one never lands last.
    static var pending: Task<Void, Never>?

    /// nil ends it. A new one is only asked for when `starting`, so one the user swiped away stays away.
    static func show(_ state: WorkoutContent?, starting: Bool) {
        let previous = pending
        pending = Task {
            await previous?.value
            var current: Activity<WorkoutAttributes>?
            for activity in Activity<WorkoutAttributes>.activities {
                let isLive = activity.activityState == .active || activity.activityState == .stale
                if current == nil, isLive, activity.attributes.startedAt == state?.workout.startedAt {
                    current = activity
                } else {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
            guard let state else { return }
            // Stale at the end of the rest: the activity then shows the next set by itself.
            let content = ActivityContent(state: state, staleDate: state.workout.restEndsAt)
            if let current {
                if current.content.state != state { await current.update(content) }
            } else if starting {
                // Fails when Live Activities are off, or in the background: the workout goes on without one.
                _ = try? Activity.request(attributes: WorkoutAttributes(startedAt: state.workout.startedAt), content: content)
            }
        }
    }
}
