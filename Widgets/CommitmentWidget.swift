import Core
import SwiftUI
import WidgetKit

struct CommitmentEntry: TimelineEntry {
    let date: Date
    let snapshot: CommitmentSnapshot
}

struct CommitmentProvider: TimelineProvider {
    func placeholder(in context: Context) -> CommitmentEntry { CommitmentEntry(date: .now, snapshot: CommitmentSnapshot()) }

    func getSnapshot(in context: Context, completion: @escaping (CommitmentEntry) -> Void) {
        CommitmentStore.shared.reload()
        completion(CommitmentEntry(date: .now, snapshot: CommitmentSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CommitmentEntry>) -> Void) {
        CommitmentStore.shared.reload()
        let now = Date.now
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        // The line changes at the deadline to leave home, and again at midnight.
        let deadline = Calendar.current.date(bySettingHour: CommitmentStore.shared.rules.leaveBy, minute: 0, second: 0, of: now)
        let entries = ([now] + [deadline].compactMap { $0 }.filter { $0 > now } + [midnight])
            .map { CommitmentEntry(date: $0, snapshot: CommitmentSnapshot(at: $0)) }
        completion(Timeline(entries: entries, policy: .after(midnight)))
    }
}

struct CommitmentWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "commitment", provider: CommitmentProvider()) { entry in
            CommitmentView(snapshot: entry.snapshot)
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
