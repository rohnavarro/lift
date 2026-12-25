import Core
import SwiftUI

struct FollowView: View {
    @State var model: FollowModel
    @Environment(LiveCounter.self) private var counter
    @Environment(Sensors.self) private var sensors
    @Environment(WatchLink.self) private var link
    @State private var confirmsFinish = false
    /// The set whose load is being chosen.
    @State private var loading: CountedSet?
    @State private var position = ScrollPosition(edge: .top)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                switch model.step {
                case .lifting: lifting
                case .resting(let end): resting(until: end)
                case .allDone:
                    KiloSays(text: "All sets done", mood: .happy)
                    if let change = model.change { ChangeNote(change: change) }
                    correction
                    notASet
                    Text("You can still add more on the iPhone.").font(.footnote)
                }
                if let workout = link.workout, (workout.doneSets ?? 0) > 0 || model.counted != nil {
                    Button("Finish workout") {
                        if model.sets.isEmpty { link.finishWorkout() } else { confirmsFinish = true }
                    }
                    .buttonStyle(PlateButtonStyle())
                    .padding(.top, 12)
                }
                if let warning = sensors.warning { Text(warning).font(.footnote).foregroundStyle(.orange) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
        }
        .scrollPosition($position)
        // Finishing or starting a set by hand is at the bottom, and what comes next starts at the top.
        .onChange(of: model.counted?.set.id) { position.scrollTo(edge: .top) }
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
        // The load covers this screen without leaving it.
        .onDisappear { if loading == nil { model.pause() } }
        .sheet(item: $loading) { counted in
            LoadPicker(current: counted.set.weightKg) { model.setWeight($0, of: counted.set, reps: counted.reps) }
        }
        // The next set is about to be counted.
        .onChange(of: model.step) { if model.step == .lifting { loading = nil } }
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
            Adjuster(Text("\(counted.reps) reps").font(.figure(.title2))) { model.correct(by: $0) }
            Button { loading = CountedSet(set: counted.set, reps: counted.reps) } label: {
                Label { counted.set.weightKg.map { Text($0.kilograms) } ?? Text("Set the load") } icon: { Image(systemName: "dumbbell.fill") }
            }
            .buttonStyle(PlateButtonStyle())
            .accessibilityIdentifier("load")
            if counted.set.asksReserve == true, counted.reps == counted.lift, counted.slowdown != nil,
               !counted.confirmed || counted.reserve != nil {
                ReserveButtons(chosen: counted.reserve) { model.answer($0) }
            }
            if counted.confirmed {
                Label("Saved", systemImage: "checkmark").font(.footnote).foregroundStyle(Color.done)
            } else {
                Button("That's right") { model.confirm() }.buttonStyle(PlateButtonStyle(isPrimary: true))
            }
        }
    }

    @ViewBuilder private var notASet: some View {
        if model.counted != nil { Button("Not a set") { Task { await model.notASet() } }.buttonStyle(PlateButtonStyle()) }
    }

    @ViewBuilder private func resting(until end: Date) -> some View {
        RestTime(end: end)
        if let change = model.change { ChangeNote(change: change) }
        correction
        Button("Start now") { Task { await model.endRest() } }.buttonStyle(PlateButtonStyle(isPrimary: true))
        Text("Next").font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
        NextFigure(exercise: model.current?.exercise)
        next
        notASet
    }
}

private struct CountedSet: Identifiable {
    let set: RemoteWorkout.NextSet
    let reps: Int
    var id: UUID { self.set.id }
}

/// The crown turns the wheel, so any load is one turn away.
private struct LoadPicker: View {
    let current: Double?
    let onChoose: (Double) -> Void
    @State private var weightKg: Double
    @Environment(\.dismiss) private var dismiss

    init(current: Double?, onChoose: @escaping (Double) -> Void) {
        self.current = current
        self.onChoose = onChoose
        _weightKg = State(initialValue: current ?? 0)
    }

    /// Dumbbells go kilo by kilo, bars and machines by 2.5 kg.
    private var choices: [Double] {
        let dumbbells = Set<Double>(stride(from: 0, through: 40, by: 1)), others = Set<Double>(stride(from: 0, through: 300, by: 2.5))
        return dumbbells.union(others).union([current ?? 0]).sorted()
    }

    var body: some View {
        VStack {
            Picker("Weight", selection: $weightKg) {
                ForEach(choices, id: \.self) { Text($0.kilograms).tag($0) }
            }
            .pickerStyle(.wheel)
            Button("Done") { dismiss() }.buttonStyle(PlateButtonStyle(isPrimary: true))
        }
        // Also when the rest ends first and the screen goes by itself.
        .onDisappear { if weightKg != current ?? 0 { onChoose(weightKg) } }
    }
}
