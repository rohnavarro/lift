import Core
import SwiftUI

/// Which set it is, in two lines. Only the name while counting, to leave the screen to the count and the curve.
struct SetHeader: View {
    let exercise: String
    let number: Int
    let count: Int
    let reps: Int?
    let weightKg: Double?
    var isCounting = false

    var body: some View {
        Text(exercise).font(isCounting ? .footnote : .headline).lineLimit(isCounting ? 1 : 2)
        if !isCounting {
            HStack {
                Text("Set \(number) of \(count)")
                if let weightKg { Text(weightKg.kilograms) }
                if let reps { Text("\(reps) reps") }
            }
            .font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

/// Whether to start, wait or go on, readable at a glance: yellow waits, green goes.
struct LiftingStatus: View {
    /// nil until the set starts.
    let reps: Int?
    let target: Int?
    @Environment(LiveCounter.self) private var counter
    @Environment(Sensors.self) private var sensors

    var body: some View {
        if let reps {
            HStack(alignment: .firstTextBaseline) {
                Text(String(reps)).font(.system(size: 52, weight: .bold, design: .rounded)).contentTransition(.numericText())
                    .accessibilityLabel(Text("\(reps) reps"))
                    .accessibilityIdentifier("live-reps")
                if let target { Text("of \(target)").font(.title3).foregroundStyle(.secondary) }
            }
            if let movement = counter.movement { MovementChart(movement: movement, isLive: true) }
        } else if counter.phase != .off {
            // The watch also vibrates at this moment.
            Text("Go!").font(.system(size: 44, weight: .bold, design: .rounded)).foregroundStyle(Color.done)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text("Kilo counts by itself").font(.footnote).foregroundStyle(.secondary)
        } else if sensors.warning == nil {
            Text("Wait…").font(.system(.title, design: .rounded).bold()).foregroundStyle(Color.partial)
        }
    }
}

/// The rest running out, as a ring.
struct RestRing: View {
    let end: Date
    /// The set just done, beside the one of the last time.
    var change: SetChange?
    @State private var total = 1.0

    var body: some View {
        HStack(spacing: 12) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = max(0, end.timeIntervalSince(context.date))
                ZStack {
                    Circle().stroke(Color.sky.opacity(0.2), lineWidth: 8)
                    Circle().trim(from: 0, to: min(1, left / total))
                        .stroke(Color.sky, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: left)
                }
            }
            .overlay {
                Text(timerInterval: Date()...max(Date(), end))
                    .font(.system(.title3, design: .rounded).bold().monospacedDigit())
                    .multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.horizontal, 10)
            }
            .frame(width: 76, height: 76)
            VStack(alignment: .leading, spacing: 2) {
                Text("Rest").font(.system(.headline, design: .rounded)).foregroundStyle(Color.sky)
                    .lineLimit(1).minimumScaleFactor(0.6)
                if let change { ChangeNote(change: change) }
            }
        }
        .padding(4)
        .onChange(of: end, initial: true) { total = max(1, end.timeIntervalSinceNow) }
    }
}

/// "+2 reps, since last time".
struct ChangeNote: View {
    let change: SetChange

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: change.text).font(.system(.headline, design: .rounded))
                .foregroundStyle(change.isBetter ? Color.done : .primary)
            if change != .same { Text("Since last time").font(.caption2).foregroundStyle(.secondary) }
        }
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
    }
}

/// The exercise after the rest. Nothing for those without a picture.
struct NextFigure: View {
    let exercise: String?

    var body: some View {
        let images = exercise.map(ExerciseFigures.images(for:)) ?? []
        if !images.isEmpty {
            FigureView(images: images, size: .small).frame(maxWidth: .infinity).clipShape(.rect(cornerRadius: 14))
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
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
    }
}
