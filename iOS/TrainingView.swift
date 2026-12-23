import Core
import SwiftUI

/// Start a workout: from a routine, or empty.
struct TrainingView: View {
    @Environment(Library.self) private var library
    @Environment(ActiveWorkout.self) private var active
    @Environment(\.scenePhase) private var scenePhase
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
    /// Turns on when the tab opens: the name, the light over the figure and the week come in.
    @State private var isOpen = Moving.isFrozen
    @State private var scroll = ScrollDepth()
    @Namespace private var zoom

    var body: some View {
        let plans = library.payload.plans
        // A running workout takes the poster's place, and today's routine goes back to the list.
        let featured = active.log == nil ? plans.first { $0.id == todayID } : nil
        let others = plans.filter { $0.id != featured?.id }
        NavigationStack {
            List {
                Group {
                    poster(featured)
                    WeekSection(isOpen: isOpen)
                    if plans.isEmpty {
                        Text("Create a routine, or import yours from Hevy.").foregroundStyle(.secondary)
                        if active.log == nil {
                            Button(action: startEmpty) { Label("Empty workout", systemImage: "plus") }
                                .buttonStyle(PillButtonStyle(fills: true))
                        }
                    }
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                ForEach(others) { row($0) }
                    .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 0)
            .scrollContentBackground(.hidden)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { scroll.offset = $1 }
            // Black, as the figures' own background.
            .background(Color.black)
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
        // A moment later than onAppear, where the list has no rows yet and they would be born already in.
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

    /// The top of the screen, black and edge to edge: the running workout, today's routine, or the day of rest.
    @ViewBuilder private func poster(_ plan: Plan?) -> some View {
        if let log = active.log {
            let next = log.upcoming.first?.exercise
            let images = next.map { ExerciseFigures.images(for: $0) } ?? []
            Poster(
                figures: images.isEmpty ? [] : [images], caption: Text(log.startedAt, style: .timer), name: log.title,
                isOpen: isOpen, scroll: scroll
            ) {
                showsWorkout = true
            } action: {
                Button("Continue workout") { showsWorkout = true }
                    .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
            }
        } else if let plan {
            let figures = plan.exercises.map { ExerciseFigures.images(for: $0.name) }.filter { !$0.isEmpty }
            let duration = Duration.seconds(plan.estimatedDuration).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
            Poster(
                figures: figures, caption: Text("Today's workout"), name: plan.name,
                detail: Text("\(plan.exercises.count) exercises · \(duration)"), identifier: "routine-\(plan.name)",
                isOpen: isOpen, scroll: scroll
            ) {
                opened = plan.id
            } action: {
                Button("Start") { start(WorkoutLog(plan: plan, history: library.workouts)) }
                    .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
                    .accessibilityLabel(Text("Start \(plan.name)"))
            }
            // The new routine starts from its first figure.
            .id(plan.id)
            .matchedTransitionSource(id: plan.id, in: zoom)
            .contextMenu { menu(plan) }
        } else if !library.payload.plans.isEmpty {
            Text("Rest day").font(.poster(64)).padding(.top, 24)
        }
    }

    private func row(_ plan: Plan) -> some View {
        Button { opened = plan.id } label: {
            HStack(spacing: 14) {
                FigureThumbnail(exercise: plan.exercises.first { !ExerciseFigures.images(for: $0.name).isEmpty }?.name ?? "")
                Text(plan.name).font(.headline)
                Spacer(minLength: 8)
                if let ago = ago[plan.name] { Text(ago).font(.footnote).foregroundStyle(.secondary) }
            }
            .frame(minHeight: 56)
            .contentShape(.rect)
            .matchedTransitionSource(id: plan.id, in: zoom)
        }
        .buttonStyle(.plain)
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
    let isOpen: Bool
    let scroll: ScrollDepth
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
        let moves = scenePhase == .active && !reduceMotion && !Moving.isFrozen
        let still = reduceMotion || Moving.isFrozen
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
                        // The one leaving falls back, and the next comes from behind.
                        .scrollTransition(.interactive, axis: .horizontal) { figure, phase in
                            let away = still ? 0 : abs(phase.value)
                            return figure.scaleEffect(1 - 0.22 * away).opacity(1 - 0.7 * away)
                                .offset(x: still ? 0 : -60 * phase.value)
                        }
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
            // A light that crosses the marble once. Overlay leaves the black around it black.
            .overlay {
                GeometryReader { area in
                    LinearGradient(colors: [.clear, .white.opacity(0.8), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: area.size.width * 0.5, height: area.size.height * 1.6)
                        .rotationEffect(.degrees(18))
                        .offset(x: area.size.width * (isOpen ? 1.3 : -0.8), y: -area.size.height * 0.3)
                        .animation(still ? nil : .easeInOut(duration: 1.6).delay(0.2), value: isOpen)
                }
                .blendMode(.overlay)
                .allowsHitTesting(false)
            }
            .modifier(Depth(scroll: scroll))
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

/// A figure doing it, large, with the name in the poster letter under it and the one thing to press.
private struct Poster<Action: View>: View {
    /// Empty shows just the name.
    let figures: [[String]]
    let caption: Text
    let name: String
    var detail: Text?
    var identifier: String?
    let isOpen: Bool
    let scroll: ScrollDepth
    let open: () -> Void
    @ViewBuilder let action: Action
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let still = reduceMotion || Moving.isFrozen
        VStack(alignment: .leading, spacing: 12) {
            if !figures.isEmpty {
                FigureCarousel(figures: figures, isOpen: isOpen, scroll: scroll, onTap: open).padding(.horizontal, -16)
            }
            Button(action: open) {
                VStack(alignment: .leading, spacing: 0) {
                    caption.font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    Text(verbatim: name).font(.poster(64)).lineLimit(2).minimumScaleFactor(0.5)
                    detail?.font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
                .opacity(isOpen ? 1 : 0)
                .offset(y: isOpen ? 0 : 14)
                .animation(still ? nil : .spring(duration: 0.3), value: isOpen)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(identifier ?? "")
            // Kilo stands on the pill's edge.
            action
                .overlay(alignment: .topTrailing) {
                    PillKilo().alignmentGuide(.top) { $0[.bottom] - 1.5 }.padding(.trailing, 28)
                }
                .padding(.top, detail == nil ? 20 : 8)
        }
        .padding(.top, figures.isEmpty ? 24 : 0)
    }
}

/// How far the list has scrolled. Apart, so that only the figure is redrawn on the way.
@Observable @MainActor private final class ScrollDepth {
    var offset: CGFloat = 0
}

/// The figure stays behind as the list goes up, and comes closer when pulled down.
private struct Depth: ViewModifier {
    let scroll: ScrollDepth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let y = reduceMotion || Moving.isFrozen ? 0 : scroll.offset
        content
            .scaleEffect(1 + min(max(-y, 0) / 500, 0.15))
            .offset(y: max(y, 0) * 0.35)
            .clipped()
    }
}

/// Small, with the face of the day. A tap gets a rep out of him.
private struct PillKilo: View {
    @Environment(\.heat) private var heat
    @State private var taps = 0
    @State private var nags = 0

    var body: some View {
        Button { taps += 1 } label: {
            // Violet: chalk on the chalk pill would be a bump.
            Mascot(mood: heat.face, color: .done).frame(width: 56).kiloMove(.lift, on: taps).kiloMove(.nag, on: nags)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityHidden(true)
        .task {
            guard heat == .hot, (try? await Task.sleep(for: .seconds(0.5))) != nil else { return }
            nags += 1
        }
    }
}
