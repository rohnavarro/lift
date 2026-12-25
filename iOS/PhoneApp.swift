import Core
import SwiftUI

enum AppTab: Hashable { case home, training, meals, sleep }

@main
struct PhoneApp: App {
    @State private var library: Library
    @State private var active: ActiveWorkout
    @State private var sensors: Sensors
    @State private var recorder: Recorder
    @State private var counter: LiveCounter
    @State private var coach: CoachSession
    @State private var scale: BathroomScale
    @State private var nutrition = Nutrition()
    @State private var sleep = SleepData()

    @State private var wake = Date.now
    @State private var justifies = false
    /// Yesterday's report, opened from the strip in the test period.
    @State private var reviews = false
    @State private var tab = AppTab.home
    /// Here, not in HomeView: the chat must open even before Home has appeared.
    @State private var homePath: [HomeRoute] = []
    @State private var showsWorkout = false
    @State private var life = KiloLife()

    @Environment(\.scenePhase) private var scenePhase

    /// Reading `wake` makes these re-evaluate whenever it ticks.
    /// Yesterday's review, then the oath, each taking the whole screen until done.
    private var morning: Bool { _ = wake; return WakeShared.forcedReview() != nil || WakeShared.oathDue() }
    private var heat: Heat {
        _ = wake
        // UI tests: "-heat hot" draws the afternoon at any hour.
        if let demo = UserDefaults.standard.string(forKey: "heat").flatMap(Heat.init) { return demo }
        let store = CommitmentStore.shared, today = Days.key(.now)
        return DayFacts(day: today, rules: store.rules, proofs: store.days.mapValues(\.counted), reported: store.reportFiled(on: today))
            .heat(hour: Calendar.current.component(.hour, from: .now))
    }
    /// In the test period, would be blocked.
    private var blocked: Bool { _ = wake; return WakeShared.shouldBlock() && !morning }

    init() {
        if WakeShared.isDemo { WakeShared.startDemo() }
        let sensors = Sensors()
        let library = Library()
        _library = State(initialValue: library)
        let active = ActiveWorkout(library: library)
        _active = State(initialValue: active)
        _sensors = State(initialValue: sensors)
        _recorder = State(initialValue: Recorder(sensors: sensors))
        _counter = State(initialValue: LiveCounter(sensors: sensors))
        // Here, not in a view: leaving home wakes the app in the background, where no view exists, and must lift the block.
        NotificationCenter.default.addObserver(forName: CommitmentStore.didChange, object: nil, queue: .main) { _ in
            Task { @MainActor in await WakeAlarm.reschedule() }
        }
        CommitmentLocation.shared.start()
        WhereAreYou.start(library: library)
        let coach = CoachSession(library: library, active: active)
        _coach = State(initialValue: coach)
        KiloMessages.shared.start(session: coach)
        let scale = BathroomScale()
        scale.onWeighing = {
            Task { await library.server.sync() }
            // A weighing cancels the reminder to weigh.
            Task { await CoachNotifications.reschedule(library: library) }
        }
        _scale = State(initialValue: scale)
        CoachNotifications.start(library: library)
    }

    /// Kilo as an icon: a template image, so it tints like the symbols.
    @MainActor static let kiloIcon: UIImage = {
        let kilo = Mascot(color: .black, eyes: .black, animated: false, cutsEyes: true).frame(width: 32, height: 17)
        let renderer = ImageRenderer(content: kilo)
        renderer.scale = 3
        return renderer.uiImage?.withRenderingMode(.alwaysTemplate) ?? UIImage()
    }()

    private func openChat() {
        KiloMessages.shared.opensChat = false
        tab = .home
        homePath = [.chat]
    }

    /// The tab's name for his spot on it.
    private static func seat(_ tab: AppTab) -> String {
        switch tab {
        case .home: "home"
        case .training: "training"
        case .meals: "meals"
        case .sleep: "sleep"
        }
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                // Icons only; the names are for VoiceOver.
                Tab(value: AppTab.home) {
                    HomeView(
                        path: $homePath, lock: blocked ? LockStrip { justifies = true } onReview: { reviews = true } : nil,
                        isCovered: showsWorkout, onSelect: { tab = $0 }
                    ) { log in
                        if let log { active.start(log) }
                        showsWorkout = true
                    }
                } label: { Image(systemName: "house.fill") }
                    .accessibilityLabel(Text("Overview"))
                Tab(value: AppTab.training) { TrainingView().tint(Subject.training.color) } label: { Image(systemName: "dumbbell.fill") }
                    .accessibilityLabel(Text("Training"))
                Tab(value: AppTab.meals) { MealsView().tint(Subject.food.color) } label: { Image(systemName: "fork.knife") }
                    .accessibilityLabel(Text("Meals"))
                Tab(value: AppTab.sleep) { SleepView() } label: { Image(systemName: "moon.fill") }
                    .accessibilityLabel(Text("Sleep"))
            }
            .overlay { KiloActor(life: life, mood: heat.face) }
            .onChange(of: tab) { life.go(to: Self.seat(tab)) }
            .runningWorkout(active.log) { showsWorkout = true }
            .workoutCover(isPresented: $showsWorkout)
            .fullScreenCover(isPresented: Binding { morning } set: { _ in }) {
                if let day = WakeShared.forcedReview() {
                    MissReviewView(day: day, purpose: .yesterdaysMiss) { wake = .now }
                } else {
                    OathView { wake = .now }
                }
            }
            .sheet(isPresented: $justifies, onDismiss: { wake = .now }) {
                MissReviewView(day: WakeShared.today(), purpose: .unlockToday) { justifies = false }
            }
            .sheet(isPresented: $reviews, onDismiss: { wake = .now }) {
                if let day = WakeShared.reviewDue() {
                    MissReviewView(day: day, purpose: .yesterdaysMiss) { reviews = false }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .openMissReport)) { _ in justifies = true }
            .onReceive(NotificationCenter.default.publisher(for: .openWorkout)) { _ in showsWorkout = true }
            .onReceive(NotificationCenter.default.publisher(for: .openKilo)) { _ in openChat() }
            .task(id: scenePhase) {
                while scenePhase == .active, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    wake = .now
                }
            }
            .messageAlert($active.message)
            .alert("Data from the watch could not be saved.", isPresented: $library.failedToReceive) {}
            .alert("Could not save. Free up some space and try again.", isPresented: $library.failedToSave) {}
            // The server may be in reach now.
            .onChange(of: scenePhase) {
                // Meals and the chat written since the app opened don't wait for the next time.
                if scenePhase == .background { Task { await library.server.sync() } }
                guard scenePhase == .active else { return }
                wake = .now
                // A penalty day, 15h still at home, or a routine to rethink: Kilo's chat opens to talk, once for each.
                coach.hear()
                if KiloMessages.shared.opensChat || !CommandLine.arguments.contains("-uiTest") && coach.opensForNews() { openChat() }
                EmergencyExit.releaseIfDue()
                Task { await WakeAlarm.reschedule() }
                Task { await library.server.sync() }
                Task { await CommitmentLocation.shared.checkNow() }
                Task { await CoachNotifications.reschedule(library: library) }
                // Last night reaches the coach and the server, and its heart rate the watch's plan for tonight.
                Task {
                    await sleep.load()
                    WakeAlarm.tellWatch()
                    await library.server.sync()
                }
            }
            .tint(.sky)
            .environment(\.heat, heat)
            .environment(life)
            .preferredColorScheme(.light)
            .environment(library)
            .environment(active)
            .environment(sensors)
            .environment(recorder)
            .environment(counter)
            .environment(coach)
            .environment(scale)
            .environment(nutrition)
            .environment(sleep)
        }
        .backgroundTask(.appRefresh(WakeAlarm.refreshTask)) {
            await CommitmentLocation.shared.applyConditions()
            await WakeAlarm.reschedule()
            await WakeAlarm.scheduleRefresh()
        }
        .backgroundTask(.appRefresh(CoachNotifications.refreshTask)) { await CoachNotifications.refresh() }
    }
}

private extension View {
    /// The workout in progress, pinned above the tab bar; the workout screen covers both.
    @ViewBuilder func runningWorkout(_ log: WorkoutLog?, open: @escaping () -> Void) -> some View {
        // shortcut: 26.0 can't hide an empty accessory, so it has no bar, only the card in Training.
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: log != nil) {
                if let log { RunningBar(log: log, open: open) }
            }
        } else {
            self
        }
    }
}

private struct RunningBar: View {
    let log: WorkoutLog
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                VStack(alignment: .leading) {
                    Text(log.title).font(.subheadline.weight(.semibold))
                    if let exercise = log.upcoming.first?.exercise { Text(exercise).font(.caption).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Text(log.startedAt, style: .timer).font(.number(.body)).multilineTextAlignment(.trailing)
            }
            .padding(.horizontal, 16)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Continue workout"))
    }
}

/// What unlocks the apps today, on Home; in the test period, what would.
struct LockStrip: View {
    let onNotGoing: () -> Void
    let onReview: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    init(onNotGoing: @escaping () -> Void, onReview: @escaping () -> Void) {
        self.onNotGoing = onNotGoing
        self.onReview = onReview
    }

    var body: some View {
        // Side by side, large text squeezes the button until its label is cut.
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        // Outside the test the review takes the whole screen before this strip shows.
        let review = WakeShared.reviewDue() != nil
        layout {
            Group {
                if WakeShared.isTest() {
                    if review {
                        Text("Test: it would be locked until yesterday's report")
                    } else if WakeShared.penalty().isEmpty {
                        Text("Test: it would be locked until you leave home")
                    } else {
                        Text("Test: penalty day, it would be locked until the gym")
                    }
                } else if WakeShared.penalty().isEmpty {
                    Text("Locked until you leave home")
                } else {
                    Text("Locked until you get to the gym")
                }
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(review ? "Write report" : "Not going today", action: review ? onReview : onNotGoing)
                .buttonStyle(PillButtonStyle(fills: large))
        }
        .padding(.leading, 16).padding([.trailing, .vertical], 8)
        .background(.black.opacity(0.28), in: .rect(cornerRadius: 26))
        .onSilk()
    }
}
