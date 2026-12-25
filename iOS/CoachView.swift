import Combine
import Core
import SwiftUI

extension Notification.Name {
    /// Kilo's shortcut: the app opens the miss report form, the same one as the lock's button.
    static let openMissReport = Notification.Name("openMissReport")
    /// A workout Kilo proposed has started: the app shows it.
    static let openWorkout = Notification.Name("openWorkout")
}

/// The chat with Kilo, as in any messaging app: his notifications, what he brings up and the answers, all in one conversation.
struct CoachView: View {
    @Environment(CoachSession.self) private var session
    @State private var text = ""
    @State private var message: LocalizedStringKey?
    @State private var hasKey = true
    @State private var showsKiloSettings = false
    @State private var showsNotes = false
    @State private var showsOath = false
    @State private var checkInDue = false
    @FocusState private var typing: Bool
    @Environment(\.heat) private var heat
    @Environment(\.scenePhase) private var scenePhase

    /// UI tests: the chat as it starts, without erasing the seeded one.
    private static let isEmptyDemo = CommandLine.arguments.contains("-emptyChat")
    /// The check-in depends on the hour the test runs.
    private var showsCheckIn: Bool { checkInDue && !Self.isEmptyDemo }

    /// A line with something to show, and its place among its neighbors.
    private struct Item: Identifiable {
        let line: CoachSession.Line
        let bubbles: [String]
        /// More than an hour after the one before.
        var opensTime = true
        /// The next one is from the other side, or much later: the avatar and the tail go here.
        var closesGroup = true
        var id: UUID { line.id }
    }

    private var items: [Item] {
        guard !Self.isEmptyDemo else { return [] }
        var items: [Item] = []
        for line in session.lines {
            // The oath has a card of its own.
            let oath = Coach.oath(in: line.text) ?? ""
            let shown = line.shown ?? (oath.isEmpty || line.role == .user ? Coach.shown(line.text) : Coach.shown(line.text).replacingOccurrences(of: oath, with: "\n\n"))
            guard !shown.isEmpty || !oath.isEmpty && line.role == .assistant || !session.proposals(in: line).isEmpty else { continue }
            var item = Item(line: line, bubbles: shown.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
            if let last = items.last {
                item.opensTime = line.at.timeIntervalSince(last.line.at) > 3600
                items[items.count - 1].closesGroup = item.opensTime || last.line.role != line.role
            }
            items.append(item)
        }
        return items
    }

    var body: some View {
        let items = items
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 3) {
                    if items.isEmpty {
                        Bubble(text: Text("Hi! I'm \(Coach.name). Tell me how today is going, or build your oath with me."), isUser: false, heat: heat, isLast: true)
                    }
                    // One view per line: with loose ones, the lazy stack left them blank while scrolling.
                    ForEach(items) { item in VStack(spacing: 3) { row(item) } }
                    if showsCheckIn { reportShortcut.padding(.top, 12) }
                    if session.isSending { TypingBubble(heat: heat).padding(.top, 10) }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
            // The keyboard hides the tab bar: dragging the chat or tapping it puts the keyboard away.
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(TapGesture().onEnded { typing = false })
            .onChange(of: session.lines.count) { withAnimation { proxy.scrollTo("end") } }
            .onChange(of: session.isSending) { withAnimation { proxy.scrollTo("end") } }
        }
        .defaultScrollAnchor(.bottom)
        // The soft edge let the messages show through his name.
        .scrollEdgeEffectStyle(.hard, for: .top)
        .sensoryFeedback(.impact(weight: .light), trigger: items.last?.id) { _, _ in items.last?.line.role == .assistant }
        .screen()
        .toolbarVisibility(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { header }
            ToolbarItem(placement: .topBarTrailing) { oathMenu }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                quickReplies(after: items.last?.line)
                inputBar
            }
        }
        .messageAlert($message)
        .sheet(isPresented: $showsKiloSettings, onDismiss: { hasKey = session.hasKey }) { SettingsView(page: .kilo) }
        .sheet(isPresented: $showsNotes) {
            NotesSheet { notes in
                ask(Coach.oathRequest(notes: notes, current: session.oath), shown: String(localized: "Here are my notes. Let's write my oath."))
            }
        }
        .sheet(isPresented: $showsOath) { OathSheet(oath: session.oath ?? "") }
        .onReceive(NotificationCenter.default.publisher(for: CommitmentStore.didChange).receive(on: RunLoop.main)) { _ in
            checkInDue = CommitmentStore.shared.checkInDue()
            Task { if let error = await session.commentOnNewReport() { message = error } }
        }
        .onAppear {
            KiloMessages.shared.chatIsOpen = scenePhase == .active
            checkInDue = CommitmentStore.shared.checkInDue()
            hasKey = session.hasKey
        }
        .onChange(of: scenePhase) { KiloMessages.shared.chatIsOpen = scenePhase == .active }
        .onDisappear { KiloMessages.shared.chatIsOpen = false }
        .task {
            session.hear()
            // UI tests: no system prompt over the screenshots, and nothing sent to Claude.
            guard !CommandLine.arguments.contains("-uiTest") else { return }
            session.open()
            await CoachNotifications.askPermissions()
            if let error = await session.speakUpIfDue() { message = error; return }
            message = await session.commentOnNewReport()
        }
    }

    /// Who is on the other side, and how he feels about today.
    private var header: some View {
        HStack(spacing: 8) {
            KiloAvatar(heat: heat, size: 34)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: Coach.name).font(.headline)
                Group {
                    if session.isSending {
                        Text("Typing…")
                    } else {
                        switch heat {
                        case .calm: Text("Keeping an eye on you")
                        case .warm: Text("Waiting for you to leave")
                        case .hot: Text("Running out of patience")
                        case .done: Text("Proud of you today")
                        }
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
                .contentTransition(.opacity)
            }
            .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func row(_ item: Item) -> some View {
        let line = item.line, isUser = line.role == .user
        if item.opensTime {
            Text(line.at, format: Calendar.current.isDateInToday(line.at) ? .dateTime.hour().minute() : .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
                .font(.caption).foregroundStyle(.secondary)
                .padding(.top, 18).padding(.bottom, 6)
        }
        // Someone who wins or loses his patience changes face; what was said before keeps the calm one.
        let face = item.closesGroup && Calendar.current.isDateInToday(line.at) ? heat : Heat.calm
        let proposals = session.proposals(in: line), oath = isUser ? nil : Coach.oath(in: line.text)
        ForEach(Array(item.bubbles.enumerated()), id: \.offset) { index, bubble in
            Bubble(
                text: Text(verbatim: bubble), isUser: isUser, heat: face,
                isLast: item.closesGroup && index == item.bubbles.count - 1 && proposals.isEmpty && oath == nil)
        }
        if let oath { oathCard(oath).padding(.leading, 36).padding(.top, 6) }
        ForEach(proposals) { proposal in
            ProposalCard(change: proposal.change, decision: line.decisions?[proposal.id], isOpen: session.isOpen(proposal.id, in: line)) { confirm in
                decide([proposal.id], in: line, confirm: confirm)
            }
            .padding(.leading, 36).padding(.top, 6)
        }
        // A whole meal comes as one card per food.
        let open = proposals.map(\.id).filter { session.isOpen($0, in: line) }
        if open.count > 1 {
            Button("Confirm all") { decide(open, in: line, confirm: true) }
                .buttonStyle(PillButtonStyle(isPrimary: true))
                .padding(.leading, 36).padding(.top, 6)
        }
        if item.closesGroup { Color.clear.frame(height: 9) }
    }

    private func decide(_ ids: [String], in line: CoachSession.Line, confirm: Bool) {
        Task { if let error = await session.decide(ids, in: line, confirm: confirm) { message = error } }
    }

    /// The three answers to a Kilo who wants him out of home; the last opens the miss report.
    @ViewBuilder private func quickReplies(after last: CoachSession.Line?) -> some View {
        if hasKey, !session.isSending, !typing, heat == .warm || heat == .hot, last?.role == .assistant, last?.message.toolUses.isEmpty != false {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Button("On my way") { ask(String(localized: "On my way"), shown: nil) }
                    Button("In 20 minutes") { ask(String(localized: "In 20 minutes"), shown: nil) }
                    Button("Not going today") { NotificationCenter.default.post(name: .openMissReport, object: nil) }
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(QuickReplyStyle())
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden)
            .padding(.top, 8)
        }
    }

    /// The way into the miss report form, which belongs to the lock: the only unlock without leaving home.
    private var reportShortcut: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Staying home today?").font(.headline)
            Text("The miss report is the only way to unlock the apps without leaving home.").font(.subheadline).foregroundStyle(.secondary)
            Button("Write the miss report") { NotificationCenter.default.post(name: .openMissReport, object: nil) }
                .buttonStyle(PillButtonStyle(isPrimary: true))
        }
        .card()
    }

    private func oathCard(_ oath: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: oath)
            if oath == session.oath {
                Label("This is your oath", systemImage: "checkmark").font(.footnote.bold()).foregroundStyle(Color.done)
            } else {
                Button("Save as my oath") { session.saveOath(oath) }.buttonStyle(PillButtonStyle(isPrimary: true))
            }
        }
        .card()
    }

    private var oathMenu: some View {
        Menu {
            Button("Paste notes from ChatGPT") { showsNotes = true }
            if let oath = session.oath {
                Button("Renew my oath") { ask(Coach.oathRequest(notes: nil, current: oath), shown: String(localized: "Let's renew my oath.")) }
                Button("Show my oath") { showsOath = true }
            }
        } label: {
            Label("Oath", systemImage: "text.quote")
        }
    }

    @ViewBuilder private var inputBar: some View {
        if hasKey {
            HStack(alignment: .bottom, spacing: 8) {
                if typing {
                    Button { typing = false } label: {
                        Image(systemName: "keyboard.chevron.compact.down").font(.system(size: 22)).frame(width: 36, height: 44)
                    }
                    .accessibilityLabel("Hide keyboard")
                }
                TextField("Message", text: $text, axis: .vertical)
                    .focused($typing)
                    .lineLimit(1...5)
                    .padding(.vertical, 11)
                Button { ask(text.trimmingCharacters(in: .whitespacesAndNewlines), shown: nil, clearing: true) } label: {
                    Image(systemName: "arrow.up").font(.headline).foregroundStyle(Color.onPlate)
                        .frame(width: 44, height: 44).background(Color.plate, in: .circle)
                }
                .buttonStyle(.plain)
                .opacity(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || session.isSending ? 0.5 : 1)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || session.isSending)
                .accessibilityLabel("Send")
            }
            .padding(.leading, typing ? 8 : 20).padding([.trailing, .vertical], 6)
            .glassEffect(.regular, in: .rect(cornerRadius: 28))
            .padding(.horizontal).padding(.vertical, 8)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("Connect your server or add a Claude key to talk to \(Coach.name).")
                Button("Open Settings") { showsKiloSettings = true }.buttonStyle(PillButtonStyle(isPrimary: true))
            }
            .card()
            .padding(.horizontal).padding(.vertical, 8)
        }
    }

    /// Sends a message; if it fails, what was typed goes back to the field.
    private func ask(_ request: String, shown: String?, clearing: Bool = false) {
        let typed = text
        if clearing { text = "" }
        Task {
            if let error = await session.send(request, shown: shown) {
                if clearing { text = typed }
                message = error
            }
        }
    }
}

/// A change Kilo proposes: nothing happens until Confirm.
private struct ProposalCard: View {
    let change: CoachChange
    /// true once confirmed, false for Not now.
    let decision: Bool?
    let isOpen: Bool
    let onDecide: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            details
            if isOpen {
                HStack {
                    Button("Confirm") { onDecide(true) }.buttonStyle(PillButtonStyle(isPrimary: true))
                    Button("Not now") { onDecide(false) }.buttonStyle(PillButtonStyle(isPrimary: false))
                }
            } else {
                switch decision {
                case true?: Label("Confirmed", systemImage: "checkmark").font(.footnote.bold()).foregroundStyle(Color.done)
                case false?: Label("Left as it was", systemImage: "xmark").font(.footnote.bold()).foregroundStyle(.secondary)
                case nil: Label("Not answered", systemImage: "minus").font(.footnote.bold()).foregroundStyle(.secondary)
                }
            }
        }
        .card()
    }

    private var title: LocalizedStringKey {
        switch change {
        case .oath: "Save as my oath?"
        case .plan(_, let isNew): isNew ? "New workout plan" : "Change workout plan"
        case .meal(_, let isNew): isNew ? "Log a meal" : "Change a meal"
        case .water: "Log water"
        case .start: "Start this workout?"
        }
    }

    @ViewBuilder private var details: some View {
        switch change {
        case .oath(let text):
            Text(verbatim: text)
        case .plan(let plan, _), .start(let plan):
            Text(verbatim: plan.name).font(.subheadline.bold())
            ForEach(plan.exercises) { exercise in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: exercise.name)
                    Text(verbatim: exercise.sets.map { set in
                        (set.reps.map(String.init) ?? "?") + (set.weightKg.map { " × \($0.formatted(.number.precision(.fractionLength(0...1)))) kg" } ?? "")
                    }.joined(separator: ", "))
                    .font(.footnote).foregroundStyle(.secondary)
                }
            }
        case .meal(let entry, _):
            Text(entry.meal.title).font(.subheadline.bold())
            Text(verbatim: "\(entry.food.name) · \(entry.amount) · \(Int(entry.nutrients.kcal.rounded())) kcal")
        case .water(let bottles):
            Text(verbatim: "\((Double(bottles) * WaterBottle.liters).formatted()) L").font(.number(.title2))
        }
    }
}

private struct QuickReplyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 16).frame(minHeight: 40)
            .background(Color.raised, in: .capsule)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

private struct Bubble: View {
    let text: Text
    let isUser: Bool
    let heat: Heat
    /// The last of its group: Kilo's face beside it, and the corner that points to who speaks.
    let isLast: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if isUser {
                Spacer(minLength: 56)
            } else if isLast {
                KiloAvatar(heat: heat)
            } else {
                Color.clear.frame(width: 28, height: 1)
            }
            text
                .foregroundStyle(isUser ? Color.white : .primary)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(
                    isUser ? Color.mine : .card,
                    in: UnevenRoundedRectangle(
                        topLeadingRadius: 20, bottomLeadingRadius: !isUser && isLast ? 5 : 20,
                        bottomTrailingRadius: isUser && isLast ? 5 : 20, topTrailingRadius: 20))
                .textSelection(.enabled)
            if !isUser { Spacer(minLength: 44) }
        }
    }
}

private extension Color {
    /// The user's bubbles.
    static let mine = Color(hex: 0x3B5BFF)
}

private struct TypingBubble: View {
    let heat: Heat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            KiloAvatar(heat: heat)
            Image(systemName: "ellipsis")
                .font(.title2.weight(.bold)).foregroundStyle(.secondary)
                // Still in UI tests, like Mascot.
                .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !reduceMotion && !Moving.isFrozen)
                .padding(.horizontal, 14).frame(height: 40)
                .background(Color.card, in: UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 5, bottomTrailingRadius: 20, topTrailingRadius: 20))
            Spacer(minLength: 0)
        }
        .accessibilityElement()
        .accessibilityLabel(Text("\(Coach.name) is typing…"))
    }
}

private struct NotesSheet: View {
    let onSend: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Paste what ChatGPT answered to the oath prompt. It goes to Claude together with your week.")
                    .font(.subheadline).foregroundStyle(.secondary)
                TextEditor(text: $notes).accessibilityIdentifier("oath-notes").scrollContentBackground(.hidden).padding(8).background(Color.raised, in: .rect(cornerRadius: 12))
            }
            .padding()
            .screen()
            .navigationTitle("Oath")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        onSend(notes.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                    .disabled(notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

private struct OathSheet: View {
    let oath: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView { Text(verbatim: oath).font(.title2).card().padding() }
                .screen()
                .navigationTitle("Oath")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
