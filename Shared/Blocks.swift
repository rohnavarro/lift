import SwiftUI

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
    /// Letters, bars and buttons as they are on silk.
    func onSilk() -> some View { foregroundStyle(.white).environment(\.colorScheme, .dark) }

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

/// "24:10", or "1:24:10" after an hour.
func clock(_ seconds: TimeInterval) -> String {
    let duration = Duration.seconds(max(0, seconds.rounded()))
    return duration.formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
}
