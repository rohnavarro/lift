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
            VStack(alignment: .leading, spacing: 6) {
                switch model.step {
                case .lifting: lifting
                case .resting(let end): resting(until: end)
                case .allDone:
                    Text("All sets done").font(.headline)
                    correction
                    notASet
                    Text("You can still add more on the iPhone.").font(.footnote)
                }
                if let workout = link.workout, (workout.doneSets ?? 0) > 0 || model.counted != nil {
                    Button("Finish workout") {
                        if model.sets.isEmpty { link.finishWorkout() } else { confirmsFinish = true }
                    }
                    .padding(.top, 12)
                }
                if let warning = sensors.warning { Text(warning).font(.footnote).foregroundStyle(.orange) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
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
        .onChange(of: counter.movement) { if let movement = counter.movement { link.sendLive(movement) } }
        .onChange(of: sensors.bpm) { if let bpm = sensors.bpm { link.sendLive(bpm: bpm) } }
        .onChange(of: link.workout) {
            if let workout = link.workout { Task { await model.workoutChanged(workout) } }
        }
    }

    @ViewBuilder private var next: some View {
        if let set = model.current {
            SetHeader(
                exercise: set.exercise, number: set.number, count: set.count, reps: set.reps, weightKg: set.weightKg,
                isCounting: model.liveReps != nil)
        }
    }

    @ViewBuilder private var lifting: some View {
        next
        if model.iPhoneCounts {
            Label("Tap Count here on the iPhone and place it", systemImage: "iphone").font(.footnote)
        } else {
            LiftingStatus(reps: model.liveReps, target: model.current?.reps)
        }
        FinishSetButton(isCounting: model.liveReps != nil) { model.done() }
    }

    @ViewBuilder private var correction: some View {
        if let counted = model.counted {
            Text("Kilo counted \(counted.lift). How many were they?").font(.footnote).foregroundStyle(.secondary)
            Adjuster(Text("\(counted.reps) reps").font(.title3.bold())) { model.correct(by: $0) }
            if counted.set.asksReserve == true, counted.reps == counted.lift, counted.slowdown != nil,
               !counted.confirmed || counted.reserve != nil {
                ReserveButtons(chosen: counted.reserve) { model.answer($0) }
            }
            if counted.confirmed {
                Label("Saved", systemImage: "checkmark").font(.footnote).foregroundStyle(Color.done)
            } else {
                Button("That's right") { model.confirm() }.tint(.done).frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder private var notASet: some View {
        if model.counted != nil { Button("Not a set") { Task { await model.notASet() } }.font(.footnote) }
    }

    @ViewBuilder private func resting(until end: Date) -> some View {
        RestRing(end: end)
        correction
        Button("Start now") { Task { await model.endRest() } }.tint(.done).frame(maxWidth: .infinity)
        Text("Next").font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
        NextFigure(exercise: model.current?.exercise)
        next
        notASet
    }
}
