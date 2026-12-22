import Core
import SwiftUI

/// "+0.4 kg", "-1.2 kg".
private func signedKilograms(_ kg: Double) -> String {
    kg == 0 ? 0.0.kilograms : kg.formatted(.number.sign(strategy: .always()).precision(.fractionLength(1))) + " kg"
}

/// Weighings, body composition and the scale itself.
struct BodyView: View {
    @Environment(BathroomScale.self) private var scale
    @AppStorage(ScaleProfile.heightKey) private var height = 0
    @AppStorage(ScaleProfile.birthYearKey) private var birthYear = 0
    @AppStorage(ScaleProfile.maleKey) private var male = ScaleProfile.maleDefault

    var body: some View {
        Form {
            Group {
            if let last = scale.weighings.last {
                Section {
                    LabeledContent("Weight") { Text(last.weightKg.kilograms).font(.figure(.largeTitle)).foregroundStyle(Color.primary) }
                    if let change = scale.weighings.change() { LabeledContent("Last 30 days") { Text(signedKilograms(change)) } }
                    if let composition = last.composition {
                        LabeledContent("Body fat") { Text(percent(composition.fatPercent)) }
                        LabeledContent("Muscle") { Text(percent(composition.musclePercent)) }
                        LabeledContent("Water") { Text(percent(composition.waterPercent)) }
                        LabeledContent("Visceral fat") { Text(composition.visceralFat, format: .number) }
                    } else if height <= 0 {
                        Text("Add your height below to get body fat, muscle and water from the next weighing.")
                            .foregroundStyle(Color.partial)
                    }
                } header: {
                    Text(last.date, format: .dateTime.day().month().hour().minute())
                }
            }
            Section {
                if scale.isOn {
                    switch scale.status {
                    case .off: EmptyView()
                    case .noBluetooth: Text("Bluetooth is off or not allowed for Kilo.").foregroundStyle(Color.partial)
                    case .searching: Label("Step on the scale to find it", systemImage: "magnifyingglass")
                    case .waiting: Label("Connected. Step on it to weigh yourself", systemImage: "checkmark")
                    case .measuring(let kg): Label(kg > 0 ? kg.kilograms : String(localized: "Measuring…"), systemImage: "scalemass")
                    }
                    Button("Find another scale") { scale.forget() }
                    Button("Disconnect scale", role: .destructive) { scale.setEnabled(false) }
                } else {
                    Button("Connect scale") { scale.setEnabled(true) }
                }
            } header: {
                Text("Scale")
            } footer: {
                Text("Relaxmedic scales (Fitdays app). Close Fitdays: the scale talks to one app at a time. Kilo reads it in the background, but not after being closed from the app switcher.")
            }
            Section {
                TextField("Height (cm)", value: $height, format: .number.grouping(.never)).keyboardType(.numberPad)
                TextField("Year of birth", value: $birthYear, format: .number.grouping(.never)).keyboardType(.numberPad)
                Picker("Sex", selection: $male) {
                    Text("Male").tag(true)
                    Text("Female").tag(false)
                }
            } header: {
                Text("You")
            } footer: {
                Text("Body fat, muscle and water are calculated from these.")
            }
            if !scale.weighings.isEmpty {
                Section("Weighings") {
                    ForEach(Array(scale.weighings.reversed().prefix(60)), id: \.date) { weighing in
                        LabeledContent {
                            Text(weighing.weightKg.kilograms)
                        } label: {
                            Text(weighing.date, format: .dateTime.day().month().hour().minute())
                        }
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) { scale.delete(weighing) }
                        }
                    }
                }
            }
            }
            .listRowBackground(Color.slate)
        }
        .scrollContentBackground(.hidden)
        .screen()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Body")
        .task(id: scale.isOn) { await scale.askHealth() }
    }
}

private func percent(_ value: Double) -> String {
    (value / 100).formatted(.percent.precision(.fractionLength(1)))
}
