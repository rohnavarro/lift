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
