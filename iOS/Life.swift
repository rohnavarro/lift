import SwiftUI

/// What Kilo does with his body, once, when something happens. The eyes stay the mood's.
enum KiloMove {
    /// A rep: down, up in the air, and lands. For a set done, food logged, a tap on him.
    case lift
    /// A jump with a full turn. Only for a record or a goal met.
    case flip
    /// Rocks from side to side: come on.
    case nag
    /// A small dip: noted.
    case nod

    fileprivate struct Pose {
        /// In his own heights, up is negative.
        var y = 0.0
        var width = 1.0
        var height = 1.0
        var turn = 0.0
    }

    fileprivate var steps: [(time: Double, pose: Pose)] {
        switch self {
        case .lift: [
            (0.12, Pose(width: 1.10, height: 0.80)), (0.16, Pose(y: -0.42, width: 0.95, height: 1.08)),
            (0.14, Pose()), (0.08, Pose(width: 1.08, height: 0.86)), (0.14, Pose()),
        ]
        case .flip: [
            (0.14, Pose(width: 1.12, height: 0.76)), (0.24, Pose(y: -0.95, turn: 180)), (0.24, Pose(turn: 360)),
            (0.09, Pose(width: 1.12, height: 0.80, turn: 360)), (0.16, Pose(turn: 360)),
        ]
        case .nag: [
            (0.10, Pose(turn: -8)), (0.14, Pose(turn: 8)), (0.14, Pose(turn: -7)), (0.14, Pose(turn: 6)), (0.12, Pose()),
        ]
        case .nod: [(0.10, Pose(width: 1.05, height: 0.88)), (0.18, Pose())]
        }
    }
}

extension View {
    /// Plays `move` each time `trigger` changes.
    func kiloMove(_ move: KiloMove, on trigger: some Equatable) -> some View { modifier(KiloMoves(move: move, trigger: trigger)) }

    /// `isIn` goes from false to true, with a spring, each time the view comes on screen: for charts that draw themselves.
    /// At once with Reduce Motion and in UI tests.
    func entering(_ isIn: Binding<Bool>, delay: Double = 0) -> some View { modifier(Entering(isIn: isIn, delay: delay)) }
}

private struct KiloMoves<Trigger: Equatable>: ViewModifier {
    let move: KiloMove
    let trigger: Trigger
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion || Moving.isFrozen {
            content
        } else {
            content.keyframeAnimator(initialValue: KiloMove.Pose(), trigger: trigger) { kilo, pose in
                kilo
                    .rotationEffect(.degrees(pose.turn), anchor: move == .flip ? .center : .bottom)
                    .scaleEffect(x: pose.width, y: pose.height, anchor: .bottom)
                    .visualEffect { kilo, area in kilo.offset(y: pose.y * area.size.height) }
            } keyframes: { _ in
                KeyframeTrack(\.y) { for step in move.steps { CubicKeyframe(step.pose.y, duration: step.time) } }
                KeyframeTrack(\.width) { for step in move.steps { CubicKeyframe(step.pose.width, duration: step.time) } }
                KeyframeTrack(\.height) { for step in move.steps { CubicKeyframe(step.pose.height, duration: step.time) } }
                KeyframeTrack(\.turn) { for step in move.steps { CubicKeyframe(step.pose.turn, duration: step.time) } }
            }
        }
    }
}

private struct Entering: ViewModifier {
    @Binding var isIn: Bool
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .onAppear {
                if reduceMotion || Moving.isFrozen {
                    isIn = true
                } else {
                    withAnimation(.spring(duration: 0.8, bounce: 0.15).delay(delay)) { isIn = true }
                }
            }
            .onDisappear { isIn = false }
    }
}

/// A block filled with liquid up to `level` (0 to 1). It sways, and sloshes when the level changes.
struct Liquid: View {
    let level: Double
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// How rough the surface is: 1 right after a change, then it calms down.
    @State private var swell = 0.0

    var body: some View {
        let still = reduceMotion || Moving.isFrozen
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still || scenePhase != .active || level <= 0)) { timeline in
            let phase = still ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 200 * .pi)
            ZStack {
                Wave(level: level, swell: swell, phase: phase * 1.3 + 2).fill(color.opacity(0.45))
                Wave(level: level, swell: swell, phase: -phase).fill(color)
            }
        }
        .animation(still ? nil : .spring(duration: 0.9, bounce: 0.25), value: level)
        .onChange(of: level) {
            guard !still else { return }
            swell = 1
            withAnimation(.easeOut(duration: 2)) { swell = 0 }
        }
        .accessibilityHidden(true)
    }
}

private struct Wave: Shape {
    var level: Double
    var swell: Double
    let phase: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(level, swell) }
        set { (level, swell) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        guard level > 0 else { return Path() }
        // Full is full: no wave shows at the top edge.
        let height = level >= 1 ? 0 : 2.5 + 7 * swell
        let top = rect.maxY - rect.height * min(1, level)
        return Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            for x in stride(from: rect.minX, through: rect.maxX + 6, by: 6) {
                path.addLine(to: CGPoint(x: x, y: top + height * sin(x / 34 + phase)))
            }
            path.addLine(to: CGPoint(x: rect.maxX + 6, y: rect.maxY))
            path.closeSubpath()
        }
    }
}
