import SwiftUI

/// The Kilo palette: near-black, one blue light, violet for what got done, orange only for alerts. Every color in the app comes from here: change a hex to restyle the app.
enum Palette {
    static let screen = 0x050406
    static let card = 0x17151A
    static let raised = 0x29262D
    static let chalk = 0xF6F4F0
    static let accent = 0x8B5CF6
    static let onAccent = 0xFFFFFF
    static let accentRow = 0x221A3D
    static let partial = 0xFF9F43
    static let light = 0x1F6BFF
    static let sky = 0x6FB0FF
    static let food = 0x4ADE80
    static let body = 0xFF7AB0
    /// Neutral near-black of the lock screen card and the wide widget, top to bottom.
    static let slate = 0x1E1C21
    static let slateDeep = 0x151317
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
    /// The light behind every screen until the day is done.
    static let light = Color(hex: Palette.light)
    /// The app's tint, what can be tapped, and sleep.
    static let sky = Color(hex: Palette.sky)
    /// One color per subject, on icons and small marks: training is `done`, sleep is `sky`.
    static let food = Color(hex: Palette.food)
    static let body = Color(hex: Palette.body)
    static let slate = Color(hex: Palette.slate)
    static let slateDeep = Color(hex: Palette.slateDeep)
}
