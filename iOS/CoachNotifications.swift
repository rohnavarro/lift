import BackgroundTasks
import Core
import Foundation
import UserNotifications

/// The coach's local notifications through the day. Texts come from Claude when there is a network, else from ready lines.
@MainActor enum CoachNotifications {
    static let refreshTask = "dev.rodrigonava.lift.coach"
    private static var last = (day: "", proof: Proof.none)
    private static var library: Library?
    private static var planning: Task<Void, Never>?

    /// Read and written with no await between, so a plan and a notification posted during it don't lose each other's.
    private static var log: NudgeLog {
        get { UserDefaults.standard.data(forKey: "coachNudgeLog").flatMap { try? JSONDecoder().decode(NudgeLog.self, from: $0) } ?? NudgeLog() }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "coachNudgeLog") }
    }

    private static func minute(of date: Date) -> Int {
        Calendar.current.component(.hour, from: date) * 60 + Calendar.current.component(.minute, from: date)
    }

    /// Call once from the App's init: listens to the store (also when the app is woken in the background by a location event) and plans the day.
    static func start(library: Library) {
        Self.library = library
        let store = CommitmentStore.shared
        let today = Days.key(Date())
        last = (today, store.days[today]?.proof ?? .none)
        NotificationCenter.default.addObserver(forName: CommitmentStore.didChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let today = Days.key(Date())
                let proof = store.days[today]?.proof ?? .none
                // The app can live past midnight: a new day starts with no proof.
                let before = last.day == today ? last.proof : .none
                last = (today, proof)
                if proof == .workout && before < .workout {
                    Task { await post(.workoutDone, library: library) }
                } else if before == .none && (proof == .leftHome || proof == .atGym) && !store.reportFiled(on: Days.key(Date())) {
                    Task { await post(.leftHome, library: library) }
                }
                Task { await reschedule(library: library) }
            }
        }
        // Logging a meal or a bottle cancels the reminder about it.
        NotificationCenter.default.addObserver(forName: FoodLogStore.didChange, object: nil, queue: .main) { _ in
            Task { await reschedule(library: library) }
        }
        Task { await reschedule(library: library) }
    }

    /// Replaces the planned notifications of today and tomorrow. One at a time, so an older plan cannot land on a newer one.
    static func reschedule(library: Library) async {
        let previous = planning
        let next = Task {
            await previous?.value
            await plan(library: library)
        }
        planning = next
        await next.value
    }

    private static func plan(library: Library) async {
        let center = UNUserNotificationCenter.current()
        let store = CommitmentStore.shared
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("coach.") }
        center.removePendingNotificationRequests(withIdentifiers: old)

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let now = minute(of: Date())
        log.keepFired(today: Days.key(today), minute: now)
        var evening: String?
        let proofs = store.days.mapValues(\.counted)
        let lastNight = await Tomorrow.lastNight()
        for date in [today, tomorrow] {
            let day = Days.key(date)
            // Tomorrow's night has not happened yet.
            let facts = DayFacts.current(day: day, library: library, lastNight: date == today ? lastNight : nil)
            let nudges = store.rules.nudges(
                on: day, proofs: proofs, facts: facts, delivered: log.nudges(on: day), after: date == today ? now : -1)
            for nudge in nudges {
                guard let fire = calendar.date(bySettingHour: nudge.hour, minute: nudge.minute, second: 0, of: date),
                      fire > Date() else { continue }
                var detail: String?
                if nudge.kind == .eve {
                    if evening == nil { evening = Tomorrow.describe(await Tomorrow.plan()) }
                    detail = evening
                } else if nudge.kind.isData {
                    detail = data(nudge.kind, facts: facts)
                } else if nudge.kind == .morning && facts.status.missedYesterday {
                    detail = KiloWord(mood: .angry, lines: [.missedYesterday], plan: facts.plan).text
                } else if nudge.kind == .morning, facts.status.plannedToday, facts.status.penalty.isEmpty, let plan = facts.plan {
                    detail = String(localized: "Today is \(plan).") + " " + line(.morning, day: day, gymOnly: false)
                }
                let content = UNMutableNotificationContent()
                content.title = Coach.name
                content.body = await text(nudge.kind, day: day, detail: detail, library: library)
                content.sound = .default
                let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
                let request = UNNotificationRequest(
                    identifier: "coach.\(day).\(nudge.kind.rawValue)", content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
                do { try await center.add(request) } catch { continue }
                log.add(nudge.kind, on: day, minute: nudge.hour * 60 + nudge.minute)
            }
        }
        scheduleRefresh()
    }

    /// Asked from the coach's screen, not at launch, so the first screen is never covered by system prompts.
    static func askPermissions() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        await Tomorrow.askForSleep()
        await refresh()
    }

    /// For the background refresh, which has no view to take the library from.
    static func refresh() async {
        if let library { await reschedule(library: library) }
    }

    /// Asks iOS to wake the app in a few hours to plan again.
    static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTask)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func post(_ kind: NudgeKind, library: Library) async {
        log.add(kind, on: Days.key(Date()), minute: minute(of: Date()))
        let content = UNMutableNotificationContent()
        content.title = Coach.name
        content.body = await text(kind, day: Days.key(Date()), detail: nil, library: library)
        content.sound = .default
        let request = UNNotificationRequest(identifier: "coach.now.\(kind.rawValue)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    private static func text(_ kind: NudgeKind, day: String, detail: String?, library: Library) async -> String {
        // A penalty day before the gym: no text may say that leaving home is enough.
        let status = CommitmentStore.shared.status(today: day)
        let gymOnly = !status.penalty.isEmpty && !status.unlockedToday && [.morning, .mustGo, .lastCall, .leftHome].contains(kind)
        let fallback = detail ?? line(kind, day: day, gymOnly: gymOnly)
        let today = Days.key(Date())
        // Short timeout: the app may be woken in the background for only a few seconds.
        guard !kind.isData, day == today, let client = ClaudeClient.configured(transport: {
            var request = $0
            request.timeoutInterval = 8
            return try await URLSession.shared.data(for: request)
        }) else { return fallback }

        // The detail is part of the key: tomorrow's time changes when tomorrow becomes a must.
        let id = "\(day).\(kind.rawValue)\(detail ?? "")"
        var cache = UserDefaults.standard.dictionary(forKey: "coachNudges") as? [String: String] ?? [:]
        if let cached = cache[id] { return cached }

        let store = CommitmentStore.shared
        let brief = CoachBrief(
            today: today,
            time: Date().formatted(date: .omitted, time: .shortened),
            language: Locale.preferredLanguages.first ?? "en",
            rules: store.rules,
            proofs: store.days.mapValues(\.counted),
            emergencies: Dictionary(store.emergencies.map { ($0.day, $0.reason) }, uniquingKeysWith: { "\($0); \($1)" }),
            workouts: library.workouts,
            oath: UserDefaults(suiteName: CommitmentStore.appGroup)?.string(forKey: "oath"),
            reviews: store.days.compactMapValues(\.review),
            routineMisses: store.routineMisses(),
            nights: SleepData.saved().map(\.night),
            plans: library.payload.plans)
        guard let reply = try? await client.send(
            system: brief.system, context: brief.now, messages: [.init(.user, Coach.nudgeRequest(kind.rawValue, detail: detail, gymOnly: gymOnly))], maxTokens: 300)
        else { return fallback }
        let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 160 else { return fallback }

        let tomorrow = Days.adding(1, to: today)
        cache = cache.filter { $0.key.hasPrefix(today) || $0.key.hasPrefix(tomorrow) }
        cache[id] = trimmed
        UserDefaults.standard.set(cache, forKey: "coachNudges")
        return trimmed
    }

    /// The reminders that carry a fact of the app, as it is when they are planned; every change plans them again.
    private static func data(_ kind: NudgeKind, facts: DayFacts) -> String? {
        switch kind {
        case .lunch: String(localized: "It's 3 p.m. and lunch isn't logged. Eat and write it down.")
        case .protein: facts.proteinShort.map { KiloWord.Line.proteinShort(grams: $0).text }
        case .weighIn: facts.daysSinceWeighing.map { String(localized: "\($0) days without weighing. Step on the scale this morning.") }
        case .bedtime: String(localized: "Last night was too late. Phone down and bed now.")
        case .water:
            facts.waterHours.isEmpty
                ? String(localized: "Midday and not a single bottle. Drink water.")
                : String(localized: "Midday and only one bottle. Drink the second one.")
        case .waterLate: String(localized: "It's 6 p.m. and the water isn't done. Drink now.")
        default: nil
        }
    }

    /// Ready lines for when there is no key or no network. The day of the month picks one, so it changes daily but not on every launch.
    private static func line(_ kind: NudgeKind, day: String, gymOnly: Bool) -> String {
        if CommitmentRules.isTest(day), gymOnly || kind == .penalty {
            return kind == .leftHome
                ? String(localized: "You left home! For real, today would still take the gym.")
                : KiloWord.Line.penalty.text
        }
        if gymOnly {
            return kind == .leftHome
                ? String(localized: "You left home. Today only the gym unlocks: go!")
                : String(localized: "Only the gym unlocks today. Bag on, go.")
        }
        let lines: [String]
        switch kind {
        // Always come with their text, from `data`.
        case .lunch, .protein, .weighIn, .bedtime, .water, .waterLate:
            return ""
        case .morning, .eve:
            lines = [
                String(localized: "Morning. Shoes on and out the door before noon?"),
                String(localized: "Ten minutes out of the house already count. Go now?"),
            ]
        case .mustGo:
            lines = [
                String(localized: "Today can't be skipped. The minimum is leaving home."),
                String(localized: "No two misses in a row: put your shoes on and step out."),
            ]
        case .lastCall:
            lines = [
                String(localized: "Last call: a walk around the block saves the day."),
                String(localized: "Still time. Leave home for ten minutes and today counts."),
            ]
        case .leftHome:
            lines = [
                String(localized: "You left home. Today already counts!"),
                String(localized: "Out the door. That's the hardest part done."),
            ]
        case .penalty:
            lines = [
                String(localized: "Penalty day: only the gym unlocks today. Go this morning."),
                String(localized: "Today only the gym counts. Bag on, go this morning."),
            ]
        case .checkIn:
            lines = [
                String(localized: "Not out yet? What's going on?"),
                String(localized: "It's 3 p.m. and you're still home. Tell me what's happening."),
            ]
        case .workoutDone:
            lines = [
                String(localized: "Workout recorded. That's what consistency looks like."),
                String(localized: "Done and logged. See you tomorrow."),
            ]
        }
        return lines[(Int(day.suffix(2)) ?? 0) % lines.count]
    }
}
