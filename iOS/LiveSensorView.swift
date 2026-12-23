import Core
import SwiftUI

/// The iPhone on the machine or in the pocket: counts and sends every rep to the watch.
struct LiveSensorView: View {
    @Environment(Library.self) private var library
    @Environment(LiveCounter.self) private var counter
    @Environment(Sensors.self) private var sensors
    @State private var pattern = MovementPattern.legMachine

    var body: some View {
        VStack(spacing: 24) {
            if let warning = sensors.warning { Text(warning).font(.footnote).foregroundStyle(Color.partial) }
            switch counter.phase {
            case .off:
                Picker("iPhone position", selection: $pattern) {
                    Text(Placement.phoneMachine.name).tag(MovementPattern.legMachine)
                    Text(Placement.phonePocket.name).tag(MovementPattern.squat)
                }
                .pickerStyle(.segmented)
                Text("Secure the iPhone firmly on the sled or weight stack, away from moving parts.")
                    .font(.footnote).multilineTextAlignment(.center)
                Button("Start") { Task { await counter.start(library.payload.parameters(for: pattern)) } }
                    .prominent()
            case .waiting:
                Text("Waiting for the set")
                stopButton
            case .counting(let reps), .done(let reps):
                Text(String(reps)).font(.system(size: 160, weight: .bold, design: .rounded))
                    .accessibilityLabel(Text("\(reps) reps"))
                stopButton
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .screen(.training)
        .navigationTitle("iPhone as sensor")
        .onChange(of: counter.phase) {
            switch counter.phase {
            case .counting(let reps): library.sendReps(reps, done: false)
            case .done(let reps): library.sendReps(reps, done: true)
            case .off, .waiting: break
            }
        }
        .onDisappear { stop() }
    }

    private var stopButton: some View {
        Button("Stop", role: .destructive) { stop() }
    }

    private func stop() {
        counter.stop()
        Task { await sensors.endWorkout(save: false) }
    }
}
