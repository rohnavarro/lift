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
            VStack(spacing: 6) {
                content()
                if let warning = sensors.warning {
                    Text(warning).font(.footnote).foregroundStyle(.orange)
                }
            }
            .frame(maxWidth: .infinity)
        }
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
        adjuster(Text("\(model.reps) reps").font(.title3.bold())) { model.reps = min(max(model.reps + $0, 0), 100) }
        adjuster(Text(model.weightKg.kilograms)) { model.weightKg = min(max(model.weightKg + 2.5 * Double($0), 0), 1000) }
        Button("OK") { model.accept() }.buttonStyle(.borderedProminent)
        Button("Not a set") { Task { await model.retry() } }
    }

    /// The system stepper is too tall to fit reps, load and OK on one screen.
    private func adjuster(_ value: Text, change: @escaping (Int) -> Void) -> some View {
        HStack {
            Button { change(-1) } label: { Image(systemName: "minus").frame(width: 36, height: 36) }
            value.lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
            Button { change(1) } label: { Image(systemName: "plus").frame(width: 36, height: 36) }
        }
        .buttonStyle(.plain)
        .background(.fill.tertiary, in: .capsule)
        .accessibilityElement()
        .accessibilityLabel(value)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: change(1)
            case .decrement: change(-1)
            @unknown default: break
            }
        }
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
