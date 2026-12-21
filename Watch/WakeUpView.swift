import Core
import SwiftUI

/// The morning on the watch: the vibration to stop, then what is still missing to prove getting up.
struct WakeUpView: View {
    @State private var alarm = SmartAlarm.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                switch alarm.phase {
                case .idle, .watching, .ringing:
                    Text(Date.now, format: .dateTime.hour().minute()).font(.system(size: 44, weight: .heavy, design: .rounded))
                    Text("Good morning").font(.headline)
                    Button("I'm awake") { alarm.stop() }
                        .buttonStyle(.borderedProminent).tint(.purple)
                        .accessibilityIdentifier("stop-alarm")
                case .checking(let state):
                    checking(state)
                case .done:
                    Label("You're up", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(.green)
                    Text("The iPhone alarm was called off.").font(.footnote)
                    Button("Close") { alarm.dismiss() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func checking(_ state: WakeCheck.State) -> some View {
        switch state {
        case .up:
            Label("You're up", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(.green)
            Text("Don't go back to bed: the watch keeps checking for a few minutes.").font(.footnote)
        case .dozing:
            Text("Back in bed?").font(.headline).foregroundStyle(.orange)
            Text("Get up and walk again.").font(.footnote)
        case .offWrist:
            Text("Put the watch on").font(.headline).foregroundStyle(.orange)
            Text("It only counts with the watch on your wrist.").font(.footnote)
        case .waiting:
            Text("Get up and walk").font(.headline)
            Text("Until you do, the iPhone alarm still rings.").font(.footnote)
        }
        if let check = alarm.check, state != .up {
            let steps = check.stepCount
            Gauge(value: Double(min(steps, WakeCheck.stepsNeeded)), in: 0...Double(WakeCheck.stepsNeeded)) {
                Text("Steps")
            } currentValueLabel: {
                Text("\(steps) of \(WakeCheck.stepsNeeded) steps")
            }
            .tint(.purple)
            if check.sleepingHeartRate != nil {
                Label(check.heartIsAwake ? LocalizedStringKey("Heart awake") : "Heart still asleep", systemImage: "heart.fill")
                    .font(.footnote).foregroundStyle(check.heartIsAwake ? Color.green : Color.secondary)
            }
        }
        Button("Close") { alarm.dismiss() }.font(.footnote)
    }
}
