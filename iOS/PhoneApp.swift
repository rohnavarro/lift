import Core
import SwiftUI

@main
struct PhoneApp: App {
    @State private var library: Library
    @State private var active: ActiveWorkout
    @State private var sensors: Sensors
    @State private var recorder: Recorder
    @State private var counter: LiveCounter

    @Environment(\.scenePhase) private var scenePhase

    init() {
        let sensors = Sensors()
        let library = Library()
        _library = State(initialValue: library)
        _active = State(initialValue: ActiveWorkout(library: library))
        _sensors = State(initialValue: sensors)
        _recorder = State(initialValue: Recorder(sensors: sensors))
        _counter = State(initialValue: LiveCounter(sensors: sensors))
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("Training", systemImage: "dumbbell") { TrainingView() }
                Tab("History", systemImage: "calendar") { HistoryView() }
            }
            .messageAlert($active.message)
            .alert("Data from the watch could not be saved.", isPresented: $library.failedToReceive) {}
            .alert("Could not save. Free up some space and try again.", isPresented: $library.failedToSave) {}
            // The server may be in reach now.
            .onChange(of: scenePhase) { if scenePhase == .active { Task { await library.server.sync() } } }
            .tint(.plate)
            .preferredColorScheme(.dark)
            .environment(library)
            .environment(active)
            .environment(sensors)
            .environment(recorder)
            .environment(counter)
        }
    }
}
