import Core
import SwiftUI

/// Start a workout: from a routine, or empty.
struct TrainingView: View {
    @Environment(Library.self) private var library
    @Environment(ActiveWorkout.self) private var active
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date()
    @State private var importsFile = false
    @State private var isImporting = false
    @State private var showsWorkout = false
    @State private var opened: String?
    @State private var countsHere = false
    @State private var edited: Plan?
    @State private var createsRoutine = false
    @State private var undo: Undo?
    @State private var message: LocalizedStringKey?

    var body: some View {
        let day = Days.key(now)
        let plans = library.payload.plans
        let today = DayFacts.todaysPlan(plans: plans, day: day, rules: CommitmentStore.shared.rules, after: library.workouts)
        // A running workout takes the card's place, and today's routine goes back to the list.
        let featured = active.log == nil ? today : nil
        let others = plans.filter { $0.id != featured?.id }
        NavigationStack {
            List {
                WeekSection()
                if let log = active.log {
                    Section {
                        Button { showsWorkout = true } label: { RunningCard(log: log) }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                } else if let featured {
                    Section { card(featured) }.listRowBackground(Color.card)
                }
                if plans.isEmpty {
                    Section {
                        Text("Create a routine, or import yours from Hevy.").foregroundStyle(.secondary)
                            .listRowBackground(Color.card)
                        if active.log == nil {
                            Button(action: startEmpty) { Label("Empty workout", systemImage: "plus") }
                                .buttonStyle(PillButtonStyle(fills: true))
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                        }
                    }
                }
                if !others.isEmpty {
                    Section {
                        ForEach(others) { row($0) }
                    } header: {
                        if featured == nil { Text("Routines") } else { Text("Other routines") }
                    }
                    .listRowBackground(Color.card)
                }
            }
            .listSectionSpacing(12)
            .contentMargins(.top, 0, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .screen()
            .undoBar($undo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink { HistoryList() } label: { Label("History", systemImage: "calendar") }
                    if isImporting {
                        ProgressView()
                    } else {
                        Menu {
                            Button("Empty workout", systemImage: "figure.strengthtraining.traditional", action: startEmpty)
                                .disabled(active.log != nil)
                            Button("New routine", systemImage: "plus") { createsRoutine = true }
                            Button("Import from Hevy", systemImage: "arrow.down.circle") { Task { await importFromHevy() } }
                            Button("Import JSON file", systemImage: "doc") { importsFile = true }
                            Divider()
                            Button("Count leg exercises with this iPhone", systemImage: "iphone.radiowaves.left.and.right") {
                                countsHere = true
                            }
                        } label: {
                            Label("Add", systemImage: "plus")
                        }
                    }
                }
            }
            .navigationDestination(item: $opened) { id in RoutineDetail(id: id) { start($0) } }
            .navigationDestination(isPresented: $countsHere) { LiveSensorView() }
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

    /// Today's routine: Start begins it right away, the rest of the card opens its preview.
    private func card(_ plan: Plan) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // Each button has a style of its own, or a tap on the row would press both.
            Button { opened = plan.id } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Today's workout").font(.subheadline).foregroundStyle(.secondary)
                    Text(plan.name).font(.title2.bold())
                    Text(plan.exercises.map(\.name).formatted(.list(type: .and, width: .narrow)))
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("routine-\(plan.name)")
            Button("Start") { start(WorkoutLog(plan: plan, history: library.workouts)) }
                .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
                .accessibilityLabel(Text("Start \(plan.name)"))
        }
        .padding(.vertical, 6)
        .contextMenu { menu(plan) }
    }

    private func row(_ plan: Plan) -> some View {
        NavigationLink { RoutineDetail(id: plan.id) { start($0) } } label: {
            Text(plan.name).font(.headline)
        }
        .accessibilityIdentifier("routine-\(plan.name)")
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button("Delete routine", systemImage: "trash", role: .destructive) { delete(plan) }
        }
        .contextMenu { menu(plan) }
    }

    @ViewBuilder private func menu(_ plan: Plan) -> some View {
        Button("Edit routine", systemImage: "pencil") { edited = plan }
        Button("Delete routine", systemImage: "trash", role: .destructive) { delete(plan) }
    }

    private func startEmpty() {
        start(WorkoutLog(title: String(localized: "Workout")))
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
