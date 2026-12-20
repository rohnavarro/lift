import SwiftUI

struct SettingsView: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var hasKey = Keychain.read() != nil
    @State private var keyFailed = false
    @State private var isCalibrating = false
    @State private var calibrated: Int?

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
                    Text("Version \(Bundle.main.version)").foregroundStyle(.secondary)
                } footer: {
                    Text("The exercise pictures were made with AI and may be wrong in details. Don't learn an exercise from them.")
                }
            }
            .navigationTitle("Settings")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func store(_ new: String?) {
        keyFailed = !Keychain.write(new)
        key = ""
        hasKey = Keychain.read() != nil
    }
}
