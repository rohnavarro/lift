import Core
import SwiftUI

/// Records and labels one set. Used by both apps.
struct RecordView: View {
    /// nil starts recording right away and asks for the exercise at the end.
    let exercise: Exercise?
    let placement: Placement
    let parameters: DetectorParameters
    var onSave: () -> Void

    @Environment(Recorder.self) private var recorder
    @Environment(Sensors.self) private var sensors
    @Environment(\.dismiss) private var dismiss
    @State private var reps = 10
    @AppStorage("lastRecordedExercise") private var chosen = Exercise.bicepsCurl

    var body: some View {
        VStack(spacing: 12) {
            if let warning = sensors.warning {
                Text(warning).font(.footnote).foregroundStyle(.orange)
            }
            switch recorder.state {
            case .idle:
                Text("Stay still for 3 seconds before and after the set.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                Button("Start") { Task { await recorder.start(parameters) } }
                    .buttonStyle(.borderedProminent)
            case .preparing:
                ProgressView()
            case .recording:
                if let movement = recorder.movement {
                    MovementChart(movement: movement, firstRep: recorder.firstRep, isLive: true)
                }
                Text(String(recorder.counted))
                    .font(.system(size: recorder.movement == nil ? 56 : 40, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                    .accessibilityLabel(Text("\(recorder.counted) reps"))
                if let startedAt = recorder.startedAt {
                    Text(startedAt, style: .timer).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                }
                if let bpm = sensors.bpm {
                    Label(String(Int(bpm)), systemImage: "heart.fill")
                        .accessibilityLabel(Text("Heart rate \(Int(bpm))"))
                }
                Button("Stop", role: .destructive) { recorder.stop() }
                    .buttonStyle(.borderedProminent)
            case .labeling:
                Text("Lift counted \(recorder.counted) reps").font(.headline)
                if let movement = recorder.movement {
                    MovementChart(movement: movement, firstRep: recorder.firstRep, isLive: false)
                }
                HStack {
                    if exercise == nil {
                        Picker("Exercise", selection: $chosen) {
                            ForEach(Exercise.allCases) { Text($0.name).lineLimit(1).minimumScaleFactor(0.5).tag($0) }
                        }
                    }
                    Picker("How many reps did you do?", selection: $reps) {
                        ForEach(1...50, id: \.self) { Text(String($0)) }
                    }
                }
                .pickerStyle(.wheel)
                HStack {
                    Button("Discard", role: .destructive) { recorder.discard() }
                    Button("Save") {
                        if recorder.save(exercise: exercise ?? chosen, placement: placement, reps: reps) {
                            onSave()
                            dismiss()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(.horizontal)
        .onChange(of: recorder.state) {
            if recorder.state == .labeling, recorder.counted > 0 { reps = min(recorder.counted, 50) }
        }
        .task { if exercise == nil { await recorder.start(parameters) } }
        .navigationTitle(exercise?.name ?? "Record")
        // Leaving mid-set would orphan the recording.
        .navigationBarBackButtonHidden(recorder.state != .idle)
    }
}

extension Exercise {
    var name: LocalizedStringKey {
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
