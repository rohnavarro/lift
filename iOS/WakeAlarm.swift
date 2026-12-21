import ActivityKit
import AlarmKit
import AppIntents
import BackgroundTasks
import Core
import DeviceActivity
import HealthKit
import SwiftUI

struct WakeAlarmData: AlarmMetadata {}

/// Stopping the alarm opens the Lift (the oath) and puts the shield up before the user can reach another app.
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
            guard let date = Wake.alarm(on: day, rules: WakeShared.rules, mustGo: mustGo, asleepAt: asleep, suggested: WakeShared.suggestedWakeTime),
                  date > now else { continue }
            next = date
            break
        }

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
