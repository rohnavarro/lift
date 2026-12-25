import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The Kilo palette: warm paper with ink on it, and blocks of silk in the color of their subject, where the letters are chalk.
/// Every color in the app comes from here: change a hex to restyle the app.
/// The first of each pair is on paper, the second on silk, on the watch and in the widgets.
enum Palette {
    static let screen = (0xEFEDE8, 0x07050A)
    static let card = (0xFBFAF7, 0x17131F)
    static let raised = (0xE2DFD8, 0x2A2434)
    static let ink = 0x0B0A0D
    static let paper = 0xF6F4F0
    static let accent = (0x7A3FF2, 0x8B5CF6)
    static let onAccent = 0xFFFFFF
    static let accentRow = (0xE4DAFB, 0x2A1A5E)
    static let partial = (0xB85409, 0xFF9F43)
    static let record = 0xFFC145
    static let calm = 0x2747F5
    static let warm = 0xE8730C
    static let hot = 0xE3202B
    static let won = 0x7A3FF2
    static let sky = (0x1F5BD6, 0x6FB0FF)
    static let food = (0x14783A, 0x4ADE80)
    static let body = (0xB02F6C, 0xFF7AB0)
}

extension Color {
    init(hex: Int) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// Follows the color scheme of where it is drawn, so a block of silk only has to say it is dark.
    init(_ pair: (paper: Int, silk: Int)) {
        #if os(watchOS)
        self.init(hex: pair.silk)
        #else
        if Self.isExtension {
            self.init(hex: pair.silk)
        } else {
            self.init(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? pair.silk : pair.paper)) })
        }
        #endif
    }

    /// The widgets, the island and the shield are always dark.
    private static let isExtension = Bundle.main.bundlePath.hasSuffix(".appex")

    /// Behind every screen.
    static let screen = Color(Palette.screen)
    static let card = Color(Palette.card)
    static let raised = Color(Palette.raised)
    /// The same on paper and on silk: Kilo's body, and his eyes.
    static let ink = Color(hex: Palette.ink)
    static let paper = Color(hex: Palette.paper)
    /// Primary buttons and highlighted cards: ink on paper, chalk on silk.
    static let plate = Color((Palette.ink, Palette.paper))
    static let onPlate = Color((Palette.paper, Palette.ink))
    /// The brand color, only for what got done: a set, a rep, a day.
    static let done = Color(Palette.accent)
    static let onDone = Color(hex: Palette.onAccent)
    static let doneRow = Color(Palette.accentRow)
    /// Only alerts: a rep cut short, a missed day, a short night, a reading off its usual.
    static let partial = Color(Palette.partial)
    /// A personal record, and nothing else. What is written on it is ink.
    static let record = Color(hex: Palette.record)
    /// The app's tint, what can be tapped, and sleep.
    static let sky = Color(Palette.sky)
    /// One color per subject, on icons and small marks: training is `done`, sleep is `sky`.
    static let food = Color(Palette.food)
    static let body = Color(Palette.body)
}

/// What a block or a screen is about. Its block is a silk of `silk`; `deep` and `fill` are for what is flat, and today or the latest is `color`.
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

    /// Dark, middle and light of its silk.
    var silk: [Int] {
        switch self {
        case .training: [0x22104F, 0x5A30CC, 0xA582FF]
        case .food: [0x0B4A28, 0x1C8A48, 0x8FDC84]
        case .sleep: [0x0B1A4A, 0x234A9F, 0x86B6F2]
        case .body: [0x58123C, 0xA1386F, 0xF291B5]
        }
    }
}
