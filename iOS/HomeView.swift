import Combine
import Core
import SwiftUI

/// What can be pushed over Home.
enum HomeRoute: Hashable { case chat, body }

/// The day at a glance: today's readiness, Kilo's word (the way into the chat), and a tile each for training, meals, sleep and body.
struct HomeView: View {
    @Binding var path: [HomeRoute]
    let onSelect: (AppTab) -> Void
    @Environment(Library.self) private var library
    @Environment(Nutrition.self) private var nutrition
    @Environment(SleepData.self) private var sleep
    @Environment(BathroomScale.self) private var scale
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date.now
    @State private var showsSettings = false

    // The memberwise initializer would be private, like the properties above.
    init(path: Binding<[HomeRoute]>, onSelect: @escaping (AppTab) -> Void) {
        _path = path
        self.onSelect = onSelect
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 12) {
                    if let readiness = Readiness.of(day: Days.key(now), nights: sleep.nights, workouts: library.workouts) {
                        ReadinessGauge(readiness: readiness)
                    }
                    KiloWordCard()
                    Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                        GridRow {
                            training
                            meals
                        }
                        GridRow {
                            lastNight
                            bodyWeight
                        }
                    }
                }
                .padding()
            }
            .screen()
            .navigationTitle("Today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button { showsSettings = true } label: { Label("Settings", systemImage: "gearshape") }
            }
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .chat: CoachView()
                case .body: BodyView().scrollContentBackground(.hidden).screen()
                }
            }
            .sheet(isPresented: $showsSettings) { SettingsView() }
            .task { await sleep.load() }
        }
        .onAppear {
            now = .now
            library.importRecordsIfNeeded()
        }
        .onChange(of: scenePhase) { if scenePhase == .active { now = .now } }
        .onReceive(NotificationCenter.default.publisher(for: CommitmentStore.didChange).receive(on: RunLoop.main)) { _ in now = .now }
    }

    private var training: some View {
        let store = CommitmentStore.shared
        let status = store.rules.status(today: Days.key(now), proofs: store.days.mapValues(\.counted))
        // Newest first in the library; the line reads left to right.
        let sets = library.workouts.prefix(6).reversed().map { Double($0.setCount) }
        return HomeTile(
            name: "Training", icon: "dumbbell", color: .done, history: sets,
            value: Text("\(status.done) of \(status.goal)"), detail: Text("This week")
        ) { onSelect(.training) }
    }

    private var meals: some View {
        let total = nutrition.log.total(on: Days.key(now)).kcal
        // Only days with food logged: an empty day is unknown, not zero.
        let history = (0..<7).reversed().map { nutrition.log.total(on: Days.adding(-$0, to: Days.key(now))).kcal }.filter { $0 > 0 }
        let left = nutrition.log.goal.map { ($0.daily.kcal - total).rounded() }
        let value = Int(abs(left ?? total.rounded())).formatted()
        let detail: Text = if let left {
            left < 0 ? Text("kcal over").foregroundStyle(Color.partial) : Text("kcal left")
        } else {
            Text("kcal eaten")
        }
        return HomeTile(name: "Meals", icon: "fork.knife", color: .food, history: history, value: Text(verbatim: value), detail: detail) {
            onSelect(.meals)
        }
    }

    private var lastNight: some View {
        let night = sleep.nights.first { $0.day == Days.key(now) }
        let value: Text
        let detail: Text
        if let night {
            value = Text(verbatim: sleepDuration(night.asleep))
            let score = Text("Score \(SleepScore(night, previous: sleep.nights).total)")
            detail = night.asleep < Sleep.target ? score.foregroundStyle(Color.partial) : score
        } else {
            value = Text(verbatim: "—")
            detail = Text("No night recorded today.")
        }
        let hours = sleep.nights.suffix(7).map { $0.asleep / 3600 }
        return HomeTile(name: "Sleep", icon: "bed.double.fill", color: .sky, history: hours, value: value, detail: detail) {
            onSelect(.sleep)
        }
    }

    private func signed(_ change: Double) -> String {
        change.formatted(.number.sign(strategy: .always(includingZero: false)).precision(.fractionLength(1)))
    }

    private var bodyWeight: some View {
        let value = scale.weighings.last.map { Text(verbatim: $0.weightKg.kilograms) } ?? Text(verbatim: "—")
        let detail: Text = if let change = scale.weighings.change() {
            Text("\(signed(change)) in a month")
        } else if let last = scale.weighings.last {
            Text(last.date, format: .dateTime.day().month(.abbreviated))
        } else {
            Text("No weighing yet")
        }
        return HomeTile(
            name: "Body", icon: "figure", color: Color.body, history: scale.weighings.suffix(7).map(\.weightKg), value: value, detail: detail
        ) { path.append(.body) }
    }
}

/// One of Home's four equal blocks.
private struct HomeTile: View {
    let name: LocalizedStringKey
    let icon: String
    let color: Color
    /// Oldest first; no line with fewer than two.
    let history: [Double]
    let value: Text
    let detail: Text
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Text(name).font(.subheadline.weight(.medium))
                    Spacer(minLength: 0)
                    if history.count > 1 { Sparkline(values: history, color: color).frame(width: 46, height: 26) }
                }
                Spacer(minLength: 0)
                HStack(alignment: .bottom, spacing: 4) {
                    VStack(alignment: .leading, spacing: 0) {
                        value.font(.figure(.title2)).lineLimit(1).minimumScaleFactor(0.7)
                        detail.font(.caption).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: icon)
                        .font(.subheadline)
                        .foregroundStyle(color)
                        .frame(width: 32, height: 32)
                        .background(color.opacity(0.22), in: .rect(cornerRadius: 10))
                        .accessibilityHidden(true)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 124)
            .surface()
            .contentShape(.rect(cornerRadius: 24))
        }
        .buttonStyle(.plain)
    }
}

/// The shape of the recent values, with the latest one in the subject's color.
private struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        Canvas { context, size in
            let low = values.min() ?? 0, range = (values.max() ?? 0) - low
            let points = values.enumerated().map { index, value in
                CGPoint(
                    x: 4 + (size.width - 8) * Double(index) / Double(values.count - 1),
                    y: range > 0 ? size.height - 4 - (size.height - 8) * (value - low) / range : size.height / 2)
            }
            var line = Path()
            line.addLines(points)
            context.stroke(line, with: .color(.white.opacity(0.2)), lineWidth: 1.5)
            for (index, point) in points.enumerated() {
                let dot = Path(ellipseIn: CGRect(x: point.x - 2.5, y: point.y - 2.5, width: 5, height: 5))
                context.fill(dot, with: .color(index == points.count - 1 ? color : .white.opacity(0.3)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Today's verdict from sleep, the body at night and the last days of training, on an arc of the three levels.
private struct ReadinessGauge: View {
    let readiness: Readiness

    /// Left to right, in degrees clockwise from the right.
    private static let arcs: [(level: Readiness.Level, from: Double, to: Double)] = [
        (.easy, 171, 228), (.normal, 242, 298), (.push, 312, 369),
    ]
    private static let center = CGPoint(x: 150, y: 146)
    private static let radius = 130.0

    var body: some View {
        ZStack(alignment: .bottom) {
            ForEach(Self.arcs, id: \.level) { arc in
                let on = arc.level == readiness.level
                Path { path in
                    path.addArc(
                        center: Self.center, radius: Self.radius,
                        startAngle: .degrees(arc.from), endAngle: .degrees(arc.to), clockwise: false)
                }
                .stroke(on ? color.opacity(0.5) : .white.opacity(0.14), style: StrokeStyle(lineWidth: 18, lineCap: .round))
                if on {
                    let angle = (arc.from + arc.to) / 2 * .pi / 180
                    Circle().fill(color).frame(width: 22, height: 22)
                        .position(x: Self.center.x + Self.radius * cos(angle), y: Self.center.y + Self.radius * sin(angle))
                }
            }
            VStack(spacing: 2) {
                Text("Today's readiness").font(.footnote).foregroundStyle(.secondary)
                Text(title).font(.title)
                if let reason = readiness.reasons.first {
                    Text(verbatim: describe(reason)).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.8)
            .frame(width: 220)
            .padding(.bottom, 8)
        }
        .frame(width: 300, height: 178)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("readiness")
    }

    private var color: Color {
        switch readiness.level {
        case .push: .done
        case .normal: .sky
        case .easy: .partial
        }
    }

    private var title: LocalizedStringKey {
        switch readiness.level {
        case .push: "Go heavy"
        case .normal: "Train as planned"
        case .easy: "Go light"
        }
    }

    private func describe(_ reason: Readiness.Reason) -> String {
        switch reason {
        case .slept(let seconds): String(localized: "Slept \(sleepDuration(seconds))")
        case .score(let total): String(localized: "Sleep score \(String(total)) of 100")
        case .debt(let seconds): String(localized: "Sleep debt of \(sleepDuration(seconds)) this week")
        case .vitals: String(localized: "Your body is off its usual at night")
        case .trainedInARow(let days): String(localized: "Trained \(days) days in a row")
        }
    }
}
