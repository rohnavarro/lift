import Core
import SwiftUI

/// One row: the last weight and how it moved in 30 days. Opens `BodyView`, connecting the scale first if there is none.
struct BodyCard: View {
    @Environment(BathroomScale.self) private var scale
    @State private var opens = false
    private var connects: Bool { scale.weighings.isEmpty && !scale.isOn }

    var body: some View {
        // A container that stays put: connecting swaps the button for the link while the screen is open.
        VStack {
            if connects {
                Button {
                    scale.setEnabled(true)
                    opens = true
                } label: { row }
            } else {
                NavigationLink { BodyView() } label: { row }
            }
        }
        .buttonStyle(.plain)
        .navigationDestination(isPresented: $opens) { BodyView() }
    }

    private var row: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Body").font(.headline)
            Spacer(minLength: 0)
            if let last = scale.weighings.last {
                if let change = scale.weighings.change() { WeightChange(kg: change) }
                Text(last.weightKg.kilograms).font(.number(.title3))
            } else if connects {
                Text("Connect scale").font(.subheadline.weight(.semibold)).foregroundStyle(Color.done)
            }
            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .card()
    }
}

/// "−1.2 kg in 30 days".
private struct WeightChange: View {
    let kg: Double

    var body: some View {
        Text("\(signedKilograms(kg)) in 30 days").font(.subheadline).foregroundStyle(.secondary)
    }
}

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
            if let last = scale.weighings.last {
                Section {
                    LabeledContent("Weight") { Text(last.weightKg.kilograms) }
                    if let change = scale.weighings.change() { LabeledContent("Last 30 days") { Text(signedKilograms(change)) } }
                    if let composition = last.composition {
                        LabeledContent("Body fat") { Text(percent(composition.fatPercent)) }
                        LabeledContent("Muscle") { Text(percent(composition.musclePercent)) }
                        LabeledContent("Water") { Text(percent(composition.waterPercent)) }
                        LabeledContent("Visceral fat") { Text(composition.visceralFat, format: .number) }
                    } else if height <= 0 {
                        Text("Add your height below to get body fat, muscle and water from the next weighing.")
                            .foregroundStyle(.orange)
                    }
                } header: {
                    Text(last.date, format: .dateTime.day().month().hour().minute())
                }
            }
            Section {
                if scale.isOn {
                    switch scale.status {
                    case .off: EmptyView()
                    case .noBluetooth: Text("Bluetooth is off or not allowed for Lift.").foregroundStyle(.orange)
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
                Text("Relaxmedic scales (Fitdays app). Close Fitdays: the scale talks to one app at a time. Lift reads it in the background, but not after being closed from the app switcher.")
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
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Body")
        // Asked here: a weighing arrives in the background, where Health can't show its sheet.
        .task(id: scale.isOn) { if scale.isOn { await HealthFood.authorize() } }
    }
}

private func percent(_ value: Double) -> String {
    (value / 100).formatted(.percent.precision(.fractionLength(1)))
}
