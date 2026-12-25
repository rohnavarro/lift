import Core
import Foundation
import Observation
import SwiftUI

/// The chat with the coach, kept between launches.
@Observable @MainActor final class CoachSession {
    struct Line: Codable, Identifiable, Equatable {
        var id = UUID()
        var role: ClaudeClient.Message.Role
        /// What Claude sees, unless `blocks` is set; then only its text, for the chat.
        var text: String
        /// What the chat shows, when it differs (a long request built by the app).
        var shown: String?
        var at = Date()
        /// Content blocks with tool calls or results; nil for plain text.
        var blocks: [JSON]?
        /// Kilo's proposals in this line, by tool_use id: true once confirmed, false for "Not now".
        var decisions: [String: Bool]?

        init(role: ClaudeClient.Message.Role, text: String, shown: String? = nil, blocks: [JSON]? = nil) {
            self.role = role
            self.text = text
            self.shown = shown
            self.blocks = blocks
        }

        init(_ message: ClaudeClient.Message) {
            self.init(role: message.role, text: message.text, blocks: message.content == [.text(message.text)] ? nil : message.content)
        }

        var message: ClaudeClient.Message { ClaudeClient.Message(role, blocks ?? [.text(text)]) }
        /// A user line Claude's context can start from: one without results of calls made before it.
        var startsTurn: Bool { role == .user && !message.hasToolResults }
    }

    private(set) var lines: [Line]
    private(set) var isSending = false
    /// The oath the user saved, read by the alarm in the App Group.
    private(set) var oath: String?

    @ObservationIgnored private let library: Library
    @ObservationIgnored private let active: ActiveWorkout
    static let file = URL.documentsDirectory.appending(path: "coach.json")
    private static let oathKey = "oath"
    private static let reportSeenKey = "coachReportSeen"
    private static let memoryThroughKey = "coachMemoryThrough"
    private static let openedForKey = "coachOpenedFor"
    private static let raisedKey = "coachRaised"
    private static let wordKey = "coachWord"
    /// Past this many unsummarized lines, the older ones fold into `memory`; the last `keptLines` stay word for word.
    private static let foldAt = 40
    private static let keptLines = 10

    /// Kilo's summary of the chat up to `memoryThrough`: sent instead of those lines.
    @ObservationIgnored private var memory: String? {
        get { UserDefaults.standard.string(forKey: PersonalProfile.memoryKey) }
        set { UserDefaults.standard.set(newValue, forKey: PersonalProfile.memoryKey) }
    }
    @ObservationIgnored private var memoryThrough: Date {
        get { UserDefaults.standard.object(forKey: Self.memoryThroughKey) as? Date ?? .distantPast }
        set { UserDefaults.standard.set(newValue, forKey: Self.memoryThroughKey) }
    }

    /// The lines sent word for word: those after the memory, starting with one of the user's.
    private var unsummarized: [Line] {
        Array(lines.filter { $0.at > memoryThrough }.drop { !$0.startsTurn })
    }

    /// Kilo's last line when it still waits for answers: tool calls with no results after them.
    private var waiting: Line? {
        guard let last = lines.last, last.role == .assistant, !last.message.toolUses.isEmpty else { return nil }
        return last
    }

    init(library: Library, active: ActiveWorkout) {
        self.library = library
        self.active = active
        lines = (try? JSONDecoder().decode([Line].self, from: Data(contentsOf: Self.file))) ?? []
        // Earlier versions showed the app's own requests as if the user had asked them.
        let requests = [Coach.penaltyRequest(), Coach.checkInRequest(), Coach.routineRequest()]
        for index in lines.indices where requests.contains(lines[index].text) { lines[index].shown = "" }
        oath = UserDefaults(suiteName: CommitmentStore.appGroup)?.string(forKey: Self.oathKey)
        // Reports written before this version are not news.
        if UserDefaults.standard.object(forKey: Self.reportSeenKey) == nil {
            UserDefaults.standard.set(Date(), forKey: Self.reportSeenKey)
        }
    }

    var hasKey: Bool { ClaudeClient.configured() != nil }

    /// nil on success, else the error to show. Cards still unanswered count as not confirmed.
    func send(_ text: String, shown: String? = nil) async -> LocalizedStringKey? {
        let results = waiting.map { CoachTools.results(for: $0.message, records: records, decisions: $0.decisions ?? [:]) } ?? []
        return await talk(Line(role: .user, text: text, shown: shown, blocks: results.isEmpty ? nil : results + [.text(text)]))
    }

    /// Kilo's proposals in `line`, in order.
    func proposals(in line: Line) -> [CoachProposal] {
        guard line.role == .assistant, line.blocks != nil else { return [] }
        if let known = proposed[line.id] { return known }
        let new = CoachTools.proposals(in: line.message, records: records)
        proposed[line.id] = new
        return new
    }

    /// As each was first shown: the chat asks on every key typed, and `records` reads a file.
    @ObservationIgnored private var proposed: [UUID: [CoachProposal]] = [:]

    /// True while the card's buttons work: its line is the last one and the card has no answer yet.
    func isOpen(_ id: String, in line: Line) -> Bool { line.id == waiting?.id && line.decisions?[id] == nil && !isSending }

    /// A tap on a card, or on the button for all of them: applies the changes only on Confirm. Once every card of the line is answered, Kilo goes on.
    func decide(_ ids: [String], in line: Line, confirm: Bool) async -> LocalizedStringKey? {
        let open = proposals(in: line).filter { ids.contains($0.id) && isOpen($0.id, in: line) }
        guard !open.isEmpty, let index = lines.firstIndex(where: { $0.id == line.id }) else { return nil }
        for proposal in open {
            if confirm { apply(proposal.change) }
            lines[index].decisions = (lines[index].decisions ?? [:]).merging([proposal.id: confirm]) { $1 }
        }
        save()
        let decided = lines[index]
        guard proposals(in: decided).allSatisfy({ decided.decisions?[$0.id] != nil }) else { return nil }
        // The results go as a line of their own; on failure the answers stay and go with the next message.
        return await talk(Line(role: .user, text: "", blocks: CoachTools.results(for: decided.message, records: records, decisions: decided.decisions ?? [:])))
    }

    private func apply(_ change: CoachChange) {
        switch change {
        case .oath(let text): saveOath(text)
        case .plan(let plan, _): library.save(plan)
        case .meal(let entry, let isNew):
            FoodLogStore.shared.change { log in
                if isNew { log.log(entry) } else { log.update(entry) }
            }
            // Saving the same id again replaces the copy in Health, as the Meals tab does.
            Task { await HealthFood.save(entry) }
        case .water(let count):
            let bottles = (0..<count).map { _ in WaterBottle(at: .now) }
            FoodLogStore.shared.change { log in bottles.forEach { log.drink($0) } }
            Task { for bottle in bottles { await HealthFood.save(bottle) } }
        case .start(let plan):
            // Does nothing over a workout in progress: that one opens instead.
            active.start(WorkoutLog(plan: plan, history: library.workouts))
            NotificationCenter.default.post(name: .openWorkout, object: nil)
        }
    }

    private func talk(_ line: Line) async -> LocalizedStringKey? {
        guard let client = ClaudeClient.configured() else { return "Add your Claude key in Settings." }
        lines.append(line)
        save()
        isSending = true
        defer { isSending = false }
        let brief = brief
        do {
            // Only appended to between messages, so the API reads all of it but the new lines from its cache.
            let added = try await Coach.converse(
                client: client, system: brief.system, context: brief.now, history: unsummarized.map(\.message), records: records)
            lines += added.map { Line($0) }
            save()
            await fold(client: client, brief: brief)
            return nil
        } catch {
            // This line and whatever came after it; `save` may have dropped old lines, so go by id.
            if let index = lines.firstIndex(where: { $0.id == line.id }) { lines.removeSubrange(index...) }
            save()
            if error is URLError { return "No connection. Try again in a moment." }
            switch error as? ClaudeError {
            case .unauthorized: return "Claude refused the key. Check it in Settings."
            case .rateLimited, .overloaded: return "Claude is busy. Try again in a moment."
            default: return "Kilo could not answer. Try again."
            }
        }
    }

    /// What Kilo brings up by himself, in order; `stamp` keeps each to once a day, the routine to once a week.
    private var topics: [(key: String, stamp: String, due: Bool, request: String)] {
        let store = CommitmentStore.shared
        let today = Days.key(Date())
        return [
            ("coachPenalty", today, !store.status.penalty.isEmpty && !store.reportFiled(on: today), Coach.penaltyRequest()),
            ("coachCheckIn", today, store.checkInDue(), Coach.checkInRequest()),
            ("coachRoutine", Days.week(of: today)[0], store.routineMisses() >= CommitmentStore.routineMissLimit, Coach.routineRequest()),
        ]
    }

    private var nextTopic: (key: String, stamp: String, due: Bool, request: String)? {
        topics.first { $0.due && UserDefaults.standard.string(forKey: $0.key) != $0.stamp }
    }

    /// True once per piece of news (the penalty day, the 15h check-in, the routine): the app opens Kilo's chat for it once, then lets the user be.
    func opensForNews() -> Bool {
        guard let topic = nextTopic, UserDefaults.standard.string(forKey: Self.openedForKey) != topic.key + topic.stamp else { return false }
        UserDefaults.standard.set(topic.key + topic.stamp, forKey: Self.openedForKey)
        return true
    }

    /// The notifications that fired become lines of the chat, at the time they fired. Left for later while a talk is running or a card waits.
    func hear() {
        guard !isSending, waiting == nil else { return }
        let heard = KiloMessages.takeHeard()
        guard !heard.isEmpty else { return }
        for (index, said) in heard.enumerated() {
            // A hidden line of the user's before each burst, so what Kilo wrote reaches Claude: its history starts with the user.
            if index == 0 || heard[index - 1].kind != said.kind {
                var request = Line(role: .user, text: Coach.openingRequest, shown: "")
                request.at = said.at
                lines.append(request)
            }
            var line = Line(role: .assistant, text: said.text)
            line.at = said.at
            lines.append(line)
            // Said once is enough.
            let topic: String? = switch said.kind {
            case .penalty: "coachPenalty"
            case .checkIn: "coachCheckIn"
            default: nil
            }
            if let topic { UserDefaults.standard.set(Days.key(said.at), forKey: topic) }
        }
        save()
    }

    /// Puts Kilo's own opening in the chat, written by the app, when today holds something he has not raised yet.
    /// Skipped while a talk of `topics` is about to start, or a card waits for an answer.
    func open() {
        guard !isSending, waiting == nil, !hasKey || nextTopic == nil else { return }
        let today = Days.key(Date())
        // He already wrote today: nothing to break the ice about.
        guard !lines.contains(where: { $0.role == .assistant && Days.key($0.at) == today }) else { return }
        let facts = DayFacts.current(library: library)
        let raised = (UserDefaults.standard.stringArray(forKey: Self.raisedKey) ?? []).filter { $0.hasPrefix(today) }
        let news = facts.openings(hour: Calendar.current.component(.hour, from: Date()))
            .filter { !raised.contains("\(today).\($0.situation)") }
        guard !news.isEmpty else { return }
        // The plan's name goes with the lines about going, not with the ones about food or the report.
        let going = news.contains { ["missedYesterday", "weekAtRisk"].contains($0.situation) }
        let word = KiloWord(mood: .normal, lines: news, plan: going ? facts.plan : nil)
        lines.append(Line(role: .user, text: Coach.openingRequest, shown: ""))
        lines.append(Line(role: .assistant, text: word.text))
        save()
        UserDefaults.standard.set(raised + news.map { "\(today).\($0.situation)" }, forKey: Self.raisedKey)
    }

    /// `text` in Kilo's voice. Claude is asked at most once a day; any other text, and offline, comes back as it is.
    func word(_ text: String) async -> String {
        let today = Days.key(Date())
        let saved = UserDefaults.standard.dictionary(forKey: Self.wordKey) as? [String: String] ?? [:]
        if saved["day"] == today { return saved["source"] == text ? saved["reply"] ?? text : text }
        guard !CommandLine.arguments.contains("-uiTest"), let client = ClaudeClient.configured() else { return text }
        // Marked before asking, so a second card or a failure does not ask again.
        let asked = ["day": today, "source": text]
        UserDefaults.standard.set(asked, forKey: Self.wordKey)
        let brief = brief
        // Its own task: leaving the tab must not cancel the one request of the day.
        return await Task {
            guard let reply = try? await client.send(
                system: brief.system, context: brief.now, messages: [.init(.user, Coach.wordRequest(text))], maxTokens: 300)
            else { return text }
            let said = reply.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !said.isEmpty, said.count <= 200 else { return text }
            UserDefaults.standard.set(asked.merging(["reply": said]) { $1 }, forKey: Self.wordKey)
            return said
        }.value
    }

    /// Folds the older lines into `memory`, as chat apps do, so a long chat stops costing more with every message.
    /// The rest of the chat stays on screen; on failure it tries again after the next message.
    private func fold(client: ClaudeClient, brief: CoachBrief) async {
        let pending = unsummarized
        guard pending.count > Self.foldAt else { return }
        // The kept lines must start with one of the user's, as the API requires, and never with results of calls folded away.
        var cut = pending.count - Self.keptLines
        while cut > 0, !pending[cut].startsTurn { cut -= 1 }
        let folded = pending[..<cut]
        guard let last = folded.last,
              let summary = try? await client.send(
                system: brief.system, context: brief.now,
                messages: [.init(.user, Coach.summaryRequest(previous: memory, lines: folded.filter { !$0.text.isEmpty }.map { .init($0.role, $0.text) }))],
                maxTokens: 600)
        else { return }
        memory = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        memoryThrough = last.at
    }

    /// Kilo says what is due, one message per topic; stops at the first error.
    func speakUpIfDue() async -> LocalizedStringKey? {
        while hasKey, !isSending, let topic = nextTopic {
            if let error = await send(topic.request, shown: "") { return error }
            UserDefaults.standard.set(topic.stamp, forKey: topic.key)
        }
        return nil
    }

    /// Once a miss report is saved in the form, Kilo reads it back: the triggers, the ones that repeat, the plan.
    func commentOnNewReport() async -> LocalizedStringKey? {
        let seen = UserDefaults.standard.object(forKey: Self.reportSeenKey) as? Date ?? .distantPast
        guard hasKey, !isSending,
              let latest = CommitmentStore.shared.days.compactMapValues(\.review).filter({ $0.value.at > seen }).max(by: { $0.value.at < $1.value.at })
        else { return nil }
        let error = await send(Coach.reportRequest(day: latest.key, review: latest.value), shown: "")
        if error == nil { UserDefaults.standard.set(latest.value.at, forKey: Self.reportSeenKey) }
        return error
    }

    func saveOath(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        UserDefaults(suiteName: CommitmentStore.appGroup)?.set(trimmed, forKey: Self.oathKey)
        oath = trimmed
    }

    private var brief: CoachBrief {
        let store = CommitmentStore.shared
        return CoachBrief(
            today: Days.key(Date()),
            time: Date().formatted(date: .omitted, time: .shortened),
            language: Locale.preferredLanguages.first ?? "en",
            rules: store.rules,
            proofs: store.days.mapValues(\.counted),
            emergencies: Dictionary(store.emergencies.map { ($0.day, $0.reason) }, uniquingKeysWith: { "\($0); \($1)" }),
            workouts: library.workouts,
            oath: oath,
            memory: memory,
            reviews: store.days.compactMapValues(\.review),
            reviewDue: store.reviewDue(),
            routineMisses: store.routineMisses(),
            nights: SleepData.saved().map(\.night),
            plans: library.payload.plans,
            food: FoodLogStore.shared.log,
            weighings: weighings,
            workout: active.log)
    }

    private var weighings: [Weighing] {
        (try? JSONDecoder().decode([Weighing].self, from: Data(contentsOf: BathroomScale.url))) ?? []
    }

    /// What Kilo's tools read, as it is now.
    private var records: CoachRecords {
        let store = CommitmentStore.shared
        return CoachRecords(
            workouts: library.workouts, plans: library.payload.plans, catalog: library.catalog, food: FoodLogStore.shared.log,
            weighings: weighings,
            days: store.days, rules: store.rules, oath: oath)
    }

    private func save() {
        lines = Array(lines.suffix(200))
        try? JSONEncoder().encode(lines).write(to: Self.file, options: .atomic)
    }
}
