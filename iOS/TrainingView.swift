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
                    let figures = featured.exercises.map { ExerciseFigures.images(for: $0.name) }.filter { !$0.isEmpty }
                    Section {
                        if figures.isEmpty {
                            card(featured).listRowBackground(Color.card)
                        } else {
                            banner(featured, figures: figures)
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                        }
                    }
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
            startButton(plan)
        }
        .padding(.vertical, 6)
        .contextMenu { menu(plan) }
    }

    /// Today's routine as a picture: its exercises take turns, under its name. Black, so the figures melt into it.
    private func banner(_ plan: Plan, figures: [[String]]) -> some View {
        VStack(spacing: 14) {
            ZStack(alignment: .topLeading) {
                FigureCarousel(figures: figures) { opened = plan.id }
                    // The new routine starts from its first figure.
                    .id(plan.id)
                    .padding(.top, 52)
                Button { opened = plan.id } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Today's workout").font(.subheadline).foregroundStyle(.secondary)
                        Text(plan.name).font(.title2.bold())
                    }
                    .padding([.horizontal, .top], 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("routine-\(plan.name)")
            }
            startButton(plan).padding([.horizontal, .bottom], 16)
        }
        .background(Color.black)
        .clipShape(.rect(cornerRadius: 24))
        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.08)).allowsHitTesting(false) }
        .contextMenu { menu(plan) }
    }

    private func startButton(_ plan: Plan) -> some View {
        Button("Start") { start(WorkoutLog(plan: plan, history: library.workouts)) }
            .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
            .accessibilityLabel(Text("Start \(plan.name)"))
    }

    private func row(_ plan: Plan) -> some View {
        NavigationLink { RoutineDetail(id: plan.id) { start($0) } } label: {
            HStack(spacing: 6) {
                Text(plan.name).font(.headline)
                Spacer()
                ForEach(Array(plan.exercises.map(\.name).filter { !ExerciseFigures.images(for: $0).isEmpty }.prefix(2).enumerated()), id: \.offset) {
                    FigureThumbnail(exercise: $0.element)
                }
            }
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

/// One rep of each exercise, then on to the next, around and around. A swipe changes it by hand.
private struct FigureCarousel: View {
    /// Never empty.
    let figures: [[String]]
    let onTap: () -> Void

    /// `figures.count` is a copy of the first, so the loop keeps sliding the same way.
    @State private var page: Int? = 0
    @State private var isFar = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Turn: Equatable {
        let page: Int
        let moves: Bool
    }

    var body: some View {
        let count = figures.count
        let shown = (page ?? 0) % count
        // Still in UI tests, like Mascot.
        let moves = scenePhase == .active && !reduceMotion && !CommandLine.arguments.contains("-uiTest")
        VStack(spacing: 8) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(0..<(count > 1 ? count + 1 : 1), id: \.self) { index in
                        // Only the pictures on screen and beside it are loaded.
                        let gap = abs(index % count - shown)
                        Group {
                            if min(gap, count - gap) <= 1 {
                                FigureView(images: figures[index % count], size: .large, isFar: index == page && isFar)
                            } else {
                                Color.black.aspectRatio(4 / 3, contentMode: .fit)
                            }
                        }
                        .containerRelativeFrame(.horizontal)
                        .id(index)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $page)
            .scrollIndicators(.hidden)
            .aspectRatio(4 / 3, contentMode: .fit)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2)], startPoint: .top, endPoint: .bottom))
            .contentShape(.rect)
            .onTapGesture(perform: onTap)
            if count > 1 {
                HStack(spacing: 5) {
                    ForEach(0..<count, id: \.self) { Circle().fill(.white.opacity($0 == shown ? 0.8 : 0.2)).frame(width: 5, height: 5) }
                }
                .accessibilityHidden(true)
            }
        }
        // Cancelled off screen, and started over by every change of page, a swipe's too.
        .task(id: Turn(page: page ?? 0, moves: moves)) {
            isFar = false
            if page == count {
                // Once the slide has stopped, back to the real first one, which looks the same.
                guard (try? await Task.sleep(for: .seconds(0.5))) != nil else { return }
                page = 0
                return
            }
            guard moves else { return }
            do {
                try await Task.sleep(for: .seconds(1))
                isFar = true
                try await Task.sleep(for: .seconds(1.2))
                isFar = false
                try await Task.sleep(for: .seconds(0.8))
            } catch { return }
            if count > 1 { withAnimation { page = shown + 1 } }
        }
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
