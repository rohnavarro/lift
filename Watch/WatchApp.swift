import Core
import SwiftUI

@main
struct WatchApp: App {
    @State private var sensors: Sensors
    @State private var recorder: Recorder
    @State private var counter: LiveCounter
    @State private var link = WatchLink()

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

struct HomeView: View {
    private enum Route: Hashable {
        case plan(Plan), resume, recordings, quickRecording
        case record(Exercise)
    }

    @Environment(Sensors.self) private var sensors
    @Environment(LiveCounter.self) private var counter
    @Environment(WatchLink.self) private var link
    @State private var path: [Route] = []
    @State private var saved = WorkoutModel.saved()

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    NavigationLink(value: Route.quickRecording) { Label("Start recording", systemImage: "record.circle") }
                } footer: {
                    Text("Version \(Bundle.main.version)")
                }
                if let saved {
                    Section("Unfinished workout") {
                        NavigationLink(value: Route.resume) { Text(saved.plan.name) }
                        Button("Discard", role: .destructive) {
                            WorkoutModel.deleteSaved()
                            self.saved = nil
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
                            NavigationLink(value: Route.plan(plan)) { Text(plan.name) }
                        }
                    }
                    if link.payload.plans.isEmpty {
                        Text("Add a workout on the iPhone.").font(.footnote)
                    }
                }
                NavigationLink(value: Route.recordings) { Label("Record a set", systemImage: "waveform.path") }
            }
            .navigationTitle("Lift")
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .plan(let plan): workout(WorkoutRun(plan: plan))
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
            .onChange(of: path) { if path.isEmpty { saved = WorkoutModel.saved() } }
        }
    }

    private func workout(_ run: WorkoutRun) -> some View {
        WorkoutView(model: WorkoutModel(run: run, counter: counter, link: link))
    }
}
