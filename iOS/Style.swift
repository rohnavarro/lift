import Core
import SwiftUI

extension EnvironmentValues {
    /// How hard Kilo pushes right now: the color of the silk on Home and of the light behind the screens of no subject.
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

    /// Behind every screen: paper, with a breath of its subject's color at the top, or of Kilo's mood without one.
    func screen(_ subject: Subject? = nil) -> some View { background { Backdrop(subject: subject).ignoresSafeArea() } }
}

struct Backdrop: View {
    var subject: Subject?
    @Environment(\.heat) private var heat

    var body: some View {
        Color.screen.overlay(alignment: .top) {
            LinearGradient(
                colors: [(subject?.fill ?? heat.color).opacity(0.16), .clear], startPoint: .top, endPoint: .bottom
            )
            .frame(height: 260)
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

    /// Dark, middle and light of the silk behind his word.
    var silk: [Int] {
        switch self {
        case .calm: [0x1A2FC4, 0x2747F5, 0x8FB0FF]
        case .warm: [0xB84A00, 0xF0790F, 0xFFC078]
        case .hot: [0xA80D1C, 0xEC2430, 0xFF8F5E]
        case .done: [0x4A1BB8, 0x7A3FF2, 0xC7A6FF]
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
    var barColor = Color.done

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(sizes.enumerated()), id: \.offset) { _, size in
                RoundedRectangle(cornerRadius: 2)
                    .fill(size < short ? Color.partial : barColor)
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

/// The exercise, large.
struct ExerciseHero: View {
    let exercise: String
    /// Where the user is in the rep, while a set is counted. nil moves by itself.
    var isFar: Bool?

    var body: some View {
        // Marble comes on its own black, so it is a picture with corners; the drawings stand on the paper.
        FigureView(exercise, size: .large, isFar: isFar)
            .clipShape(.rect(cornerRadius: 28))
            .frame(maxWidth: .infinity)
            .frame(height: 220)
    }
}

/// Small picture of an exercise for a list. Nothing for those without one.
struct FigureThumbnail: View {
    let exercise: String

    var body: some View {
        if FigureView.has(exercise) {
            FigureView(exercise, size: .small, moves: false).frame(width: 72, height: 54).background(Color.screen).clipShape(.rect(cornerRadius: 16))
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
