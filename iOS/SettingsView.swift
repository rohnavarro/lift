import Core
import SwiftUI

struct SettingsView: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var hasKey = Keychain.read() != nil
    @State private var keyFailed = false
    @State private var isCalibrating = false
    @State private var calibrated: Int?
    @State private var addedTest = false
    @State private var hasHome = false
    @State private var gym = Place.redFitVilaMatilde
    @State private var isLocating = false
    @State private var notFound = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if hasKey {
                        Label("API key saved", systemImage: "checkmark")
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
                WakeSection()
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
                    Button("Add test routine") {
                        library.save(.liftTest)
                        addedTest = true
                    }
                    if addedTest { Label("Test routine added", systemImage: "checkmark") }
                } header: {
                    Text("Test")
                } footer: {
                    Text("Seven sets per exercise, each imitating a case that is hard to count: picking up the weight, a pause, slow last reps.")
                }
                Section {
                    LabeledContent("Home") { Text(hasHome ? "Marked" : "Not marked").foregroundStyle(.secondary) }
                    Button("Set home to here") { locate { await CommitmentLocation.shared.setHomeHere() } }
                    LabeledContent("Gym") {
                        if let name = gym.name { Text(verbatim: name).foregroundStyle(.secondary) } else { Text("Marked on the map").foregroundStyle(.secondary) }
                    }
                    Button("Set gym to here") { locate { await CommitmentLocation.shared.setGymHere() } }
                    if gym != .redFitVilaMatilde {
                        Button("Use RedFit Vila Matilde") {
                            CommitmentLocation.shared.useDefaultGym()
                            refreshPlaces()
                        }
                    }
                    // What the widgets show.
                    HStack(spacing: 16) {
                        CommitmentView(family: .systemSmall, snapshot: CommitmentSnapshot())
                            .padding()
                            .frame(width: 155, height: 155)
                            .background(.fill.tertiary, in: .rect(cornerRadius: 22))
                        CommitmentView(family: .accessoryCircular, snapshot: CommitmentSnapshot())
                            .frame(width: 64, height: 64)
                    }
                    .accessibilityElement(children: .combine)
                    if isLocating { ProgressView() }
                    if notFound { Text("Couldn't find where you are. Try again outside.").foregroundStyle(.orange) }
                } header: {
                    Text("Commitment")
                } footer: {
                    Text("Leaving home counts as going out. Location stays on this iPhone.")
                }
                .disabled(isLocating)
                ScaleSection()
                Section {
                    Text("Version \(Bundle.main.version)").foregroundStyle(.secondary)
                } footer: {
                    Text("The exercise pictures were made with AI and may be wrong in details. Don't learn an exercise from them.")
                }
            }
            .navigationTitle("Settings")
            .onAppear(perform: refreshPlaces)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func refreshPlaces() {
        hasHome = CommitmentStore.shared.home != nil
        gym = CommitmentStore.shared.gym
    }

    private func locate(_ find: @escaping () async -> Bool) {
        Task {
            isLocating = true
            notFound = !(await find())
            isLocating = false
            refreshPlaces()
        }
    }

    private func store(_ new: String?) {
        keyFailed = !Keychain.write(new)
        key = ""
        hasKey = Keychain.read() != nil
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
            Text("Kilo, the coach, talks through Claude. With a server of yours that has the key, leave this empty: Lift talks through the server. A key saved here stays in this iPhone's keychain and is used first. Your messages, your week and your workouts are sent to Anthropic's API.")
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
                if server.failed { Text("The server didn't accept everything. Lift tries again when it opens.").foregroundStyle(.orange) }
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

private struct ScaleSection: View {
    @Environment(BathroomScale.self) private var scale
    @AppStorage(BathroomScale.enabledKey) private var enabled = false
    @AppStorage(ScaleProfile.heightKey) private var height = 0
    @AppStorage(ScaleProfile.birthYearKey) private var birthYear = 0
    @AppStorage(ScaleProfile.maleKey) private var male = true

    var body: some View {
        Section {
            Toggle("Read my scale", isOn: Binding { enabled } set: { scale.setEnabled($0) })
            if enabled {
                TextField("Height (cm)", value: $height, format: .number.grouping(.never)).keyboardType(.numberPad)
                TextField("Year of birth", value: $birthYear, format: .number.grouping(.never)).keyboardType(.numberPad)
                Picker("Sex", selection: $male) {
                    Text("Male").tag(true)
                    Text("Female").tag(false)
                }
                switch scale.status {
                case .off: EmptyView()
                case .noBluetooth: Text("Bluetooth is off or not allowed for Lift.").foregroundStyle(.orange)
                case .searching: Label("Step on the scale to find it", systemImage: "magnifyingglass")
                case .waiting: Label("Waiting for you to step on it", systemImage: "checkmark")
                case .measuring(let kg): Label(kg > 0 ? kg.kilograms : String(localized: "Measuring…"), systemImage: "scalemass")
                }
                if let last = scale.weighings.last {
                    LabeledContent("Last weighing") { Text(last.date, format: .dateTime.day().month().hour().minute()) }
                    LabeledContent("Weight") { Text(last.weightKg.kilograms) }
                    if let composition = last.composition {
                        LabeledContent("Body fat") { Text(percent(composition.fatPercent)) }
                        LabeledContent("Muscle") { Text(percent(composition.musclePercent)) }
                        LabeledContent("Water") { Text(percent(composition.waterPercent)) }
                        LabeledContent("Visceral fat") { Text(composition.visceralFat, format: .number) }
                    }
                }
                Button("Find another scale") { scale.forget() }
            }
        } header: {
            Text("Scale")
        } footer: {
            Text("Relaxmedic scales (Fitdays app). Close Fitdays: the scale talks to one app at a time. Lift reads it in the background, but not after being closed from the app switcher.")
        }
    }

    private func percent(_ value: Double) -> String {
        (value / 100).formatted(.percent.precision(.fractionLength(1)))
    }
}

extension Plan {
    /// Each set is a case that is hard to count, always in this order, so a recording can be checked against what was done:
    /// clean, picking up the weight, putting it down, a pause halfway, slow last reps, a half rep at the end, adjusting the grip.
    static let liftTest = Plan(id: "lift-test", name: "Teste Lift", exercises: [
        ("Biceps curl", MovementPattern.pull), ("Lateral raise", .push), ("Overhead press", .push),
    ].map { name, pattern in
        PlannedExercise(
            id: "lift-test-\(name)", name: name, pattern: pattern, placement: .wrist, restSeconds: 30,
            sets: [10, 8, 8, 10, 8, 8, 8].map { PlannedSet(reps: $0, weightKg: nil) })
    })
}
