import Core
import SwiftUI
import WidgetKit

struct CommitmentEntry: TimelineEntry {
    let date: Date
    let status: WeekStatus
}

struct CommitmentProvider: TimelineProvider {
    private static var sample: WeekStatus { CommitmentRules().status(today: Days.key(.now), proofs: [:]) }

    func placeholder(in context: Context) -> CommitmentEntry { CommitmentEntry(date: .now, status: Self.sample) }

    func getSnapshot(in context: Context, completion: @escaping (CommitmentEntry) -> Void) {
        completion(CommitmentEntry(date: .now, status: context.isPreview ? Self.sample : CommitmentStore.shared.status))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CommitmentEntry>) -> Void) {
        let store = CommitmentStore.shared
        store.reload()
        let now = Date.now
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        let entries = [
            CommitmentEntry(date: now, status: store.status),
            CommitmentEntry(date: midnight, status: store.status(today: Days.key(midnight))),
        ]
        completion(Timeline(entries: entries, policy: .after(midnight)))
    }
}

struct CommitmentView: View {
    @Environment(\.widgetFamily) private var family
    let status: WeekStatus

    private var score: String { "\(status.done)/\(status.goal)" }

    private var line: LocalizedStringKey {
        if status.isVacation { "Vacation" }
        else if status.doneToday { "Done today" }
        else if status.mustGoToday { "Today is a must" }
        else { "Rest is allowed today" }
    }

    var body: some View {
        switch family {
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
            VStack(alignment: .leading) {
                Text(verbatim: score).font(.title2.bold())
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
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

struct CommitmentWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "commitment", provider: CommitmentProvider()) { entry in
            CommitmentView(status: entry.status)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("This week")
        .description("Days you went out this week.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct LiftWidgets: WidgetBundle {
    var body: some Widget { CommitmentWidget() }
}
