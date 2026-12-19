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
        ScrollView {
            VStack(spacing: 8) {
                if let warning = sensors.warning {
                    Text(warning).font(.footnote).foregroundStyle(.orange)
                }
                switch model.step {
                case .lifting: lifting
                case .confirming: confirming
                case .resting(let end): resting(until: end)
                case .finished: finished
                }
            }
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(model.run.plan.name)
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

    @ViewBuilder private var header: some View {
        if let exercise = model.run.exercise {
            Text(exercise.name).font(.headline).multilineTextAlignment(.center)
            Text("Set \(model.run.setIndex + 1) of \(exercise.sets.count)").font(.footnote).foregroundStyle(.secondary)
            HStack {
                if let reps = model.run.plannedSet?.reps { Text("\(reps) reps") }
                if let weight = model.run.suggestedWeightKg { Text(weight.kilograms) }
            }
            .font(.footnote)
        }
    }

    @ViewBuilder private var lifting: some View {
        header
        if let reps = model.liveReps {
            Text(String(reps)).font(.system(size: 64, weight: .bold, design: .rounded)).contentTransition(.numericText())
                .accessibilityLabel(Text("\(reps) reps"))
        } else if model.run.exercise?.placement == .wrist {
            Text("Start when you're ready").font(.footnote)
        } else {
            Label("Start live counting on the iPhone and place it", systemImage: "iphone").font(.footnote)
        }
        Button("Done") { model.confirm() }
    }

    @ViewBuilder private var confirming: some View {
        Stepper(value: $model.reps, in: 0...100) { Text("\(model.reps) reps").font(.headline) }
        Stepper(value: $model.weightKg, in: 0...1000, step: 2.5) { Text(model.weightKg.kilograms) }
        Button("OK") { model.accept() }.buttonStyle(.borderedProminent)
        Button("Not a set") { Task { await model.retry() } }
    }

    @ViewBuilder private func resting(until end: Date) -> some View {
        Text("Rest").font(.headline)
        Text(timerInterval: Date()...max(Date(), end)).font(.largeTitle.monospacedDigit())
        Text("Next").font(.footnote).foregroundStyle(.secondary)
        header
        Button("Skip rest") { Task { await model.endRest() } }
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
