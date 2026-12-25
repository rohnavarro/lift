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
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if link.workout != nil {
                        NavigationLink(value: Route.follow) { live }.buttonStyle(.plain)
                    }
                    if let plan = nearPlan, isNight(plan) { morning(plan) }
                    if let saved { unfinished(saved) }
                    if sensors.isWorkoutActive {
                        Button("End workout", role: .destructive) { Task { await sensors.endWorkout(save: false) } }.buttonStyle(PlateButtonStyle())
                    }
                    workouts
                    if let plan = nearPlan, !isNight(plan) { morning(plan) }
                    NavigationLink(value: Route.quickRecording) { row("Start recording", "record.circle", .partial) }.buttonStyle(.plain).padding(.top, 8)
                    NavigationLink(value: Route.recordings) { row("Record a set", "waveform.path", .sky) }.buttonStyle(.plain)
                    Text("Version \(Bundle.main.version)").font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
                    if let other = link.otherVersion {
                        Text("The iPhone has version \(other). Update both in TestFlight.").font(.footnote).foregroundStyle(Color.partial)
                    }
                }
                .padding(.horizontal, 4)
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

    /// The workout running on the iPhone, before anything else.
    private var live: some View {
        VStack(alignment: .leading, spacing: 6) {
            Mascot(mood: .pushing).frame(width: 64)
            Text("Workout on the iPhone").font(.poster(26)).lineLimit(2)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .block(.training, cornerRadius: 26)
    }

    /// Today's plan large, the others below it. None beside an unfinished workout: starting another would overwrite it.
    @ViewBuilder private var workouts: some View {
        let plans = link.payload.plans
        if plans.isEmpty {
            Mascot(mood: .waiting).frame(width: 64)
            Text("Add a workout on the iPhone.").font(.footnote)
        } else if saved == nil {
            let today = plans.scheduled(on: Days.key(.now)), first = today ?? plans[0]
            NavigationLink(value: Route.plan(first)) { poster(first, isToday: today != nil) }
                .buttonStyle(.plain).accessibilityLabel(Text(verbatim: first.name))
            ForEach(plans.filter { $0.id != first.id }) { plan in
                NavigationLink(value: Route.plan(plan)) { row("\(plan.name)", "dumbbell.fill", .done) }.buttonStyle(.plain)
            }
        }
    }

    private func poster(_ plan: Plan, isToday: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                if isToday { Text("Today").font(.footnote.weight(.semibold)).opacity(0.8) }
                Spacer(minLength: 0)
                Mascot().frame(width: 54)
            }
            Text(verbatim: plan.name).font(.poster(32)).lineLimit(2).minimumScaleFactor(0.7)
            Text("\(plan.exercises.reduce(0) { $0 + $1.sets.count }) sets").font(.footnote.weight(.semibold)).opacity(0.8)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .block(.training, cornerRadius: 26)
    }

    private func unfinished(_ saved: WorkoutRun) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Unfinished workout").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            NavigationLink(value: Route.resume) { row("\(saved.plan.name)", "play.fill", .done) }.buttonStyle(.plain)
            Button("Discard", role: .destructive) { confirmsDiscard = true }
                .buttonStyle(PlateButtonStyle())
                .confirmationDialog("Discard this workout?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                    Button("Discard workout", role: .destructive) {
                        WorkoutModel.deleteSaved()
                        self.saved = nil
                    }
                }
        }
    }

    /// The next alarm, whether the watch is ready for it, and the way to prove getting up before it rings.
    private func morning(_ plan: WakePlan) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(isNight(plan) ? LocalizedStringKey("Good night") : "Alarm").font(.footnote.weight(.semibold)).opacity(0.8)
                Spacer(minLength: 0)
                if isNight(plan) { Mascot(mood: .sleepy).frame(width: 44) }
            }
            Group {
                if plan.window > 0 {
                    let from = plan.alarm.addingTimeInterval(-plan.window).formatted(date: .omitted, time: .shortened)
                    Text(verbatim: "\(from) – \(plan.alarm.formatted(date: .omitted, time: .shortened))")
                } else {
                    Text(plan.alarm, format: .dateTime.hour().minute())
                }
            }
            .font(.poster(isNight(plan) ? 32 : 24)).lineLimit(1).minimumScaleFactor(0.6)
            Text(plan.alarm, format: .dateTime.weekday(.wide)).font(.footnote).opacity(0.8)
            if alarm.armedFor == plan.alarm {
                Text(plan.window > 0 ? LocalizedStringKey("Smart alarm on") : "Alarm on the watch").font(.footnote.weight(.semibold))
            } else {
                Text("Open Kilo here at night to arm it").font(.footnote).foregroundStyle(Color.partial)
            }
            if plan.alarm.timeIntervalSinceNow < 3 * 3600, alarm.upDay != Days.key(plan.alarm) {
                Button("I'm already up") { alarm.stop() }.buttonStyle(PlateButtonStyle(isPrimary: true)).padding(.top, 4)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .block(.sleep, cornerRadius: 26)
    }

    private func row(_ title: LocalizedStringKey, _ image: String, _ color: Color) -> some View {
        Label { Text(title).font(.headline).lineLimit(2) } icon: { Image(systemName: image).foregroundStyle(color) }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(Color.card, in: .rect(cornerRadius: 24))
            .contentShape(.rect(cornerRadius: 24))
    }

    private func workout(_ run: WorkoutRun) -> some View {
        WorkoutView(model: WorkoutModel(run: run, counter: counter, link: link))
    }
}
