import SwiftUI

/// Kilo, the dumbbell (docs/brand): one flat color, and only the eyes change with the mood.
struct Mascot: View {
    enum Mood { case normal, happy, waiting, angry }

    var mood = Mood.normal
    var color = Color.plate
    var eyes = Color.screen

    /// The drawing's box in the coordinates of docs/brand/index.html.
    private static let box = CGRect(x: 80, y: 280, width: 864, height: 464)
    private static let parts: [(CGRect, CGFloat)] = [
        (CGRect(x: 96, y: 420, width: 90, height: 184), 40), (CGRect(x: 838, y: 420, width: 90, height: 184), 40),
        (CGRect(x: 320, y: 392, width: 384, height: 240), 104),
        (CGRect(x: 160, y: 300, width: 200, height: 424), 84), (CGRect(x: 664, y: 300, width: 200, height: 424), 84),
    ]

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / Self.box.width, size.height / Self.box.height)
            context.translateBy(x: (size.width - Self.box.width * scale) / 2, y: (size.height - Self.box.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -Self.box.minX, y: -Self.box.minY)
            for (rect, radius) in Self.parts {
                context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(color))
            }
            switch mood {
            case .normal:
                fillPills(context, y: 454, width: 58, height: 104)
            case .waiting:
                fillPills(context, y: 500, width: 70, height: 30)
            case .happy:
                var arcs = Path()
                for x in [425.0, 531.0] {
                    arcs.move(to: CGPoint(x: x, y: 520))
                    arcs.addQuadCurve(to: CGPoint(x: x + 68, y: 520), control: CGPoint(x: x + 34, y: 468))
                }
                context.stroke(arcs, with: .color(eyes), style: StrokeStyle(lineWidth: 30, lineCap: .round))
            case .angry:
                // Each eye slants down toward the middle.
                for flip in [false, true] {
                    var eye = Path()
                    eye.move(to: CGPoint(x: 432, y: 474))
                    eye.addLine(to: CGPoint(x: 488, y: 500))
                    eye.addLine(to: CGPoint(x: 488, y: 548))
                    eye.addQuadCurve(to: CGPoint(x: 470, y: 566), control: CGPoint(x: 488, y: 566))
                    eye.addLine(to: CGPoint(x: 450, y: 566))
                    eye.addQuadCurve(to: CGPoint(x: 432, y: 548), control: CGPoint(x: 432, y: 566))
                    eye.closeSubpath()
                    let mirror = CGAffineTransform(translationX: 1024, y: 0).scaledBy(x: -1, y: 1)
                    context.fill(flip ? eye.applying(mirror) : eye, with: .color(eyes))
                }
            }
        }
        .aspectRatio(Self.box.width / Self.box.height, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// Two eyes side by side, centered on the grip.
    private func fillPills(_ context: GraphicsContext, y: CGFloat, width: CGFloat, height: CGFloat) {
        for x: CGFloat in [512 - 24 - width, 512 + 24] {
            context.fill(Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: min(width, height) / 2), with: .color(eyes))
        }
    }
}

#Preview {
    VStack(spacing: 24) {
        Mascot()
        Mascot(mood: .happy)
        Mascot(mood: .waiting)
        Mascot(mood: .angry)
    }
    .padding(40)
    .background(Color.screen)
}
