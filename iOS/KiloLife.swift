import SwiftUI

/// The one Kilo of the app. He sits where a screen keeps a `KiloSpot` for him; between spots, on a visit or thrown across the
/// screen he is drawn over everything by `KiloActor`. So scrolling never leaves him behind, and there is never a second one.
@Observable @MainActor final class KiloLife {
    /// Where he stands: the middle of his feet, on the whole screen.
    struct Place: Equatable {
        var feet: CGPoint
        var width: Double
    }

    struct Flight {
        let from: Place
        let to: Place
        let start: Date
        let seconds: Double
    }

    /// The spot he belongs to now.
    private(set) var seat: String?
    private(set) var flight: Flight?
    /// Where he stays for a moment, away from his spot.
    private(set) var perch: Place?
    /// In the user's hand, or falling from it.
    private(set) var body: Falling?
    /// Over the mood of the place, for a moment.
    private(set) var feeling: Mascot.Mood?
    private(set) var line: String?
    /// One more for each hop in place.
    private(set) var hops = 0
    private(set) var landings = 0

    @ObservationIgnored private var places: [String: Place] = [:]
    @ObservationIgnored private var trip: Task<Void, Never>?
    @ObservationIgnored private var mooding: Task<Void, Never>?
    @ObservationIgnored private var talking: Task<Void, Never>?

    var isAway: Bool { flight != nil || perch != nil || body != nil }

    private var isStill: Bool { UIAccessibility.isReduceMotionEnabled || Moving.isFrozen }

    /// The spots, and what he can jump on, say where they are.
    func place(_ id: String, _ frame: CGRect, width: Double? = nil) {
        places[id] = Place(feet: CGPoint(x: frame.midX, y: width == nil ? frame.minY + 2 : frame.maxY), width: width ?? 76)
        if seat == nil, width != nil { seat = id }
    }

    /// Moves to the spot of another screen, once that screen has said where it is.
    func go(to id: String) {
        guard id != seat else { return }
        let from = current
        trip?.cancel()
        perch = nil
        body = nil
        flight = nil
        // The one kept from the last visit may have scrolled.
        places[id] = nil
        seat = id
        guard !isStill, let from else { return }
        perch = from
        trip = Task {
            for _ in 0..<12 where places[id] == nil { try? await Task.sleep(for: .milliseconds(30)) }
            // On a screen without him he is just gone.
            guard !Task.isCancelled, let to = places[id], await fly(from: from, to: to) else { return perch = nil }
            perch = nil
            feel(.surprised, for: 0.4)
        }
    }

    /// Jumps on something of this screen, does it, and goes back.
    func visit(_ target: String, width: Double = 76, times: Int = 1, stay: Double = 0.6, land: @escaping () -> Void = {}) {
        guard !isStill, !isAway, let from = current, var to = places[target] else { return land() }
        to.width = width
        trip = Task {
            var here = from
            for turn in 0..<times {
                guard await fly(from: here, to: to, seconds: turn == 0 ? 0.5 : 0.28) else { return }
                here = to
                land()
            }
            try? await Task.sleep(for: .seconds(stay))
            await comeBack()
        }
    }

    /// Holds on to a point, like the end of a line, until `release`.
    func ride(_ feet: CGPoint, width: Double = 64) {
        guard !isStill, let from = current else { return }
        trip?.cancel()
        let to = Place(feet: feet, width: width)
        trip = Task { _ = await fly(from: from, to: to, seconds: perch == nil ? 0.55 : 0.24) }
    }

    func release() {
        guard perch != nil || flight != nil else { return }
        let from = current
        trip?.cancel()
        flight = nil
        perch = from
        trip = Task { await comeBack() }
    }

    func feel(_ mood: Mascot.Mood, for seconds: Double = 1.5) {
        mooding?.cancel()
        feeling = mood
        mooding = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { feeling = nil }
        }
    }

    func say(_ text: String, for seconds: Double = 1.9) {
        talking?.cancel()
        withAnimation(.spring(duration: 0.3, bounce: 0.4)) { line = text }
        talking = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.15)) { line = nil } }
        }
    }

    func hop() { hops += 1 }

    // MARK: In the hand

    func drag(to point: CGPoint) {
        guard !isStill else { return }
        if body == nil {
            guard let from = current else { return }
            trip?.cancel()
            flight = nil
            perch = nil
            body = Falling(from)
            feel(.surprised, for: 20)
            say(String(localized: "Hey, let me go."), for: 1.4)
        }
        body?.pull(to: point)
    }

    /// Thrown with the speed of the finger, in points a second. `floor` is where he can stand.
    func drop(speed: CGSize, area: CGSize, floor: Double) {
        guard let body else { return }
        body.fall(speed: speed, area: area, floor: floor)
        trip = Task {
            // The screen draws the fall; this only waits for its end.
            for _ in 0..<80 where !body.hasLanded { try? await Task.sleep(for: .milliseconds(50)) }
            guard !Task.isCancelled else { return }
            let hard = body.bounces > 2
            feel(hard ? .dizzy : .angry, for: 1.4)
            say(hard ? String(localized: "I see two workouts.") : String(localized: "Does that count as cardio?"), for: 1.6)
            landings += 1
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            perch = body.place
            self.body = nil
            await comeBack()
        }
    }

    // MARK: Moving

    private var current: Place? {
        if let body { return body.place }
        if let flight { return KiloActor.place(of: flight, at: .now) }
        return perch ?? seat.flatMap { places[$0] }
    }

    private func fly(from: Place, to: Place, seconds: Double = 0.58) async -> Bool {
        flight = Flight(from: from, to: to, start: .now, seconds: seconds)
        try? await Task.sleep(for: .seconds(seconds))
        guard !Task.isCancelled else { return false }
        perch = to
        flight = nil
        landings += 1
        return true
    }

    private func comeBack() async {
        guard !Task.isCancelled, let from = perch, let seat, let to = places[seat] else { return perch = nil }
        guard await fly(from: from, to: to, seconds: 0.5) else { return }
        perch = nil
    }
}

/// Held by a finger, then falling. Its numbers move with each frame drawn, so nothing observes them.
@MainActor final class Falling {
    private(set) var place: KiloLife.Place
    private(set) var turn = 0.0
    private(set) var bounces = 0
    private(set) var hasLanded = false
    private var target: CGPoint
    private var speed: CGSize?
    private var area = CGSize.zero
    private var floor = 0.0
    private var last: Date?

    init(_ place: KiloLife.Place) {
        self.place = place
        target = place.feet
    }

    func pull(to point: CGPoint) { target = CGPoint(x: point.x, y: point.y + 34) }

    func fall(speed: CGSize, area: CGSize, floor: Double) {
        self.speed = CGSize(width: min(1500, max(-1500, speed.width)), height: min(1500, max(-1500, speed.height)))
        self.area = area
        self.floor = floor
    }

    func step(to now: Date) {
        let time = min(1.0 / 30, max(0, last.map { now.timeIntervalSince($0) } ?? 0))
        last = now
        guard var speed else {
            // Hangs behind the finger, and swings.
            let pull = 1 - pow(0.0001, time)
            let step = (target.x - place.feet.x) * pull
            place.feet.x += step
            place.feet.y += (target.y - place.feet.y) * pull
            turn += (step * 3 - turn) * min(1, time * 10)
            return
        }
        guard !hasLanded else { return }
        speed.height += 2600 * time
        place.feet.x += speed.width * time
        place.feet.y += speed.height * time
        turn += speed.width * time * 0.5
        let edge = place.width * 0.4
        if place.feet.x < edge || place.feet.x > area.width - edge {
            place.feet.x = min(max(place.feet.x, edge), area.width - edge)
            speed.width *= -0.7
            bounces += 1
        }
        if place.feet.y > floor {
            place.feet.y = floor
            bounces += 1
            speed.height *= -0.42
            speed.width *= 0.7
            if abs(speed.height) < 220 {
                hasLanded = true
                turn = 0
            }
        }
        self.speed = speed
    }
}

/// Draws him while he is away from his spot. Over the whole screen, and touches go through.
struct KiloActor: View {
    let life: KiloLife
    var mood = Mascot.Mood.normal

    var body: some View {
        ZStack {
            if life.isAway {
                TimelineView(.animation) { timeline in
                    GeometryReader { area in
                        let now = timeline.date
                        let pose = pose(at: now)
                        let origin = area.frame(in: .global).origin
                        Mascot(mood: life.feeling ?? mood, color: .ink, eyes: .paper)
                            .frame(width: pose.place.width)
                            .scaleEffect(x: pose.wide, y: 2 - pose.wide, anchor: .bottom)
                            .rotationEffect(.degrees(pose.turn))
                            .overlay(alignment: .top) { KiloLine(text: life.line).offset(y: -44) }
                            .position(
                                x: pose.place.feet.x - origin.x,
                                y: pose.place.feet.y - origin.y - pose.place.width / Mascot.ratio / 2)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .sensoryFeedback(.impact(weight: .light), trigger: life.landings)
    }

    private func pose(at now: Date) -> (place: KiloLife.Place, turn: Double, wide: Double) {
        if let body = life.body {
            body.step(to: now)
            return (body.place, body.turn, 1)
        }
        if let flight = life.flight {
            let part = Self.part(of: flight, at: now)
            let side = flight.to.feet.x > flight.from.feet.x ? 1.0 : -1.0
            // Long in the air, wide when he leaves and lands.
            return (Self.place(of: flight, at: now), sin(part * .pi) * 14 * side, 1 + 0.14 * cos(part * 2 * .pi))
        }
        return (life.perch ?? KiloLife.Place(feet: .zero, width: 0), 0, 1)
    }

    private static func part(of flight: KiloLife.Flight, at now: Date) -> Double {
        min(1, max(0, now.timeIntervalSince(flight.start) / flight.seconds))
    }

    static func place(of flight: KiloLife.Flight, at now: Date) -> KiloLife.Place {
        let part = part(of: flight, at: now), eased = part * part * (3 - 2 * part)
        let (from, to) = (flight.from, flight.to)
        let rise = min(130, 40 + 0.28 * hypot(to.feet.x - from.feet.x, to.feet.y - from.feet.y))
        return KiloLife.Place(
            feet: CGPoint(
                x: from.feet.x + (to.feet.x - from.feet.x) * eased,
                y: from.feet.y + (to.feet.y - from.feet.y) * eased - sin(part * .pi) * rise),
            width: from.width + (to.width - from.width) * eased)
    }
}

/// What he says out of the chat. The screen always has the same said in full, so VoiceOver skips it.
struct KiloLine: View {
    let text: String?

    var body: some View {
        if let text {
            Text(verbatim: text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(.white, in: .rect(cornerRadius: 19))
                .shadow(color: .black.opacity(0.18), radius: 10, y: 5)
                .fixedSize()
                .transition(.scale(scale: 0.5).combined(with: .opacity))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Where a screen keeps Kilo. A tap gets a word out of him; he can also be picked up and thrown.
struct KiloSpot: View {
    let id: String
    let width: Double
    var mood = Mascot.Mood.normal
    /// Where the words go, so they cover no number.
    var lineEdge = Edge.trailing
    /// Said one after another, a tap each.
    var lines: [String] = []
    /// Where he lands when thrown, from the bottom of the screen.
    var floor = 96.0
    var identifier = "kilo-body"
    var onTap: () -> Void = {}
    @Environment(KiloLife.self) private var life
    @State private var taps = 0

    var body: some View {
        let isHere = life.seat == id && !life.isAway
        Mascot(mood: life.feeling ?? mood, color: .ink, eyes: .paper)
            .frame(width: width)
            .kiloMove(.lift, on: taps + life.hops)
            .opacity(isHere ? 1 : 0)
            .overlay(alignment: alignment) {
                if isHere { KiloLine(text: life.line).modifier(Beside(edge: lineEdge)) }
            }
            .contentShape(.rect)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { life.place(id, $0, width: width) }
            .onTapGesture {
                taps += 1
                life.feel(taps % 3 == 0 ? .angry : .happy, for: 1.2)
                if !lines.isEmpty { life.say(lines[(taps - 1) % lines.count]) }
                onTap()
            }
            .highPriorityGesture(
                DragGesture(minimumDistance: 8, coordinateSpace: .global)
                    .onChanged { life.drag(to: $0.location) }
                    .onEnded {
                        let area = UIScreen.main.bounds.size
                        life.drop(speed: $0.velocity, area: area, floor: area.height - floor)
                    })
            .sensoryFeedback(.impact, trigger: taps)
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: "Kilo"))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(identifier)
    }

    private var alignment: Alignment {
        switch lineEdge {
        case .leading: .topLeading
        case .trailing: .topTrailing
        case .top, .bottom: .top
        }
    }

    /// Off the body, on its side.
    private struct Beside: ViewModifier {
        let edge: Edge

        func body(content: Content) -> some View {
            switch edge {
            case .trailing: content.alignmentGuide(.trailing) { $0[.leading] - 6 }
            case .leading: content.alignmentGuide(.leading) { $0[.trailing] + 6 }
            case .top, .bottom: content.alignmentGuide(.top) { $0[.bottom] + 6 }
            }
        }
    }
}

extension View {
    /// Something Kilo can jump on, by its top edge.
    func kiloTarget(_ id: String, _ life: KiloLife) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { life.place(id, $0) }
    }
}
