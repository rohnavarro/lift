import Core
import SwiftUI

extension EnvironmentValues {
    /// How hard Kilo pushes right now: the color of the sky on Home and of the light behind the screens of no subject.
    @Entry var heat = Heat.calm
}

extension Font {
    /// The one number, or name, that rules a screen or a block: tall and narrow, like a poster. One per block.
    static func poster(_ size: CGFloat) -> Font { .system(size: size, weight: .black).width(.compressed).monospacedDigit() }

    /// The other numbers: the same letter, at the size of the text around them.
    static func figure(_ style: Font.TextStyle) -> Font { .system(style, weight: .heavy).width(.condensed).monospacedDigit() }

    /// Numbers are read from a distance, in the middle of a set.
    static func number(_ style: Font.TextStyle) -> Font { figure(style) }

    /// What Kilo says, outside the chat.
    static func kilo(_ style: Font.TextStyle) -> Font { .system(style, design: .rounded, weight: .semibold) }
}

extension View {
    func card() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading).surface()
    }

    /// The flat block things sit on. No gradient and no hairline: what sets a block apart is its color.
    func surface(_ color: Color = .card, cornerRadius: CGFloat = 28) -> some View {
        background(color, in: .rect(cornerRadius: cornerRadius))
    }

    /// Behind every screen: near-black, lit from the top in the color of its subject, or of Kilo's mood without one.
    func screen(_ subject: Subject? = nil) -> some View { background { Backdrop(subject: subject).ignoresSafeArea() } }
}

struct Backdrop: View {
    var subject: Subject?
    @Environment(\.heat) private var heat

    var body: some View {
        Color.screen.overlay(alignment: .top) {
            LinearGradient(
                colors: [subject?.fill.opacity(0.85) ?? heat.color.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom
            )
            .frame(height: subject == nil ? 260 : 420)
        }
        .animation(.easeInOut(duration: 0.8), value: heat)
    }
}

extension Heat {
    var color: Color {
        switch self {
        case .calm: Color(hex: Palette.calm)
        case .warm: Color(hex: Palette.warm)
        case .hot: Color(hex: Palette.hot)
        case .done: Color(hex: Palette.won)
        }
    }

    /// A second light in the sky, so it is never one flat color.
    fileprivate var glow: Color {
        switch self {
        case .calm: Color(hex: 0x7E9BFF)
        case .warm: Color(hex: 0xFFC44D)
        case .hot: Color(hex: 0xFF8A3D)
        case .done: Color(hex: 0xE07BFF)
        }
    }

    var face: Mascot.Mood {
        switch self {
        case .calm: .normal
        case .warm: .waiting
        case .hot: .angry
        case .done: .happy
        }
    }
}

/// Kilo's mood as weather: it drifts slowly, and changes color as the day goes by without a workout.
struct Sky: View {
    let heat: Heat
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Still in UI tests, like Mascot.
        let still = scenePhase != .active || reduceMotion || Moving.isFrozen
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: still)) { timeline in
            let t = still ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 24 * .pi)
            let x = Float(0.5 + 0.22 * sin(t / 4)), y = Float(0.42 + 0.12 * cos(t / 3))
            MeshGradient(
                width: 3, height: 3,
                points: [[0, 0], [0.5, 0], [1, 0], [0, 0.45], [x, y], [1, 0.4], [0, 1], [0.5, 1], [1, 1]],
                // The top row is one color, so what sits above the sky can continue it.
                colors: [
                    heat.color, heat.color, heat.color,
                    heat.glow, heat.color, heat.color.mix(with: .screen, by: 0.25),
                    .screen, .screen, .screen,
                ])
        }
        .animation(.easeInOut(duration: 1.2), value: heat)
        .accessibilityHidden(true)
    }
}

/// Kilo's round picture, as in any chat: the color and the eyes say how he is.
struct KiloAvatar: View {
    let heat: Heat
    var size = 28.0

    var body: some View {
        Mascot(mood: heat.face, animated: false)
            .frame(width: size * 0.74)
            .frame(width: size, height: size)
            .background(heat.color, in: .circle)
            .accessibilityHidden(true)
    }
}

/// Monday to Sunday, a dot each.
struct WeekDots: View {
    let states: [(day: String, state: DayState)]
    let today: String
    var size = 22.0
    /// Something is over the screen: today's pop waits for it to go.
    var isCovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let won = !isCovered && states.contains { $0.day == today && $0.state == .trained }
        let still = reduceMotion || Moving.isFrozen
        HStack(spacing: size * 0.28) {
            ForEach(states, id: \.day) { day, state in
                Text(Days.noon(day), format: .dateTime.weekday(.narrow))
                    .font(.system(size: size * 0.45, weight: .bold))
                    .foregroundStyle(state == .trained ? Color.onDone : day == today ? .onPlate : state == .missed || state == .penalty ? .partial : .white.opacity(0.6))
                    .frame(width: size, height: size)
                    .background(state == .trained ? Color.done : day == today ? .plate : state == .rest ? .white.opacity(0.1) : .clear, in: .circle)
                    .overlay {
                        if state != .trained, state != .rest, day != today {
                            Circle().strokeBorder(state == .planned ? Color.white.opacity(0.3) : .partial.opacity(0.7), lineWidth: 1.5)
                        }
                    }
                    .keyframeAnimator(initialValue: 1.0, trigger: day == today && won && !still) { dot, scale in
                        dot.scaleEffect(scale)
                    } keyframes: { _ in
                        CubicKeyframe(day == today && won && !still ? 0.5 : 1, duration: 0.1)
                        SpringKeyframe(day == today && won && !still ? 1.45 : 1, duration: 0.2)
                        SpringKeyframe(1, duration: 0.4)
                    }
            }
        }
        .accessibilityHidden(true)
    }
}

struct PillButtonStyle: ButtonStyle {
    var isPrimary = false
    var fills = false
    @Environment(\.isEnabled) var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, fills ? 12 : 18)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: fills ? 52 : 44)
            .foregroundStyle(isPrimary ? Color.onPlate : .primary)
            .background(isPrimary ? Color.plate : .raised, in: .capsule)
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
    }
}

/// A deletion that can still be taken back.
struct Undo: Identifiable {
    let id = UUID()
    let restore: () -> Void
}

extension View {
    /// Offers to take the last deletion back, for a few seconds.
    func undoBar(_ undo: Binding<Undo?>) -> some View {
        safeAreaInset(edge: .bottom) {
            if let pending = undo.wrappedValue {
                HStack {
                    Text("Deleted")
                    Spacer()
                    Button("Undo") {
                        pending.restore()
                        undo.wrappedValue = nil
                    }
                    .buttonStyle(PillButtonStyle())
                }
                .padding(.leading, 20).padding(6)
                .background(Color.card, in: .capsule)
                .padding(.horizontal).padding(.bottom, 8)
                .task(id: pending.id) {
                    try? await Task.sleep(for: .seconds(6))
                    if !Task.isCancelled { undo.wrappedValue = nil }
                }
            }
        }
    }
}

struct Stat: View {
    let title: LocalizedStringKey
    let value: Text
    var font = Font.number(.title3)
    var color = Color.primary
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Large text was asked for: wrap rather than shrink it.
        let large = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote).foregroundStyle(.secondary)
            value.font(font).foregroundStyle(color).lineLimit(large ? nil : 1).minimumScaleFactor(large ? 1 : 0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Stats side by side; two to a row at accessibility text sizes, where more don't fit.
struct Stats<Content: View>: View {
    var alignment = VerticalAlignment.center
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .top), count: 2), spacing: 12) { content }
        } else {
            HStack(alignment: alignment) { content }
        }
    }
}

/// One bar per rep, as tall as the movement was. A rep cut short is lower and orange.
struct RepBars: View {
    let sizes: [Double]
    let short: Double

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(sizes.enumerated()), id: \.offset) { _, size in
                RoundedRectangle(cornerRadius: 2)
                    .fill(size < short ? Color.partial : .done)
                    .frame(maxWidth: 18)
                    .frame(height: 14 * min(max(size, 0.2), 1.1))
            }
        }
        .frame(height: 16, alignment: .bottom)
        .accessibilityElement()
        .accessibilityLabel(Text("\(sizes.filter { $0 < short }.count) incomplete reps"))
    }
}

/// How complete each rep was, compared to the longest the user goes, out and back. Nothing when that can't be measured.
struct RepQuality: View {
    let reps: Int
    let ranges: [RepRange]?
    /// The user's full movement, if known.
    let full: RepRange?

    var body: some View {
        if let ranges = ranges.flatMap({ RepRange.fitted($0, to: reps) }), let full {
            let shares = ranges.map { $0.share(of: full) }
            VStack(alignment: .leading, spacing: 4) {
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
                    GridRow {
                        Text("Out")
                        RepBars(sizes: shares.map(\.out), short: RepRange.short)
                    }
                    GridRow {
                        Text("Back")
                        RepBars(sizes: shares.compactMap(\.back), short: RepRange.short)
                    }
                }
                ForEach(Array(shares.enumerated()), id: \.offset) { index, share in
                    if share.out < RepRange.short { Text("Rep \(String(index + 1)) went only \(percent(share.out))") }
                    if let back = share.back, back < RepRange.short { Text("Rep \(String(index + 1)) came back only \(percent(back))") }
                }
            }
            .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func percent(_ share: Double) -> String { share.formatted(.percent.precision(.fractionLength(0))) }
}

/// The exercise, large, fading into the screen on every side.
struct ExerciseHero: View {
    let images: [String]
    /// Where the user is in the rep, while a set is counted. nil moves by itself.
    var isFar: Bool?

    var body: some View {
        FigureView(images: images, size: .large, isFar: isFar)
            .frame(maxWidth: .infinity)
            .frame(height: 220)
            .mask(LinearGradient(
                stops: [.init(color: .clear, location: 0.1), .init(color: .black, location: 0.25),
                        .init(color: .black, location: 0.75), .init(color: .clear, location: 0.9)],
                startPoint: .leading, endPoint: .trailing))
            .background(LinearGradient(stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
    }
}

/// Small picture of an exercise for a list. Nothing for those without one.
struct FigureThumbnail: View {
    let exercise: String

    var body: some View {
        let images = ExerciseFigures.images(for: exercise)
        if !images.isEmpty {
            FigureView(images: images, size: .small, moves: false).frame(width: 64, height: 48).clipShape(.rect(cornerRadius: 10))
        }
    }
}

/// Swiping the row to the left uncovers a button that removes it, as in a list, which the cards are not.
struct SwipeToRemove<Row: View>: View {
    let label: Text
    let remove: () -> Void
    @ViewBuilder let row: Row

    var body: some View {
        ScrollView(.horizontal) {
            row
                .containerRelativeFrame(.horizontal)
                .padding(.trailing, SwipeStop.width)
                .overlay(alignment: .trailing) {
                    Button(role: .destructive, action: remove) {
                        Image(systemName: "trash").font(.headline).foregroundStyle(.white)
                            .frame(width: SwipeStop.width).frame(maxHeight: .infinity)
                            .background(.red)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label)
                }
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(SwipeStop())
    }
}

/// Rests either closed or with the whole button showing.
private struct SwipeStop: ScrollTargetBehavior {
    static let width: CGFloat = 76

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        target.rect.origin.x = target.rect.origin.x > Self.width / 2 ? Self.width : 0
    }
}

extension TimeInterval {
    /// "1h 5m".
    var hoursAndMinutes: String { Duration.seconds(self).formatted(.units(allowed: [.hours, .minutes], width: .narrow)) }
}

/// "24:10", or "1:24:10" after an hour.
func clock(_ seconds: TimeInterval) -> String {
    let duration = Duration.seconds(max(0, seconds.rounded()))
    return duration.formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
}
