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
    /// Today's deadline to leave home, while it still matters.
    var leaveBy: Date?

    init(_ store: CommitmentStore = .shared, at now: Date = .now) {
        rules = store.rules
        today = Days.key(now)
        status = store.status(today: today)
        done = Set(Days.week(of: today).filter { store.proof(on: $0) >= store.rules.minimumProof })
        reviewDue = store.reviewDue(at: now) != nil
        let deadline = Calendar.current.date(bySettingHour: rules.leaveBy, minute: 0, second: 0, of: now) ?? now
        let open = (status.plannedToday || status.mustGoToday) && !status.doneToday && !status.isVacation
        leaveBy = open && now < deadline ? deadline : nil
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
        if status.isVacation { "Vacation" }
        else if status.doneToday { "Done today" }
        else if status.mustGoToday { "Today is a must" }
        else if !status.plannedToday { "Today is rest" }
        else { "Training day today" }
    }

    @ViewBuilder private var review: some View {
        if snapshot.reviewDue {
            Text("Review pending").foregroundStyle(.orange)
        } else if let leaveBy = snapshot.leaveBy {
            Text("Leave by \(leaveBy, format: .dateTime.hour().minute())").foregroundStyle(.secondary)
        }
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
                    .foregroundStyle(status.mustGoToday && !status.doneToday ? Color.orange : Color.secondary)
                review.font(.subheadline)
                Spacer(minLength: 0)
                week
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}
