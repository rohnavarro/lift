import Combine
import Core
import SwiftUI

/// What can be pushed over Home.
enum HomeRoute: Hashable { case chat }

/// The day at a glance: Kilo's word (the way into the chat), today's readiness, and training, meals and sleep in one line each.
struct HomeView: View {
    @Binding var path: [HomeRoute]
    let onSelect: (AppTab) -> Void
    @Environment(Library.self) private var library
    @Environment(Nutrition.self) private var nutrition
    @Environment(SleepData.self) private var sleep
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date.now
    @State private var showsSettings = false

    // The memberwise initializer would be private, like the properties above.
    init(path: Binding<[HomeRoute]>, onSelect: @escaping (AppTab) -> Void) {
        _path = path
        self.onSelect = onSelect
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 16) {
                    KiloWordCard()
                    if let readiness = Readiness.of(day: Days.key(now), nights: sleep.nights, workouts: library.workouts) {
                        ReadinessCard(readiness: readiness)
                    }
                    training
                    meals
                    lastNight
                }
                .padding()
            }
            .screen()
            .navigationTitle("Today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button { showsSettings = true } label: { Label("Settings", systemImage: "gearshape") }
            }
            .navigationDestination(for: HomeRoute.self) { _ in CoachView() }
            .sheet(isPresented: $showsSettings) { SettingsView() }
            .task { await sleep.load() }
        }
        .onAppear {
            now = .now
            library.importRecordsIfNeeded()
        }
        .onChange(of: scenePhase) { if scenePhase == .active { now = .now } }
        .onReceive(NotificationCenter.default.publisher(for: CommitmentStore.didChange).receive(on: RunLoop.main)) { _ in now = .now }
    }

    private var training: some View {
        let store = CommitmentStore.shared
        let rules = store.rules
        let today = Days.key(now)
        let proofs = store.days.mapValues(\.counted)
        let worked = Set(library.workouts.map { Days.key($0.startedAt) })
        let status = rules.status(today: today, proofs: proofs)
        let plan = DayFacts.todaysPlan(plans: library.payload.plans, day: today, rules: rules, after: library.workouts)
        let title: Text = if rules.state(of: today, today: today, proofs: proofs, worked: worked) == .trained {
            Text("Done today")
        } else if rules.isVacation(today) {
            Text("Vacation")
        } else if let plan {
            Text(verbatim: plan.name)
        } else {
            rules.isTrainingDay(today) ? Text("Training day") : Text("Rest day")
        }
        return row(.training, "dumbbell", title, Text("\(status.done) of \(status.goal) this week"))
    }

    private var meals: some View {
        let day = Days.key(now)
        let total = nutrition.log.total(on: day)
        let goal = nutrition.log.goal?.daily
        let title: Text
        if let goal {
            let left = (goal.kcal - total.kcal).rounded()
            let amount = Int(abs(left)).formatted()
            title = left < 0 ? Text("\(amount) kcal over") : Text("\(amount) kcal left")
        } else {
            title = Text("\(Int(total.kcal.rounded()).formatted()) kcal eaten")
        }
        let protein = Int(total.protein.rounded())
        let water = (Double(nutrition.log.bottles(on: day).count) * WaterBottle.liters).formatted()
        let waterGoal = (Double(WaterBottle.dailyGoal) * WaterBottle.liters).formatted()
        let detail = if let goal {
            Text("Protein \(protein) of \(Int(goal.protein.rounded())) g · Water \(water) of \(waterGoal) L")
        } else {
            Text("Protein \(protein) g · Water \(water) of \(waterGoal) L")
        }
        return row(.meals, "fork.knife", title, detail)
    }

    private var lastNight: some View {
        let title: Text
        let detail: Text
        if let night = sleep.nights.first(where: { $0.day == Days.key(now) }) {
            let score = SleepScore(night, previous: sleep.nights)
            title = Text("\(sleepDuration(night.asleep)) of sleep")
            detail = Text("Score \(score.total) · \(label(score.label))")
        } else {
            title = Text("Sleep")
            detail = Text("No night recorded today.")
        }
        return row(.sleep, "bed.double.fill", title, detail)
    }

    private func label(_ label: SleepScore.Label) -> String {
        switch label {
        case .excellent: String(localized: "Excellent")
        case .good: String(localized: "Good")
        case .fair: String(localized: "Fair")
        case .poor: String(localized: "Poor")
        }
    }

    private func row(_ tab: AppTab, _ icon: String, _ title: Text, _ detail: Text) -> some View {
        Button { onSelect(tab) } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(Color.done).frame(width: 28)
                VStack(alignment: .leading, spacing: 4) {
                    title.font(.headline)
                    detail.font(.subheadline).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .card()
        }
        .buttonStyle(.plain)
    }
}

/// Today's verdict from sleep, the body at night and the last days of training.
struct ReadinessCard: View {
    let readiness: Readiness

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Today's readiness").font(.subheadline).foregroundStyle(.secondary)
            Text(title).font(.title2.bold()).foregroundStyle(color)
            if !readiness.reasons.isEmpty {
                Text(verbatim: readiness.reasons.map(describe).joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("readiness")
    }

    private var color: Color {
        switch readiness.level {
        case .push: .done
        case .normal: .primary
        case .easy: .partial
        }
    }

    private var title: LocalizedStringKey {
        switch readiness.level {
        case .push: "Go heavy"
        case .normal: "Train as planned"
        case .easy: "Go light"
        }
    }

    private func describe(_ reason: Readiness.Reason) -> String {
        switch reason {
        case .slept(let seconds): String(localized: "Slept \(sleepDuration(seconds))")
        case .score(let total): String(localized: "Sleep score \(String(total)) of 100")
        case .debt(let seconds): String(localized: "Sleep debt of \(sleepDuration(seconds)) this week")
        case .vitals: String(localized: "Your body is off its usual at night")
        case .trainedInARow(let days): String(localized: "Trained \(days) days in a row")
        }
    }
}
