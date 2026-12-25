import Core
import SwiftUI

/// The top of Training: the week, colored by how each day went, the streak, and the tapped day's numbers and workouts.
struct WeekSection: View {
    /// Turns on when the tab opens: the dots pop in.
    let isOpen: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var ring
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var scenePhase
    @State private var days = CommitmentStore.shared.days
    @State private var now = Date()
    /// nil shows no day's summary.
    @State private var selected: String?
    @State private var showsGrid = false
    /// The history by day, kept: grouping it goes over every workout.
    @State private var byDay: [String: [CompletedWorkout]] = [:]

    var body: some View {
        let rules = CommitmentStore.shared.rules
        let today = Days.key(now)
        let week = Days.week(of: today)
        let proofs = days.mapValues(\.counted)
        let worked = Set(byDay.keys)
        let states = Dictionary(uniqueKeysWithValues: week.map {
            ($0, rules.state(of: $0, today: today, proofs: proofs, worked: worked))
        })
        let status = rules.status(today: today, proofs: proofs)
        let day = selected.flatMap { week.contains($0) ? $0 : nil }
        let reviewDue = CommitmentStore.shared.reviewDue(at: now) != nil
        let urgent = urgent(today: today, state: states[today] ?? .planned, status: status, rules: rules)

        HStack(spacing: 0) {
            ForEach(Array(week.enumerated()), id: \.element) { index, key in
                dayButton(key, state: states[key] ?? .planned, isToday: key == today, isSelected: key == day)
                    .scaleEffect(isOpen ? 1 : 0.3)
                    .opacity(isOpen ? 1 : 0)
                    .animation(
                        reduceMotion || Moving.isFrozen ? nil : .spring(duration: 0.35, bounce: 0.3).delay(Double(index) * 0.05),
                        value: isOpen)
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
        .onAppear(perform: refresh)
        .onChange(of: library.workouts, initial: true) { byDay = Dictionary(grouping: library.workouts) { Days.key($0.startedAt) } }
        .onReceive(NotificationCenter.default.publisher(for: CommitmentStore.didChange).receive(on: RunLoop.main)) { _ in refresh() }
        .onChange(of: scenePhase) { if scenePhase == .active { refresh() } }

        if let day {
            DaySummary(
                date: Days.noon(day), now: now,
                line: line(day, today: today, state: states[day] ?? .planned, status: status, rules: rules),
                reviewDue: day == today && reviewDue,
                workouts: byDay[day] ?? []
            )
            // Another day's numbers must not show while these are read.
            .id(day)

            ForEach(byDay[day] ?? []) { workout in
                NavigationLink { CompletedWorkoutView(workout: workout) } label: {
                    HStack {
                        Text(workout.title).font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        } else if urgent != nil || reviewDue {
            // Nothing tapped: only what can't wait.
            VStack(alignment: .leading, spacing: 4) {
                if let urgent { Text(urgent).font(.headline) }
                if reviewDue { ReviewPending() }
            }
        }

        Button { withAnimation { showsGrid.toggle() } } label: {
            HStack(spacing: 8) {
                Text("\(status.done) of \(status.goal) this week")
                Spacer()
                let streak = rules.streak(today: today, proofs: proofs, worked: worked)
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill").foregroundStyle(streak > 0 ? Color.done : .secondary)
                    Text(String(streak)).monospacedDigit()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Streak: \(streak)"))
                Image(systemName: showsGrid ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(.tertiary)
            }
            .font(.subheadline).foregroundStyle(.secondary)
            .frame(minHeight: 32)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("week-grid")

        if showsGrid {
            // Above the grid, so it is on screen as soon as this opens.
            NavigationLink("See consistency") { ConsistencyView() }
                .font(.subheadline).foregroundStyle(Color.sky)
                .accessibilityIdentifier("consistency")
            ConsistencyGrid(today: today, rules: rules, proofs: proofs, worked: worked)
        }

        if status.isWeekComplete { WeekDone(week: week[0]) }
    }

    private func refresh() {
        days = CommitmentStore.shared.days
        now = Date()
    }

    private func line(_ day: String, today: String, state: DayState, status: WeekStatus, rules: CommitmentRules) -> LocalizedStringKey {
        if rules.isVacation(day), state != .trained { return "Vacation" }
        let routine = rules.isTrainingDay(day) ? library.payload.plans.scheduled(on: day) : nil
        if day > today, let routine {
            // Portuguese abbreviates as "qui.", which would read "qui.: ".
            let weekday = Days.noon(day).formatted(.dateTime.weekday(.abbreviated)).trimmingCharacters(in: .punctuationCharacters)
            return "\(weekday.localizedCapitalized): \(routine.name)"
        }
        guard day == today, state != .trained else { return state.title }
        return urgent(today: today, state: state, status: status, rules: rules)
            ?? (state == .rest ? "Today is rest" : "Training day today")
    }

    /// What is said about today even with no day tapped. nil on an ordinary day.
    private func urgent(today: String, state: DayState, status: WeekStatus, rules: CommitmentRules) -> LocalizedStringKey? {
        guard state != .trained, !rules.isVacation(today) else { return nil }
        if status.todayLine(reported: CommitmentStore.shared.reportFiled(on: today)) == .missed { return "Today is a miss. On to tomorrow." }
        if !status.penalty.isEmpty { return CommitmentRules.isTest(today) ? "Penalty day (test)" : "Penalty day: gym only" }
        return status.mustGoToday ? "Today is a must" : nil
    }

    private func dayButton(_ key: String, state: DayState, isToday: Bool, isSelected: Bool) -> some View {
        let date = Days.noon(key)
        let isFilled = state == .trained || isToday
        return Button {
            withAnimation(reduceMotion || Moving.isFrozen ? nil : .spring(duration: 0.35)) { selected = isSelected ? nil : key }
        } label: {
            Text(date, format: .dateTime.weekday(.narrow))
                .font(.subheadline.weight(.bold))
                .foregroundStyle(isToday && state != .trained ? Color.onPlate : state.textColor)
                .frame(width: 40, height: 40)
                .background(state == .trained ? Color.done : isToday ? .plate : state.fill, in: .circle)
                .overlay {
                    if !isFilled, state == .planned || state == .missed {
                        Circle().strokeBorder(state == .missed ? Color.partial : .primary.opacity(0.25), lineWidth: 1.5)
                    }
                    if isSelected {
                        // The ring slides from day to day.
                        Circle().strokeBorder(Color.plate, lineWidth: 2).matchedGeometryEffect(id: "ring", in: ring).padding(-4)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 52)
                .contentShape(.rect)
        }
        // Not the row's style, or a tap on the row would press every day at once.
        .buttonStyle(.borderless)
        .tint(.primary)
        .accessibilityLabel(Text(date, format: .dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue(Text(state.title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(isToday ? "today" : "day-\(key)")
    }
}

/// The goal is met. Kilo hops and the iPhone taps once per week; after that the row just stays.
private struct WeekDone: View {
    /// Its Monday.
    let week: String
    @AppStorage("weekCelebrated") private var celebrated = ""
    @State private var hops = 0
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Still in UI tests, like Mascot.
        let still = reduceMotion || Moving.isFrozen
        HStack(spacing: 12) {
            Mascot(mood: .happy, animated: false)
                .frame(width: 52, height: 28)
                .keyframeAnimator(initialValue: 0.0, trigger: hops) { kilo, y in
                    kilo.offset(y: still ? 0 : y)
                } keyframes: { _ in
                    CubicKeyframe(-12, duration: 0.18)
                    CubicKeyframe(0, duration: 0.18)
                    CubicKeyframe(-6, duration: 0.14)
                    CubicKeyframe(0, duration: 0.14)
                }
            Text("Week done.").font(.headline).foregroundStyle(Color.done)
        }
        .padding(.vertical, 4)
        .sensoryFeedback(.success, trigger: hops)
        // The task is cancelled off screen, so another tab or the background doesn't use up the week's one time.
        // shortcut: a sheet or cover over this tab still counts as on screen; the goal is met by leaving home, rarely with one up.
        .task(id: scenePhase) {
            guard scenePhase == .active, celebrated != week else { return }
            guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            celebrated = week
            hops += 1
        }
    }
}

/// The last 13 weeks, a column each, Monday on top.
private struct ConsistencyGrid: View {
    let today: String
    let rules: CommitmentRules
    let proofs: [String: Proof]
    let worked: Set<String>

    var body: some View {
        let weeks = (-12...0).map { offset in
            Days.week(of: Days.adding(7 * offset, to: today)).map {
                (day: $0, state: rules.state(of: $0, today: today, proofs: proofs, worked: worked))
            }
        }
        let states = weeks.joined().map(\.state)
        let trained = states.count { $0 == .trained }
        let missed = states.count { $0 == .missed || $0 == .penalty }
        HStack(spacing: 4) {
            ForEach(weeks, id: \.first?.day) { week in
                VStack(spacing: 4) {
                    ForEach(week, id: \.day) { day, state in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(color(state))
                            .aspectRatio(1, contentMode: .fit)
                            .overlay {
                                if day == today { RoundedRectangle(cornerRadius: 4).strokeBorder(Color.plate, lineWidth: 1.5) }
                            }
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement()
        .accessibilityLabel(Text("Last 13 weeks"))
        .accessibilityValue(Text("Trained: \(trained), missed: \(missed)"))
    }

    /// Planned days from before anything was recorded are as empty as rest days.
    private func color(_ state: DayState) -> Color {
        switch state {
        case .trained: .done
        case .missed, .penalty: .partial.opacity(0.35)
        case .rest, .planned: .primary.opacity(0.07)
        }
    }
}

private extension DayState {
    var title: LocalizedStringKey {
        switch self {
        case .trained: "Trained"
        case .missed: "Missed"
        case .penalty: "Penalty day"
        case .rest: "Rest day"
        case .planned: "Training day"
        }
    }

    var fill: Color {
        switch self {
        case .trained: .done
        case .missed: .partial.opacity(0.25)
        case .penalty: .partial
        case .rest: .primary.opacity(0.07)
        case .planned: .clear
        }
    }

    var textColor: Color {
        switch self {
        case .trained: .onDone
        case .missed: .partial
        case .penalty: .onDone
        case .rest: .secondary
        case .planned: .primary
        }
    }
}

private struct ReviewPending: View {
    var body: some View { Text("Review pending").font(.subheadline).foregroundStyle(Color.partial) }
}

private struct DaySummary: View {
    let date: Date
    /// Ticks when the app comes back, to read Health again.
    let now: Date
    let line: LocalizedStringKey
    let reviewDue: Bool
    let workouts: [CompletedWorkout]
    @State private var health = HealthDay()
    @Environment(Library.self) private var library
    @State private var records: [PersonalRecord] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(line).font(.headline)
            if reviewDue { ReviewPending() }
            Stats {
                Stat(title: "Active calories", value: Text(health.activeKcal.map { "\(Int($0)) kcal" as String } ?? "–"), font: .figure(.title3))
                Stat(title: "Steps", value: Text(health.steps.map { Int($0).formatted() } ?? "–"), font: .figure(.title3))
                if !workouts.isEmpty {
                    Stat(title: "Volume", value: Text(workouts.reduce(0.0) { $0 + $1.volumeKg }.kilograms), font: .figure(.title3))
                    Stat(title: "Sets", value: Text(String(workouts.reduce(0) { $0 + $1.setCount })), font: .figure(.title3))
                }
            }
            ForEach(Array(records.enumerated()), id: \.offset) { _, record in
                RecordRow(record: record)
            }
        }
        .padding(.vertical, 4)
        .task(id: now) { health = await HealthDay.read(date) }
        .task(id: workouts) {
            guard !workouts.isEmpty else { return records = [] }
            let book = library.recordBook
            records = workouts.sorted { $0.startedAt < $1.startedAt }.flatMap { book.records(in: $0) }
        }
    }
}
