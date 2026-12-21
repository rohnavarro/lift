import Core
import Foundation
import Observation
import SwiftUI

/// The chat with the coach, kept between launches.
@Observable @MainActor final class CoachSession {
    struct Line: Codable, Identifiable, Equatable {
        var id = UUID()
        var role: ClaudeClient.Message.Role
        /// What Claude sees.
        var text: String
        /// What the chat shows, when it differs (a long request built by the app).
        var shown: String?
        var at = Date()
    }

    private(set) var lines: [Line]
    private(set) var isSending = false
    /// The oath the user saved, read by the alarm in the App Group.
    private(set) var oath: String?

    @ObservationIgnored private let library: Library
    private static let file = URL.documentsDirectory.appending(path: "coach.json")
    private static let oathKey = "oath"
    private static let checkInKey = "coachCheckIn"
    private static let reportSeenKey = "coachReportSeen"

    init(library: Library) {
        self.library = library
        lines = (try? JSONDecoder().decode([Line].self, from: Data(contentsOf: Self.file))) ?? []
        oath = UserDefaults(suiteName: CommitmentStore.appGroup)?.string(forKey: Self.oathKey)
        // Reports written before this version are not news.
        if UserDefaults.standard.object(forKey: Self.reportSeenKey) == nil {
            UserDefaults.standard.set(Date(), forKey: Self.reportSeenKey)
        }
    }

    var hasKey: Bool { Keychain.read(.claudeAPIKey) != nil }

    /// nil on success, else the error to show.
    func send(_ text: String, shown: String? = nil) async -> LocalizedStringKey? {
        guard let key = Keychain.read(.claudeAPIKey) else { return "Add your Claude key in Settings." }
        let line = Line(role: .user, text: text, shown: shown)
        lines.append(line)
        save()
        isSending = true
        defer { isSending = false }
        var recent = Array(lines.suffix(30))
        while recent.first?.role == .assistant { recent.removeFirst() }
        do {
            let reply = try await ClaudeClient(apiKey: key).send(
                system: brief.system, messages: recent.map { ClaudeClient.Message($0.role, $0.text) })
            lines.append(Line(role: .assistant, text: reply))
            save()
            return nil
        } catch {
            lines.removeAll { $0.id == line.id }
            save()
            if error is URLError { return "No connection. Try again in a moment." }
            switch error as? ClaudeError {
            case .unauthorized: return "Claude refused the key. Check it in Settings."
            case .rateLimited, .overloaded: return "Claude is busy. Try again in a moment."
            default: return "Kilo could not answer. Try again."
            }
        }
    }

    /// 15h on a training day still at home, and Kilo has not started the talk today.
    var checkInPending: Bool {
        CommitmentStore.shared.checkInDue() && UserDefaults.standard.string(forKey: Self.checkInKey) != Days.key(Date())
    }

    /// Kilo starts the talk by himself, once a day, and points to the miss report form.
    func checkInIfDue() async -> LocalizedStringKey? {
        guard hasKey, !isSending, checkInPending else { return nil }
        let error = await send(Coach.checkInRequest(), shown: String(localized: "I haven't left home yet."))
        if error == nil { UserDefaults.standard.set(Days.key(Date()), forKey: Self.checkInKey) }
        return error
    }

    /// Once a miss report is saved in the form, Kilo reads it back: the triggers, the ones that repeat, the plan.
    func commentOnNewReport() async -> LocalizedStringKey? {
        let seen = UserDefaults.standard.object(forKey: Self.reportSeenKey) as? Date ?? .distantPast
        guard hasKey, !isSending,
              let latest = CommitmentStore.shared.days.compactMapValues(\.review).filter({ $0.value.at > seen }).max(by: { $0.value.at < $1.value.at })
        else { return nil }
        let error = await send(Coach.reportRequest(day: latest.key, review: latest.value), shown: String(localized: "I wrote my miss report."))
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
            reviews: store.days.compactMapValues(\.review),
            reviewDue: store.reviewDue(),
            routineMisses: store.routineMisses())
    }

    private func save() {
        lines = Array(lines.suffix(200))
        try? JSONEncoder().encode(lines).write(to: Self.file, options: .atomic)
    }
}
