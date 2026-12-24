import SwiftUI

/// The Kilo palette: near-black, flat blocks in the color of their subject, and a sky with the color of Kilo's mood. Every color in the app comes from here: change a hex to restyle the app.
enum Palette {
    static let screen = 0x07050A
    static let card = 0x17131F
    static let raised = 0x2A2434
    static let chalk = 0xF6F4F0
    static let accent = 0x8B5CF6
    static let onAccent = 0xFFFFFF
    static let accentRow = 0x2A1A5E
    static let partial = 0xFF9F43
    static let record = 0xFFC145
    static let calm = 0x2747F5
    static let warm = 0xE8730C
    static let hot = 0xE3202B
    static let won = 0x7A3FF2
    static let sky = 0x6FB0FF
    static let food = 0x4ADE80
    static let body = 0xFF7AB0
}

extension Color {
    init(hex: Int) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// Behind every screen.
    static let screen = Color(hex: Palette.screen)
    static let card = Color(hex: Palette.card)
    static let raised = Color(hex: Palette.raised)
    /// Chalk: primary buttons and highlighted cards (the mascot's white).
    static let plate = Color(hex: Palette.chalk)
    static let onPlate = Color(hex: Palette.screen)
    /// The brand color, only for what got done: a set, a rep, a day.
    static let done = Color(hex: Palette.accent)
    static let onDone = Color(hex: Palette.onAccent)
    static let doneRow = Color(hex: Palette.accentRow)
    /// Only alerts: a rep cut short, a missed day, a short night, a reading off its usual.
    static let partial = Color(hex: Palette.partial)
    /// A personal record, and nothing else.
    static let record = Color(hex: Palette.record)
    /// The app's tint, what can be tapped, and sleep.
    static let sky = Color(hex: Palette.sky)
    /// One color per subject, on icons and small marks: training is `done`, sleep is `sky`.
    static let food = Color(hex: Palette.food)
    static let body = Color(hex: Palette.body)
}

/// What a block or a screen is about. Its block is flat `deep`; what is drawn on it is `fill`, and today or the latest is `color`.
enum Subject {
    case training, food, sleep, body

    var deep: Color {
        switch self {
        case .training: Color(hex: 0x1F1147)
        case .food: Color(hex: 0x0A3A20)
        case .sleep: Color(hex: 0x0C2A66)
        case .body: Color(hex: 0x4A1033)
        }
    }

    var fill: Color {
        switch self {
        case .training: Color(hex: 0x5B34C9)
        case .food: Color(hex: 0x1F9A50)
        case .sleep: Color(hex: 0x2C5BAE)
        case .body: Color(hex: 0x93386B)
        }
    }

    var color: Color {
        switch self {
        case .training: .done
        case .food: .food
        case .sleep: .sky
        case .body: .body
        }
    }
}
