import Core
import SwiftUI

struct WorkoutView: View {
    @State var model: WorkoutModel
    @Environment(LiveCounter.self) private var counter
    @Environment(Sensors.self) private var sensors
    @Environment(\.dismiss) private var dismiss
    @State private var showsOptions = false
    @State private var saveFailed = false

    var body: some View {
        // One scroll view per step, so each step opens at the top.
        VStack {
            switch model.step {
            case .lifting: page { lifting }
            case .confirming: page { confirming }
            case .resting(let end): page { resting(until: end) }
            case .finished: page { finished }
            }
        }
        .toolbar {
            if model.step != .finished {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showsOptions = true } label: { Label("Options", systemImage: "ellipsis") }
                }
            }
        }
        .confirmationDialog("Options", isPresented: $showsOptions) {
            Button("Skip exercise") { Task { await model.skipExercise() } }
            Button("Finish workout") { model.finish() }
        }
        .task { await model.begin() }
        .onDisappear { model.pause() }
        .onChange(of: counter.phase) { model.counterChanged(counter.phase) }
    }

    private func page(@ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                content()
                if let warning = sensors.warning {
                    Text(warning).font(.footnote).foregroundStyle(.orange)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
        }
    }

    @ViewBuilder private var header: some View {
        if let exercise = model.run.exercise {
            SetHeader(
                exercise: exercise.name, number: model.run.setIndex + 1, count: exercise.sets.count,
                reps: model.run.plannedSet?.reps, weightKg: model.run.suggestedWeightKg,
                isCounting: model.step == .lifting && model.liveReps != nil)
        }
    }

    @ViewBuilder private var lifting: some View {
        header
        if model.liveReps != nil || model.run.exercise?.placement == .wrist {
            LiftingStatus(reps: model.liveReps, target: model.run.plannedSet?.reps)
        } else {
            Label("Start live counting on the iPhone and place it", systemImage: "iphone").font(.footnote)
        }
        FinishSetButton(isCounting: model.liveReps != nil) { model.confirm() }
    }

    @ViewBuilder private var confirming: some View {
        Adjuster(Text("\(model.reps) reps").font(.title3.bold())) { model.reps = min(max(model.reps + $0, 0), 100) }
        Adjuster(Text(model.weightKg.kilograms)) { model.weightKg = min(max(model.weightKg + 2.5 * Double($0), 0), 1000) }
        Button("OK") { model.accept() }.buttonStyle(.borderedProminent)
        Button("Not a set") { Task { await model.retry() } }
    }

    @ViewBuilder private func resting(until end: Date) -> some View {
        RestRing(end: end)
        Button("Start now") { Task { await model.endRest() } }.tint(.green).frame(maxWidth: .infinity)
        Text("Next").font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
        NextFigure(exercise: model.run.exercise?.name)
        header
    }

    @ViewBuilder private var finished: some View {
        Text("Workout finished").font(.headline)
        if saveFailed {
            Text("Could not save the workout. Free up some space and try again.").font(.footnote).foregroundStyle(.orange)
        }
        Button(model.run.hasCompletedSets ? "Save" : "Close") {
            Task {
                guard model.save() else {
                    saveFailed = true
                    return
                }
                await sensors.endWorkout(save: model.run.hasCompletedSets)
                dismiss()
            }
        }
        .buttonStyle(.borderedProminent)
    }
}
