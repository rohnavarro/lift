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
        // A burst that began goes on, unless what it asks for has just happened.
        let kept = store.status.doneToday ? [] : KiloMessages.midBurst()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("coach.") && !$0.hasPrefix("coach.now.") && !kept.contains($0) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        KiloMessages.forget(Set(old))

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
                    detail = String(localized: "Yesterday you didn't show up.\nI waited.") + "\n" + (facts.plan.map { String(localized: "Today is \($0).") } ?? String(localized: "Today is not optional."))
                } else if nudge.kind == .morning, facts.status.plannedToday, facts.status.penalty.isEmpty, let plan = facts.plan {
                    detail = String(localized: "Today is \(plan).") + "\n" + line(.morning, facts: facts, gymOnly: false)
                }
                let messages = Coach.bubbles(await text(nudge.kind, facts: facts, detail: detail, library: library))
                for (index, message) in messages.enumerated() {
                    let at = fire.addingTimeInterval(KiloMessages.burst[index])
                    let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: at)
                    let request = UNNotificationRequest(
                        identifier: "coach.\(day).\(nudge.kind.rawValue).\(index)",
                        content: KiloMessages.content(message, heat: heat(nudge.kind), urgent: [.lastCall, .checkIn, .penalty].contains(nudge.kind)),
                        trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
                    do { try await center.add(request) } catch { continue }
                    KiloMessages.add(.init(id: request.identifier, kind: nudge.kind, text: message, at: at))
                }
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
        let messages = Coach.bubbles(await text(kind, facts: .current(library: library), detail: nil, library: library))
        let now = Date.now
        for (index, message) in messages.enumerated() {
            let wait = KiloMessages.burst[index]
            let request = UNNotificationRequest(
                identifier: "coach.now.\(kind.rawValue).\(index)", content: KiloMessages.content(message, heat: heat(kind)),
                trigger: wait == 0 ? nil : UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false))
            do { try await UNUserNotificationCenter.current().add(request) } catch { continue }
            KiloMessages.add(.init(id: request.identifier, kind: kind, text: message, at: now.addingTimeInterval(wait)))
        }
    }

    /// The face each message comes with.
    private static func heat(_ kind: NudgeKind) -> Heat {
        switch kind {
        case .penalty, .lastCall, .checkIn: .hot
        case .mustGo, .protein, .waterLate: .warm
        case .leftHome, .workoutDone: .done
        default: .calm
        }
    }

    /// Up to three messages, a line each.
    private static func text(_ kind: NudgeKind, facts: DayFacts, detail: String?, library: Library) async -> String {
        let day = facts.day
        // A penalty day before the gym: no text may say that leaving home is enough.
        let status = CommitmentStore.shared.status(today: day)
        let gymOnly = !status.penalty.isEmpty && !status.unlockedToday && [.morning, .mustGo, .lastCall, .leftHome].contains(kind)
        let fallback = detail ?? line(kind, facts: facts, gymOnly: gymOnly)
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
        guard !trimmed.isEmpty, trimmed.count <= 280 else { return fallback }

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

    /// Ready messages for when there is no key or no network. The day of the month picks one, so it changes daily but not on every launch.
    private static func line(_ kind: NudgeKind, facts: DayFacts, gymOnly: Bool) -> String {
        let isTest = CommitmentRules.isTest(facts.day)
        if gymOnly && kind == .leftHome {
            return isTest
                ? String(localized: "You left.\nFor real, today would still take the gym.")
                : String(localized: "You left.\nToday only the gym unlocks. Go.")
        }
        if gymOnly || kind == .penalty {
            return isTest
                ? String(localized: "Today is a penalty day.\nFor real, only the gym would count. The test locks nothing, but I'm writing it down.\nThe test ends on Jan 10. Want to find out what it's like? I didn't.")
                : String(localized: "Today is a penalty day.\nYour apps only open at the gym.\nI have nothing else to say. Go.")
        }
        let streak = facts.streak
        let lines: [String]
        switch kind {
        // Always come with their text, from `data`.
        case .lunch, .protein, .weighIn, .bedtime, .water, .waterLate:
            return ""
        case .morning, .eve:
            lines = [
                streak > 1 ? String(localized: "Shoes on before noon, deal?\nStay in today and your \(streak)-day streak goes to zero.") : String(localized: "Shoes on before noon, deal?"),
                String(localized: "Ten minutes out of the house already count.\nThere is no smaller excuse than that."),
            ]
        case .mustGo:
            lines = [
                String(localized: "It's 11 a.m.\nYou're still there, aren't you.\nToday can't be skipped. You know why."),
                String(localized: "I'm looking at the clock.\nLeave now, or I write \"stayed home\" with date and everything."),
            ]
        case .lastCall:
            lines = streak > 1
                ? [
                    String(localized: "It's 2 p.m.\nIf you don't leave today, your \(streak)-day streak goes to zero.\nAnd tomorrow there's no day off."),
                    String(localized: "\(streak) days.\nYou're going to throw that away for a couch?"),
                ]
                : [
                    String(localized: "It's 2 p.m.\nNobody is coming to get you.\nTen minutes outside. Now."),
                    String(localized: "One hour left before I start asking questions.\nLeave."),
                ]
        case .leftHome:
            lines = [
                String(localized: "HEY\nYou left!! The day is safe.\nNow don't go back for \"just one thing\"."),
                String(localized: "Finally.\nSince you're out… the gym is right there."),
            ]
        case .penalty: return ""
        case .checkIn:
            lines = [
                String(localized: "It's 3 p.m. So, what happened?\nIf you don't leave, today goes down as a miss."),
                String(localized: "I waited until 3.\nAre you leaving, or are you going to explain it to me in the report?"),
            ]
        case .workoutDone:
            lines = [
                String(localized: "I SAW THAT\nWorkout done. Beast.\nGo eat."),
                streak > 1 ? String(localized: "Done and logged.\nStreak: \(streak). Don't touch it, it looks good.") : String(localized: "Done and logged.\nSame time tomorrow?"),
            ]
        }
        return lines[(Int(facts.day.suffix(2)) ?? 0) % lines.count]
    }
}
