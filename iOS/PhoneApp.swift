import Core
import SwiftUI

@main
struct PhoneApp: App {
    @State private var library = Library()
    @State private var recorder = Recorder()

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environment(library)
                .environment(recorder)
        }
    }
}

struct LibraryView: View {
    @Environment(Library.self) private var library
    @Environment(Recorder.self) private var recorder

    var body: some View {
        @Bindable var library = library
        NavigationStack {
            List {
                if recorder.isWorkoutActive {
                    Button("End workout", role: .destructive) { recorder.endWorkout() }
                }
                ForEach(library.items) { item in
                    ShareLink(item: item.url) {
                        VStack(alignment: .leading) {
                            HStack {
                                Text(item.info.exercise.name).font(.headline)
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
                }
                .onDelete { library.delete(at: $0) }
            }
            .overlay {
                if library.items.isEmpty {
                    ContentUnavailableView(
                        "No recordings yet", systemImage: "waveform.path",
                        description: Text("Record a set on your watch, or use this iPhone as the sensor.")
                    )
                }
            }
            .navigationTitle("Recordings")
            .toolbar {
                if !library.items.isEmpty {
                    ShareLink("Export all", items: library.items.map(\.url))
                }
                NavigationLink { PhoneRecordSetup() } label: {
                    Label("Use iPhone as sensor", systemImage: "iphone.radiowaves.left.and.right")
                }
            }
            .alert("A recording from the watch could not be saved.", isPresented: $library.failedToReceive) {}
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
                    RecordView(exercise: exercise, placement: placement) { library.reload() }
                }
            } footer: {
                Text("Secure the iPhone firmly on the sled or weight stack, away from moving parts.")
            }
        }
        .navigationTitle("iPhone as sensor")
        .onChange(of: exercise) { placement = exercise == .squat ? .phonePocket : .phoneMachine }
    }
}
