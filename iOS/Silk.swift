import SwiftUI

/// Silk: three inks folding into each other, slowly. The ground of what is alive, where letters are chalk.
struct Silk: View {
    /// Dark, middle and light, as hex.
    let inks: [Int]
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isOnScreen = false

    var body: some View {
        let still = reduceMotion || Moving.isFrozen
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: still || !isOnScreen || scenePhase != .active)) { timeline in
            let time = still ? 40 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000)
            if let image = Self.weave(inks, at: time) {
                Image(decorative: image, scale: 1).resizable().interpolation(.high)
            }
        }
        // Another mood is another silk, and it comes through the old one.
        .id(inks)
        .transition(.opacity)
        .onAppear { isOnScreen = true }
        .onDisappear { isOnScreen = false }
        .accessibilityHidden(true)
    }

    private static let width = 36, height = 48

    /// So few points that they cost nothing; drawn large, the screen smooths them into cloth.
    private static func weave(_ inks: [Int], at time: Double) -> CGImage? {
        let colors = inks.map { ink in [16, 8, 0].map { Double((ink >> $0) & 0xFF) } }
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for row in 0..<height {
            for column in 0..<width {
                let u = Double(column) / Double(width), v = Double(row) / Double(height)
                let bend = sin(u * 2.2 + time * 0.23 + sin(v * 2.7 - time * 0.17) * 1.4)
                let fold = (sin((u * 1.6 - v * 2.3) * 1.9 + bend * 1.7 + time * 0.29) + 1) / 2
                let light = fold * fold * (3 - 2 * fold)
                let low = light < 0.55
                let part = low ? light / 0.55 : (light - 0.55) / 0.45 * 0.8
                for channel in 0..<3 {
                    let from = colors[low ? 0 : 1][channel], to = colors[low ? 1 : 2][channel]
                    bytes[(row * width + column) * 4 + channel] = UInt8(from + (to - from) * part)
                }
            }
        }
        guard let data = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data, decode: nil,
            shouldInterpolate: true, intent: .defaultIntent)
    }
}

extension View {
    /// Letters, bars and buttons as they are on silk.
    func onSilk() -> some View { foregroundStyle(.white).environment(\.colorScheme, .dark) }

    /// A card of paper on silk.
    func onPaper() -> some View { foregroundStyle(Color.ink).environment(\.colorScheme, .light) }

    /// The top of a screen: silk from above the clock down to the end of this view. `inset` is the padding of the scroll around it.
    func silkTop(_ inks: [Int], inset: Double = 0) -> some View {
        onSilk().background {
            Silk(inks: inks)
                .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 44, bottomTrailingRadius: 44))
                // Enough for the pull.
                .padding(.top, -500).padding(.horizontal, -inset)
        }
    }

    /// A block of its subject, still: it is only the top of a screen that moves.
    func block(_ subject: Subject, cornerRadius: CGFloat = 32) -> some View {
        let inks = subject.silk.map { Color(hex: $0) }
        return onSilk()
            .background {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(LinearGradient(
                        stops: [.init(color: inks[0], location: 0), .init(color: inks[1], location: 0.6), .init(color: inks[2], location: 1)],
                        startPoint: UnitPoint(x: 0.4, y: 0), endPoint: UnitPoint(x: 0.6, y: 1))
                        .shadow(.inner(color: .white.opacity(0.22), radius: 8)))
            }
            .clipShape(.rect(cornerRadius: cornerRadius))
            .contentShape(.rect(cornerRadius: cornerRadius))
    }
}

/// The bar over a silk top is chalk while the silk is under it, and ink once the paper is.
struct SilkBar: ViewModifier {
    /// Points of scroll until the silk is gone.
    let height: Double
    @Binding var isOnPaper: Bool

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > height } action: { isOnPaper = $1 }
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .toolbarColorScheme(isOnPaper ? .light : .dark, for: .navigationBar)
    }
}
