import Foundation

/// The emergency exit from the morning block.
public struct EmergencyRules: Equatable, Sendable {
    public var minimumWords = 25
    public var approvedWait: TimeInterval = 10 * 60
    public var offlineWait: TimeInterval = 60 * 60
    public var perWeek = 1
    public var historyWeeks = 8
    public init() {}

    public enum Refusal: Equatable, Sendable { case tooShort(missing: Int), alreadyAskedToday, weekUsed }

    /// Why a request can't be sent, or nil when it can. `history` holds every past request, approved or not.
    public func refusal(today: String, reason: String, history: [Emergency]) -> Refusal? {
        if history.contains(where: { $0.day == today }) { return .alreadyAskedToday }
        let week = Set(Days.week(of: today))
        if history.filter({ $0.approved && week.contains($0.day) }).count >= perWeek { return .weekUsed }
        let words = Self.wordCount(reason)
        return words < minimumWords ? .tooShort(missing: minimumWords - words) : nil
    }

    /// Runs of letters and digits, so "não-sei, 3 dias" is 4 words.
    public static func wordCount(_ text: String) -> Int {
        text.split { !($0.isLetter || $0.isNumber) }.count
    }
}

/// Asks Claude to judge an emergency reason.
public enum EmergencyJudge {
    /// Instructions for Claude.
    public static func system(rules: EmergencyRules) -> String {
        """
        You are the strict but fair judge of an emergency exit in an app that blocks the phone every morning until the user leaves home to train.
        Approve only real emergencies or obligations that truly prevent leaving home today: illness with symptoms, a family emergency, an unmovable commitment.
        Deny excuses that are vague, about laziness, tiredness or mood, or that repeat or resemble past reasons (look at the history). The user may use this exit at most \(rules.perWeek) time(s) a week, so be careful.
        Reply with only a JSON object: {"approved": true|false, "answer": "<one sentence to the user, in the language the reason is written in>"}
        """
    }

    /// The user message: today's date, the week's status, the past requests and the new reason.
    public static func message(reason: String, today: String, status: WeekStatus, history: [Emergency], rules: EmergencyRules) -> String {
        let cutoff = Days.adding(-rules.historyWeeks * 7, to: today)
        let past = history.filter { $0.day >= cutoff }.sorted { $0.day < $1.day }
            .map { "- \($0.day) \($0.approved ? "approved" : "denied"): \($0.reason)" }
        return """
        Today: \(today)
        This week: \(status.done) of \(status.goal) training days done. Must go today: \(status.mustGoToday ? "yes" : "no").
        Past requests (last \(rules.historyWeeks) weeks):
        \(past.isEmpty ? "none" : past.joined(separator: "\n"))
        New reason: \(reason)
        """
    }

    /// Reads Claude's reply; nil when it can't be understood.
    public static func verdict(from reply: String) -> (approved: Bool, answer: String)? {
        struct Reply: Decodable { let approved: Bool; let answer: String }
        guard let open = reply.firstIndex(of: "{"), let close = reply.lastIndex(of: "}"), open < close,
              let reply = try? JSONDecoder().decode(Reply.self, from: Data(reply[open...close].utf8))
        else { return nil }
        return (reply.approved, reply.answer)
    }
}
