import Combine
import Core
import SwiftUI

extension Notification.Name {
    /// The word of the day was tapped: the app opens the chat on Home.
    static let openKilo = Notification.Name("openKilo")
}

/// Kilo's word of the day, on Home's sky. Tapping it opens the chat.
struct KiloWordCard: View {
    @Environment(Library.self) private var library
    @Environment(CoachSession.self) private var session
    @Environment(Nutrition.self) private var nutrition
    @Environment(BathroomScale.self) private var scale
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date.now
    @State private var lastNight: LastNight?
    @State private var sleepRead = false
    /// What Claude made of `source`.
    @State private var voiced: (source: String, text: String)?

    var body: some View {
        let word = DayFacts.current(day: Days.key(now), library: library, food: nutrition.log, weighings: scale.weighings, lastNight: lastNight)
            .word(hour: Calendar.current.component(.hour, from: now))
        let source = word.text
        Button { NotificationCenter.default.post(name: .openKilo, object: nil) } label: {
            Text(verbatim: voiced?.source == source ? voiced?.text ?? source : source)
                .font(.kilo(.title2))
                .foregroundStyle(.white)
                .lineLimit(5)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentTransition(.opacity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("kilo-word")
        .accessibilityHint(Text("Opens the chat with \(Coach.name)"))
        .onAppear { now = .now }
        .onChange(of: scenePhase) { now = .now }
        .onReceive(NotificationCenter.default.publisher(for: CommitmentStore.didChange).receive(on: RunLoop.main)) { _ in now = .now }
        // Sleep first, so Claude is not asked about a text that is about to change.
        .task(id: "\(sleepRead) \(source)") {
            guard sleepRead else {
                lastNight = await Tomorrow.lastNight()
                sleepRead = true
                return
            }
            // A word about sleep stays on the iPhone.
            guard !word.lines.contains(where: { $0.situation == "shortSleep" }) else { return }
            voiced = (source, await session.word(source))
        }
    }
}

extension DayFacts {
    /// The facts of `day` from the app's stores.
    @MainActor static func current(
        day: String = Days.key(.now), library: Library, food: FoodLog = FoodLogStore.shared.log,
        weighings: [Weighing]? = nil, lastNight: LastNight? = nil
    ) -> DayFacts {
        let store = CommitmentStore.shared
        return DayFacts(
            day: day, rules: store.rules, proofs: store.days.mapValues(\.counted), workouts: library.workouts, plans: library.payload.plans,
            food: food, weighings: weighings ?? (try? JSONDecoder().decode([Weighing].self, from: Data(contentsOf: BathroomScale.url))) ?? [],
            lastNight: lastNight, reviewDue: day == Days.key(.now) && store.reviewDue() != nil,
            reported: store.reportFiled(on: day))
    }
}

extension KiloWord {
    var text: String {
        let named = plan.map { [String(localized: "Today is \($0).")] } ?? []
        return (named + lines.map(\.text)).joined(separator: " ")
    }
}

extension KiloWord.Line {
    var text: String {
        switch self {
        case .vacation: String(localized: "Vacation. Rest well, I'll be here.")
        case .penalty:
            WakeShared.isTest()
                ? String(localized: "Test: today would be a penalty day, and only the gym would unlock.")
                : String(localized: "Penalty day: only the gym unlocks today.")
        case .missedYesterday: String(localized: "You skipped yesterday. No excuses today.")
        case .reviewDue: String(localized: "Yesterday's miss report is still waiting.")
        case .missedToday: String(localized: "Today is a miss. On to tomorrow.")
        case .weekAtRisk(let toGo, true): String(localized: "\(toGo) still to go this week, with one day to spare.")
        case .weekAtRisk(let toGo, false): String(localized: "\(toGo) still to go this week and no day to spare.")
        case .done(let done, let toGo): String(localized: "Done for today. \(done) this week, \(toGo) to go.")
        case .training(let done, let toGo): String(localized: "\(done) this week, \(toGo) to go.")
        case .stillHome: String(localized: "Still home? The day won't train itself.")
        case .lastCall(streak: 2...): String(localized: "Past 2 p.m. and nothing. Stay in and your streak goes back to zero.")
        case .lastCall: String(localized: "Past 2 p.m. and nothing. Out the door, now.")
        case .twoInARow: String(localized: "Yesterday you didn't go. Today again? Not happening.")
        case .rest(let done, let toGo): String(localized: "Rest day. \(done) this week, \(toGo) to go.")
        case .weekComplete(let done): String(localized: "\(done) this week: goal hit. Don't get soft.")
        case .proteinShort(let grams): String(localized: "Protein is \(grams) g short, dinner needs to fix it.")
        case .shortSleep(let hours): Self.shortSleepText(hours)
        case .water(let bottles, let goal): String(localized: "Water: only \(bottles) of \(goal) bottles. Drink.")
        case .streak(let days): String(localized: "\(days) days in a row. Don't break it.")
        }
    }

    private static func shortSleepText(_ hours: Double) -> String {
        let slept = hours.formatted(.number.precision(.fractionLength(0...1)))
        return String(localized: "Only \(slept) h of sleep. In bed early tonight.")
    }
}
