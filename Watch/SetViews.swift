import Core
import SwiftUI

/// The watch's buttons: chalk for the one thing to do now, dark for the rest.
struct PlateButtonStyle: ButtonStyle {
    var isPrimary = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(isPrimary ? Color.onPlate : .primary)
            .background(isPrimary ? Color.plate : .raised, in: .capsule)
            .contentShape(.capsule)
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
    }
}

/// Kilo beside something said large.
struct KiloSays: View {
    let text: LocalizedStringKey
    let mood: Mascot.Mood
    var color = Color.primary

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                words.lineLimit(1)
                Spacer(minLength: 0)
                Mascot(mood: mood).frame(width: 46)
            }
            VStack(alignment: .leading, spacing: 6) {
                Mascot(mood: mood).frame(width: 58)
                words.lineLimit(2).minimumScaleFactor(0.7)
            }
        }
    }

    private var words: some View { Text(text).font(.poster(28)).foregroundStyle(color) }
}

/// Which set it is, in two lines. Only the name while counting, to leave the screen to the count and the curve.
struct SetHeader: View {
    let exercise: String
    let number: Int
    let count: Int
    let reps: Int?
    let weightKg: Double?
    var isCounting = false

    var body: some View {
        Text(exercise).font(isCounting ? .footnote.weight(.semibold) : .poster(21)).lineLimit(isCounting ? 1 : 2).minimumScaleFactor(0.8)
        if !isCounting {
            Text("Set \(number) of \(count)").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                if let weightKg { Text(weightKg.kilograms) }
                if let reps { Text("\(reps) reps").foregroundStyle(weightKg == nil ? .primary : .secondary) }
            }
            .font(.figure(.title3)).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

/// Whether to start, wait or go on, readable at a glance: orange waits, violet goes. Kilo is the bar: he goes up with every rep.
struct LiftingStatus: View {
    /// nil until the set starts.
    let reps: Int?
    let target: Int?
    @Environment(LiveCounter.self) private var counter
    @Environment(Sensors.self) private var sensors
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let reps {
            HStack(alignment: .bottom, spacing: 8) {
                // Room for two digits from the start, so the tenth rep moves nothing.
                Dots(String(reps), size: 7.5)
                    .accessibilityHidden(true)
                    .overlay {
                        Color.clear.accessibilityElement()
                            .accessibilityLabel(Text("\(reps) reps"))
                            .accessibilityAddTraits(.isStaticText)
                            .accessibilityIdentifier("live-reps")
                    }
                if let target { Text("of \(target)").font(.figure(.title3)).foregroundStyle(.secondary).fixedSize() }
                Spacer(minLength: 0)
                Mascot(mood: reps >= target ?? .max ? .happy : .pushing)
                    .frame(width: 54)
                    .phaseAnimator([0.0, -12, 0], trigger: reps) { kilo, height in
                        kilo.offset(y: reduceMotion || Moving.isFrozen ? 0 : height)
                    } animation: { _ in .easeOut(duration: 0.18) }
            }
            if let movement = counter.movement { MovementChart(movement: movement, isLive: true) }
        } else if counter.phase != .off {
            // The watch also vibrates at this moment.
            KiloSays(text: "Go!", mood: .normal, color: .done)
            Text("Kilo counts by itself").font(.footnote).foregroundStyle(.secondary)
        } else if sensors.warning == nil {
            KiloSays(text: "Wait…", mood: .waiting, color: .partial)
        }
    }
}

/// The rest running out: the time in points, and Kilo asleep on a bar that he crosses until it is time.
struct RestTime: View {
    let end: Date
    @State private var total = 1.0

    var body: some View {
        // Ticks on whole seconds of the rest.
        TimelineView(.periodic(from: end.addingTimeInterval(-3600), by: 1)) { context in
            let left = max(0, end.timeIntervalSince(context.date))
            VStack(alignment: .leading, spacing: 6) {
                Text("Rest").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Dots(clock(left), size: 6)
                track(done: 1 - min(1, left / total), isWaking: left <= 10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: end, initial: true) { total = max(1, end.timeIntervalSinceNow) }
    }

    private func track(done: Double, isWaking: Bool) -> some View {
        GeometryReader { space in
            let kilo = 44.0, x = (space.size.width - kilo) * done
            Capsule().fill(Color.raised).frame(height: 6).frame(maxHeight: .infinity, alignment: .bottom)
            Capsule().fill(Color.done).frame(width: x + kilo / 2, height: 6).frame(maxHeight: .infinity, alignment: .bottom)
            Mascot(mood: isWaking ? .surprised : .sleepy).frame(width: kilo).offset(x: x)
        }
        .frame(height: 44 / Mascot.ratio + 5)
        .animation(Moving.isFrozen ? nil : .linear(duration: 1), value: done)
        .accessibilityHidden(true)
    }
}

/// "+2 reps since last time".
struct ChangeNote: View {
    let change: SetChange

    var body: some View {
        Group {
            if change == .same { Text(verbatim: change.text) } else { Text("\(change.text) since last time") }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(change.isBetter ? Color.done : .primary)
        .lineLimit(1).minimumScaleFactor(0.7)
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

/// Only needed when Kilo missed the set or its end.
struct FinishSetButton: View {
    let isCounting: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { if isCounting { Text("End set") } else { Text("Mark as done") } }
            .accessibilityIdentifier("finish-set")
            .buttonStyle(PlateButtonStyle(isPrimary: true))
            .padding(.top, 4)
    }
}
