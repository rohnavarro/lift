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
    /// Opens a tab out of the block that was tapped, with its frame on screen and its color.
    let onSelect: (AppTab, CGRect, Color) -> Void
    /// The workout screen is over Home, so reactions wait.
    let isCovered: Bool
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var zoom
    @State private var pull = Pull()
    @State private var frames = Frames()
    @State private var opens = 0
    @State private var taps = 0
    @State private var hops = 0
    @State private var nags = 0
    @State private var flips = 0
    @State private var nagged = false
    /// The day he already jumped for being done.
    @AppStorage("homeFlipDay") private var flipDay = ""
    // Each turns true as its piece comes on screen.
    @State private var mealsIn = false
    @State private var sleepIn = false
    @State private var bodyIn = false
    @State private var figureIn = false
    @State private var shineDone = false

    private var still: Bool { reduceMotion || Moving.isFrozen }

    // The memberwise initializer would be private, like the properties above.
    init(
        path: Binding<[HomeRoute]>, lock: LockStrip?, isCovered: Bool, onSelect: @escaping (AppTab, CGRect, Color) -> Void,
        onTrain: @escaping (WorkoutLog?) -> Void
    ) {
        _path = path
        self.lock = lock
        self.isCovered = isCovered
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
                        VStack(spacing: 8) {
                            Button { showsSettings = true } label: { Label("Settings", systemImage: "gearshape.fill").modifier(SkyButton()) }
                            Button { path = [.chat] } label: { Label("Chat with \(Coach.name)", systemImage: "bubble.fill").modifier(SkyButton()) }
                        }
                    }
                    .padding(.horizontal, 8).padding(.top, 8)
                    lock
                    VStack(spacing: 0) {
                        Button { taps += 1 } label: {
                            Mascot(mood: heat.face).frame(width: 132)
                                .kiloMove(.lift, on: taps + hops)
                                .kiloMove(.nag, on: nags)
                                .kiloMove(.flip, on: flips)
                                .modifier(Squashed(pull: pull))
                        }
                            .buttonStyle(.plain)
                            .sensoryFeedback(.impact, trigger: taps)
                            .accessibilityLabel(Text(verbatim: Coach.name))
                            .accessibilityIdentifier("kilo-body")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 18)
                            // His feet touch the block, whatever the drawing leaves under them.
                            .padding(.bottom, -3)
                            .zIndex(1)
                        training
                    }
                    .padding(.top, 4)
                    HStack(spacing: 10) {
                        meals
                        VStack(spacing: 10) {
                            lastNight
                            bodyWeight
                        }
                    }
                    .frame(height: 212)
                }
                .padding(.horizontal, 12).padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: Double.self) { max(0, -($0.contentOffset.y + $0.contentInsets.top)) } action: { _, points in
                if !still { pull.points = points }
            }
            .onScrollPhaseChange { old, new in
                if old == .interacting, new != .interacting, pull.points > 40 { hops += 1 }
            }
            .background(alignment: .top) { PulledSky(heat: heat, pull: pull).ignoresSafeArea() }
            .background(Color.screen)
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .chat: CoachView()
                case .body: BodyView().tint(Subject.body.color).navigationTransition(.zoom(sourceID: HomeRoute.body, in: zoom))
                }
            }
            .sheet(isPresented: $showsSettings) { SettingsView() }
            .task { await sleep.load() }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: opens)
        .task {
            guard !nagged, heat == .hot else { return }
            nagged = true
            // After the opening settles, so it is seen.
            try? await Task.sleep(for: .seconds(0.7))
            nags += 1
        }
        .onChange(of: heat == .done && !isCovered, initial: true) { _, won in
            guard won, flipDay != Days.key(.now) else { return }
            flipDay = Days.key(.now)
            flips += 1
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

    private func open(_ tab: AppTab, color: Color) {
        opens += 1
        onSelect(tab, frames.of[tab] ?? .zero, color)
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
            WeekDots(states: states, today: today, isCovered: isCovered)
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
                        .offset(x: figureIn ? 14 : 60)
                        .opacity(figureIn ? 1 : 0)
                        // Light crosses the marble once; over the black it does not show.
                        .overlay {
                            GeometryReader { box in
                                LinearGradient(colors: [.clear, .white, .clear], startPoint: .leading, endPoint: .trailing)
                                    .frame(width: box.size.width * 0.5)
                                    .offset(x: box.size.width * (shineDone ? 1.5 : -0.8))
                                    .blendMode(.overlay)
                            }
                            .allowsHitTesting(false)
                        }
                        .entering($figureIn)
                        .entering($shineDone, delay: 0.5)
                }
            }
        }
        .clipShape(.rect(cornerRadius: 28))
        .contentShape(.rect(cornerRadius: 28))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.of[.training] = $0 }
        .onTapGesture { open(.training, color: .black) }
        .accessibilityAction(named: Text("Training")) { open(.training, color: .black) }
    }

    // MARK: Meals, sleep and body

    private var meals: some View {
        let day = Days.key(now)
        let total = nutrition.log.total(on: day)
        let goal = nutrition.log.goal?.daily
        let left = goal.map { ($0.kcal - total.kcal).rounded() }
        let eaten = goal.map { $0.kcal > 0 ? min(1, total.kcal / $0.kcal) : 0 } ?? 0
        let empty = nutrition.log.entries(on: day).isEmpty
        return Button { open(.meals, color: Subject.food.deep) } label: {
            VStack(alignment: .leading, spacing: 0) {
                if empty {
                    Text("Nothing yet.").font(.poster(34))
                    mealQuestion.font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                    Image(systemName: "plus").font(.title2.weight(.bold)).foregroundStyle(Subject.food.deep)
                        .frame(width: 52, height: 52).background(Color.plate, in: .circle)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .accessibilityHidden(true)
                } else {
                    CountUp(value: abs(left ?? total.kcal.rounded())) { Int($0.rounded()).formatted() }.font(.poster(60))
                    Group {
                        if let left { left < 0 ? Text("kcal over") : Text("kcal left") } else { Text("kcal eaten") }
                    }
                    .font(.subheadline.weight(.semibold))
                    if let goal, goal.protein - total.protein >= 1 {
                        Text("\(Int((goal.protein - total.protein).rounded())) g of protein to go").font(.footnote).foregroundStyle(.white.opacity(0.75))
                    }
                }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // The block fills up with the day's food.
            .background { Liquid(level: mealsIn ? eaten : 0, color: Subject.food.fill) }
            .tile(.food)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityIdentifier("tile-meals")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.of[.meals] = $0 }
        .entering($mealsIn)
    }

    private var mealQuestion: Text {
        switch Calendar.current.component(.hour, from: now) {
        case ..<11: Text("Had breakfast?")
        case ..<16: Text("Had lunch?")
        default: Text("Had dinner?")
        }
    }

    private var lastNight: some View {
        let night = sleep.nights.first { $0.day == Days.key(now) }
        let hours = sleep.nights.suffix(7).map { $0.asleep / 3600 }
        return Button { open(.sleep, color: Subject.sleep.deep) } label: {
            Group {
                if let night {
                    SmallTile(subject: .sleep) {
                        CountUp(value: night.asleep) { sleepDuration($0) }
                    } detail: {
                        Text("Score \(SleepScore(night, previous: sleep.nights).total)")
                    } chart: {
                        HStack(alignment: .bottom, spacing: 4) {
                            ForEach(Array(hours.enumerated()), id: \.offset) { index, value in
                                UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
                                    .fill(index == hours.count - 1 ? Subject.sleep.color : Subject.sleep.fill)
                                    // Nine hours fill the chart.
                                    .frame(maxWidth: .infinity).frame(height: 40 * min(1, value / 9))
                                    .scaleEffect(y: sleepIn ? 1 : 0, anchor: .bottom)
                                    .animation(still ? nil : .spring(duration: 0.45).delay(Double(index) * 0.06), value: sleepIn)
                            }
                        }
                        .padding(.horizontal, 14)
                    }
                } else if sleep.isRead, !sleep.isLoading {
                    EmptyTile(subject: .sleep, title: Text("Sleep with your watch"), symbol: "moon.zzz.fill")
                } else {
                    Color.clear.tile(.sleep)
                }
            }
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityIdentifier("tile-sleep")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.of[.sleep] = $0 }
        .entering($sleepIn)
    }

    private func signed(_ change: Double) -> String {
        change.formatted(.number.sign(strategy: .always(includingZero: false)).precision(.fractionLength(1)))
    }

    private var bodyWeight: some View {
        let change = scale.weighings.change()
        return Button { opens += 1; path.append(.body) } label: {
            Group {
                if let last = scale.weighings.last {
                    SmallTile(subject: .body) {
                        CountUp(value: last.weightKg) { $0.kilograms }
                    } detail: {
                        if let change { Text("\(signed(change)) in a month") } else { Text(last.date, format: .dateTime.day().month(.abbreviated)) }
                    } chart: {
                        // Uncovered from the left, so the line draws itself.
                        Trend(values: scale.weighings.suffix(12).map(\.weightKg))
                            .mask { Rectangle().scaleEffect(x: bodyIn ? 1 : 0, anchor: .leading) }
                    }
                } else {
                    EmptyTile(subject: .body, title: Text("Step on the scale"), symbol: "scalemass.fill")
                }
            }
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityIdentifier("tile-body")
        .matchedTransitionSource(id: HomeRoute.body, in: zoom) { $0.clipShape(.rect(cornerRadius: 28)) }
        .entering($bodyIn)
    }
}

/// How far the scroll is pulled down. Apart, so only what moves with it is drawn again.
@Observable private final class Pull {
    var points = 0.0
}

/// Where each tappable block is on screen. Not observed: only read on a tap.
private final class Frames {
    var of: [AppTab: CGRect] = [:]
}

private struct PulledSky: View {
    let heat: Heat
    let pull: Pull

    var body: some View { Sky(heat: heat).frame(height: 540 + pull.points * 1.5) }
}

private struct Squashed: ViewModifier {
    let pull: Pull

    func body(content: Content) -> some View {
        let squash = min(1, pull.points / 120)
        content.scaleEffect(x: 1 + 0.14 * squash, y: 1 - 0.22 * squash, anchor: .bottom)
    }
}

private struct SkyButton: ViewModifier {
    func body(content: Content) -> some View {
        content.labelStyle(.iconOnly).foregroundStyle(.white).frame(width: 44, height: 44).background(.white.opacity(0.16), in: .circle)
    }
}

/// Counts up from zero the first time it shows, not on each return to Home, and rolls to a new value.
private struct CountUp: View {
    let value: Double
    let text: (Double) -> String
    @State private var shown = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RollingText(value: shown, text: text)
            .animation(reduceMotion || Moving.isFrozen ? nil : .easeOut(duration: 0.7), value: shown)
            .onAppear { shown = value }
            .onChange(of: value) { shown = value }
    }
}

/// Unlike `Counting`, it shrinks to fit a tile.
private struct RollingText: View, Animatable {
    var value: Double
    let text: (Double) -> String

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View { Text(verbatim: text(value)) }
}

/// A block with nothing yet: what to do about it, and its subject's sign.
private struct EmptyTile: View {
    let subject: Subject
    let title: Text
    let symbol: String

    var body: some View {
        title.font(.poster(26)).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
            .padding(.horizontal, 14).padding(.top, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(alignment: .bottomTrailing) {
                Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(subject.color).padding(12).accessibilityHidden(true)
            }
            .tile(subject)
    }
}

/// A number, a word about it, and its chart standing on the bottom edge.
private struct SmallTile<Value: View, Detail: View, Chart: View>: View {
    let subject: Subject
    @ViewBuilder let value: Value
    @ViewBuilder let detail: Detail
    @ViewBuilder let chart: Chart

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            value.font(.poster(32))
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
