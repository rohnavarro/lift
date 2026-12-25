import ActivityKit
import AlarmKit
import AppIntents
import BackgroundTasks
import Core
import DeviceActivity
import HealthKit
import SwiftUI
import WatchConnectivity

struct WakeAlarmData: AlarmMetadata {}

/// Stopping the alarm opens the Kilo (the oath) and puts the shield up before the user can reach another app.
struct WakeStopIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop alarm"
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "Alarm") var alarmID: String

    init(alarmID: String) { self.alarmID = alarmID }
    init() {}

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) { try? AlarmManager.shared.stop(id: id) }
        WakeShared.refresh()
        return .result()
    }
}

enum WakeAlarm {
    static let refreshTask = "dev.rodrigonava.lift.wake"
    private static var sleepType: HKCategoryType { HKCategoryType(.sleepAnalysis) }
    private static var health: HKHealthStore { HKHealthStore() }

    static func requestAuthorization() async -> Bool {
        try? await health.requestAuthorization(toShare: [], read: [sleepType])
        return (try? await AlarmManager.shared.requestAuthorization()) == .authorized
    }

    static func scheduleRefresh() {
        let calendar = Calendar.current
        var evening = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: .now) ?? .now
        if evening <= .now { evening = calendar.date(byAdding: .day, value: 1, to: evening) ?? evening }
        let request = BGAppRefreshTaskRequest(identifier: refreshTask)
        request.earliestBeginDate = evening
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Also puts the shield up or down, so it is the one call to make whenever something changed.
    static func reschedule() async {
        defer { WakeShared.refresh() }
        let manager = AlarmManager.shared
        guard manager.authorizationState == .authorized else { return }
        let now = Date.now
        let today = Days.key(now)
        let done = WakeShared.doneToday(now)
        // Today's alarm already rang and today isn't done: the block still depends on `WakeShared.alarm`,
        // so tomorrow's alarm gets scheduled without touching it or today's monitoring.
        let holdsToday = !done && (WakeShared.alarm.map { Days.key($0) == today && $0 <= now } ?? false)
        let recent = await sleepStarts(since: now.addingTimeInterval(-15 * 86400))

        var next: Date?
        for offset in 0...14 where offset > 0 || !holdsToday {
            let day = Days.adding(offset, to: today)
            if offset == 0 && done { continue }
            let night = recent.first { Days.key($0.addingTimeInterval(-18 * 3600)) == Days.adding(-1, to: day) }
            let asleep = night ?? Wake.expectedSleep(before: day, recent: nightStarts(recent))
            // A rest day rings only when it is a must, judged with today as it stands: not done yet counts as missed,
            // and the week's math is included, so nothing new has to run at midnight.
            // A penalty day rings too, rest day or not.
            let status = WakeShared.store.status(today: day)
            let mustGo = status.mustGoToday || !status.penalty.isEmpty
            guard let date = Wake.alarm(on: day, rules: WakeShared.rules, mustGo: mustGo, asleepAt: asleep),
                  date > now else { continue }
            next = date
            break
        }

        nextAlarm = next
        tellWatch()
        guard let next else {
            if !holdsToday {
                cancelScheduled(WakeShared.alarmID)
                WakeShared.alarm = nil
                DeviceActivityCenter().stopMonitoring([WakeShared.activity])
            }
            return
        }

        let existing = (try? manager.alarms) ?? []
        let id = WakeShared.alarmID
        if existing.contains(where: { alarm in
            if case .fixed(let date)? = alarm.schedule { return alarm.id == id && date == next }
            return false
        }) { return }

        cancelScheduled(id)
        let newID = UUID()
        let attributes = AlarmAttributes<WakeAlarmData>(
            presentation: AlarmPresentation(
                // The stopButton form is deprecated in 26.1, but the newer one doesn't exist on 26.0.
                alert: .init(title: "Time to get up", stopButton: AlarmButton(text: "Stop", textColor: .onPlate, systemImageName: "sun.max"))),
            metadata: WakeAlarmData(), tintColor: .plate)
        let configuration = AlarmManager.AlarmConfiguration<WakeAlarmData>.alarm(
            schedule: .fixed(next), attributes: attributes,
            stopIntent: WakeStopIntent(alarmID: newID.uuidString), sound: .named("wake.wav"))
        do {
            _ = try await manager.schedule(id: newID, configuration: configuration)
        } catch {
            print("wake alarm:", error)
            return
        }
        WakeShared.alarmID = newID
        if !holdsToday {
            WakeShared.alarm = next
            monitor(next, now: now)
        }
    }

    /// Ring early on the watch, inside the 30 minutes before the alarm, when the wrist feels light sleep.
    static var smartWindow: Bool {
        get { UserDefaults.standard.object(forKey: "wake.smartWindow") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "wake.smartWindow"); tellWatch() }
    }

    /// After the alarm, the watch waits for proof of getting up before the iPhone stays quiet.
    static var checksGettingUp: Bool {
        get { UserDefaults.standard.object(forKey: "wake.checks") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "wake.checks"); tellWatch() }
    }

    /// The next alarm scheduled here, which may be tomorrow's while today's still holds the lock.
    static var nextAlarm: Date? {
        get { UserDefaults.standard.object(forKey: "wake.next") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "wake.next") }
    }

    /// The morning the watch said it is ready for, and the alarm it is ready for.
    static var watchArmedFor: Date? {
        get { UserDefaults.standard.object(forKey: "wake.watchArmed") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "wake.watchArmed") }
    }

    /// When the watch saw the user get up, by morning.
    static var gotUp: [String: Date] {
        get { UserDefaults.standard.dictionary(forKey: "wake.gotUp") as? [String: Date] ?? [:] }
        set { UserDefaults.standard.set(newValue.filter { $0.key >= Days.adding(-60, to: Days.key(.now)) }, forKey: "wake.gotUp") }
    }

    /// The watch rings first and checks that the user got up; the alarm here is the loud backup for when they didn't.
    static func tellWatch() {
        // The watch may ring from the window's start, never before.
        let plan = nextAlarm.map {
            WakePlan(alarm: $0, window: smartWindow ? max(0, $0.timeIntervalSince(Wake.windowStart(on: Days.key($0), rules: WakeShared.rules))) : 0,
                     checks: checksGettingUp, sleepingHeartRate: SleepData.sleepingHeartRate())
        }
        WCSession.default.updateContext("wake", plan.flatMap { try? JSONEncoder().encode($0) } ?? Data())
    }

    /// The watch saw the user up. Before the alarm here rang, it is called off, and the morning starts now:
    /// the oath and the lock come as if it had rung.
    static func watchSawUp(_ news: WakeNews) async {
        guard let up = news.upAt, news.day == Days.key(.now) else { return }
        gotUp[news.day] = up
        if let alarm = WakeShared.alarm, Days.key(alarm) == news.day, alarm > up {
            cancelScheduled(WakeShared.alarmID)
            WakeShared.alarm = min(news.rangAt ?? up, up)
        }
        await reschedule()
    }

    /// A ringing alarm is left alone: cancelling it would silence it.
    private static func cancelScheduled(_ id: UUID?) {
        guard let id, (try? AlarmManager.shared.alarms)?.contains(where: { $0.id == id && $0.state == .scheduled }) == true else { return }
        try? AlarmManager.shared.cancel(id: id)
    }

    private static func monitor(_ alarm: Date, now: Date) {
        let center = DeviceActivityCenter()
        center.stopMonitoring([WakeShared.activity])
        guard alarm.timeIntervalSince(now) <= 86400 else { return }
        let start = Calendar.current.dateComponents([.hour, .minute], from: alarm)
        let schedule = DeviceActivitySchedule(intervalStart: start, intervalEnd: DateComponents(hour: 23, minute: 59), repeats: false)
        do { try center.startMonitoring(WakeShared.activity, during: schedule) } catch { print("wake monitor:", error) }
    }

    /// Start of every asleep sample from the last 15 days, oldest first.
    private static func sleepStarts(since start: Date) async -> [Date] {
        let query = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: sleepType, predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        let samples = (try? await query.result(for: health)) ?? []
        let asleep = HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue)
        return samples.filter { asleep.contains($0.value) }.map(\.startDate)
    }

    /// The first asleep sample of each of the last 14 nights; a night is named after the evening it began.
    private static func nightStarts(_ starts: [Date]) -> [Date] {
        var nights: [String: Date] = [:]
        for start in starts {
            let key = Days.key(start.addingTimeInterval(-18 * 3600))
            if nights[key] == nil { nights[key] = start }
        }
        return nights.sorted { $0.key < $1.key }.suffix(14).map(\.value)
    }
}
