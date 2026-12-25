import Core
import SwiftUI

/// Start a workout: from a routine, or empty.
struct TrainingView: View {
    @Environment(Library.self) private var library
    @Environment(ActiveWorkout.self) private var active
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.heat) private var heat
    @State private var importsFile = false
    @State private var isImporting = false
    @State private var showsWorkout = false
    @State private var opened: String?
    @State private var countsHere = false
    @State private var edited: Plan?
    @State private var createsRoutine = false
    @State private var undo: Undo?
    @State private var message: LocalizedStringKey?
    /// Today's routine, and "2 days ago" per routine title: both go over the history, so they are kept.
    @State private var todayID: String?
    @State private var ago: [String: String] = [:]
    /// Turns on when the tab opens: the week and the figure come in.
    @State private var isOpen = Moving.isFrozen
    @Namespace private var zoom

    var body: some View {
        let plans = library.payload.plans
        // A running workout takes the big card, and today's routine goes back to the others.
        let featured = active.log == nil ? plans.first { $0.id == todayID } : nil
        let others = plans.filter { $0.id != featured?.id }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .bottom) {
                        Text("Your week").font(.poster(46))
                        Spacer()
                        KiloSpot(id: "training", width: 82, mood: heat.face, lineEdge: .leading, lines: [
                            String(localized: "That's a good one."), String(localized: "Just pick one."),
                        ])
                    }
                    .padding(.horizontal, 10)
                    WeekSection(isOpen: isOpen).padding(.horizontal, 10)
                    poster(featured)
                    if plans.isEmpty {
                        Text("Create a routine, or import yours from Hevy.").foregroundStyle(.secondary).padding(.horizontal, 10)
                        if active.log == nil {
                            Button(action: startEmpty) { Label("Empty workout", systemImage: "plus") }
                                .buttonStyle(PillButtonStyle(fills: true))
                        }
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                        ForEach(others) { block($0) }
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 12)
            }
            .background(Color.screen)
            .undoBar($undo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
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
            .navigationDestination(item: $opened) { id in
                RoutineDetail(id: id) { start($0) }.navigationTransition(.zoom(sourceID: id, in: zoom))
            }
            .navigationDestination(isPresented: $countsHere) { LiveSensorView() }
            .sheet(isPresented: $createsRoutine) { RoutineEditor(plan: nil) }
            .sheet(item: $edited) { RoutineEditor(plan: $0) }
            .fileImporter(isPresented: $importsFile, allowedContentTypes: [.json]) { importFile($0) }
            .messageAlert($message)
        }
        // On the stack, which a push doesn't take off screen: back from a routine nothing enters again.
        .task {
            try? await Task.sleep(for: .milliseconds(120))
            isOpen = true
        }
        .onDisappear { isOpen = Moving.isFrozen }
        // On the stack, so that it also opens from a routine's preview.
        .workoutCover(isPresented: $showsWorkout)
        .onAppear {
            refresh()
            library.importRecordsIfNeeded()
        }
        .onChange(of: scenePhase) { refresh() }
        .onChange(of: library.workouts) { refresh() }
        .onChange(of: library.payload.plans) { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: CommitmentStore.didChange).receive(on: RunLoop.main)) { _ in refresh() }
    }

    private func refresh() {
        let now = Date.now
        todayID = DayFacts.todaysPlan(
            plans: library.payload.plans, day: Days.key(now), rules: CommitmentStore.shared.rules, after: library.workouts)?.id
        let calendar = Calendar.current, formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        // Newest first, so the first of each title is the last time.
        ago = library.workouts.reduce(into: [:]) { ago, workout in
            guard ago[workout.title] == nil else { return }
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: workout.startedAt), to: calendar.startOfDay(for: now)).day ?? 0
            ago[workout.title] = formatter.localizedString(from: DateComponents(day: -days))
        }
    }

    /// The one thing to press: the running workout, today's routine, or the day of rest.
    @ViewBuilder private func poster(_ plan: Plan?) -> some View {
        if let log = active.log {
            BigCard(
                figures: log.upcoming.prefix(1).map(\.exercise), caption: Text(log.startedAt, style: .timer), name: log.title, isOpen: isOpen
            ) { showsWorkout = true } action: {
                Button("Continue workout") { showsWorkout = true }.buttonStyle(PillButtonStyle(isPrimary: true))
            }
        } else if let plan {
            let duration = Duration.seconds(plan.estimatedDuration).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
            BigCard(
                figures: plan.exercises.map(\.name), caption: Text("\(plan.exercises.count) exercises · \(duration)"), name: plan.name,
                identifier: "routine-\(plan.name)", isOpen: isOpen
            ) { opened = plan.id } action: {
                Button("Start") { start(WorkoutLog(plan: plan, history: library.workouts)) }
                    .buttonStyle(PillButtonStyle(isPrimary: true))
                    .accessibilityLabel(Text("Start \(plan.name)"))
            }
            // The new routine starts from its first figure.
            .id(plan.id)
            .matchedTransitionSource(id: plan.id, in: zoom)
            .contextMenu { menu(plan) }
        } else if !library.payload.plans.isEmpty {
            Text("Rest day").font(.poster(40)).card()
        }
    }

    private func block(_ plan: Plan) -> some View {
        let figures = plan.exercises.map(\.name).filter(FigureView.has)
        return Button { opened = plan.id } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: -14) {
                    ForEach(Array(figures.prefix(2).enumerated()), id: \.offset) { _, name in
                        FigureView(name, size: .small, moves: false).frame(width: 60, height: 45)
                            .frame(width: 52, height: 52).background(Color.screen).clipShape(.circle)
                            .overlay(Circle().strokeBorder(Color.card, lineWidth: 2))
                    }
                    if plan.exercises.count > 2 {
                        Text(verbatim: "+\(plan.exercises.count - min(2, figures.count))").font(.footnote.weight(.bold))
                            .frame(width: 52, height: 52).background(Color.raised, in: .circle)
                            .overlay(Circle().strokeBorder(Color.card, lineWidth: 2))
                    }
                }
                .frame(height: 52)
                Spacer(minLength: 12)
                Text(plan.name).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                Text(verbatim: ago[plan.name] ?? " ").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .surface(cornerRadius: 32)
            .contentShape(.rect(cornerRadius: 32))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("routine-\(plan.name)")
        .matchedTransitionSource(id: plan.id, in: zoom)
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

/// A figure of the workout, large, then the next, with the name and the one thing to press.
private struct BigCard<Action: View>: View {
    /// The exercises; those without a picture are skipped.
    let figures: [String]
    let caption: Text
    let name: String
    var identifier = ""
    let isOpen: Bool
    let open: () -> Void
    @ViewBuilder let action: Action
    @State private var page = 0
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shown = figures.filter(FigureView.has)
        let still = reduceMotion || Moving.isFrozen
        VStack(spacing: 0) {
            if !shown.isEmpty {
                ZStack {
                    FigureView(shown[page % shown.count], size: .large)
                        .clipShape(.rect(cornerRadius: 24))
                        .id(page)
                        .transition(.asymmetric(
                            insertion: .offset(x: 70).combined(with: .opacity), removal: .offset(x: -70).combined(with: .opacity)))
                }
                .frame(maxWidth: .infinity).frame(height: 236)
                .scaleEffect(isOpen ? 1 : 0.86).opacity(isOpen ? 1 : 0)
                .animation(still ? nil : .spring(duration: 0.5, bounce: 0.25), value: isOpen)
                .contentShape(.rect)
                .onTapGesture(perform: open)
            }
            HStack(alignment: .bottom, spacing: 12) {
                Button(action: open) {
                    VStack(alignment: .leading, spacing: 2) {
                        caption.font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        Text(verbatim: name).font(.poster(38)).lineLimit(2).minimumScaleFactor(0.6)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(identifier)
                action
            }
        }
        .padding(18)
        .surface(cornerRadius: 36)
        // Two reps of each, then on to the next.
        .task(id: scenePhase) {
            guard !still, shown.count > 1, scenePhase == .active else { return }
            while (try? await Task.sleep(for: .seconds(4.8))) != nil {
                withAnimation(.spring(duration: 0.5)) { page += 1 }
            }
        }
    }
}
