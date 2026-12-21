import Core
import SwiftUI

/// Start a workout: from a routine, or empty.
struct TrainingView: View {
    @Environment(Library.self) private var library
    @Environment(ActiveWorkout.self) private var active
    @Environment(SleepData.self) private var sleep
    @State private var importsFile = false
    @State private var isImporting = false
    @State private var showsWorkout = false
    @State private var showsSettings = false
    @State private var edited: Plan?
    @State private var createsRoutine = false
    @State private var deleted: Plan?
    @State private var message: LocalizedStringKey?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    let trainedToday = library.workouts.contains { Calendar.current.isDateInToday($0.startedAt) }
                    Mascot(mood: trainedToday ? .happy : .normal).frame(height: 72).frame(maxWidth: .infinity)
                    WeekStrip(days: library.workouts.map(\.startedAt))
                    WeekScore()
                    if let readiness = Readiness.of(day: Days.key(.now), nights: sleep.nights, workouts: library.workouts) {
                        ReadinessCard(readiness: readiness)
                    }
                    if let log = active.log {
                        Button { showsWorkout = true } label: { RunningCard(log: log) }.buttonStyle(.plain)
                    } else {
                        Button { start(WorkoutLog(title: String(localized: "Workout"))) } label: {
                            Label("Empty workout", systemImage: "plus")
                        }
                        .buttonStyle(PillButtonStyle(fills: true))
                    }
                    routines
                    NavigationLink { LiveSensorView() } label: {
                        Label("Count leg exercises with this iPhone", systemImage: "iphone.radiowaves.left.and.right")
                            .font(.subheadline)
                    }
                    .padding(.top, 8)
                }
                .padding()
            }
            .screen()
            .navigationTitle("Training")
            .toolbar {
                Button { showsSettings = true } label: { Label("Settings", systemImage: "gearshape") }
            }
            .fullScreenCover(isPresented: $showsWorkout) { ActiveWorkoutView() }
            .sheet(isPresented: $showsSettings) { SettingsView() }
            .sheet(isPresented: $createsRoutine) { RoutineEditor(plan: nil) }
            .sheet(item: $edited) { RoutineEditor(plan: $0) }
            .fileImporter(isPresented: $importsFile, allowedContentTypes: [.json]) { importFile($0) }
            .confirmationDialog(
                "Delete this routine from Kilo?", isPresented: Binding { deleted != nil } set: { if !$0 { deleted = nil } },
                titleVisibility: .visible, presenting: deleted
            ) { plan in
                Button("Delete routine", role: .destructive) { library.delete(plan) }
            }
            .messageAlert($message)
        }
    }

    @ViewBuilder private var routines: some View {
        HStack {
            Text("Routines").font(.title3.bold())
            Spacer()
            if isImporting {
                ProgressView()
            } else {
                Menu {
                    Button("New routine", systemImage: "plus") { createsRoutine = true }
                    Button("Import from Hevy", systemImage: "arrow.down.circle") { Task { await importFromHevy() } }
                    Button("Import JSON file", systemImage: "doc") { importsFile = true }
                } label: {
                    Text("Add").font(.headline).frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                }
            }
        }
        .padding(.top, 8)
        if library.payload.plans.isEmpty {
            Text("Create a routine, or import yours from Hevy.").foregroundStyle(.secondary)
        }
        ForEach(library.payload.plans) { plan in
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(plan.name).font(.headline)
                    Spacer()
                    Menu {
                        Button("Edit routine", systemImage: "pencil") { edited = plan }
                        Button("Delete routine", systemImage: "trash", role: .destructive) { deleted = plan }
                    } label: {
                        Label("Options", systemImage: "ellipsis").labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 32)
                    }
                    .foregroundStyle(.secondary)
                }
                Text(plan.exercises.map(\.name).formatted(.list(type: .and, width: .narrow)))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                if let unsupported = plan.unsupported {
                    Text("Left out, no reps to count: \(unsupported.joined(separator: ", "))")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                HStack {
                    if let last = library.workouts.first(where: { $0.title == plan.name }) {
                        Text(last.startedAt, format: .relative(presentation: .named)).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Start") { start(WorkoutLog(plan: plan, history: library.workouts)) }
                        .buttonStyle(PillButtonStyle(isPrimary: true))
                        .accessibilityLabel(Text("Start \(plan.name)"))
                        .disabled(active.log != nil)
                        .opacity(active.log == nil ? 1 : 0.4)
                }
            }
            .card()
        }
    }

    private func start(_ log: WorkoutLog) {
        active.start(log)
        showsWorkout = true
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
            let kept = library.add(plans)
            if kept == 0 {
                message = "Imported \(plans.count) routines."
            } else {
                message = "Imported \(plans.count - kept) routines. Kept \(kept) that you changed here later."
            }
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
        library.save(plan)
    }
}

private struct RunningCard: View {
    let log: WorkoutLog

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(log.title).font(.headline)
                Text("Continue workout").font(.subheadline)
            }
            Spacer()
            Text(log.startedAt, style: .timer).font(.number(.title2)).multilineTextAlignment(.trailing)
        }
        .foregroundStyle(Color.onPlate)
        .padding(16)
        .background(Color.plate, in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}

/// The current week, with the days trained filled in.
/// The commitment's score, the same as the widget's.
private struct WeekScore: View {
    @State private var snapshot = CommitmentSnapshot()

    var body: some View {
        CommitmentView(family: .accessoryRectangular, snapshot: snapshot)
            .padding()
            .background(.fill.tertiary, in: .rect(cornerRadius: 16))
            .onAppear { snapshot = CommitmentSnapshot() }
            .onReceive(NotificationCenter.default.publisher(for: CommitmentStore.didChange).receive(on: RunLoop.main)) { _ in
                snapshot = CommitmentSnapshot()
            }
    }
}

private struct WeekStrip: View {
    let days: [Date]

    var body: some View {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        HStack {
            ForEach(0..<7, id: \.self) { offset in
                let day = calendar.date(byAdding: .day, value: offset, to: start) ?? start
                let trained = days.contains { calendar.isDate($0, inSameDayAs: day) }
                VStack(spacing: 6) {
                    Text(day, format: .dateTime.weekday(.abbreviated)).font(.caption).foregroundStyle(.secondary)
                    Text(day, format: .dateTime.day())
                        .font(.number(.body))
                        .foregroundStyle(trained ? Color.onDone : .primary)
                        .frame(width: 36, height: 36)
                        .background(trained ? Color.done : .clear, in: .circle)
                        .overlay { if calendar.isDateInToday(day) { Circle().strokeBorder(Color.plate, lineWidth: 2) } }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(trained ? .isSelected : [])
            }
        }
    }
}
