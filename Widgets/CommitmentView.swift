import Core
import SwiftUI
import WidgetKit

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

    init(_ store: CommitmentStore = .shared, at now: Date = .now) {
        rules = store.rules
        today = Days.key(now)
        status = store.status(today: today)
        done = Set(Days.week(of: today).filter { store.proof(on: $0) >= store.rules.minimumProof })
        reviewDue = store.reviewDue(at: now) != nil
        todayLine = status.todayLine(reported: store.reportFiled(on: today))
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
        switch snapshot.todayLine {
        case .vacation: "Vacation"
        case .missed: "Today is a miss. On to tomorrow."
        case .gymDue: "Left home — the gym unlocks today"
        case .done: "Done today"
        case .penalty: "Penalty day: gym only"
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
        if snapshot.reviewDue { Text("Review pending").foregroundStyle(.orange) }
    }

    /// Monday to Sunday: filled when the day counts, a ring on training days, a dash on rest days.
    private var week: some View {
        HStack(spacing: 5) {
            ForEach(Days.week(of: snapshot.today), id: \.self) { day in
                Group {
                    if snapshot.done.contains(day) {
                        Circle().fill(.tint)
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
        default:
            VStack(alignment: .leading) {
                Text(verbatim: score).font(.system(size: 44, weight: .bold, design: .rounded))
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(urgent ? Color.orange : Color.secondary)
                review.font(.subheadline)
                Spacer(minLength: 0)
                week
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}
