import ActivityKit
import SwiftUI
import WidgetKit

/// An angry Kilo, the routine waiting and the time to the check-in. A tap opens the app.
struct WhereAreYouActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WhereAreYouAttributes.self) { context in
            let it = context.attributes
            VStack(spacing: 12) {
                HStack(spacing: 14) {
                    Mascot(mood: .angry, animated: false).frame(width: 76)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: it.routine).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        Text("Where are you?").font(.system(size: 34, weight: .black).width(.compressed))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Past the check-in hour there is nothing left to count.
                    if !context.isStale { countdown(it, size: 34, width: 96) }
                }
                if !context.isStale {
                    ProgressView(timerInterval: it.from...it.until, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                        .tint(Color(hex: Palette.hot))
                }
            }
            .padding(16)
            .foregroundStyle(.white)
            .activityBackgroundTint(.screen)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let it = context.attributes
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { kilo(width: 60).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.trailing) {
                    if !context.isStale { countdown(it, size: 34, width: 96).padding(.trailing, 4) }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 0) {
                        Text("Where are you?").font(.system(size: 30, weight: .black).width(.compressed))
                        Text(verbatim: it.routine).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                }
            } compactLeading: {
                kilo(width: 30)
            } compactTrailing: {
                if !context.isStale { countdown(it, size: 17, width: 52) }
            } minimal: {
                kilo(width: 24)
            }
            .keylineTint(Color(hex: Palette.hot))
        }
    }

    private func kilo(width: CGFloat) -> some View {
        Mascot(mood: .angry, color: Color(hex: Palette.hot), animated: false).frame(width: width)
    }

    private func countdown(_ it: WhereAreYouAttributes, size: CGFloat, width: CGFloat) -> some View {
        Text(timerInterval: it.from...it.until, countsDown: true)
            .font(.system(size: size, weight: .black).width(.compressed).monospacedDigit())
            .foregroundStyle(Color(hex: Palette.hot))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .multilineTextAlignment(.trailing)
            // A timer takes all the width it is offered.
            .frame(width: width, alignment: .trailing)
    }
}
