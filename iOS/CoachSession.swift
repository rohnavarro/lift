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

    init(library: Library) {
        self.library = library
        lines = (try? JSONDecoder().decode([Line].self, from: Data(contentsOf: Self.file))) ?? []
        oath = UserDefaults(suiteName: CommitmentStore.appGroup)?.string(forKey: Self.oathKey)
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
            oath: oath)
    }

    private func save() {
        lines = Array(lines.suffix(200))
        try? JSONEncoder().encode(lines).write(to: Self.file, options: .atomic)
    }
}
