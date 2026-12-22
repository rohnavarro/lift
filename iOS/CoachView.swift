import Combine
import Core
import SwiftUI

extension Notification.Name {
    /// Kilo's shortcut: the app opens the miss report form, the same one as the lock's button.
    static let openMissReport = Notification.Name("openMissReport")
}

struct CoachView: View {
    @Environment(CoachSession.self) private var session
    @State private var text = ""
    @State private var message: LocalizedStringKey?
    @State private var hasKey = true
    @State private var showsKiloSettings = false
    @State private var showsNotes = false
    @State private var showsOath = false
    @State private var checkInDue = false
    /// The user wrote or answered during this visit: from then on it is a normal chat.
    @State private var talked = false
    @FocusState private var typing: Bool
    @Environment(\.dayIsDone) private var dayIsDone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The longest line that still reads as a headline.
    private static let headlineLength = 90

    /// UI tests: the chat as it starts, without erasing the seeded one.
    private static let isEmptyDemo = CommandLine.arguments.contains("-emptyChat")
    private var lines: [CoachSession.Line] { Self.isEmptyDemo ? [] : session.lines }
    /// The check-in depends on the hour the test runs.
    private var showsCheckIn: Bool { checkInDue && !Self.isEmptyDemo }

    /// Kilo's latest line, big, when it is the last thing said and short enough; nil shows the bubbles.
    private var headline: (id: UUID?, text: String)? {
        guard !talked, !session.isSending, !showsCheckIn else { return nil }
        guard let line = lines.last(where: { !($0.shown ?? $0.text).isEmpty }) else {
            return lines.isEmpty ? (nil, String(localized: "Hi! I'm \(Coach.name). Tell me how today is going, or build your oath with me.")) : nil
        }
        let text = line.shown ?? Coach.shown(line.text)
        guard line.role == .assistant, line.id == lines.last?.id, text.count <= Self.headlineLength, !text.contains("\n"),
              Coach.oath(in: line.text) == nil, session.proposals(in: line).isEmpty else { return nil }
        return (line.id, text)
    }

    var body: some View {
        let headline = self.headline
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if lines.isEmpty, headline == nil {
                        Bubble(text: Text("Hi! I'm \(Coach.name). Tell me how today is going, or build your oath with me."), isUser: false)
                    }
                    ForEach(lines) { line in
                        // Lines of tool results only have nothing to show.
                        if !(line.shown ?? line.text).isEmpty, line.id != headline?.id {
                            Bubble(text: Text(verbatim: line.shown ?? Coach.shown(line.text)), isUser: line.role == .user)
                        }
                        if line.role == .assistant, let oath = Coach.oath(in: line.text) { oathCard(oath) }
                        ForEach(session.proposals(in: line)) { proposal in
                            ProposalCard(change: proposal.change, decision: line.decisions?[proposal.id], isOpen: session.isOpen(proposal.id, in: line)) { confirm in
                                talked = true
                                Task { if let error = await session.decide(proposal.id, in: line, confirm: confirm) { message = error } }
                            }
                        }
                    }
                    if showsCheckIn { reportShortcut }
                    if session.isSending {
                        Bubble(text: Text("\(Coach.name) is typing…"), isUser: false)
                    }
                    // A screen of its own, so older messages are a scroll up.
                    if let headline { hero(headline.text).containerRelativeFrame(.vertical) }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding()
            }
            // The keyboard hides the tab bar: dragging the chat or tapping it puts the keyboard away.
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(TapGesture().onEnded { typing = false })
            .onChange(of: session.lines.count) { proxy.scrollTo("end") }
            .onChange(of: session.isSending) { proxy.scrollTo("end") }
        }
        .defaultScrollAnchor(.bottom)
        .safeAreaInset(edge: .top, spacing: 0) {
            if talked {
                Mascot().frame(width: 72, height: 40).padding(.vertical, 4)
                    .shadow(color: glow, radius: 12)
                    .transition(.scale(scale: 2).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .spring, value: talked)
        .background { backdrop(rising: headline != nil || talked).ignoresSafeArea() }
        .toolbarVisibility(.hidden, for: .tabBar)
        .navigationTitle(Text(verbatim: Coach.name))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { oathMenu }
        }
        .safeAreaInset(edge: .bottom) { inputBar }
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
            checkInDue = CommitmentStore.shared.checkInDue()
            hasKey = session.hasKey
        }
        .task {
            // UI tests: no system prompt over the screenshots, and nothing sent to Claude.
            guard !CommandLine.arguments.contains("-uiTest") else { return }
            session.open()
            await CoachNotifications.askPermissions()
            if let error = await session.speakUpIfDue() { message = error; return }
            message = await session.commentOnNewReport()
        }
    }

    private var light: Color { dayIsDone ? .done : .light }
    private var glow: Color { light.mix(with: .white, by: 0.3).opacity(0.7) }

    /// Kilo large in the middle, with what he has to say.
    private func hero(_ text: String) -> some View {
        VStack(spacing: 12) {
            Mascot().frame(width: 150, height: 84).shadow(color: glow, radius: 22).padding(.bottom, 28)
            Text("Hey").font(.subheadline).foregroundStyle(.secondary)
            Text(verbatim: text).font(.title.weight(.medium)).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("chat-hero")
    }

    /// With Kilo on screen the light also rises from the bottom; over long text it stays the calm backdrop.
    @ViewBuilder private func backdrop(rising: Bool) -> some View {
        if rising {
            Color.screen.overlay {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.46), .init(color: light.opacity(0.25), location: 0.68),
                        .init(color: light.opacity(0.85), location: 0.9), .init(color: light.mix(with: .white, by: 0.55), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
            }
        } else {
            Backdrop()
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
        .frame(maxWidth: .infinity, alignment: .leading)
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
        .overlay { RoundedRectangle(cornerRadius: 24).stroke(Color.plate.opacity(0.6), lineWidth: 1) }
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
        talked = true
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .overlay { RoundedRectangle(cornerRadius: 24).stroke(Color.plate.opacity(0.6), lineWidth: 1) }
    }

    private var title: LocalizedStringKey {
        switch change {
        case .oath: "Save as my oath?"
        case .plan(_, let isNew): isNew ? "New workout plan" : "Change workout plan"
        case .meal(_, let isNew): isNew ? "Log a meal" : "Change a meal"
        }
    }

    @ViewBuilder private var details: some View {
        switch change {
        case .oath(let text):
            Text(verbatim: text)
        case .plan(let plan, _):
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
        }
    }
}

private struct Bubble: View {
    let text: Text
    let isUser: Bool

    var body: some View {
        text
            .foregroundStyle(isUser ? Color.onPlate : .primary)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(isUser ? Color.plate : .raised, in: .rect(cornerRadius: 18))
            .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
            .padding(isUser ? .leading : .trailing, 48)
            .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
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
