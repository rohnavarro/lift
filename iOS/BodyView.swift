import Charts
import Core
import SwiftUI

/// "+0.4 kg", "-1.2 kg".
private func signedKilograms(_ kg: Double) -> String {
    kg == 0 ? 0.0.kilograms : kg.formatted(.number.sign(strategy: .always()).precision(.fractionLength(1))) + " kg"
}

/// Weighings, body composition and the scale itself. The trend leads.
struct BodyView: View {
    @Environment(BathroomScale.self) private var scale
    @AppStorage(ScaleProfile.heightKey) private var height = 0
    @AppStorage(ScaleProfile.birthYearKey) private var birthYear = 0
    @AppStorage(ScaleProfile.maleKey) private var male = ScaleProfile.maleDefault
    /// The weighing under the finger on the line, shown in the big numbers.
    @State private var picked: Date?

    var body: some View {
        List {
            if let last = scale.weighings.last {
                let recent = Array(scale.weighings.suffix(60))
                let shown = picked.flatMap { date in recent.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) } } ?? last
                Section {
                    hero(shown)
                    if recent.count > 1 {
                        WeightTrend(weighings: recent, shown: shown.date, picked: $picked)
                            .listRowInsets(EdgeInsets())
                    }
                    if let composition = shown.composition {
                        HStack(alignment: .top) {
                            part("Body fat", percent(composition.fatPercent))
                            part("Muscle", percent(composition.musclePercent))
                            part("Water", percent(composition.waterPercent))
                            part("Visceral fat", composition.visceralFat.formatted())
                        }
                    } else if height <= 0 {
                        Text("Add your height below to get body fat, muscle and water from the next weighing.")
                            .foregroundStyle(Color.partial)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                Section("Weighings") {
                    ForEach(recent.reversed(), id: \.date) { weighing in
                        LabeledContent {
                            Text(weighing.weightKg.kilograms).font(.figure(.title3)).foregroundStyle(Color.primary)
                        } label: {
                            Text(weighing.date, format: .dateTime.day().month().hour().minute())
                        }
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) { scale.delete(weighing) }
                        }
                    }
                }
                .listRowBackground(Color.clear)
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
            .listRowBackground(Color.clear)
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
            .listRowBackground(Color.clear)
        }
        .listStyle(.grouped)
        .scrollContentBackground(.hidden)
        .screen(.body)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Body")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(trigger: picked) { _, new in new == nil ? nil : .selection }
        .task(id: scale.isOn) { await scale.askHealth() }
    }

    private func hero(_ weighing: Weighing) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(weighing.date, format: .dateTime.day().month().hour().minute())
                .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(weighing.weightKg, format: .number.precision(.fractionLength(1)))
                    .font(.poster(110)).contentTransition(.numericText())
                Text(verbatim: "kg").font(.poster(34))
            }
            .foregroundStyle(Color.body)
            .lineLimit(1).minimumScaleFactor(0.6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Weight"))
            .accessibilityValue(Text(verbatim: weighing.weightKg.kilograms))
            if let change = scale.weighings.change() {
                HStack(spacing: 6) {
                    Text(verbatim: signedKilograms(change)).font(.figure(.title2))
                    Text("Last 30 days").foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func part(_ name: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value).font(.figure(.title2)).contentTransition(.numericText())
            Text(name).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The weighings as a filled line, edge to edge; a finger on it picks one.
private struct WeightTrend: View {
    let weighings: [Weighing]
    let shown: Date
    @Binding var picked: Date?

    var body: some View {
        let weights = weighings.map(\.weightKg)
        let low = (weights.min() ?? 0) - 0.5, high = (weights.max() ?? 0) + 0.3
        Chart {
            ForEach(weighings, id: \.date) { weighing in
                AreaMark(x: .value("Time", weighing.date), yStart: .value("Weight", low), yEnd: .value("Weight", weighing.weightKg))
                    .foregroundStyle(Subject.body.fill)
                LineMark(x: .value("Time", weighing.date), y: .value("Weight", weighing.weightKg))
                    .foregroundStyle(Subject.body.color)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineJoin: .round))
                if weighing.date == shown {
                    PointMark(x: .value("Time", weighing.date), y: .value("Weight", weighing.weightKg))
                        .foregroundStyle(Color.plate)
                }
            }
        }
        .chartXScale(domain: (weighings.first?.date ?? .now)...(weighings.last?.date ?? .now))
        .chartYScale(domain: low...high)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartXSelection(value: $picked)
        .frame(height: 170)
        .accessibilityHidden(true)
    }
}

private func percent(_ value: Double) -> String {
    (value / 100).formatted(.percent.precision(.fractionLength(1)))
}
