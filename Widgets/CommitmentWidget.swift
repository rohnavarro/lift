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
