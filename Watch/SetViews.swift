import Core
import SwiftUI

/// Which set it is, in two lines.
struct SetHeader: View {
    let exercise: String
    let number: Int
    let count: Int
    let reps: Int?
    let weightKg: Double?

    var body: some View {
        Text(exercise).font(.headline).multilineTextAlignment(.center).lineLimit(2)
        HStack {
            Text("Set \(number) of \(count)")
            if let weightKg { Text(weightKg.kilograms) }
            if let reps { Text("\(reps) reps") }
        }
        .font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
    }
}

/// Whether to start, wait or go on, readable at a glance: yellow waits, green goes.
struct LiftingStatus: View {
    /// nil until the set starts.
    let reps: Int?
    /// The watch also vibrates when it becomes true.
    let isListening: Bool
    @Environment(Sensors.self) private var sensors

    var body: some View {
        if let reps {
            Text(String(reps)).font(.system(size: 64, weight: .bold).width(.condensed)).contentTransition(.numericText())
                .accessibilityLabel(Text("\(reps) reps"))
            Text("Counting your reps").font(.footnote.bold()).foregroundStyle(.green)
        } else if isListening {
            Text("Go!").font(.system(size: 40, weight: .bold)).foregroundStyle(.green)
            Text("Lift counts by itself").font(.footnote)
        } else if sensors.warning == nil {
            Text("Wait…").font(.title2.bold()).foregroundStyle(.yellow)
        }
    }
}

/// Only needed when Lift missed the set or its end.
struct FinishSetButton: View {
    let isCounting: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { if isCounting { Text("End set") } else { Text("Mark as done") } }
            .accessibilityIdentifier("finish-set")
            .padding(.top, 4)
    }
}
