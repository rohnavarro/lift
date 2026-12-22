import SwiftUI

/// The Kilo palette ("Violeta", docs/brand/paletas.html). Every color in the app comes from here: change a hex to restyle the app.
enum Palette {
    static let screen = 0x0F0C16
    static let card = 0x1B1726
    static let raised = 0x2A2439
    static let chalk = 0xF6F4F0
    static let accent = 0x8B5CF6
    static let onAccent = 0xFFFFFF
    static let accentRow = 0x221A3D
    static let partial = 0xFF9F43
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
    /// A rep cut short, a warning, a rest.
    static let partial = Color(hex: Palette.partial)
    static let slate = Color(hex: Palette.slate)
    static let slateDeep = Color(hex: Palette.slateDeep)
}
