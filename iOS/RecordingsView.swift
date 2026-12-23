import Core
import SwiftUI

struct RecordingsView: View {
    @Environment(Library.self) private var library
    @Environment(Sensors.self) private var sensors

    var body: some View {
        List {
            if sensors.isWorkoutActive {
                Button("End workout", role: .destructive) { Task { await sensors.endWorkout(save: false) } }
            }
            ForEach(library.recordings) { item in
                ShareLink(item: item.url) {
                    VStack(alignment: .leading) {
                        HStack {
                            (item.info.exercise.map { Text($0.name) } ?? Text(item.info.name ?? "–")).font(.headline)
                            Spacer()
                            Text("\(item.info.reps) reps").monospacedDigit()
                        }
                        HStack {
                            Text(item.info.placement.name)
                            Spacer()
                            Text(item.info.startedAt, format: .dateTime.day().month().hour().minute())
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }
                .tint(.primary)
                .listRowBackground(Color.card)
            }
            .onDelete { library.deleteRecordings(at: $0) }
        }
        .scrollContentBackground(.hidden)
        .screen(.training)
        .overlay {
            if library.recordings.isEmpty {
                ContentUnavailableView(
                    "No recordings yet", systemImage: "waveform.path",
                    description: Text("Record a set on your watch, or use this iPhone as the sensor.")
                )
            }
        }
        .navigationTitle("Recordings")
        .toolbar {
            if !library.recordings.isEmpty {
                ShareLink("Export all", items: library.recordings.map(\.url))
            }
            NavigationLink { PhoneRecordSetup() } label: {
                Label("Use iPhone as sensor", systemImage: "iphone.radiowaves.left.and.right")
            }
        }
    }
}

struct PhoneRecordSetup: View {
    @Environment(Library.self) private var library
    @State private var exercise = Exercise.legPress
    @State private var placement = Placement.phoneMachine

    var body: some View {
        Form {
            Picker("Exercise", selection: $exercise) {
                ForEach(Exercise.allCases) { Text($0.name).tag($0) }
            }
            Picker("iPhone position", selection: $placement) {
                Text(Placement.phoneMachine.name).tag(Placement.phoneMachine)
                Text(Placement.phonePocket.name).tag(Placement.phonePocket)
            }
            Section {
                NavigationLink("Continue") {
                    RecordView(
                        exercise: exercise, placement: placement,
                        parameters: library.payload.parameters(for: exercise.pattern)
                    ) { library.reload() }
                }
            } footer: {
                Text("Secure the iPhone firmly on the sled or weight stack, away from moving parts.")
            }
        }
        .scrollContentBackground(.hidden)
        .screen(.training)
        .navigationTitle("iPhone as sensor")
        .onChange(of: exercise) { placement = exercise == .squat ? .phonePocket : .phoneMachine }
    }
}
