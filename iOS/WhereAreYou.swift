import ActivityKit
import Core
import UIKit

/// Keeps the "Where are you?" Live Activity in step with the day: at most one, on a training day not yet done.
@MainActor
enum WhereAreYou {
    private static let startHour = 13
    /// The day it was last shown from, so one the user swiped away stays away.
    private static let shownKey = "whereAreYou.day"
    private static var library: Library?
    /// Refreshes run one after the other.
    private static var pending: Task<Void, Never>?

    /// Call once, at launch. It then follows the day on its own.
    static func start(library: Library) {
        guard self.library == nil, !CommandLine.arguments.contains("-uiTest") else { return }
        self.library = library
        // Proven or reported, maybe in the background: it ends at once.
        for name in [CommitmentStore.didChange, UIApplication.didBecomeActiveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in refresh() }
            }
        }
        refresh()
    }

    private static func refresh() {
        let previous = pending
        pending = Task {
            await previous?.value
            await update()
        }
    }

    private static func update() async {
        let wanted = attributes(at: .now)
        var current: Activity<WhereAreYouAttributes>?
        for activity in Activity<WhereAreYouAttributes>.activities {
            let alive = [.active, .pending, .stale].contains(activity.activityState)
            if current == nil, alive, activity.attributes.day == wanted?.day, activity.attributes.routine == wanted?.routine {
                current = activity
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        guard let wanted, current == nil else { return }
        let defaults = UserDefaults.standard
        if wanted.from <= .now, defaults.string(forKey: shownKey) == wanted.day { return }
        let content = ActivityContent(state: WhereAreYouAttributes.ContentState(), staleDate: wanted.until)
        // Both fail in the background and with Live Activities off; the next time the app is open tries again.
        do {
            if wanted.from > .now {
                // The system starts it then, even with the app closed. It requires an alert.
                _ = try Activity.request(
                    attributes: wanted, content: content, pushType: nil, style: .standard,
                    alertConfiguration: AlertConfiguration(title: "Where are you?", body: "Time to head out.", sound: .default),
                    start: wanted.from)
            } else {
                _ = try Activity.request(attributes: wanted, content: content)
            }
            defaults.set(wanted.day, forKey: shownKey)
        } catch {}
    }

    /// nil when nothing should show: not a training day, already proven or reported, or past the check-in.
    private static func attributes(at now: Date) -> WhereAreYouAttributes? {
        guard let library else { return nil }
        let store = WakeShared.store
        // Without the file every day looks unproven.
        guard store.reload() else { return nil }
        let rules = store.rules, day = Days.key(now), calendar = Calendar.current
        guard rules.isTrainingDay(day), store.proof(on: day) < rules.minimumProof, !store.reportFiled(on: day),
              let from = calendar.date(bySettingHour: startHour, minute: 0, second: 0, of: now),
              let until = calendar.date(bySettingHour: rules.checkInHour, minute: 0, second: 0, of: now),
              from < until, now < until,
              let plan = DayFacts.todaysPlan(plans: library.payload.plans, day: day, rules: rules, after: library.workouts)
        else { return nil }
        return WhereAreYouAttributes(day: day, routine: plan.name, from: from, until: until)
    }
}
