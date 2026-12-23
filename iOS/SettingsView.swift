import Core
import SwiftUI

/// One row for each thing to set up, saying how it stands; each opens its own screen.
struct SettingsView: View {
    enum Page: Hashable { case places, trainingDays, vacations, wake, kilo, hevy, counting }

    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library
    @State private var path: [Page]
    /// Bumped each time the list shows: what the rows say comes from the keychain and the stores, which publish nothing.
    @State private var visits = 0

    init(page: Page? = nil) { _path = State(initialValue: page.map { [$0] } ?? []) }

    var body: some View {
        _ = visits
        let store = CommitmentStore.shared
        let hasHome = store.home != nil
        let changes = store.pendingChange(.home) != nil || store.pendingChange(.gym) != nil
        let rules = store.rules, today = Days.key(.now)
        let wakes = WakeSection.isReady
        let talks = ClaudeClient.configured() != nil
        return NavigationStack(path: $path) {
            Form {
                Group {
                Section {
                    row(.places, Text("Home and gym"), Image(systemName: "house"),
                        state: !hasHome ? Text("Not marked") : changes ? Text("Changes tomorrow") : Text("Marked"), warns: !hasHome)
                    row(.trainingDays, Text("Training days"), Image(systemName: "calendar"),
                        state: rules.pendingTrainingDays(today: today) != nil ? Text("Changes Monday")
                            : Text("\(rules.weeklyGoal(on: today)) a week"))
                    row(.vacations, Text("Vacations"), Image(systemName: "sun.max"), state: vacationState(rules, today: today))
                    row(.wake, Text("Wake up"), Image(systemName: "alarm"),
                        state: !wakes ? Text("Off") : WakeShared.alarm.map { Text($0, format: .dateTime.weekday().hour().minute()) } ?? Text("No alarm"),
                        warns: !wakes)
                    row(.kilo, Text(verbatim: Coach.name), Image(uiImage: PhoneApp.kiloIcon),
                        state: talks ? Text("Connected") : Text("Not connected"), warns: !talks)
                    row(.hevy, Text(verbatim: "Hevy"), Image(systemName: "arrow.up.arrow.down"),
                        state: Keychain.read() != nil ? Text("Connected") : Text("Optional"))
                    row(.counting, Text("Rep counting"), Image(systemName: "waveform.path"))
                }
                Section {
                    Text("Version \(Bundle.main.version)").foregroundStyle(.secondary)
                } footer: {
                    Text("The exercise pictures were made with AI and may be wrong in details. Don't learn an exercise from them.")
                }
                }
                .settingsRows()
            }
            .settingsSurface()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { done }
            .onAppear { visits += 1 }
            .navigationDestination(for: Page.self) { screen($0).toolbar { done } }
        }
    }

    /// The vacation running or the next one, or that the list changes tomorrow.
    private func vacationState(_ rules: CommitmentRules, today: String) -> Text {
        if rules.pendingVacations(today: today) != nil { return Text("Changes tomorrow") }
        let next = rules.vacations(on: today).filter { $0.upperBound >= today }.min { $0.lowerBound < $1.lowerBound }
        return next.map { Text(verbatim: VacationsSettings.describe($0)) } ?? Text("No vacations")
    }

    private var done: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
    }

    /// The state goes under the name when large text leaves no room beside it.
    private func row(_ page: Page, _ name: Text, _ icon: Image, state: Text? = nil, warns: Bool = false) -> some View {
        let state = state?.foregroundStyle(warns ? Color.partial : Color.secondary)
        return NavigationLink(value: page) {
            Label {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        name
                        Spacer()
                        state
                    }
                    VStack(alignment: .leading) {
                        name
                        state
                    }
                }
            } icon: {
                icon.accessibilityHidden(true)
            }
        }
        .accessibilityIdentifier("settings-\(page)")
    }

    @ViewBuilder private func screen(_ page: Page) -> some View {
        switch page {
        case .places:
            Form { CommitmentSection().settingsRows() }.settingsSurface().navigationTitle("Home and gym").navigationBarTitleDisplayMode(.inline)
        case .trainingDays:
            TrainingDaysSettings()
        case .vacations:
            VacationsSettings()
        case .wake:
            Form { Group { WakeSection() }.settingsRows() }.settingsSurface().navigationTitle("Wake up").navigationBarTitleDisplayMode(.inline)
        case .kilo:
            // The server first: it has the Claude key too.
            Form {
                Group {
                    ServerSection(server: library.server)
                    ClaudeSection()
                }
                .settingsRows()
            }
            .settingsSurface()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(Text(verbatim: Coach.name))
            .navigationBarTitleDisplayMode(.inline)
        case .hevy:
            HevySettings()
        case .counting:
            CountingSettings()
        }
    }
}

extension View {
    /// A settings form on the app's backdrop.
    func settingsSurface() -> some View { scrollContentBackground(.hidden).screen() }

    /// Flat blocks, no lines between their rows.
    func settingsRows() -> some View { listRowBackground(Color.card).listRowSeparator(.hidden) }
}

/// The one main action of a settings screen.
struct MainButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(title, action: action)
            .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
    }
}

private struct HevySettings: View {
    @Environment(Library.self) private var library
    @State private var key = ""
    @State private var hasKey = Keychain.read() != nil
    @State private var keyFailed = false
    @State private var message: LocalizedStringKey?

    var body: some View {
        Form {
            Group {
            Section {
                if hasKey {
                    Label("API key saved", systemImage: "checkmark")
                    if library.isImportingRecords {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Importing records…").foregroundStyle(.secondary)
                        }
                    } else {
                        Button("Import records from Hevy") { Task { await importRecords() } }
                    }
                    Button("Remove key", role: .destructive) { store(nil) }
                } else {
                    SecureField("API key", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    MainButton("Save") { store(key.trimmingCharacters(in: .whitespacesAndNewlines)) }.disabled(key.isEmpty)
                }
                if keyFailed { Text("The keychain refused the change. Try again.").foregroundStyle(Color.partial) }
            } footer: {
                Text("Optional, needs Hevy Pro; the key stays in this iPhone's keychain. You choose whether each workout also goes to Hevy.")
            }
            }
            .settingsRows()
        }
        .settingsSurface()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(Text(verbatim: "Hevy"))
        .navigationBarTitleDisplayMode(.inline)
        .messageAlert($message)
    }

    private func store(_ new: String?) {
        keyFailed = !Keychain.write(new)
        key = ""
        hasKey = Keychain.read() != nil
        library.importRecordsIfNeeded()
    }

    private func importRecords() async {
        guard let key = Keychain.read() else { return }
        do {
            let count = try await library.importRecords(key: key)
            message = "Imported records from \(count) workouts."
        } catch {
            message = hevyMessage(for: error)
        }
    }
}

/// Home and gym, the places that count the day.
private struct CommitmentSection: View {
    @State private var hasHome = false
    @State private var gym = Place.redFitVilaMatilde
    @State private var homeChange: PlaceChange?
    @State private var gymChange: PlaceChange?
    @State private var isLocating = false
    @State private var notFound = false

    var body: some View {
        Section {
            LabeledContent("Home") { Text(hasHome ? "Marked" : "Not marked").foregroundStyle(.secondary) }
            if homeChange != nil { pending(.home) }
            Button("Set home to here") { locate { await CommitmentLocation.shared.setHomeHere() } }
            LabeledContent("Gym") {
                if let name = gym.name { Text(verbatim: name).foregroundStyle(.secondary) } else { Text("Marked on the map").foregroundStyle(.secondary) }
            }
            if gymChange != nil { pending(.gym) }
            Button("Set gym to here") { locate { await CommitmentLocation.shared.setGymHere() } }
            if (gymChange?.place ?? gym) != .redFitVilaMatilde {
                Button("Use RedFit Vila Matilde") {
                    CommitmentLocation.shared.useDefaultGym()
                    refreshPlaces()
                }
            }
            if isLocating { ProgressView() }
            if notFound { Text("Couldn't find where you are. Try again outside.").foregroundStyle(Color.partial) }
        } footer: {
            Text("Leaving home counts as going out, and a new home or gym counts from tomorrow. Location stays on this iPhone; with a server of yours, home and gym go there too.")
        }
        .disabled(isLocating)
        .onAppear(perform: refreshPlaces)
    }

    private func refreshPlaces() {
        hasHome = CommitmentStore.shared.home != nil
        gym = CommitmentStore.shared.gym
        homeChange = CommitmentStore.shared.pendingChange(.home)
        gymChange = CommitmentStore.shared.pendingChange(.gym)
    }

    private func pending(_ kind: PlaceChange.Kind) -> some View {
        LabeledContent {
            Button("Cancel change") {
                CommitmentStore.shared.cancelChange(kind)
                refreshPlaces()
            }
            .buttonStyle(.borderless)
        } label: {
            Text("Counts from tomorrow").foregroundStyle(.secondary)
        }
    }

    private func locate(_ find: @escaping () async -> Bool) {
        Task {
            isLocating = true
            notFound = !(await find())
            isLocating = false
            refreshPlaces()
        }
    }
}

private struct CountingSettings: View {
    @Environment(Library.self) private var library
    @State private var isCalibrating = false
    @State private var calibrated: Int?
    @State private var addedCheck = false

    var body: some View {
        Form {
            Group {
            Section {
                NavigationLink("Recordings") { RecordingsView() }
                Button("Calibrate with my recordings") {
                    Task {
                        isCalibrating = true
                        calibrated = await library.calibrate()
                        isCalibrating = false
                    }
                }
                .disabled(isCalibrating || library.recordings.isEmpty)
                if isCalibrating {
                    ProgressView()
                } else if let calibrated {
                    if calibrated > 0 { Text("Counting adjusted to you.") } else { Text("The default settings already fit your recordings.") }
                }
            } footer: {
                Text("Uses the sets you recorded and labeled to adjust the counting to the way you move.")
            }
            Section {
                Button("Add counting check routine") {
                    library.save(.countingCheck)
                    addedCheck = true
                }
                if addedCheck { Label("Routine added", systemImage: "checkmark") }
            } footer: {
                Text("Seven sets per exercise, each imitating a case that is hard to count: picking up the weight, a pause, slow last reps.")
            }
            }
            .settingsRows()
        }
        .settingsSurface()
        .navigationTitle("Rep counting")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ClaudeSection: View {
    @State private var key = ""
    @State private var hasKey = Keychain.read(.claudeAPIKey) != nil
    @State private var keyFailed = false

    var body: some View {
        Section {
            if hasKey {
                Label("API key saved", systemImage: "checkmark")
                Button("Remove key", role: .destructive) { store(nil) }
            } else {
                SecureField("API key", text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("claude-key")
                Button("Save") { store(key.trimmingCharacters(in: .whitespacesAndNewlines)) }.disabled(key.isEmpty)
                    .accessibilityIdentifier("claude-key-save")
            }
            if keyFailed { Text("The keychain refused the change. Try again.").foregroundStyle(Color.partial) }
        } header: {
            Text(verbatim: "Claude")
        } footer: {
            Text("Or use your own Claude key, kept in this iPhone's keychain and used first. Either way, your messages, your week, your workouts and your last nights of sleep are sent to Anthropic's API.")
        }
    }

    private func store(_ new: String?) {
        keyFailed = !Keychain.write(new, to: .claudeAPIKey)
        key = ""
        hasKey = Keychain.read(.claudeAPIKey) != nil
    }
}

private struct ServerSection: View {
    let server: ServerSync
    @State private var address = ""
    @State private var refused = false

    var body: some View {
        Section {
            if server.hasAddress {
                if server.waiting == 0 {
                    Label("Everything was sent", systemImage: "checkmark")
                } else {
                    Text("Files waiting to be sent: \(server.waiting)")
                }
                if server.tiedToAnotherPhone {
                    Text("This server is tied to another iPhone. Run forget-device on the server to use this one.").foregroundStyle(Color.partial)
                } else if server.failed {
                    Text("The server didn't accept everything. Kilo tries again when it opens.").foregroundStyle(Color.partial)
                }
                Button("Remove address", role: .destructive) { refused = !server.setAddress(nil) }
            } else {
                SecureField("Server address", text: $address)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Connect") {
                    refused = !server.setAddress(address.trimmingCharacters(in: .whitespacesAndNewlines))
                    if !refused { address = "" }
                }
                .disabled(address.isEmpty)
            }
            if refused { Text("This address can't be used. It starts with https:// and ends with the password.").foregroundStyle(Color.partial) }
        } header: {
            Text("Your server")
        } footer: {
            Text("With a Claude key on it, Kilo talks through your server. It also gets a copy of your workouts, routines, set movement, meals, chat with Kilo, sleep and commitment days, without you asking each time.")
        }
    }
}

extension Plan {
    /// Each set is a case that is hard to count, always in this order, so a recording can be checked against what was done:
    /// clean, picking up the weight, putting it down, a pause halfway, slow last reps, a half rep at the end, adjusting the grip.
    static let countingCheck = Plan(id: "lift-test", name: String(localized: "Counting check"), exercises: [
        ("Biceps curl", MovementPattern.pull), ("Lateral raise", .push), ("Overhead press", .push),
    ].map { name, pattern in
        PlannedExercise(
            id: "lift-test-\(name)", name: name, pattern: pattern, placement: .wrist, restSeconds: 30,
            sets: [10, 8, 8, 10, 8, 8, 8].map { PlannedSet(reps: $0, weightKg: nil) })
    })
}
