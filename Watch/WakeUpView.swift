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
                    Dots(Date.now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)), size: 5.5)
                    KiloSays(text: "Good morning", mood: .surprised)
                    Button("I'm awake") { alarm.stop() }
                        .buttonStyle(PlateButtonStyle(isPrimary: true))
                        .accessibilityIdentifier("stop-alarm")
                case .checking(let state):
                    checking(state)
                case .done:
                    KiloSays(text: "You're up", mood: .happy, color: .done)
                    Text("The iPhone alarm was called off.").font(.footnote)
                    Button("Close") { alarm.dismiss() }.buttonStyle(PlateButtonStyle(isPrimary: true))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func checking(_ state: WakeCheck.State) -> some View {
        switch state {
        case .up:
            KiloSays(text: "You're up", mood: .happy, color: .done)
            Text("Don't go back to bed: the watch keeps checking for a few minutes.").font(.footnote)
        case .dozing:
            KiloSays(text: "Back in bed?", mood: .angry, color: .partial)
            Text("Get up and walk again.").font(.footnote)
        case .offWrist:
            KiloSays(text: "Put the watch on", mood: .waiting, color: .partial)
            Text("It only counts with the watch on your wrist.").font(.footnote)
        case .waiting:
            KiloSays(text: "Get up and walk", mood: .pushing)
            Text("Until you do, the iPhone alarm still rings.").font(.footnote)
        }
        if let check = alarm.check, state != .up {
            let steps = check.stepCount
            Gauge(value: Double(min(steps, WakeCheck.stepsNeeded)), in: 0...Double(WakeCheck.stepsNeeded)) {
                Text("Steps")
            } currentValueLabel: {
                Text("\(steps) of \(WakeCheck.stepsNeeded) steps")
            }
            .tint(.done)
            if check.sleepingHeartRate != nil {
                Label(check.heartIsAwake ? LocalizedStringKey("Heart awake") : "Heart still asleep", systemImage: "heart.fill")
                    .font(.footnote).foregroundStyle(check.heartIsAwake ? Color.done : Color.secondary)
            }
        }
        Button("Close") { alarm.dismiss() }.buttonStyle(PlateButtonStyle())
    }
}
