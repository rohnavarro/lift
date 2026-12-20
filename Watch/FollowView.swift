import Core
import SwiftUI

struct FollowView: View {
    @State var model: FollowModel
    @Environment(LiveCounter.self) private var counter
    @Environment(Sensors.self) private var sensors
    @Environment(WatchLink.self) private var link
    @State private var confirmsFinish = false

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                switch model.step {
                case .lifting: lifting
                case .resting(let end): resting(until: end)
                case .allDone:
                    Text("All sets done").font(.headline)
                    correction
                    Text("You can still add more on the iPhone.").font(.footnote).multilineTextAlignment(.center)
                }
                if let workout = link.workout, (workout.doneSets ?? 0) > 0 || model.counted != nil {
                    Button("Finish workout") {
                        if model.sets.isEmpty { link.finishWorkout() } else { confirmsFinish = true }
                    }
                    .padding(.top, 12)
                }
                if let warning = sensors.warning { Text(warning).font(.footnote).foregroundStyle(.orange) }
            }
            .frame(maxWidth: .infinity)
        }
        .toolbar {
            if let bpm = sensors.bpm {
                ToolbarItem(placement: .topBarTrailing) {
                    Label(String(Int(bpm)), systemImage: "heart.fill").labelStyle(.titleAndIcon).font(.footnote).foregroundStyle(.red)
                }
            }
        }
        .confirmationDialog("\(model.sets.count) sets not done will be left out.", isPresented: $confirmsFinish, titleVisibility: .visible) {
            Button("Finish workout") { link.finishWorkout() }
        }
        .task { await model.begin() }
        .onDisappear { model.pause() }
        .onChange(of: counter.phase) { model.counterChanged(counter.phase) }
        .onChange(of: counter.movement) { if let movement = counter.movement { link.sendLive(movement) } }
        .onChange(of: sensors.bpm) { if let bpm = sensors.bpm { link.sendLive(bpm: bpm) } }
        .onChange(of: link.workout) {
            if let workout = link.workout { Task { await model.workoutChanged(workout) } }
        }
    }

    @ViewBuilder private var next: some View {
        if let set = model.current {
            Text(set.exercise).font(.headline).multilineTextAlignment(.center)
            HStack {
                Text("Set \(set.number) of \(set.count)")
                if let weight = set.weightKg { Text(weight.kilograms) }
                if let reps = set.reps { Text("\(reps) reps") }
            }
            .font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    @ViewBuilder private var lifting: some View {
        next
        if model.iPhoneCounts {
            Label("Tap Count here on the iPhone and place it", systemImage: "iphone").font(.footnote)
        } else if let reps = model.liveReps {
            Text(String(reps)).font(.system(size: 72, weight: .bold).width(.condensed)).contentTransition(.numericText())
                .accessibilityLabel(Text("\(reps) reps"))
        } else {
            Text("Start when you're ready").font(.footnote)
        }
        Button("Done") { model.done() }
    }

    @ViewBuilder private var correction: some View {
        if let counted = model.counted {
            Adjuster(Text("\(counted.reps) reps").font(.title3.bold())) { model.correct(by: $0) }
            Button("Not a set") { Task { await model.notASet() } }.font(.footnote)
        }
    }

    @ViewBuilder private func resting(until end: Date) -> some View {
        Text(timerInterval: Date()...max(Date(), end)).font(.largeTitle.bold().monospacedDigit())
        correction
        next
        Button("Skip rest") { Task { await model.endRest() } }
    }
}
