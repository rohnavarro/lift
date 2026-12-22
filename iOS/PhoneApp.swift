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

    @Environment(\.scenePhase) private var scenePhase

    /// Reading `wake` makes these re-evaluate whenever it ticks.
    /// Yesterday's review, then the oath, each taking the whole screen until done.
    private var morning: Bool { _ = wake; return WakeShared.forcedReview() != nil || WakeShared.oathDue() }
    private var dayIsDone: Bool { _ = wake; return CommitmentStore.shared.status.doneToday }
    /// In the test period, would be blocked.
    private var blocked: Bool { _ = wake; return WakeShared.shouldBlock() && !morning }

    init() {
        if WakeShared.isDemo { WakeShared.startDemo() }
        let sensors = Sensors()
        let library = Library()
        _library = State(initialValue: library)
        _active = State(initialValue: ActiveWorkout(library: library))
        _sensors = State(initialValue: sensors)
        _recorder = State(initialValue: Recorder(sensors: sensors))
        _counter = State(initialValue: LiveCounter(sensors: sensors))
        // Here, not in a view: leaving home wakes the app in the background, where no view exists, and must lift the block.
        NotificationCenter.default.addObserver(forName: CommitmentStore.didChange, object: nil, queue: .main) { _ in
            Task { @MainActor in await WakeAlarm.reschedule() }
        }
        CommitmentLocation.shared.start()
        _coach = State(initialValue: CoachSession(library: library))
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
        tab = .home
        homePath = [.chat]
    }

    var body: some Scene {
        WindowGroup {
            // Stacked, not a safe area inset: that one covers each tab's navigation bar, and with it the way into Settings.
            VStack(spacing: 0) {
                if blocked {
                    LockStrip { justifies = true } onReview: { reviews = true }
                }
                TabView(selection: $tab) {
                    // Icons only; the names are for VoiceOver.
                    Tab(value: AppTab.home) { HomeView(path: $homePath) { tab = $0 } } label: { Image(systemName: "house.fill") }
                        .accessibilityLabel(Text("Overview"))
                    Tab(value: AppTab.training) { TrainingView() } label: { Image(systemName: "dumbbell") }
                        .accessibilityLabel(Text("Training"))
                    Tab(value: AppTab.meals) { MealsView() } label: { Image(systemName: "fork.knife") }
                        .accessibilityLabel(Text("Meals"))
                    Tab(value: AppTab.sleep) { SleepView() } label: { Image(systemName: "bed.double.fill") }
                        .accessibilityLabel(Text("Sleep"))
                }
                .runningWorkout(active.log) { showsWorkout = true }
                .workoutCover(isPresented: $showsWorkout)
            }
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
                if !CommandLine.arguments.contains("-uiTest"), coach.opensForNews() { openChat() }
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
            .environment(\.dayIsDone, dayIsDone)
            .preferredColorScheme(.dark)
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

/// What unlocks the apps today, above every tab; in the test period, what would.
private struct LockStrip: View {
    let onNotGoing: () -> Void
    let onReview: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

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
        .padding(.horizontal).padding(.vertical, 8)
        .surface()
        .padding(.horizontal, 8).padding(.bottom, 4)
        .background(Color.screen)
    }
}
