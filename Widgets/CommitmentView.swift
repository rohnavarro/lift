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

    init(_ store: CommitmentStore = .shared, today: String = Days.key(.now)) {
        rules = store.rules
        self.today = today
        status = store.status(today: today)
        done = Set(Days.week(of: today).filter { store.proof(on: $0) >= store.rules.minimumProof })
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
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryInline:
            Text("\(Text(verbatim: score)) · \(Text(line))")
        default:
            VStack(alignment: .leading) {
                Text(verbatim: score).font(.system(size: 52, weight: .bold, design: .rounded))
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(status.mustGoToday && !status.doneToday ? Color.orange : Color.secondary)
                Spacer(minLength: 0)
                week
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}
