import ActivityKit
import Core
import SwiftUI
import WidgetKit

struct WorkoutActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutAttributes.self) { context in
            let look = Look(content: context.state, isStale: context.isStale)
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Mascot(color: .plate, animated: false).frame(width: 52)
                    VStack(alignment: .leading, spacing: 0) {
                        look.caption.font(.footnote.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                        look.big.font(.island(38)).foregroundStyle(look.tint).lineLimit(1).minimumScaleFactor(0.5)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(look.state.doneSets) of \(look.state.totalSets)").font(.island(20)).foregroundStyle(.secondary)
                }
                Pips(pips: look.state.pips)
                Buttons(look: look)
            }
            .padding(16)
            .foregroundStyle(.white)
            .activityBackgroundTint(.screen)
            .activitySystemActionForegroundColor(.white)
            .widgetURL(WorkoutLink.url)
        } dynamicIsland: { context in
            let look = Look(content: context.state, isStale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Mascot(color: look.tint, animated: false).frame(width: 56).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    look.big.font(.island(34)).foregroundStyle(look.tint).lineLimit(1).minimumScaleFactor(0.4)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        look.caption.font(.subheadline.weight(.semibold)).lineLimit(1)
                        Pips(pips: look.state.pips)
                        Buttons(look: look)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Mascot(color: look.tint, animated: false).frame(width: 30)
            } compactTrailing: {
                // A timer takes all the width it is offered.
                look.short.font(.island(17)).foregroundStyle(look.tint).lineLimit(1).minimumScaleFactor(0.6)
                    .multilineTextAlignment(.trailing).frame(width: 40, alignment: .trailing)
            } minimal: {
                if let end = look.restEnd, let start = look.restStart {
                    ProgressView(timerInterval: start...end, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.circular)
                        .tint(look.tint)
                } else {
                    Mascot(color: look.tint, animated: false).frame(width: 24)
                }
            }
            .keylineTint(look.tint)
            .widgetURL(WorkoutLink.url)
        }
    }
}

private extension Font {
    /// The app's poster letter; the widgets don't have the rest of its style.
    static func island(_ size: CGFloat) -> Font { .system(size: size, weight: .black).width(.compressed).monospacedDigit() }
}

/// What the state of the workout says, the same on every presentation.
private struct Look {
    let content: WorkoutContent
    /// The rest ended while the app slept.
    let isStale: Bool

    var state: WorkoutActivityState { content.workout }
    var restEnd: Date? { isStale ? nil : state.restEndsAt }
    var restStart: Date? { content.restStartedAt.flatMap { start in restEnd.flatMap { start < $0 ? start : nil } } }
    /// Gold on a record, blue while resting, white when a set is due.
    var tint: Color { content.record ? .record : restEnd != nil ? .sky : .white }

    /// The one number beside the camera: the rest, else the reps being counted, else the set.
    var short: Text {
        if let restEnd { return Text(timerInterval: state.startedAt...restEnd, countsDown: true) }
        if let reps = state.liveReps { return Text(verbatim: String(reps)) }
        if state.setID == nil { return Text(verbatim: "\(state.doneSets)/\(state.totalSets)") }
        return Text(verbatim: "\(state.number)/\(state.count)")
    }

    var big: Text {
        if let restEnd { return Text(timerInterval: state.startedAt...restEnd, countsDown: true) }
        if state.setID == nil { return Text(verbatim: state.title) }
        if let reps = state.liveReps { return Text("\(reps) reps") }
        if let weight = state.weightKg, let reps = state.reps { return Text(verbatim: "\(weight.kilograms) × \(reps)") }
        if let reps = state.reps { return Text("\(reps) reps") }
        return short
    }

    var caption: Text {
        guard let exercise = state.exercise else { return Text("All sets done") }
        let set = Text("\(Text(verbatim: exercise)) · \(Text("Set \(state.number) of \(state.count)"))")
        return restEnd == nil ? set : Text("\(Text("Rest")) · \(set)")
    }
}

/// One dash per set of the exercise.
private struct Pips: View {
    let pips: [Bool]

    var body: some View {
        if !pips.isEmpty {
            HStack(spacing: 4) {
                ForEach(pips.indices, id: \.self) { i in
                    Capsule().fill(pips[i] ? Color.done : .white.opacity(0.17)).frame(height: 4)
                }
            }
        }
    }
}

private struct Buttons: View {
    let look: Look

    var body: some View {
        if let set = look.state.setID {
            if look.restEnd != nil {
                HStack(spacing: 8) {
                    pill(Text(verbatim: "+30 s"), .addRest, set)
                    pill(Text("Skip"), .skipRest, set, isPrimary: true)
                }
            } else if look.state.liveReps == nil, (look.state.reps ?? 0) > 0 {
                // A set with no reps yet can't be checked; while the watch counts, it does it.
                pill(Text("Set done"), .done, set, isPrimary: true)
            }
        }
    }

    private func pill(_ title: Text, _ button: WorkoutButton, _ set: UUID, isPrimary: Bool = false) -> some View {
        Button(intent: WorkoutButtonIntent(button, set: set)) {
            title.font(.headline)
                .foregroundStyle(isPrimary ? Color.onPlate : .white)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(isPrimary ? Color.plate : Color.white.opacity(0.14), in: .capsule)
        }
        .buttonStyle(.plain)
    }
}
