import Core
import SwiftUI

enum EmergencyExit {
    /// Lifts the block once an emergency's wait has passed; the day then counts as missed.
    @MainActor static func releaseIfDue(now: Date = .now) {
        guard let p = WakeShared.pending, now >= p.releaseAt else { return }
        WakeShared.recordEmergency(reason: p.reason, approved: true, at: now)
        WakeShared.releasedDay = WakeShared.today(now)
        WakeShared.pending = nil
        WakeShared.refresh()
    }
}

private func judge(_ system: String, _ message: String) async throws -> String {
    guard let key = Keychain.read(.claudeAPIKey) else { throw URLError(.userAuthenticationRequired) }
    return try await ClaudeClient(apiKey: key).send(system: system, messages: [.init(.user, message)], maxTokens: 300)
}

/// The way out of the block, with its rules: see "Saída de emergência" in docs/compromisso.md.
struct EmergencyView: View {
    /// Sets the sheet's binding: `dismiss()` left the sheet up in the UI tests.
    let onClose: () -> Void

    private enum Phase: Equatable { case writing, sending, denied(String), waiting, unlocked }

    @State private var reason = ""
    @State private var phase = Phase.writing
    @State private var pending = WakeShared.pending
    @State private var answer: String?
    @State private var offline = false

    private let rules = WakeShared.emergencyRules
    private var today: String { WakeShared.today() }

    private var refusal: EmergencyRules.Refusal? {
        if WakeShared.emergencyDay == today { return .alreadyAskedToday }
        return rules.refusal(today: today, reason: reason, history: WakeShared.history)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if pending != nil || phase == .waiting { waiting } else { content }
            Spacer(minLength: 0)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .screen()
        .interactiveDismissDisabled(phase == .sending)
        .task(id: pending) { await waitForRelease() }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .denied(let text):
            Text(text).font(.title3)
            Text("The block stays until you leave home.").foregroundStyle(.secondary)
            close
        case .unlocked:
            Text("Unlocked.").font(.title.bold())
            close
        default:
            switch refusal {
            case .alreadyAskedToday where phase == .writing:
                Text("You already asked today. Leaving home is the way out.").font(.title3)
                close
            case .weekUsed:
                Text("This week's emergency was used. Leaving home is the way out.").font(.title3)
                close
            default:
                let count = EmergencyRules.wordCount(reason)
                Text("Why can't you leave home today?").font(.title3.bold())
                TextEditor(text: $reason)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(Color.card, in: .rect(cornerRadius: 16))
                    .frame(minHeight: 180)
                    .disabled(phase == .sending)
                    .accessibilityLabel(Text("Reason"))
                Group {
                    if count == rules.minimumWords - 1 {
                        Text("One more word needed")
                    } else if count < rules.minimumWords {
                        Text("\(rules.minimumWords - count) more words needed")
                    } else {
                        Text("\(count) words (minimum \(rules.minimumWords))")
                    }
                }
                .font(.footnote).foregroundStyle(.secondary)
                Button { Task { await send() } } label: { phase == .sending ? Text("Asking…") : Text("Send") }
                    .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
                    .disabled(refusal != nil || phase == .sending)
            }
        }
    }

    @ViewBuilder private var waiting: some View {
        if let pending {
            if let answer { Text(answer).font(.title3) }
            if offline { Text("Couldn't reach Claude. The long wait applies: 60 minutes.").foregroundStyle(.secondary) }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = max(0, Int(pending.releaseAt.timeIntervalSince(context.date).rounded(.up)))
                Text(String(format: "%d:%02d", left / 60, left % 60))
                    .font(.system(size: 72, weight: .bold).width(.condensed).monospacedDigit())
                    .frame(maxWidth: .infinity).minimumScaleFactor(0.5).lineLimit(1)
                    .accessibilityLabel(Text(Duration.seconds(left), format: .units(allowed: [.minutes, .seconds], width: .wide)))
            }
            Text("The day counts as missed.").foregroundStyle(.secondary)
            // The wait is for thinking it over: what this week stands at, and what you promised this morning.
            let week = WakeShared.store.status
            Text("This week: \(week.done) of \(week.goal) days").font(.headline)
            ScrollView {
                Text(WakeShared.oath ?? OathView.provisional).frame(maxWidth: .infinity, alignment: .leading).card()
            }
            close
        } else {
            Text("Unlocked.").font(.title.bold())
            close
        }
    }

    private var close: some View {
        Button("Close", action: onClose).buttonStyle(PillButtonStyle(fills: true))
    }

    private func send() async {
        let text = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date.now
        phase = .sending
        // One request a day, whatever happens next.
        WakeShared.emergencyDay = today
        let history = WakeShared.history
        let status = WakeShared.store.status(today: today)
        do {
            let reply = try await judge(
                EmergencyJudge.system(rules: rules),
                EmergencyJudge.message(reason: text, today: today, status: status, history: history, rules: rules))
            guard let verdict = EmergencyJudge.verdict(from: reply) else { throw URLError(.cannotParseResponse) }
            answer = verdict.answer
            if verdict.approved {
                setPending(.init(reason: text, approved: true, releaseAt: .now + rules.approvedWait))
            } else {
                WakeShared.recordEmergency(reason: text, approved: false, at: now)
                phase = .denied(verdict.answer)
            }
        } catch {
            offline = true
            setPending(.init(reason: text, approved: false, releaseAt: .now + rules.offlineWait))
        }
    }

    private func setPending(_ p: WakeShared.Pending) {
        WakeShared.pending = p
        pending = p
        phase = .waiting
    }

    private func waitForRelease() async {
        guard let p = pending else { return }
        while Date.now < p.releaseAt {
            try? await Task.sleep(for: .seconds(max(0.2, min(1, p.releaseAt.timeIntervalSinceNow))))
            if Task.isCancelled { return }
        }
        EmergencyExit.releaseIfDue()
        pending = nil
        phase = .unlocked
    }
}
