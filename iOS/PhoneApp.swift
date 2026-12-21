import Core
import SwiftUI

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
    @State private var tab = 0

    @Environment(\.scenePhase) private var scenePhase

    /// Reading `wake` makes these re-evaluate whenever it ticks.
    /// Yesterday's review, then the oath, each taking the whole screen until done.
    private var morning: Bool { _ = wake; return WakeShared.reviewDue() != nil || WakeShared.oathDue() }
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
        scale.onWeighing = { Task { await library.server.sync() } }
        _scale = State(initialValue: scale)
        CoachNotifications.start(library: library)
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                Tab("Training", systemImage: "dumbbell", value: 0) { TrainingView() }
                Tab("Meals", systemImage: "fork.knife", value: 3) { MealsView() }
                Tab("Sleep", systemImage: "bed.double.fill", value: 4) { SleepView() }
                Tab("History", systemImage: "calendar", value: 1) { HistoryView() }
                Tab(Coach.name, systemImage: "bubble.left.and.text.bubble.right", value: 2) { CoachView() }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if blocked {
                    HStack {
                        Group {
                            if WakeShared.penalty().isEmpty {
                                Text("Locked until you leave home")
                            } else {
                                Text("Locked until you get to the gym")
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        Spacer()
                        Button("Not going today") { justifies = true }
                            .buttonStyle(PillButtonStyle())
                    }
                    .padding(.horizontal).padding(.vertical, 8).background(Color.card)
                }
            }
            .fullScreenCover(isPresented: Binding { morning } set: { _ in }) {
                if let day = WakeShared.reviewDue() {
                    MissReviewView(day: day, purpose: .yesterdaysMiss) { wake = .now }
                } else {
                    OathView { wake = .now }
                }
            }
            .sheet(isPresented: $justifies, onDismiss: { wake = .now }) {
                MissReviewView(day: WakeShared.today(), purpose: .unlockToday) { justifies = false }
            }
            .onReceive(NotificationCenter.default.publisher(for: .openMissReport)) { _ in justifies = true }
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
                guard scenePhase == .active else { return }
                wake = .now
                // A penalty day, 15h still at home, or a routine to rethink: Kilo's chat opens to talk, once for each.
                if !CommandLine.arguments.contains("-uiTest"), coach.opensForNews() { tab = 2 }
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
            .tint(.done)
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
            await WakeAlarm.reschedule()
            await WakeAlarm.scheduleRefresh()
        }
        .backgroundTask(.appRefresh(CoachNotifications.refreshTask)) { await CoachNotifications.refresh() }
    }
}
