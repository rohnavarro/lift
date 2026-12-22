import Core
import SwiftUI
import WidgetKit

extension WidgetFacts {
    private static let defaults = UserDefaults(suiteName: CommitmentStore.appGroup) ?? .standard
    private static let key = "widget.facts"

    /// What the app last shared.
    static func shared() -> WidgetFacts {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(WidgetFacts.self, from: $0) } ?? WidgetFacts()
    }

    func share() {
        guard self != .shared(), let data = try? JSONEncoder().encode(self) else { return }
        Self.defaults.set(data, forKey: Self.key)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// What the score shows, read from the store at one moment.
struct CommitmentSnapshot {
    var rules: CommitmentRules
    var today: String
    var status: WeekStatus
    /// Days of this week that count.
    var done: Set<String>
    /// A missed day's review is still unwritten.
    var reviewDue: Bool
    var todayLine: TodayLine
    var date: Date
    var facts: WidgetFacts
    var streak: Int

    init(_ store: CommitmentStore = .shared, at now: Date = .now) {
        rules = store.rules
        today = Days.key(now)
        status = store.status(today: today)
        done = Set(Days.week(of: today).filter { store.proof(on: $0) >= store.rules.minimumProof })
        reviewDue = store.reviewDue(at: now) != nil
        todayLine = status.todayLine(reported: store.reportFiled(on: today))
        date = now
        facts = .shared()
        streak = store.rules.streak(today: today, proofs: store.days.mapValues(\.counted), worked: facts.worked)
    }
}

/// The week's score; the app shows it too, so it can't rely on being inside a widget.
struct CommitmentView: View {
    @Environment(\.widgetFamily) private var widgetFamily
    var family: WidgetFamily?
    let snapshot: CommitmentSnapshot

    private var status: WeekStatus { snapshot.status }
    private var score: String { "\(status.done)/\(status.goal)" }

    private var line: LocalizedStringKey {
        let test = CommitmentRules.isTest(snapshot.today)
        return switch snapshot.todayLine {
        case .vacation: "Vacation"
        case .missed: "Today is a miss. On to tomorrow."
        case .gymDue: test ? "Left home (test: it would take the gym)" : "Left home — the gym unlocks today"
        case .done: "Done today"
        case .penalty: test ? "Penalty day (test)" : "Penalty day: gym only"
        case .must: "Today is a must"
        case .training: "Training day today"
        case .rest: "Today is rest"
        }
    }

    /// Something is still to be done today and it can't wait.
    private var urgent: Bool {
        switch snapshot.todayLine {
        case .gymDue, .penalty, .must: true
        default: false
        }
    }

    @ViewBuilder private var review: some View {
        if snapshot.reviewDue { Text("Review pending").foregroundStyle(Color.partial) }
    }

    /// Monday to Sunday: filled when the day counts, a ring on training days, a dash on rest days.
    private var week: some View {
        HStack(spacing: 5) {
            ForEach(Days.week(of: snapshot.today), id: \.self) { day in
                Group {
                    if snapshot.done.contains(day) {
                        Circle().fill(Color.done)
                    } else if snapshot.rules.isTrainingDay(day) {
                        Circle().strokeBorder(.secondary, lineWidth: 1.5)
                    } else {
                        Capsule().fill(.secondary).frame(width: 8, height: 2)
                    }
                }
                .frame(width: 10, height: 10)
            }
        }
        // The line already says what today is.
        .accessibilityHidden(true)
    }

    /// The wide widget: the next training, the streak, the week and the last workout.
    private var medium: some View {
        let next = snapshot.facts.nextTraining(today: snapshot.today, rules: snapshot.rules)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    Group {
                        if status.isVacation {
                            Text("Vacation")
                        } else if let next, next.daysAhead > 0 {
                            let day = snapshot.date.addingTimeInterval(Double(next.daysAhead) * 86_400)
                            Text("\(Text("Next training")) · \(Text(day, format: .dateTime.weekday(.wide)))")
                        } else {
                            Text("Next training")
                        }
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                    Group {
                        if let routine = next?.routine { Text(verbatim: routine) } else { Text(line) }
                    }
                    .font(.title2)
                }
                .lineLimit(1)
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(verbatim: String(snapshot.streak)).font(.title2).monospacedDigit()
                    Text("In a row").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack {
                if snapshot.reviewDue { review } else { Text("This week") }
                Spacer()
                Text("\(status.done) of \(status.goal) this week").foregroundStyle(.secondary)
            }
            .font(.footnote)
            HStack(spacing: 4) {
                ForEach(0..<status.goal, id: \.self) { i in
                    Capsule()
                        .fill(Color.primary.opacity(i < status.done ? 1 : 0.17))
                        .frame(height: 4)
                        .widgetAccentable(i < status.done)
                }
            }
            .accessibilityHidden(true)
            Spacer(minLength: 0)
            if let last = snapshot.facts.workouts.first {
                HStack {
                    Text("Last workout").foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Text(verbatim: last.title)) · \(Text(last.startedAt, format: .relative(presentation: .named)))")
                }
                .font(.footnote)
                .lineLimit(1)
            }
        }
    }

    var body: some View {
        switch family ?? widgetFamily {
        case .accessoryCircular:
            if status.isVacation {
                Image(systemName: "beach.umbrella").font(.title2)
            } else {
                Gauge(value: Double(status.done), in: 0...Double(max(status.goal, 1))) {
                    EmptyView()
                } currentValueLabel: {
                    Text(verbatim: score)
                }
                .gaugeStyle(.accessoryCircularCapacity)
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(verbatim: score).font(.title2.bold())
                    Spacer()
                    week
                }
                Text(line)
                review
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryInline:
            // One line only: the review comes first, since nothing unlocks before it.
            Text("\(Text(verbatim: score)) · \(snapshot.reviewDue ? Text("Review pending") : Text(line))")
        case .systemMedium:
            medium
        default:
            VStack(alignment: .leading) {
                Text(verbatim: score).font(.system(size: 44, weight: .bold, design: .rounded))
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(urgent ? Color.partial : Color.secondary)
                review.font(.subheadline)
                Spacer(minLength: 0)
                week
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}
