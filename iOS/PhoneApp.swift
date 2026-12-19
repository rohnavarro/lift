import Core
import SwiftUI

@main
struct PhoneApp: App {
    @State private var library = Library()
    @State private var sensors: Sensors
    @State private var recorder: Recorder
    @State private var counter: LiveCounter

    init() {
        let sensors = Sensors()
        _sensors = State(initialValue: sensors)
        _recorder = State(initialValue: Recorder(sensors: sensors))
        _counter = State(initialValue: LiveCounter(sensors: sensors))
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("Workouts", systemImage: "dumbbell") { WorkoutsView() }
                Tab("Recordings", systemImage: "waveform.path") { RecordingsView() }
                Tab("Settings", systemImage: "gear") { SettingsView() }
            }
            .alert("Data from the watch could not be saved.", isPresented: $library.failedToReceive) {}
            .alert("Could not save. Free up some space and try again.", isPresented: $library.failedToSave) {}
            .environment(library)
            .environment(sensors)
            .environment(recorder)
            .environment(counter)
        }
    }
}
