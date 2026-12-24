import Core
import SwiftUI

enum EmergencyExit {
    /// Keeps the report on its day and lifts what it was for: the morning's lock, or today's block. The day stays a miss.
    @MainActor static func accept(_ review: MissReview, day: String, unlock: Bool, at date: Date = .now) {
        WakeShared.store.recordReview(review, on: day)
        if unlock {
            WakeShared.recordEmergency(reason: review.triggers, approved: true, at: date)
            WakeShared.releasedDay = day
        }
        WakeShared.pending = nil
        WakeShared.setDraft(nil, for: day)
        WakeShared.refresh()
    }

    /// Without Claude, the long wait: once it passes, the report is kept as written, unjudged, for the coach to read.
    @MainActor static func releaseIfDue(now: Date = .now) {
        guard let p = WakeShared.pending, p.isDue(at: now) else { return }
        WakeShared.pending = nil
        guard let review = WakeShared.draft(p.day) else { return }
        // Reached the place in the meantime: the day counts.
        let unlock = p.stillUnlocks(today: WakeShared.today(now), doneToday: WakeShared.doneToday(now))
        accept(review, day: p.day, unlock: unlock, at: p.sentAt(rules: WakeShared.emergencyRules))
    }
}

/// Under what the rules say locks: in the test period it doesn't. Nothing outside it.
struct TestNote: View {
    var body: some View {
        if WakeShared.isTest() {
            let last = Days.noon(CommitmentRules.testUntil).formatted(.dateTime.day().month(.wide))
            Text("Test until \(last): nothing really locks, this is only the warning.").font(.headline).foregroundStyle(Color.partial)
        }
    }
}

private func judge(_ system: String, _ message: String) async throws -> String {
    guard let client = ClaudeClient.configured() else { throw URLError(.userAuthenticationRequired) }
    return try await client.send(system: system, messages: [.init(.user, message)], maxTokens: 300)
}

/// A report of a miss that Claude must accept: yesterday's before the oath, or today's to unlock without leaving home.
/// The rules are in "Saída de emergência", docs/compromisso.md.
struct MissReviewView: View {
    let day: String
    let purpose: ReviewJudge.Purpose
    let onDone: () -> Void

    private enum Phase: Equatable { case writing, sending, accepted(String) }

    @State private var triggers: String
    @State private var whatHappened: String
    @State private var plan: String
    @State private var phase = Phase.writing
    @State private var verdict: ReviewJudge.Verdict?
    @State private var pending = WakeShared.pending
    /// The last send of a penalty day's report never reached Claude.
    @State private var unreached = false

    private let rules = WakeShared.emergencyRules

    init(day: String, purpose: ReviewJudge.Purpose, onDone: @escaping () -> Void) {
        self.day = day
        self.purpose = purpose
        self.onDone = onDone
        // What was typed before, so closing the form or a refusal never loses it.
        let draft = WakeShared.draft(day)
        _triggers = State(initialValue: draft?.triggers ?? "")
        _whatHappened = State(initialValue: draft?.whatHappened ?? "")
        _plan = State(initialValue: draft?.plan ?? "")
    }

    private var review: MissReview { MissReview(triggers: triggers, whatHappened: whatHappened, plan: plan, at: .now) }
    private var complete: Bool { [triggers, whatHappened, plan].allSatisfy { rules.wordsMissing($0) == 0 } }
    private var waiting: PendingReport? { pending?.day == day ? pending : nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if case .accepted(let answer) = phase {
                    accepted(answer)
                } else if let waiting, waiting.accepted {
                    countdown(waiting)
                    Button("Close", action: onDone).buttonStyle(PillButtonStyle(fills: true))
                } else {
                    form
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .screen()
        .interactiveDismissDisabled(purpose == .yesterdaysMiss && !WakeShared.isTest() || phase == .sending)
        .onChange(of: [triggers, whatHappened, plan]) { WakeShared.setDraft(review, for: day) }
        .task(id: waiting) { await waitForRelease() }
    }

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch purpose {
            case .yesterdaysMiss:
                Text("Yesterday's miss").font(.poster(56))
                Text("Claude reads it before the oath. Nothing unlocks until it is accepted.").foregroundStyle(.secondary)
            case .unlockToday:
                Text("Not going today?").font(.poster(56))
                Text("The apps unlock if Claude accepts this report. The day still counts as missed.")
                    .foregroundStyle(.secondary)
            }
            TestNote()
        }
    }

    @ViewBuilder private var form: some View {
        if let waiting { countdown(waiting) }
        if unreached {
            Text("Couldn't reach Claude. On a penalty day waiting doesn't unlock: your report is saved. Send it again once online, or go to the gym.")
                .font(.headline)
        }
        if let verdict { Text(verdict.answer).font(.title3.weight(.semibold)) }
        field("Triggers: what pulled you away", text: $triggers, note: verdict?.triggers, id: "review-triggers")
        field("What happened", text: $whatHappened, note: verdict?.whatHappened, id: "review-what")
        field("Plan so tomorrow doesn't repeat it", text: $plan, note: verdict?.plan, id: "review-plan")
        Button { Task { await send() } } label: { phase == .sending ? Text("Asking…") : Text("Send") }
            .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
            .disabled(!complete || phase == .sending)
        if purpose == .unlockToday || WakeShared.isTest() {
            Button("Close", action: onDone).buttonStyle(PillButtonStyle(fills: true))
        }
    }

    private func field(_ title: LocalizedStringKey, text: Binding<String>, note: String?, id: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            TextField(title, text: text, axis: .vertical)
                .lineLimit(2...6)
                .padding(12)
                .surface(cornerRadius: 14)
                .disabled(phase == .sending)
                .accessibilityIdentifier(id)
            let missing = rules.wordsMissing(text.wrappedValue)
            Group {
                if missing == 1 {
                    Text("One more word needed")
                } else if missing > 0 {
                    Text("\(missing) more words needed")
                } else {
                    Text("\(EmergencyRules.wordCount(text.wrappedValue)) words (minimum \(rules.minimumWords))")
                }
            }
            .font(.footnote).foregroundStyle(.secondary)
            if let note { Text(note).font(.subheadline) }
        }
    }

    private func accepted(_ answer: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Accepted", systemImage: "checkmark.seal.fill").font(.title2.bold()).foregroundStyle(Color.done)
            Text(answer).font(.title3)
            switch purpose {
            case .yesterdaysMiss:
                Button("Continue") {
                    EmergencyExit.accept(review, day: day, unlock: false)
                    onDone()
                }
                .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
            case .unlockToday:
                if let waiting {
                    countdown(waiting)
                } else {
                    Text("Unlocked. The day counts as missed.").foregroundStyle(.secondary)
                }
                Button("Close", action: onDone).buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
            }
        }
    }

    private func countdown(_ pending: PendingReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if pending.accepted {
                Text("Penalty day: the apps unlock 60 minutes after the report is accepted.").font(.headline)
            } else {
                Text("Couldn't reach Claude. The long wait applies: 3 hours.").font(.headline)
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = max(0, Int(pending.releaseAt.timeIntervalSince(context.date).rounded(.up)))
                Text(String(format: "%d:%02d", left / 60, left % 60))
                    .font(.poster(110))
                    .contentTransition(.numericText(countsDown: true))
                    .frame(maxWidth: .infinity, alignment: .leading).minimumScaleFactor(0.5).lineLimit(1)
                    .accessibilityLabel(Text(Duration.seconds(left), format: .units(allowed: [.minutes, .seconds], width: .wide)))
            }
            if !pending.accepted {
                Text("Send again once online: accepted, it unlocks right away.").foregroundStyle(.secondary)
            }
            let week = WakeShared.store.status
            Text("This week: \(week.done) of \(week.goal) days").font(.subheadline)
        }
    }

    private func send() async {
        let review = review
        WakeShared.setDraft(review, for: day)
        phase = .sending
        unreached = false
        let store = WakeShared.store
        do {
            let reply: String
            if WakeShared.isDemo {
                reply = Self.demoReply(review)
            } else {
                reply = try await judge(
                    ReviewJudge.system(rules: rules),
                    ReviewJudge.message(
                        review, day: day, purpose: purpose, status: store.status(today: WakeShared.today()),
                        reviews: store.days.compactMapValues(\.review), emergencies: store.emergencies, rules: rules))
            }
            guard let verdict = ReviewJudge.verdict(from: reply) else { throw URLError(.cannotParseResponse) }
            if verdict.approved {
                if purpose == .yesterdaysMiss {
                    // Kept on Continue: recorded now, the morning would skip to the oath before the answer is read.
                    pending = nil
                } else if !WakeShared.penalty().isEmpty {
                    // A penalty day: the report is kept now, and the apps unlock only after the wait.
                    WakeShared.store.recordReview(review, on: day)
                    let p = PendingReport.penaltyAccepted(day: day, running: waiting, at: .now, rules: rules)
                    WakeShared.pending = p
                    pending = p
                } else {
                    EmergencyExit.accept(review, day: day, unlock: purpose == .unlockToday)
                    pending = nil
                }
                phase = .accepted(verdict.answer)
            } else {
                self.verdict = verdict
                phase = .writing
            }
        } catch {
            // No Claude: the long wait starts once, if the day allows one; sending again stays open.
            let p = PendingReport.unjudged(purpose, day: day, penalty: WakeShared.penalty(), at: .now, rules: rules)
            if let p, waiting == nil {
                WakeShared.pending = p
                pending = p
            }
            unreached = p == nil
            phase = .writing
        }
    }

    private func waitForRelease() async {
        guard let p = waiting else { return }
        try? await Task.sleep(for: .seconds(max(0, p.releaseAt.timeIntervalSinceNow)))
        guard !Task.isCancelled else { return }
        EmergencyExit.releaseIfDue()
        pending = nil
        onDone()
    }

    /// The UI tests' Claude: refuses a plan with no time in it, accepts the rest.
    private static func demoReply(_ review: MissReview) -> String {
        review.plan.contains(where: \.isNumber)
            ? "{\"approved\": true, \"answer\": \"O plano tem hora e preparo. Amanhã a gente confere.\"}"
            : "{\"approved\": false, \"answer\": \"Ainda não: falta um plano que dê para conferir.\", \"plan\": \"Diga o horário e o que vai deixar pronto.\"}"
    }
}
