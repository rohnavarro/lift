import Core
import SwiftUI

/// Records and labels one set. Used by both apps.
struct RecordView: View {
    /// nil starts recording right away and asks for the exercise when saving.
    let exercise: Exercise?
    let placement: Placement
    let parameters: DetectorParameters
    var onSave: () -> Void

    @Environment(Recorder.self) private var recorder
    @Environment(Sensors.self) private var sensors
    @Environment(\.dismiss) private var dismiss
    @State private var reps = 10
    #if os(watchOS)
    private static let spacing = 4.0
    #else
    private static let spacing = 12.0
    #endif
    @State private var isChoosingExercise = false

    var body: some View {
        VStack(spacing: Self.spacing) {
            if let warning = sensors.warning {
                Text(warning).font(.footnote).foregroundStyle(.orange)
            }
            switch recorder.state {
            case .idle:
                Text("Stay still for 3 seconds before and after the set.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                Button("Start") { Task { await recorder.start(parameters) } }
                    .prominent()
            case .preparing:
                ProgressView()
            case .countdown(let second):
                Text(String(second)).font(.system(size: 80, weight: .bold, design: .rounded)).contentTransition(.numericText())
                Text("Get into position and wait for the vibration.").font(.footnote).multilineTextAlignment(.center)
            case .recording:
                if let movement = recorder.movement {
                    MovementChart(movement: movement, firstRep: recorder.firstRep, isLive: true)
                }
                HStack(spacing: 16) {
                    Text(String(recorder.counted))
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                        .accessibilityLabel(Text("\(recorder.counted) reps"))
                    VStack(alignment: .leading) {
                        if let startedAt = recorder.startedAt {
                            Text(startedAt, style: .timer).monospacedDigit()
                        }
                        if let bpm = sensors.bpm {
                            Label(String(Int(bpm)), systemImage: "heart.fill")
                                .accessibilityLabel(Text("Heart rate \(Int(bpm))"))
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                Button("Stop", role: .destructive) { recorder.stop() }
                    .prominent()
                    #if os(watchOS)
                    .controlSize(.small)
                    #endif
            case .labeling:
                #if os(watchOS)
                ScrollView { VStack(spacing: 8) { labeling } }
                #else
                labeling
                #endif
            }
        }
        .padding(.horizontal)
        .onChange(of: recorder.state) {
            if recorder.state == .labeling, recorder.counted > 0 { reps = min(recorder.counted, 50) }
        }
        .task { if exercise == nil { await recorder.start(parameters) } }
        .navigationTitle(title)
        // Leaving mid-set would orphan the recording.
        .navigationBarBackButtonHidden(recorder.state != .idle)
    }

    private var title: LocalizedStringResource {
        #if os(watchOS)
        // The small screen needs the room for the movement.
        if recorder.state != .idle { return "" }
        #endif
        return exercise?.name ?? "Record"
    }

    @ViewBuilder private var labeling: some View {
        Text("Lift counted \(recorder.counted) reps").font(.headline).lineLimit(1).minimumScaleFactor(0.7)
        if let movement = recorder.movement {
            MovementChart(movement: movement, firstRep: recorder.firstRep, isLive: false)
        }
        #if os(watchOS)
        // A wheel here would take over the swipes and the crown that scroll to Save.
        Adjuster(Text("\(reps) reps").font(.title3.bold())) { reps = min(max(reps + $0, 1), 50) }
        #else
        Picker("How many reps did you do?", selection: $reps) {
            ForEach(1...50, id: \.self) { Text(String($0)) }
        }
        .pickerStyle(.wheel)
        #endif
        HStack {
            Button("Discard", role: .destructive) { recorder.discard() }
            Button("Save") {
                if let exercise { save(as: exercise) } else { isChoosingExercise = true }
            }
            .prominent()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .sheet(isPresented: $isChoosingExercise) {
            List(Exercise.allCases) { exercise in
                Button { save(as: exercise) } label: { Text(exercise.name) }
            }
        }
    }

    private func save(as exercise: Exercise) {
        isChoosingExercise = false
        if recorder.save(exercise: exercise, placement: placement, reps: reps) {
            onSave()
            dismiss()
        }
    }
}

extension Exercise {
    var name: LocalizedStringResource {
        switch self {
        case .benchPress: "Bench press"
        case .overheadPress: "Overhead press"
        case .latPulldown: "Lat pulldown"
        case .seatedRow: "Seated row"
        case .bicepsCurl: "Biceps curl"
        case .tricepsPushdown: "Triceps pushdown"
        case .legPress: "Leg press"
        case .legExtension: "Leg extension"
        case .legCurl: "Leg curl"
        case .squat: "Squat"
        }
    }
}

extension Placement {
    var name: LocalizedStringKey {
        switch self {
        case .wrist: "Wrist"
        case .phoneMachine: "On the machine"
        case .phonePocket: "In the pocket"
        }
    }
}

extension View {
    func prominent() -> some View {
        #if os(iOS)
        // White is hard to read on the yellow tint.
        buttonStyle(.borderedProminent).foregroundStyle(Color.onPlate)
        #else
        buttonStyle(.borderedProminent)
        #endif
    }
}
