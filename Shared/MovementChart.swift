import Charts
import Core
import SwiftUI

/// The movement as the detector sees it: one curve, with a number on every rep it counted.
struct MovementChart: View {
    let movement: SetDetector.Movement
    /// Follows the last seconds; otherwise the whole set can be scrolled.
    let isLive: Bool

    private static let visibleSeconds = 12.0
    private static let fill = LinearGradient(colors: [Color.done.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom)

    private var duration: Double { Double(movement.curve.count) / movement.samplesPerSecond }
    private var start: Double { isLive ? max(0, duration - Self.visibleSeconds) : 0 }

    var body: some View {
        let rate = movement.samplesPerSecond
        let first = Int(start * rate)
        let lowest = movement.curve.dropFirst(first).min() ?? 0
        Chart {
            // About 8 points a second are plenty for movements this slow.
            ForEach(Array(stride(from: first, to: movement.curve.count, by: max(1, Int(rate / 8)))), id: \.self) { i in
                let time = Double(i) / rate, value = movement.curve[i]
                AreaMark(x: .value("Time", time), yStart: .value("Movement", lowest), yEnd: .value("Movement", value))
                    .foregroundStyle(Self.fill)
                LineMark(x: .value("Time", time), y: .value("Movement", value))
                    .foregroundStyle(Color.done)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
            ForEach(Array(movement.reps.enumerated()).filter { $0.element >= first }, id: \.element) { number, i in
                PointMark(x: .value("Time", Double(i) / rate), y: .value("Movement", movement.curve[i]))
                    .foregroundStyle(Color.primary)
                    .symbolSize(24)
                    .annotation(position: .top, spacing: 1) {
                        Text(String(number + 1)).font(.caption2.bold())
                    }
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartXScale(domain: start...max(duration, start + Self.visibleSeconds))
        .chartYScale(range: .plotDimension(startPadding: 2, endPadding: 28))
        .chartScrollableAxes(isLive ? [] : .horizontal)
        .chartXVisibleDomain(length: Self.visibleSeconds)
        #if os(watchOS)
        .frame(height: 64)
        #else
        .frame(minHeight: 60, maxHeight: 160)
        #endif
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Movement chart, \(movement.reps.count) reps"))
    }
}
