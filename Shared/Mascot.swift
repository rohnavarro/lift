import SwiftUI

enum Moving {
    /// Still in UI tests: XCTest waits for the app to go idle. "-moves" is for the test that films the app.
    static let isFrozen = CommandLine.arguments.contains("-uiTest") && !CommandLine.arguments.contains("-moves")
}

/// Kilo, the dumbbell (docs/brand): one flat color. The eyes change with the mood, and turn around the body to look at things.
struct Mascot: View {
    enum Mood { case normal, happy, waiting, angry, sleepy, surprised, pushing, dizzy }

    var mood = Mood.normal
    var color = Color.plate
    var eyes = Color.onPlate
    /// Breathes, blinks and looks around, unless Reduce Motion is on.
    var animated = true
    /// The eyes as holes, for a template image, which keeps only the alpha.
    var cutsEyes = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    /// The drawing's box, in the coordinates of docs/brand/v3.html.
    private static let box = CGRect(x: 80, y: 280, width: 864, height: 464)
    static let ratio = box.width / box.height
    private static let parts: [(CGRect, CGFloat)] = [
        (CGRect(x: 92, y: 424, width: 96, height: 180), 42), (CGRect(x: 836, y: 424, width: 96, height: 180), 42),
        (CGRect(x: 290, y: 368, width: 444, height: 288), 124),
        (CGRect(x: 156, y: 296, width: 184, height: 432), 82), (CGRect(x: 684, y: 296, width: 184, height: 432), 82),
    ]

    /// Where he looks, from -1 to 1 each way, and how open the eyes are.
    private struct Gaze {
        var x = 0.0
        var y = 0.0
        var open = 1.0
    }

    var body: some View {
        Group {
            if animated, !reduceMotion, !Moving.isFrozen {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: scenePhase != .active)) { timeline in
                    let time = timeline.date.timeIntervalSinceReferenceDate
                    let breath = sin(time * (mood == .sleepy ? 1.3 : 2)) * 0.012
                    drawing(Self.gaze(at: time))
                        .scaleEffect(x: 1 - breath, y: 1 + breath, anchor: .bottom)
                }
            } else {
                drawing(Gaze())
            }
        }
        .aspectRatio(Self.ratio, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// Something new to look at every couple of seconds, the same for a given moment: nothing to keep between frames.
    private static func gaze(at time: TimeInterval) -> Gaze {
        let beat = 2.3
        let turn = (time / beat).rounded(.down)
        let since = time - turn * beat
        func spot(_ turn: Double) -> (x: Double, y: Double) {
            func noise(_ seed: Double) -> Double {
                let value = sin(turn.truncatingRemainder(dividingBy: 100_000) * 12.9898 + seed) * 43758.5453
                return value - value.rounded(.down)
            }
            // Straight ahead a third of the time.
            return noise(1) < 0.34 ? (0, 0) : (noise(2) * 1.8 - 0.9, noise(3) * 1.2 - 0.6)
        }
        let from = spot(turn - 1), to = spot(turn)
        let part = min(1, since / 0.4), eased = 1 - pow(1 - part, 3)
        // He blinks on the way to about every other place.
        let blinks = Int(turn) % 2 == 0 && since < 0.16
        return Gaze(
            x: from.x + (to.x - from.x) * eased, y: from.y + (to.y - from.y) * eased,
            open: blinks ? 1 - 0.95 * sin(since / 0.16 * .pi) : 1)
    }

    private func drawing(_ gaze: Gaze) -> some View {
        Canvas { context, size in
            let scale = min(size.width / Self.box.width, size.height / Self.box.height)
            context.translateBy(x: (size.width - Self.box.width * scale) / 2, y: (size.height - Self.box.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -Self.box.minX, y: -Self.box.minY)
            for (rect, radius) in Self.parts {
                context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(color))
            }
            var face = context
            if cutsEyes { face.blendMode = .destinationOut }
            for side in [-1.0, 1.0] { eye(side, gaze, in: face) }
        }
    }

    /// One eye, on the side of the body that it is on: looking away narrows it and takes it around.
    private func eye(_ side: Double, _ gaze: Gaze, in context: GraphicsContext) {
        let angle = side * 0.36 + gaze.x * 0.62
        let x = 512 + sin(angle) * 182, y = 512 + gaze.y * 36, turn = max(0.12, cos(angle))
        func line(_ width: Double, _ build: (inout Path) -> Void) {
            var path = Path()
            build(&path)
            context.stroke(path, with: .color(eyes), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
        func pill(width: Double, height: Double) {
            var tilted = context
            tilted.translateBy(x: x, y: y)
            tilted.rotate(by: .degrees(-side * 3))
            let rect = CGRect(x: -width / 2, y: -height / 2, width: width, height: height)
            tilted.fill(Path(roundedRect: rect, cornerRadius: min(width, height) / 2), with: .color(eyes))
        }
        switch mood {
        case .normal:
            pill(width: 70 * turn, height: max(12, 150 * gaze.open))
        case .waiting:
            pill(width: 84 * turn, height: 34)
        case .happy:
            line(32) {
                $0.move(to: CGPoint(x: x - 44 * turn, y: y + 22))
                $0.addQuadCurve(to: CGPoint(x: x + 44 * turn, y: y + 22), control: CGPoint(x: x, y: y - 65))
            }
        case .sleepy:
            line(32) {
                $0.move(to: CGPoint(x: x - 44 * turn, y: y - 6))
                $0.addQuadCurve(to: CGPoint(x: x + 44 * turn, y: y - 6), control: CGPoint(x: x, y: y + 69))
            }
        case .angry:
            pill(width: 70 * turn, height: max(12, 150 * gaze.open))
            // The brow, in the body's color: it slants down toward the middle.
            var brow = context
            brow.translateBy(x: x, y: y - 50)
            brow.rotate(by: .degrees(side * -24))
            brow.fill(Path(CGRect(x: -80, y: -94, width: 160, height: 92)), with: .color(color))
        case .surprised:
            let width = 52 * turn + 4
            context.fill(Path(ellipseIn: CGRect(x: x - width, y: y - 52, width: 2 * width, height: 104)), with: .color(eyes))
        case .pushing:
            line(28) {
                $0.move(to: CGPoint(x: x + side * 36, y: y - 36))
                $0.addLine(to: CGPoint(x: x - side * 30, y: y))
                $0.addLine(to: CGPoint(x: x + side * 36, y: y + 36))
            }
        case .dizzy:
            line(28) {
                $0.move(to: CGPoint(x: x - 34, y: y - 34))
                $0.addLine(to: CGPoint(x: x + 34, y: y + 34))
                $0.move(to: CGPoint(x: x + 34, y: y - 34))
                $0.addLine(to: CGPoint(x: x - 34, y: y + 34))
            }
        }
    }
}

#Preview {
    VStack(spacing: 24) {
        Mascot()
        Mascot(mood: .happy)
        Mascot(mood: .waiting)
        Mascot(mood: .angry)
        Mascot(mood: .sleepy)
        Mascot(mood: .dizzy)
    }
    .padding(40)
    .background(Color.screen)
}
