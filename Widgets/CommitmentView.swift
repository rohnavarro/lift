import Core
import SwiftUI
import WidgetKit

/// The week's score; the app shows it too, so it can't rely on being inside a widget.
struct CommitmentView: View {
    @Environment(\.widgetFamily) private var widgetFamily
    var family: WidgetFamily?
    let status: WeekStatus

    private var score: String { "\(status.done)/\(status.goal)" }

    private var line: LocalizedStringKey {
        if status.isVacation { "Vacation" }
        else if status.doneToday { "Done today" }
        else if status.mustGoToday { "Today is a must" }
        else { "Rest is allowed today" }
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
