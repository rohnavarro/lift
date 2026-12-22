import ActivityKit
import Core
import SwiftUI
import WidgetKit

struct WorkoutActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutAttributes.self) { context in
            WorkoutPanel(state: context.state, isStale: context.isStale)
                .padding(16)
                .foregroundStyle(.white)
                .overlay(ContainerRelativeShape().strokeBorder(Color.white.opacity(0.08)))
                .activityBackgroundTint(.slate)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(WorkoutLink.url)
        } dynamicIsland: { context in
            let value = IslandValue(state: context.state, isStale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    WorkoutPanel(state: context.state, isStale: context.isStale).padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill")
                    .foregroundStyle(context.state.restEndsAt != nil && !context.isStale ? Color.partial : .white)
            } compactTrailing: {
                value
            } minimal: {
                value
            }
            .widgetURL(WorkoutLink.url)
        }
    }
}

/// The one number that fits beside the camera: the rest, else the reps being counted, else the time.
private struct IslandValue: View {
    let state: WorkoutActivityState
    let isStale: Bool

    var body: some View {
        Group {
            if let end = state.restEndsAt, !isStale {
                Text(timerInterval: state.startedAt...end, countsDown: true).foregroundStyle(Color.partial)
            } else if let reps = state.liveReps {
                Text(verbatim: String(reps))
            } else {
                Text(state.startedAt, style: .timer)
            }
        }
        .font(.callout)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .multilineTextAlignment(.trailing)
        // A timer takes all the width it is offered.
        .frame(width: 46, alignment: .trailing)
    }
}

/// The lock screen card and the expanded island.
private struct WorkoutPanel: View {
    let state: WorkoutActivityState
    /// The rest ended while the app slept.
    let isStale: Bool

    private var restEnd: Date? { isStale ? nil : state.restEndsAt }

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    caption.font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    big.font(.system(size: 34)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        // The one warm accent: resting.
                        .foregroundStyle(restEnd == nil ? Color.white : .partial)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 2) {
                    if restEnd != nil {
                        Text(verbatim: state.exercise ?? state.title).font(.footnote).foregroundStyle(.secondary)
                        Text("Set \(state.number) of \(state.count)")
                    } else {
                        Text("\(state.doneSets) of \(state.totalSets)").font(.footnote).foregroundStyle(.secondary)
                        Text(state.startedAt, style: .timer).monospacedDigit().multilineTextAlignment(.trailing)
                            .frame(width: 72, alignment: .trailing)
                    }
                }
                .lineLimit(1)
            }
            if !state.pips.isEmpty {
                HStack(spacing: 4) {
                    ForEach(state.pips.indices, id: \.self) { i in
                        Capsule().fill(state.pips[i] ? Color.white : .white.opacity(0.17)).frame(height: 4)
                    }
                }
            }
            buttons
        }
    }

    private var caption: Text {
        if restEnd != nil { return Text("Rest") }
        guard let exercise = state.exercise else { return Text("All sets done") }
        return Text("\(Text(verbatim: exercise)) · \(Text("Set \(state.number) of \(state.count)"))")
    }

    @ViewBuilder private var big: some View {
        if let end = restEnd {
            Text(timerInterval: state.startedAt...end, countsDown: true)
        } else if state.setID == nil {
            Text(verbatim: state.title)
        } else if let reps = state.liveReps {
            Text("\(reps) reps")
        } else if let weight = state.weightKg, let reps = state.reps {
            Text(verbatim: "\(weight.kilograms) × \(reps)")
        } else if let reps = state.reps {
            Text("\(reps) reps")
        } else {
            Text(verbatim: state.exercise ?? "")
        }
    }

    @ViewBuilder private var buttons: some View {
        if let set = state.setID {
            if restEnd != nil {
                HStack(spacing: 8) {
                    pill(Text(verbatim: "+30 s"), .addRest, set)
                    pill(Text("Skip"), .skipRest, set, isPrimary: true)
                }
            } else if state.liveReps == nil, (state.reps ?? 0) > 0 {
                // A set with no reps yet can't be checked; while the watch counts, it does it.
                pill(Text("Set done"), .done, set, isPrimary: true)
            }
        }
    }

    private func pill(_ title: Text, _ button: WorkoutButton, _ set: UUID, isPrimary: Bool = false) -> some View {
        Button(intent: WorkoutButtonIntent(button, set: set)) {
            title.font(.subheadline.weight(.medium))
                .foregroundStyle(isPrimary ? Color.onPlate : .white)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(isPrimary ? Color.plate : Color.white.opacity(0.14), in: .capsule)
        }
        .buttonStyle(.plain)
    }
}
