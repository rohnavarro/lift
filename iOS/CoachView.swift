import Combine
import Core
import SwiftUI

/// Kilo, a 20 kg plate with eyes. The eyes follow the day.
struct KiloFace: View {
    enum Mood { case open, happy, stern, asleep }

    let mood: Mood
    var size: CGFloat = 56

    static func mood(_ status: WeekStatus) -> Mood {
        if status.isVacation { return .asleep }
        if status.unlockedToday { return .happy }
        return status.mustGoToday || status.gymDue ? .stern : .open
    }

    var body: some View {
        ZStack {
            Circle().fill(Color.plate)
            Circle().stroke(Color.onPlate.opacity(0.25), lineWidth: max(1, size / 40)).frame(width: size * 0.8, height: size * 0.8)
            Circle().fill(Color.onPlate).frame(width: size * 0.4, height: size * 0.4)
            HStack(spacing: size * 0.05) {
                eye(tilt: 1)
                eye(tilt: -1)
            }
            Text(verbatim: "20 KG").font(.system(size: size * 0.09, weight: .bold)).foregroundStyle(Color.onPlate.opacity(0.6)).offset(y: size * 0.3)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// `tilt` is 1 for the left eye and -1 for the right one, so a stern brow leans toward the middle.
    @ViewBuilder private func eye(tilt: Double) -> some View {
        switch mood {
        case .open:
            Circle().fill(Color.plate).frame(width: size * 0.08, height: size * 0.08)
        case .happy:
            Arch().stroke(Color.plate, style: StrokeStyle(lineWidth: size * 0.03, lineCap: .round))
                .frame(width: size * 0.09, height: size * 0.04)
        case .stern:
            Capsule().fill(Color.plate).frame(width: size * 0.1, height: size * 0.03).rotationEffect(.degrees(15 * tilt))
        case .asleep:
            Capsule().fill(Color.plate).frame(width: size * 0.1, height: size * 0.02)
        }
    }
}

/// An upside-down arc: ^
private struct Arch: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.midX, y: rect.minY - rect.height))
        return path
    }
}

extension Notification.Name {
    /// Kilo's shortcut: the app opens the miss report form, the same one as the lock's button.
    static let openMissReport = Notification.Name("openMissReport")
}

struct CoachView: View {
    @Environment(CoachSession.self) private var session
    @State private var status = CommitmentStore.shared.status
    @State private var text = ""
    @State private var message: LocalizedStringKey?
    @State private var hasKey = true
    @State private var showsSettings = false
    @State private var showsNotes = false
    @State private var showsOath = false
    @State private var checkInDue = false
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        header
                        if session.lines.isEmpty {
                            Bubble(text: Text("Hi! I'm \(Coach.name). Tell me how today is going, or build your oath with me."), isUser: false)
                        }
                        ForEach(session.lines) { line in
                            // Lines of tool results only have nothing to show.
                            if !(line.shown ?? line.text).isEmpty {
                                Bubble(text: Text(verbatim: line.shown ?? Coach.shown(line.text)), isUser: line.role == .user)
                            }
                            if line.role == .assistant, let oath = Coach.oath(in: line.text) { oathCard(oath) }
                            ForEach(session.proposals(in: line)) { proposal in
                                ProposalCard(change: proposal.change, decision: line.decisions?[proposal.id], isOpen: session.isOpen(proposal.id, in: line)) { confirm in
                                    Task { if let error = await session.decide(proposal.id, in: line, confirm: confirm) { message = error } }
                                }
                            }
                        }
                        if checkInDue { reportShortcut }
                        if session.isSending {
                            Bubble(text: Text("\(Coach.name) is typing…"), isUser: false)
                        }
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
            .screen()
            .navigationTitle(Text(verbatim: Coach.name))
            .toolbar { ToolbarItem(placement: .primaryAction) { oathMenu } }
            .safeAreaInset(edge: .bottom) { inputBar }
        }
        .messageAlert($message)
        .sheet(isPresented: $showsSettings, onDismiss: { hasKey = session.hasKey }) { SettingsView() }
        .sheet(isPresented: $showsNotes) {
            NotesSheet { notes in
                ask(Coach.oathRequest(notes: notes, current: session.oath), shown: String(localized: "Here are my notes. Let's write my oath."))
            }
        }
        .sheet(isPresented: $showsOath) { OathSheet(oath: session.oath ?? "") }
        .onReceive(NotificationCenter.default.publisher(for: CommitmentStore.didChange).receive(on: RunLoop.main)) { _ in
            status = CommitmentStore.shared.status
            checkInDue = CommitmentStore.shared.checkInDue()
            Task { if let error = await session.commentOnNewReport() { message = error } }
        }
        .onAppear {
            status = CommitmentStore.shared.status
            checkInDue = CommitmentStore.shared.checkInDue()
            hasKey = session.hasKey
        }
        .task {
            // UI tests: no system prompt over the screenshots, and nothing sent to Claude.
            guard !CommandLine.arguments.contains("-uiTest") else { return }
            await CoachNotifications.askPermissions()
            if let error = await session.speakUpIfDue() { message = error; return }
            message = await session.commentOnNewReport()
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            KiloFace(mood: KiloFace.mood(status), size: 72)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(status.done) of \(status.goal) this week").font(.headline)
                Text(summary).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private var summary: LocalizedStringKey {
        if status.isVacation { return "Vacation." }
        if !status.unlockedToday && CommitmentStore.shared.reportFiled(on: Days.key(Date())) { return "Today is a miss. On to tomorrow." }
        if status.mustGoToday { return "Today can't be skipped." }
        if status.gymDue { return "Left home — the gym unlocks today" }
        if status.doneToday { return "Today is done." }
        return status.plannedToday ? "Training day today." : "Rest day today."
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
        .overlay { RoundedRectangle(cornerRadius: 20).stroke(Color.plate, lineWidth: 2) }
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
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color.raised, in: .rect(cornerRadius: 20))
                Button { ask(text.trimmingCharacters(in: .whitespacesAndNewlines), shown: nil, clearing: true) } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 36))
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || session.isSending)
                .accessibilityLabel("Send")
            }
            .padding(.horizontal).padding(.vertical, 8)
            .background(Color.black)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("Add your Claude key in Settings to talk to \(Coach.name).")
                Button("Open Settings") { showsSettings = true }.buttonStyle(PillButtonStyle(isPrimary: true))
            }
            .card()
            .padding(.horizontal).padding(.vertical, 8)
            .background(Color.black)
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .overlay { RoundedRectangle(cornerRadius: 20).stroke(Color.plate, lineWidth: 2) }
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
