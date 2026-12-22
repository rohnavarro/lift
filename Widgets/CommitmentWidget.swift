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
        let entries = [now, midnight]
            .map { CommitmentEntry(date: $0, snapshot: CommitmentSnapshot(at: $0)) }
        completion(Timeline(entries: entries, policy: .after(midnight)))
    }
}

struct CommitmentWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "commitment", provider: CommitmentProvider()) { entry in
            CommitmentEntryView(snapshot: entry.snapshot)
        }
        .configurationDisplayName("This week")
        .description("Days you went out this week.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// The wide one is near-black; the others follow the system.
private struct CommitmentEntryView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: CommitmentSnapshot

    var body: some View {
        if family == .systemMedium {
            CommitmentView(snapshot: snapshot)
                .environment(\.colorScheme, .dark)
                .containerBackground(for: .widget) {
                    ContainerRelativeShape()
                        .fill(LinearGradient(colors: [.slate, .slateDeep], startPoint: .top, endPoint: .bottom))
                        .overlay(ContainerRelativeShape().strokeBorder(Color.white.opacity(0.08)))
                }
        } else {
            CommitmentView(snapshot: snapshot).containerBackground(.fill.tertiary, for: .widget)
        }
    }
}

@main
struct LiftWidgets: WidgetBundle {
    var body: some Widget {
        CommitmentWidget()
        WorkoutActivityWidget()
    }
}
