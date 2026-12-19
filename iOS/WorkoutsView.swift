import Core
import SwiftUI

struct WorkoutsView: View {
    @Environment(Library.self) private var library
    @State private var importsFile = false
    @State private var isImporting = false
    @State private var message: LocalizedStringKey?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(library.payload.plans) { plan in
                        NavigationLink(plan.name) { PlanView(plan: plan) }
                    }
                    .onDelete { library.deletePlans(at: $0) }
                } header: {
                    Text("Plans")
                } footer: {
                    if library.payload.plans.isEmpty { Text("Import a routine from Hevy or a JSON file.") }
                }
                Section {
                    NavigationLink { LiveSensorView() } label: {
                        Label("Count leg exercises with this iPhone", systemImage: "iphone.radiowaves.left.and.right")
                    }
                }
                Section("History") {
                    ForEach(library.workouts) { workout in
                        NavigationLink { CompletedWorkoutView(workout: workout) } label: {
                            VStack(alignment: .leading) {
                                Text(workout.title)
                                Text(workout.startedAt, format: .dateTime.day().month().hour().minute())
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Workouts")
            .toolbar {
                if isImporting {
                    ProgressView()
                } else {
                    Menu {
                        Button("Import from Hevy") { Task { await importFromHevy() } }
                        Button("Import JSON file") { importsFile = true }
                    } label: {
                        Label("Add", systemImage: "plus")
                    }
                }
            }
            .fileImporter(isPresented: $importsFile, allowedContentTypes: [.json]) { importFile($0) }
            .messageAlert($message)
        }
    }

    private func importFromHevy() async {
        guard let key = Keychain.read() else {
            message = "Add your Hevy API key in Settings first."
            return
        }
        isImporting = true
        defer { isImporting = false }
        do {
            let plans = try await HevyClient(apiKey: key).routines()
            library.add(plans)
            message = "Imported \(plans.count) routines."
        } catch {
            message = hevyMessage(for: error)
        }
    }

    private func importFile(_ result: Result<URL, Error>) {
        guard let url = try? result.get() else { return }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let plan = try? JSONDecoder().decode(Plan.self, from: Data(contentsOf: url)) else {
            message = "This file is not a valid plan."
            return
        }
        library.add([plan])
    }
}

private struct PlanView: View {
    let plan: Plan

    var body: some View {
        List {
            ForEach(plan.exercises) { exercise in
                Section {
                    ForEach(Array(exercise.sets.enumerated()), id: \.offset) { _, set in
                        HStack {
                            if let reps = set.reps { Text("\(reps) reps") } else { Text("Free reps") }
                            Spacer()
                            if let weight = set.weightKg { Text(weight.kilograms) }
                        }
                    }
                } header: {
                    Text(exercise.name)
                } footer: {
                    Text(exercise.placement.name)
                }
            }
            if let unsupported = plan.unsupported {
                Section("Not counted by Lift") {
                    ForEach(unsupported, id: \.self) { Text($0) }
                }
            }
        }
        .navigationTitle(plan.name)
    }
}

private struct CompletedWorkoutView: View {
    let workout: CompletedWorkout
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var isSending = false
    @State private var confirmsDelete = false
    @State private var message: LocalizedStringKey?

    var body: some View {
        List {
            ForEach(Array(workout.exercises.enumerated()), id: \.offset) { _, exercise in
                Section(exercise.name) {
                    ForEach(Array(exercise.sets.enumerated()), id: \.offset) { _, set in
                        HStack {
                            Text("\(set.reps) reps")
                            Spacer()
                            if let weight = set.weightKg { Text(weight.kilograms) }
                        }
                    }
                }
            }
            Section {
                if library.sentToHevy.contains(workout.id.uuidString) {
                    Label("Sent to Hevy", systemImage: "checkmark")
                } else {
                    Button("Send to Hevy") { Task { await send() } }.disabled(isSending)
                }
                Button("Delete workout", role: .destructive) { confirmsDelete = true }
            }
        }
        .navigationTitle(workout.title)
        .confirmationDialog("Delete this workout from the iPhone?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete workout", role: .destructive) {
                library.delete(workout)
                dismiss()
            }
        }
        .messageAlert($message)
    }

    private func send() async {
        guard let key = Keychain.read() else {
            message = "Add your Hevy API key in Settings first."
            return
        }
        isSending = true
        defer { isSending = false }
        do {
            try await HevyClient(apiKey: key).send(workout)
            library.markSentToHevy(workout)
        } catch is URLError {
            message = "The connection failed and the workout may have been saved. Check Hevy before sending again."
        } catch {
            message = hevyMessage(for: error)
        }
    }
}

/// The iPhone on the machine or in the pocket: counts and sends every rep to the watch.
private struct LiveSensorView: View {
    @Environment(Library.self) private var library
    @Environment(LiveCounter.self) private var counter
    @Environment(Sensors.self) private var sensors
    @State private var pattern = MovementPattern.legMachine

    var body: some View {
        VStack(spacing: 24) {
            if let warning = sensors.warning { Text(warning).font(.footnote).foregroundStyle(.orange) }
            switch counter.phase {
            case .off:
                Picker("iPhone position", selection: $pattern) {
                    Text(Placement.phoneMachine.name).tag(MovementPattern.legMachine)
                    Text(Placement.phonePocket.name).tag(MovementPattern.squat)
                }
                .pickerStyle(.segmented)
                Text("Secure the iPhone firmly on the sled or weight stack, away from moving parts.")
                    .font(.footnote).multilineTextAlignment(.center)
                Button("Start") { Task { await counter.start(library.payload.parameters(for: pattern)) } }
                    .buttonStyle(.borderedProminent)
            case .waiting:
                Text("Waiting for the set")
                stopButton
            case .counting(let reps), .done(let reps):
                Text(String(reps)).font(.system(size: 160, weight: .bold, design: .rounded))
                    .accessibilityLabel(Text("\(reps) reps"))
                stopButton
            }
        }
        .padding()
        .navigationTitle("iPhone as sensor")
        .onChange(of: counter.phase) {
            switch counter.phase {
            case .counting(let reps): library.sendReps(reps, done: false)
            case .done(let reps): library.sendReps(reps, done: true)
            case .off, .waiting: break
            }
        }
        .onDisappear { stop() }
    }

    private var stopButton: some View {
        Button("Stop", role: .destructive) { stop() }
    }

    private func stop() {
        counter.stop()
        Task { await sensors.endWorkout(save: false) }
    }
}

private func hevyMessage(for error: Error) -> LocalizedStringKey {
    switch error as? HevyError {
    case .unauthorized: "Hevy refused the API key. Check it in Settings; Hevy Pro is required."
    case .rateLimited: "Too many requests to Hevy. Try again in a few minutes."
    case .missingTemplate(let names): "Not sent: these exercises are not linked to Hevy: \(names.joined(separator: ", "))."
    case .server(let code): "Hevy returned error \(code)."
    case .invalidResponse: "Hevy sent an unexpected response."
    case nil: "No connection to Hevy."
    }
}

private extension View {
    func messageAlert(_ message: Binding<LocalizedStringKey?>) -> some View {
        alert(
            message.wrappedValue.map { Text($0) } ?? Text(verbatim: ""),
            isPresented: Binding { message.wrappedValue != nil } set: { if !$0 { message.wrappedValue = nil } }
        ) {}
    }
}
