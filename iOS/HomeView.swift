import Combine
import Core
import SwiftUI

/// What can be pushed over Home.
enum HomeRoute: Hashable { case chat, body }

/// The day at a glance: Kilo's word on the silk of his mood (the way into the chat), today's workout with him standing on it,
/// and a block each for meals, sleep, body and water, which opens in place into its last days.
struct HomeView: View {
    @Binding var path: [HomeRoute]
    /// What unlocks the apps, while it is due.
    let lock: LockStrip?
    let onSelect: (AppTab) -> Void
    /// The workout screen is over Home, so reactions wait.
    let isCovered: Bool
    /// Starts this workout, or opens the one in progress.
    let onTrain: (WorkoutLog?) -> Void
    @Environment(Library.self) private var library
    @Environment(ActiveWorkout.self) private var active
    @Environment(Nutrition.self) private var nutrition
    @Environment(SleepData.self) private var sleep
    @Environment(BathroomScale.self) private var scale
    @Environment(KiloLife.self) private var life
    @Environment(\.heat) private var heat
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var now = Date.now
    @State private var showsSettings = false
    @State private var pull = Pull()
    @State private var frames = Frames()
    /// The block that is open, and where it came from.
    @State private var story: (day: DayStory, from: CGRect)?
    /// The silk has scrolled out from under the clock.
    @State private var isOnPaper = false
    @State private var opens = 0
    @State private var pours = 0
    @State private var hasAsked = false
    @State private var figureIn = false
    /// The day he already cheered for being done.
    @AppStorage("homeFlipDay") private var cheeredDay = ""

    private var still: Bool { reduceMotion || Moving.isFrozen }

    // The memberwise initializer would be private, like the properties above.
    init(
        path: Binding<[HomeRoute]>, lock: LockStrip?, isCovered: Bool, onSelect: @escaping (AppTab) -> Void,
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
                    VStack(spacing: 0) {
                        header
                        KiloSpot(id: "home", width: 128, mood: heat.face, lines: lines)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 14).padding(.top, 18)
                            // His feet touch the block, whatever the drawing leaves under them.
                            .padding(.bottom, -3)
                    }
                    // The blocks come after, so they lie over the end of the silk.
                    .background { PulledSilk(heat: heat, pull: pull) }
                    .padding(.bottom, -10)
                    training
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                        meals
                        lastNight
                        bodyWeight
                        water
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: Double.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
                if !still { pull.points = max(0, -offset) }
                if isOnPaper != (offset > 250) { isOnPaper = offset > 250 }
            }
            .onScrollPhaseChange { old, new in
                if old == .interacting, new != .interacting, pull.points > 40 { life.hop() }
            }
            .blur(radius: story == nil ? 0 : 14)
            .allowsHitTesting(story == nil)
            .accessibilityHidden(story != nil)
            .background(Color.screen)
            .overlay {
                if let story {
                    Color.clear.contentShape(.rect).accessibilityHidden(true)
                    StoryBlock(story: story.day, from: story.from) { close() } open: { way in
                        close()
                        switch way {
                        case .tab(let tab): onSelect(tab)
                        case .body: path.append(.body)
                        }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            // Clear, not hidden: the clock and the battery follow the scheme only of a bar that has a background.
            .toolbarBackground(.clear, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            // The clock and the battery are chalk on the silk.
            .toolbarColorScheme(isOnPaper || story != nil ? .light : .dark, for: .navigationBar)
            .toolbar {
                if story == nil {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button { path = [.chat] } label: { Label("Chat with \(Coach.name)", systemImage: "bubble.fill") }
                        Button { showsSettings = true } label: { Label("Settings", systemImage: "gearshape.fill") }
                    }
                }
            }
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .chat: CoachView()
                case .body: BodyView().tint(Subject.body.color)
                }
            }
            .sheet(isPresented: $showsSettings) { SettingsView() }
            .task { await sleep.load() }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: opens)
        .sensoryFeedback(.impact(weight: .medium), trigger: pours)
        .task(id: scenePhase) { await ask() }
        .onChange(of: heat == .done && !isCovered, initial: true) { _, won in
            guard won, cheeredDay != Days.key(.now) else { return }
            cheeredDay = Days.key(.now)
            life.hop()
            life.say(String(localized: "Paid in full."))
        }
        .onAppear {
            now = .now
            library.importRecordsIfNeeded()
        }
        .onChange(of: scenePhase) { if scenePhase == .active { now = .now } }
        .onReceive(NotificationCenter.default.publisher(for: CommitmentStore.didChange).receive(on: RunLoop.main)) { _ in now = .now }
    }

    /// Left alone with a workout to do, he goes and stomps on its button. Once each time the app is opened.
    private func ask() async {
        guard scenePhase == .active, !hasAsked, (try? await Task.sleep(for: .seconds(7))) != nil else { return }
        guard life.seat == "home", !life.isAway, path.isEmpty, story == nil, !showsSettings, !isCovered, !isOnPaper, pull.start else { return }
        hasAsked = true
        life.visit("start", width: 84, times: 3, stay: 1.6) {
            pull.stomps += 1
            if pull.stomps == 3 { life.say(String(localized: "Press here.")) }
        }
    }

    private var lines: [String] {
        heat == .done
            ? [String(localized: "Paid. Leave me alone."), String(localized: "More tomorrow."), String(localized: "Proud. Don't tell anyone.")]
            : [String(localized: "I see you."), String(localized: "Stop poking me and train."), String(localized: "I weigh more than your excuse.")]
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            KiloWordCard()
            if let readiness, readiness.level == .easy, let reason = readiness.reasons.first {
                Label { Text("Go light: \(describe(reason))") } icon: { Image(systemName: "tortoise.fill") }
                    .font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.85))
                    .accessibilityIdentifier("readiness")
            }
            lock
        }
        .padding(.horizontal, 10).padding(.top, 2)
        .onSilk()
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
        let today = Days.key(now)
        // Newest first, so only today's are looked at.
        let done = library.workouts.first.flatMap { Days.key($0.startedAt) == today ? $0 : nil }
        let plan = done == nil ? DayFacts.todaysPlan(plans: library.payload.plans, day: today, rules: store.rules, after: library.workouts) : nil
        let figure = active.log?.upcoming.first?.exercise ?? (plan?.exercises.map(\.name) ?? done?.exercises.map(\.name) ?? []).first(where: FigureView.has)
        let canStart = active.log != nil || plan != nil
        return VStack(alignment: .leading, spacing: 4) {
            Group {
                if let log = active.log {
                    Text(log.startedAt, style: .timer).monospacedDigit()
                } else if done != nil {
                    Text("Done today")
                } else {
                    Text("Today")
                }
            }
            .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            Group {
                if let title = active.log?.title ?? done?.title ?? plan?.name {
                    Text(verbatim: title)
                } else {
                    Text("Rest day")
                }
            }
            .font(.poster(40)).lineLimit(2).minimumScaleFactor(0.6)
            .frame(maxWidth: 210, alignment: .leading)
            if let plan, active.log == nil {
                let duration = Duration.seconds(plan.estimatedDuration).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
                Text("\(plan.exercises.count) exercises · \(duration)").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            }
            if canStart {
                Spacer(minLength: 12)
                Button(active.log == nil ? "Start" : "Continue workout") {
                    onTrain(active.log == nil ? plan.map { WorkoutLog(plan: $0, history: library.workouts) } : nil)
                }
                .buttonStyle(PillButtonStyle(isPrimary: true))
                .kiloTarget("start", life)
                .modifier(Stomped(pull: pull))
                .accessibilityLabel(active.log == nil ? Text("Start \(plan?.name ?? "")") : Text("Continue workout"))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: canStart ? 212 : 0, alignment: .topLeading)
        .background(alignment: .bottomTrailing) {
            if let figure {
                FigureView(figure, size: .large, moves: canStart)
                    .frame(width: canStart ? 226 : 150)
                    .clipShape(.rect(cornerRadius: 24))
                    .offset(x: figureIn ? 18 : 60, y: 6)
                    .opacity(figureIn ? 1 : 0)
                    .entering($figureIn)
            }
        }
        .surface(cornerRadius: 32)
        .clipShape(.rect(cornerRadius: 32))
        .contentShape(.rect(cornerRadius: 32))
        .onTapGesture { onSelect(.training) }
        .accessibilityAction(named: Text("Training")) { onSelect(.training) }
        .onChange(of: canStart, initial: true) { pull.start = canStart }
    }

    // MARK: Meals, sleep, body and water

    private func open(_ day: DayStory) {
        opens += 1
        let from = frames.of[day.id] ?? .zero
        withAnimation(still ? nil : .easeOut(duration: 0.3)) { story = (day, from) }
    }

    private func close() { withAnimation(still ? nil : .easeOut(duration: 0.2)) { story = nil } }

    /// A block of Home. `story` is read on the tap, never while drawing.
    private func tile(
        _ subject: Subject, _ name: LocalizedStringKey, id: String, chip: Text?, tap: @escaping () -> Void, @ViewBuilder content: () -> some View
    ) -> some View {
        Button(action: tap) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(name).font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                    chip?.font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 3)
                        .overlay(Capsule().strokeBorder(.white.opacity(0.4)))
                }
                .lineLimit(1).minimumScaleFactor(0.7)
                content()
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 158, maxHeight: 158, alignment: .topLeading)
            .contentShape(.rect)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityIdentifier("tile-\(id)")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.of["\(subject)"] = $0 }
    }

    private var meals: some View {
        let day = Days.key(now)
        let log = nutrition.log
        let total = log.total(on: day)
        let goal = log.goal?.daily
        let left = goal.map { ($0.kcal - total.kcal).rounded() }
        let empty = log.entries(on: day).isEmpty
        return tile(.food, "Meals", id: "meals", chip: empty ? nil : Text(verbatim: "↑ " + Int(total.kcal.rounded()).formatted())) {
            let days = (-6...0).map { Days.adding($0, to: day) }.map { DayStory.Day(id: $0, value: log.total(on: $0).kcal.rounded()) }.filter { $0.value > 0 }
            guard days.count > 1 else { return onSelect(.meals) }
            let short = goal.map { Int(($0.protein - total.protein).rounded()) } ?? 0
            open(DayStory(
                subject: .food, title: "Meals", unit: "kcal", days: days, format: { Int($0).formatted() },
                note: short > 0 ? "\(short) g of protein to go" : nil, way: .tab(.meals), action: "Open meals"))
        } content: {
            if empty, goal == nil {
                Text("Nothing yet.").font(.poster(34)).lineLimit(1).minimumScaleFactor(0.6).padding(.top, 16)
                mealQuestion.font(.subheadline.weight(.semibold))
            } else {
                Dots(Int(abs(left ?? total.kcal.rounded())).formatted(), size: 5).padding(.top, 22)
                Group {
                    if empty { mealQuestion } else if let left { left < 0 ? Text("kcal over") : Text("kcal left") } else { Text("kcal eaten") }
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.85)).padding(.top, 10)
            }
        }
        .block(.food)
    }

    private var mealQuestion: Text {
        switch Calendar.current.component(.hour, from: now) {
        case ..<11: Text("Had breakfast?")
        case ..<16: Text("Had lunch?")
        default: Text("Had dinner?")
        }
    }

    private var lastNight: some View {
        let nights = sleep.nights.suffix(7)
        let night = nights.last { $0.day == Days.key(now) }
        let change = night.flatMap { night in nights.last { $0.day < night.day }.map { ((night.asleep - $0.asleep) / 60).rounded() } }
        return tile(.sleep, "Sleep", id: "sleep", chip: change.map { Text(verbatim: "\($0 < 0 ? "↓" : "↑") \(Int(abs($0))) min") }) {
            guard nights.count > 1 else { return onSelect(.sleep) }
            open(DayStory(
                subject: .sleep, title: "Sleep", days: nights.map { DayStory.Day(id: $0.day, value: $0.asleep) }, format: shortNight, note: nil,
                way: .tab(.sleep), action: "Open sleep"))
        } content: {
            if let night {
                Hypnogram(night: night).frame(height: 40).padding(.top, 14)
                Dots(shortNight(night.asleep), size: 3.9).padding(.top, 14)
            } else {
                Text("Sleep with your watch").font(.poster(28)).lineLimit(2).multilineTextAlignment(.leading).padding(.top, 16)
            }
        }
        .block(.sleep)
    }

    private var bodyWeight: some View {
        let weighings = scale.weighings
        let change = weighings.change()
        return tile(.body, "Weight", id: "body", chip: change.map { Text(verbatim: "\($0 < 0 ? "↓" : "↑") " + abs($0).formatted(.number.precision(.fractionLength(1)))) }) {
            // The last weighing of each day.
            let days = weighings.reduce(into: [DayStory.Day]()) { days, weighing in
                let key = Days.key(weighing.date)
                if days.last?.id == key { days.removeLast() }
                days.append(DayStory.Day(id: key, value: weighing.weightKg))
            }.suffix(7)
            guard days.count > 1 else {
                opens += 1
                return path.append(.body)
            }
            open(DayStory(
                subject: .body, title: "Weight", unit: "kg", days: Array(days), format: Self.weight, note: nil, way: .body, action: "Open body"))
        } content: {
            if let last = weighings.last {
                HStack(alignment: .lastTextBaseline, spacing: 5) {
                    Dots(Self.weight(last.weightKg), size: 5)
                    Text(verbatim: "kg").font(.footnote.weight(.bold))
                }
                .accessibilityElement(children: .combine)
                .padding(.top, 18)
                Trend(values: weighings.suffix(12).map(\.weightKg)).padding(.horizontal, -16).padding(.top, 10)
            } else {
                Text("Step on the scale").font(.poster(28)).lineLimit(2).multilineTextAlignment(.leading).padding(.top, 16)
            }
        }
        .block(.body)
    }

    private static func weight(_ kg: Double) -> String { kg.formatted(.number.precision(.fractionLength(1))) }

    private var water: some View {
        let bottles = nutrition.log.bottles(on: Days.key(now)).count
        let goal = Double(WaterBottle.dailyGoal) * WaterBottle.liters
        let level = Double(bottles) / Double(WaterBottle.dailyGoal)
        return tile(.sleep, "Water", id: "water", chip: Text("of \(goal.formatted()) L")) {
            pours += 1
            nutrition.day = nutrition.today
            nutrition.addBottle()
            life.visit("surface", width: 66, stay: 1.7) {
                life.feel(.surprised, for: 0.6)
                life.say(level + 0.5 >= 1 ? String(localized: "Goal hit. I'm floating.") : String(localized: "Splash."))
            }
        } content: {
            HStack(alignment: .lastTextBaseline, spacing: 5) {
                Dots((Double(bottles) * WaterBottle.liters).formatted(), size: 6)
                Text(verbatim: "L").font(.footnote.weight(.bold))
            }
            .accessibilityElement(children: .combine)
            .padding(.top, 20)
            Text("Tap: a bottle").font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.85)).padding(.top, 10)
        }
        .background {
            GeometryReader { box in
                Liquid(level: min(1, max(0.12, level)), color: Color(hex: 0x4D8DF0))
                // Where he floats: the surface once the new bottle is in.
                Color.clear.frame(height: 1).frame(maxWidth: .infinity)
                    .kiloTarget("surface", life)
                    .offset(x: box.size.width * 0.2, y: box.size.height * (1 - min(0.8, level + 0.5)) + 12)
            }
        }
        .onSilk()
        .background(Color(hex: 0x0F2C6E))
        .clipShape(.rect(cornerRadius: 32))
    }
}

/// "6H49", as the dots write it.
func shortNight(_ seconds: TimeInterval) -> String {
    let minutes = Int((seconds / 60).rounded())
    return "\(minutes / 60)H" + String(format: "%02d", minutes % 60)
}

/// How far the scroll is pulled down, and what he stomped on. Apart, so only what moves with it is drawn again.
@Observable private final class Pull {
    var points = 0.0
    var stomps = 0
    /// There is a workout to start.
    @ObservationIgnored var start = false
}

/// Where each tappable block is on screen. Not observed: only read on a tap.
private final class Frames {
    var of: [String: CGRect] = [:]
}

/// Goes up under the clock and down behind the workout's block, and stretches with the pull.
private struct PulledSilk: View {
    let heat: Heat
    let pull: Pull

    var body: some View {
        Silk(inks: heat.silk)
            .animation(.easeInOut(duration: 1.2), value: heat)
            .clipShape(.rect(bottomLeadingRadius: 44, bottomTrailingRadius: 44))
            .padding(.horizontal, -12).padding(.bottom, -84)
            .padding(.top, -160 - pull.points)
    }
}

/// Gives under his feet.
private struct Stomped: ViewModifier {
    let pull: Pull

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 0.0, trigger: pull.stomps) { button, press in
            button.scaleEffect(x: 1 + 0.06 * press, y: 1 - 0.2 * press, anchor: .bottom)
        } keyframes: { _ in
            CubicKeyframe(1, duration: 0.08)
            SpringKeyframe(0, duration: 0.25)
        }
    }
}

private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

/// The night's stages, small and in chalk: awake on top, deep at the bottom.
private struct Hypnogram: View {
    let night: Night

    var body: some View {
        Canvas { context, size in
            let segments = night.segments.filter { $0.stage != .inBed }.sorted { $0.start < $1.start }
            guard let start = segments.first?.start, let end = segments.map(\.end).max(), end > start else { return }
            for segment in segments {
                let level = switch segment.stage {
                case .awake: 0.0
                case .rem: 1.0
                case .deep: 3.0
                default: 2.0
                }
                let step = size.height / 4, scale = size.width / end.timeIntervalSince(start)
                let rect = CGRect(
                    x: segment.start.timeIntervalSince(start) * scale, y: level * step + 1,
                    width: max(2, segment.end.timeIntervalSince(segment.start) * scale), height: step - 2)
                context.fill(Path(roundedRect: rect, cornerRadius: 2.5), with: .color(.white.opacity(1 - 0.22 * level)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The recent weighings as a line, edge to edge.
private struct Trend: View {
    let values: [Double]

    var body: some View {
        Canvas { context, size in
            guard values.count > 1, let low = values.min(), let high = values.max() else { return }
            let points = values.enumerated().map { index, value in
                CGPoint(
                    x: (size.width - 22) * Double(index) / Double(values.count - 1),
                    y: high > low ? 6 + (size.height - 12) * (high - value) / (high - low) : size.height / 2)
            }
            var line = Path()
            line.addLines(points)
            context.stroke(line, with: .color(.white), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            if let last = points.last {
                context.fill(Path(ellipseIn: CGRect(x: last.x - 5, y: last.y - 5, width: 10, height: 10)), with: .color(.white))
            }
        }
        .frame(height: 38)
        .accessibilityHidden(true)
    }
}
