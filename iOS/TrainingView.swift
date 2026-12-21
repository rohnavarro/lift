import Core
import SwiftUI

/// Start a workout: from a routine, or empty.
struct TrainingView: View {
    @Environment(Library.self) private var library
    @Environment(ActiveWorkout.self) private var active
    @Environment(SleepData.self) private var sleep
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date()
    @State private var importsFile = false
    @State private var isImporting = false
    @State private var showsWorkout = false
    @State private var showsSettings = false
    @State private var edited: Plan?
    @State private var createsRoutine = false
    @State private var undo: Undo?
    @State private var message: LocalizedStringKey?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    KiloWordCard()
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                WeekSection()
                if let readiness = Readiness.of(day: Days.key(now), nights: sleep.nights, workouts: library.workouts) {
                    Section {
                        ReadinessCard(readiness: readiness)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
                Section {
                    Group {
                        if let log = active.log {
                            Button { showsWorkout = true } label: { RunningCard(log: log) }.buttonStyle(.plain)
                        } else {
                            Button { start(WorkoutLog(title: String(localized: "Workout"))) } label: {
                                Label("Empty workout", systemImage: "plus")
                            }
                            .buttonStyle(PillButtonStyle(fills: true))
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
                routines
                Section {
                    NavigationLink { HistoryList() } label: { Label("History", systemImage: "calendar") }
                    NavigationLink { LiveSensorView() } label: {
                        Label("Count leg exercises with this iPhone", systemImage: "iphone.radiowaves.left.and.right")
                    }
                }
                .listRowBackground(Color.card)
            }
            .listSectionSpacing(12)
            .contentMargins(.top, 0, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .screen()
            .undoBar($undo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if isImporting {
                        ProgressView()
                    } else {
                        Menu {
                            Button("New routine", systemImage: "plus") { createsRoutine = true }
                            Button("Import from Hevy", systemImage: "arrow.down.circle") { Task { await importFromHevy() } }
                            Button("Import JSON file", systemImage: "doc") { importsFile = true }
                        } label: {
                            Label("Add", systemImage: "plus")
                        }
                    }
                    Button { showsSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                }
            }
            .sheet(isPresented: $showsSettings) { SettingsView() }
            .sheet(isPresented: $createsRoutine) { RoutineEditor(plan: nil) }
            .sheet(item: $edited) { RoutineEditor(plan: $0) }
            .fileImporter(isPresented: $importsFile, allowedContentTypes: [.json]) { importFile($0) }
            .messageAlert($message)
        }
        // On the stack, so that it also opens from a routine's preview.
        .workoutCover(isPresented: $showsWorkout)
        .onAppear {
            now = Date()
            library.importRecordsIfNeeded()
        }
        .onChange(of: scenePhase) { now = Date() }
    }

    private var routines: some View {
        let day = Days.key(now)
        let plans = library.payload.plans
        let today = DayFacts.todaysPlan(plans: plans, day: day, rules: CommitmentStore.shared.rules, after: library.workouts)
        // Today's routine goes first.
        let ordered = today.map { first in [first] + plans.filter { $0.id != first.id } } ?? plans
        return Section {
            if plans.isEmpty {
                Text("Create a routine, or import yours from Hevy.").foregroundStyle(.secondary)
            }
            ForEach(ordered) { plan in
                NavigationLink { RoutineDetail(id: plan.id) { start($0) } } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        if plan.id == today?.id {
                            Text("Today: \(plan.name)").font(.headline).foregroundStyle(Color.done)
                        } else {
                            Text(plan.name).font(.headline)
                        }
                        Text(plan.exercises.map(\.name).formatted(.list(type: .and, width: .narrow)))
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        if let last = library.workouts.first(where: { $0.title == plan.name }) {
                            Text(last.startedAt, format: .relative(presentation: .named)).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("routine-\(plan.name)")
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button("Delete routine", systemImage: "trash", role: .destructive) { delete(plan) }
                }
                .contextMenu {
                    Button("Edit routine", systemImage: "pencil") { edited = plan }
                    Button("Delete routine", systemImage: "trash", role: .destructive) { delete(plan) }
                }
            }
        }
        .listRowBackground(Color.card)
    }

    private func delete(_ plan: Plan) {
        guard let index = library.payload.plans.firstIndex(where: { $0.id == plan.id }) else { return }
        library.delete(plan)
        undo = Undo { library.restore(plan, at: index) }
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
            let hevy = HevyClient(apiKey: key)
            let plans = try await hevy.routines()
            let kept = library.add(plans)
            // For the muscles of each exercise. Without it they are guessed from the names.
            if let catalog = try? await hevy.exercises() { library.save(catalog: catalog) }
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
