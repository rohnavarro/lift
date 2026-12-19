import Core
import SwiftUI

@main
struct WatchApp: App {
    @State private var recorder = Recorder()
    private let sender = WatchSender()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                List {
                    if recorder.isWorkoutActive {
                        Button("End workout", role: .destructive) { recorder.endWorkout() }
                    }
                    ForEach(Exercise.allCases) { exercise in
                        NavigationLink(value: exercise) { Text(exercise.name) }
                    }
                }
                .navigationTitle("Record")
                .navigationDestination(for: Exercise.self) { exercise in
                    RecordView(exercise: exercise, placement: .wrist) { sender.sendPending() }
                }
            }
            .environment(recorder)
        }
    }
}
