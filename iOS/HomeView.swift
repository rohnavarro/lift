import Combine
import Core
import SwiftUI

/// What can be pushed over Home.
enum HomeRoute: Hashable { case chat, body }

/// The day at a glance, under the sky of Kilo's mood: his word (the way into the chat), today's workout with him standing on it,
/// and a block each for meals, sleep and body, where the block itself is the chart.
struct HomeView: View {
    @Binding var path: [HomeRoute]
    /// What unlocks the apps, while it is due.
    let lock: LockStrip?
    let onSelect: (AppTab) -> Void
    /// Starts this workout, or opens the one in progress.
    let onTrain: (WorkoutLog?) -> Void
    @Environment(Library.self) private var library
    @Environment(ActiveWorkout.self) private var active
    @Environment(Nutrition.self) private var nutrition
    @Environment(SleepData.self) private var sleep
    @Environment(BathroomScale.self) private var scale
    @Environment(\.heat) private var heat
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date.now
    @State private var showsSettings = false

    // The memberwise initializer would be private, like the properties above.
    init(path: Binding<[HomeRoute]>, lock: LockStrip?, onSelect: @escaping (AppTab) -> Void, onTrain: @escaping (WorkoutLog?) -> Void) {
        _path = path
        self.lock = lock
        self.onSelect = onSelect
        self.onTrain = onTrain
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 10) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            KiloWordCard()
                            if let readiness, readiness.level == .easy, let reason = readiness.reasons.first {
                                Label { Text("Go light: \(describe(reason))") } icon: { Image(systemName: "tortoise.fill") }
                                    .font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.8))
                                    .accessibilityIdentifier("readiness")
                            }
                        }
                        Button { showsSettings = true } label: {
                            Label("Settings", systemImage: "gearshape.fill").labelStyle(.iconOnly)
                                .foregroundStyle(.white).frame(width: 44, height: 44).background(.white.opacity(0.16), in: .circle)
                        }
                    }
                    .padding(.horizontal, 8).padding(.top, 8)
                    lock
                    VStack(spacing: 0) {
                        Button { path = [.chat] } label: { Mascot(mood: heat.face).frame(width: 150) }
                            .buttonStyle(.plain).accessibilityHidden(true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 18)
                            // His feet touch the block, whatever the drawing leaves under them.
                            .padding(.bottom, -3)
                            .zIndex(1)
                        training
                    }
                    .padding(.top, 20)
                    HStack(spacing: 10) {
                        meals
                        VStack(spacing: 10) {
                            lastNight
                            bodyWeight
                        }
                    }
                    .frame(height: 236)
                }
                .padding(.horizontal, 12).padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            .background(alignment: .top) { Sky(heat: heat).frame(height: 540).ignoresSafeArea() }
            .background(Color.screen)
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .chat: CoachView()
                case .body: BodyView().tint(Subject.body.color)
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

    private var readiness: Readiness? { Readiness.of(day: Days.key(now), nights: sleep.nights, workouts: library.workouts) }

    private func describe(_ reason: Readiness.Reason) -> String {
        switch reason {
        case .slept(let seconds): String(localized: "Slept \(sleepDuration(seconds))")
        case .score(let total): String(localized: "Sleep score \(String(total)) of 100")
        case .debt(let seconds): String(localized: "Sleep debt of \(sleepDuration(seconds)) this week")
        case .vitals: String(localized: "Your body is off its usual at night")
        case .trainedInARow(let days): String(localized: "Trained \(days) days in a row")
        }
    }

    // MARK: Training

    private var training: some View {
        let store = CommitmentStore.shared
        let rules = store.rules, today = Days.key(now), week = Days.week(of: today)
        // Newest first, so only this week's are looked at.
        let recent = library.workouts.prefix { $0.startedAt >= Days.noon(week[0]).addingTimeInterval(-12 * 3600) }
        let proofs = store.days.mapValues(\.counted), worked = Set(recent.map { Days.key($0.startedAt) })
        let states = week.map { (day: $0, state: rules.state(of: $0, today: today, proofs: proofs, worked: worked)) }
        let done = recent.first { Days.key($0.startedAt) == today }
        let plan = done == nil ? DayFacts.todaysPlan(plans: library.payload.plans, day: today, rules: rules, after: library.workouts) : nil
        let figure = (active.log?.upcoming.first?.exercise).map { ExerciseFigures.images(for: $0) }
            ?? plan?.exercises.lazy.map { ExerciseFigures.images(for: $0.name) }.first { !$0.isEmpty } ?? []
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if let log = active.log {
                        Text(log.startedAt, style: .timer).monospacedDigit()
                    } else if done != nil {
                        Text("Done today")
                    } else if plan != nil {
                        Text("Today")
                    } else {
                        Text("This week")
                    }
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.65))
                Group {
                    if let title = active.log?.title ?? done?.title ?? plan?.name {
                        Text(verbatim: title)
                    } else {
                        Text("Rest day")
                    }
                }
                .font(.poster(40)).lineLimit(2).minimumScaleFactor(0.6)
                .frame(maxWidth: 210, alignment: .leading)
            }
            WeekDots(states: states, today: today)
            if active.log != nil || plan != nil {
                Button(active.log == nil ? "Start" : "Continue workout") {
                    onTrain(active.log == nil ? plan.map { WorkoutLog(plan: $0, history: library.workouts) } : nil)
                }
                .buttonStyle(PillButtonStyle(isPrimary: true))
                .accessibilityLabel(active.log == nil ? Text("Start \(plan?.name ?? "")") : Text("Continue workout"))
                .padding(.top, 14)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: plan == nil && active.log == nil ? 0 : 212, alignment: .topLeading)
        .background {
            // Black, so the marble figure melts into it.
            Color.black.overlay(alignment: .bottomTrailing) {
                if !figure.isEmpty {
                    FigureView(images: figure, size: .large, moves: false)
                        // Narrow enough to stay clear of the week's dots.
                        .frame(width: 230)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.45)], startPoint: .leading, endPoint: .trailing))
                        .offset(x: 14)
                }
            }
        }
        .clipShape(.rect(cornerRadius: 28))
        .contentShape(.rect(cornerRadius: 28))
        .onTapGesture { onSelect(.training) }
        .accessibilityAction(named: Text("Training")) { onSelect(.training) }
    }

    // MARK: Meals, sleep and body

    private var meals: some View {
        let total = nutrition.log.total(on: Days.key(now))
        let goal = nutrition.log.goal?.daily
        let left = goal.map { ($0.kcal - total.kcal).rounded() }
        let eaten = goal.map { $0.kcal > 0 ? min(1, total.kcal / $0.kcal) : 0 } ?? 0
        return Button { onSelect(.meals) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: Int(abs(left ?? total.kcal.rounded())).formatted()).font(.poster(60)).contentTransition(.numericText())
                Group {
                    if let left { left < 0 ? Text("kcal over") : Text("kcal left") } else { Text("kcal eaten") }
                }
                .font(.subheadline.weight(.semibold))
                if let goal, goal.protein - total.protein >= 1 {
                    Text("\(Int((goal.protein - total.protein).rounded())) g of protein to go").font(.footnote).foregroundStyle(.white.opacity(0.75))
                }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(alignment: .bottom) {
                // The block fills up with the day's food.
                GeometryReader { box in
                    UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14)
                        .fill(Subject.food.fill).frame(height: box.size.height * eaten).frame(maxHeight: .infinity, alignment: .bottom)
                }
                .animation(.spring(duration: 0.9), value: eaten)
            }
            .tile(.food)
        }
        .buttonStyle(TileButtonStyle())
    }

    private var lastNight: some View {
        let night = sleep.nights.first { $0.day == Days.key(now) }
        let hours = sleep.nights.suffix(7).map { $0.asleep / 3600 }
        return Button { onSelect(.sleep) } label: {
            SmallTile(
                subject: .sleep, value: Text(verbatim: night.map { sleepDuration($0.asleep) } ?? "—"),
                detail: night.map { Text("Score \(SleepScore($0, previous: sleep.nights).total)") } ?? Text("No night yet")
            ) {
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(Array(hours.enumerated()), id: \.offset) { index, value in
                        UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
                            .fill(index == hours.count - 1 && night != nil ? Subject.sleep.color : Subject.sleep.fill)
                            // Nine hours fill the chart.
                            .frame(maxWidth: .infinity).frame(height: 40 * min(1, value / 9))
                    }
                }
                .padding(.horizontal, 14)
            }
        }
        .buttonStyle(TileButtonStyle())
    }

    private func signed(_ change: Double) -> String {
        change.formatted(.number.sign(strategy: .always(includingZero: false)).precision(.fractionLength(1)))
    }

    private var bodyWeight: some View {
        let last = scale.weighings.last
        let detail: Text = if let change = scale.weighings.change() {
            Text("\(signed(change)) in a month")
        } else if let last {
            Text(last.date, format: .dateTime.day().month(.abbreviated))
        } else {
            Text("No weighing yet")
        }
        return Button { path.append(.body) } label: {
            SmallTile(subject: .body, value: Text(verbatim: last?.weightKg.kilograms ?? "—"), detail: detail) {
                Trend(values: scale.weighings.suffix(12).map(\.weightKg))
            }
        }
        .buttonStyle(TileButtonStyle())
    }
}

/// A number, a word about it, and its chart standing on the bottom edge.
private struct SmallTile<Chart: View>: View {
    let subject: Subject
    let value: Text
    let detail: Text
    @ViewBuilder let chart: Chart

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            value.font(.poster(32)).contentTransition(.numericText())
            detail.font(.footnote).foregroundStyle(.white.opacity(0.75))
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .padding(.horizontal, 14).padding(.top, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .bottom) { chart.accessibilityHidden(true) }
        .tile(subject)
    }
}

private extension View {
    func tile(_ subject: Subject) -> some View {
        foregroundStyle(.white).background(subject.deep).clipShape(.rect(cornerRadius: 28)).contentShape(.rect(cornerRadius: 28))
    }
}

private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

/// The recent weighings as a filled line, edge to edge.
private struct Trend: View {
    let values: [Double]

    var body: some View {
        Canvas { context, size in
            guard values.count > 1, let low = values.min(), let high = values.max() else { return }
            let points = values.enumerated().map { index, value in
                CGPoint(
                    x: size.width * Double(index) / Double(values.count - 1),
                    y: high > low ? 3 + (size.height * 0.6) * (high - value) / (high - low) : size.height / 2)
            }
            var line = Path()
            line.addLines(points)
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .color(Subject.body.fill))
            context.stroke(line, with: .color(Subject.body.color), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
        }
        .frame(height: 40)
    }
}
