import Core
import SwiftUI

/// What there is to set up: the commitment, Hevy, and the technical part under Advanced.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var hasKey = Keychain.read() != nil
    @State private var keyFailed = false
    @State private var message: LocalizedStringKey?
    @Environment(Library.self) private var library

    var body: some View {
        NavigationStack {
            Form {
                CommitmentSection()
                WakeSection()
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
                        Button("Save") { store(key.trimmingCharacters(in: .whitespacesAndNewlines)) }.disabled(key.isEmpty)
                    }
                    if keyFailed { Text("The keychain refused the change. Try again.").foregroundStyle(.orange) }
                } header: {
                    Text(verbatim: "Hevy")
                } footer: {
                    Text("Optional. Requires Hevy Pro. The key stays in this iPhone's keychain. You choose whether each workout also goes to Hevy.")
                }
                Section {
                    NavigationLink("Advanced") { AdvancedSettings { dismiss() } }
                } footer: {
                    Text("Kilo's Claude key, your server and the rep counting.")
                }
                Section {
                    Text("Version \(Bundle.main.version)").foregroundStyle(.secondary)
                } footer: {
                    Text("The exercise pictures were made with AI and may be wrong in details. Don't learn an exercise from them.")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Settings")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .messageAlert($message)
        }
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
            if notFound { Text("Couldn't find where you are. Try again outside.").foregroundStyle(.orange) }
        } header: {
            Text("Commitment")
        } footer: {
            Text("Leaving home counts as going out. A new home or gym counts from tomorrow. Location stays on this iPhone; with a server of yours, home and gym go there too.")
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
            Text("Counts from tomorrow").foregroundStyle(.orange)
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

/// Kilo's key and server, and the rep counting: set once, rarely looked at again.
private struct AdvancedSettings: View {
    let close: () -> Void
    @Environment(Library.self) private var library
    @State private var isCalibrating = false
    @State private var calibrated: Int?
    @State private var addedCheck = false

    var body: some View {
        Form {
            ClaudeSection()
            ServerSection(server: library.server)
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
            } header: {
                Text("Counting")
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
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Advanced")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } }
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
            if keyFailed { Text("The keychain refused the change. Try again.").foregroundStyle(.orange) }
        } header: {
            Text(verbatim: "Claude")
        } footer: {
            Text("Kilo, the coach, talks through Claude. With a server of yours that has the key, leave this empty: Kilo talks through the server. A key saved here stays in this iPhone's keychain and is used first. Your messages, your week and your workouts are sent to Anthropic's API.")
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
                    Text("This server is tied to another iPhone. Run forget-device on the server to use this one.").foregroundStyle(.orange)
                } else if server.failed {
                    Text("The server didn't accept everything. Kilo tries again when it opens.").foregroundStyle(.orange)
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
            if refused { Text("This address can't be used. It starts with https:// and ends with the password.").foregroundStyle(.orange) }
        } header: {
            Text("Your server")
        } footer: {
            Text("Optional. Sends a copy of your workouts, routines and the movement of each set to a server of your own, without you asking each time.")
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
