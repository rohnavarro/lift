import Core
import HealthKit
import SwiftUI
import WatchKit

@main
struct WatchApp: App {
    @State private var sensors: Sensors
    @State private var recorder: Recorder
    @State private var counter: LiveCounter
    @State private var link = WatchLink()
    @WKApplicationDelegateAdaptor private var delegate: Delegate

    init() {
        let sensors = Sensors()
        _sensors = State(initialValue: sensors)
        _recorder = State(initialValue: Recorder(sensors: sensors))
        _counter = State(initialValue: LiveCounter(sensors: sensors))
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(sensors)
                .environment(recorder)
                .environment(counter)
                .environment(link)
        }
    }
}

/// The iPhone opens this app when a workout starts there; `WatchLink` then receives which one.
private final class Delegate: NSObject, WKApplicationDelegate {
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {}

    /// The smart alarm's session, started by the system at its time even with the app closed.
    func handle(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        MainActor.assumeIsolated { SmartAlarm.shared.adopt(extendedRuntimeSession) }
    }

    /// A new plan from the iPhone woke the app: give the context a moment to arrive, then schedule for it.
    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            guard task is WKWatchConnectivityRefreshBackgroundTask else {
                task.setTaskCompletedWithSnapshot(false)
                continue
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(5))
                SmartAlarm.shared.arm()
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }
}

struct HomeView: View {
    private enum Route: Hashable {
        case plan(Plan), resume, recordings, quickRecording, follow
        case record(Exercise)
    }

    @Environment(Sensors.self) private var sensors
    @Environment(LiveCounter.self) private var counter
    @Environment(WatchLink.self) private var link
    @State private var path: [Route] = []
    @State private var saved = WorkoutModel.saved()
    @State private var confirmsDiscard = false
    @State private var alarm = SmartAlarm.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if link.workout != nil {
                    NavigationLink(value: Route.follow) { row("Workout on the iPhone", "iphone", .done) }
                }
                if let plan = nearPlan, isNight(plan) {
                    morning(plan)
                }
                Section {
                    NavigationLink(value: Route.quickRecording) { row("Start recording", "record.circle", .red) }
                } footer: {
                    VStack(alignment: .leading) {
                        Text("Version \(Bundle.main.version)")
                        if let other = link.otherVersion {
                            Text("The iPhone has version \(other). Update both in TestFlight.").foregroundStyle(.orange)
                        }
                    }
                }
                if let saved {
                    Section("Unfinished workout") {
                        NavigationLink(value: Route.resume) { row("\(saved.plan.name)", "pause.circle.fill", .orange) }
                        Button("Discard", role: .destructive) { confirmsDiscard = true }
                            .confirmationDialog("Discard this workout?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                                Button("Discard workout", role: .destructive) {
                                    WorkoutModel.deleteSaved()
                                    self.saved = nil
                                }
                            }
                    }
                }
                if sensors.isWorkoutActive {
                    Button("End workout", role: .destructive) { Task { await sensors.endWorkout(save: false) } }
                }
                Section("Workouts") {
                    // One at a time: starting another would overwrite the unfinished one.
                    if saved == nil {
                        ForEach(link.payload.plans) { plan in
                            NavigationLink(value: Route.plan(plan)) { row("\(plan.name)", "dumbbell.fill", .partial) }
                        }
                    }
                    if link.payload.plans.isEmpty {
                        Text("Add a workout on the iPhone.").font(.footnote)
                    }
                }
                NavigationLink(value: Route.recordings) { row("Record a set", "waveform.path", .cyan) }
                if let plan = nearPlan, !isNight(plan) {
                    morning(plan)
                }
            }
            .navigationTitle("Kilo")
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .plan(let plan): workout(WorkoutRun(plan: plan))
                case .follow: FollowView(model: FollowModel(counter: counter, link: link))
                case .resume: if let saved { workout(saved) }
                case .recordings:
                    List(Exercise.allCases) { exercise in
                        NavigationLink(value: Route.record(exercise)) { Text(exercise.name) }
                    }
                    .navigationTitle("Record")
                case .quickRecording:
                    RecordView(exercise: nil, placement: .wrist, parameters: link.payload.parameters(for: nil)) {
                        link.sendPending()
                    }
                case .record(let exercise):
                    RecordView(
                        exercise: exercise, placement: .wrist,
                        parameters: link.payload.parameters(for: exercise.pattern)
                    ) { link.sendPending() }
                }
            }
            .onChange(of: link.workout?.startedAt, initial: true) {
                if link.workout == nil {
                    path.removeAll { $0 == .follow }
                } else if path.isEmpty {
                    path = [.follow]
                }
            }
            .onChange(of: sensors.isWorkoutActive ? link.workout?.startedAt : nil, initial: true) { _, start in
                if let start { link.sendRecords(start) }
            }
            .onAppear {
                link.onWorkoutEnded = { save in Task { await sensors.endWorkout(save: save) } }
            }
            .onChange(of: scenePhase) {
                guard scenePhase == .active else { return }
                link.askForWorkout()
                alarm.arm()
            }
            .fullScreenCover(isPresented: Binding { alarm.phase != .idle && alarm.phase != .watching } set: { _ in }) {
                WakeUpView()
            }
            .onChange(of: path) { if path.isEmpty { saved = WorkoutModel.saved() } }
        }
    }

    /// The alarm worth showing: from 3 hours after it until 36 hours before, never during a workout.
    private var nearPlan: WakePlan? {
        guard link.workout == nil, !sensors.isWorkoutActive, let plan = alarm.plan,
              plan.alarm > .now.addingTimeInterval(-3 * 3600), plan.alarm < .now.addingTimeInterval(36 * 3600) else { return nil }
        return plan
    }

    /// From 20:00 until the alarm, the alarm comes first: opening Kilo at bedtime is how it gets armed.
    private func isNight(_ plan: WakePlan) -> Bool {
        plan.alarm > .now && plan.alarm < .now.addingTimeInterval(14 * 3600)
            && (Calendar.current.component(.hour, from: .now) >= 20 || Calendar.current.isDate(.now, inSameDayAs: plan.alarm))
    }

    /// The next alarm, whether the watch is ready for it, and the way to prove getting up before it rings.
    private func morning(_ plan: WakePlan) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 2) {
                if plan.window > 0 {
                    let from = plan.alarm.addingTimeInterval(-plan.window).formatted(date: .omitted, time: .shortened)
                    Text(verbatim: "\(from) – \(plan.alarm.formatted(date: .omitted, time: .shortened))")
                        .font(isNight(plan) ? .title3.bold() : .headline)
                } else {
                    Text(plan.alarm, format: .dateTime.hour().minute()).font(isNight(plan) ? .title3.bold() : .headline)
                }
                Text(plan.alarm, format: .dateTime.weekday(.wide)).font(.footnote).foregroundStyle(.secondary)
                if alarm.armedFor == plan.alarm {
                    Text(plan.window > 0 ? LocalizedStringKey("Smart alarm on") : "Alarm on the watch").font(.footnote).foregroundStyle(.green)
                } else {
                    Text("Open Kilo here at night to arm it").font(.footnote).foregroundStyle(.orange)
                }
            }
            if plan.alarm.timeIntervalSinceNow < 3 * 3600, alarm.upDay != Days.key(plan.alarm) {
                Button { alarm.stop() } label: { row("I'm already up", "sun.max.fill", .yellow) }
            }
        } header: {
            Text(isNight(plan) ? LocalizedStringKey("Good night") : "Alarm")
        }
    }

    private func row(_ title: LocalizedStringKey, _ image: String, _ color: Color) -> some View {
        Label { Text(title) } icon: { Image(systemName: image).foregroundStyle(color) }
    }

    private func workout(_ run: WorkoutRun) -> some View {
        WorkoutView(model: WorkoutModel(run: run, counter: counter, link: link))
    }
}
