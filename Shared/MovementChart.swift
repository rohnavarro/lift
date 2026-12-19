import Charts
import Core
import SwiftUI

/// The movement as the detector sees it: one curve, with a number on every rep it counted
/// and its size compared to the first rep.
struct MovementChart: View {
    let movement: SetDetector.Movement
    let firstRep: Int
    /// Follows the last seconds; otherwise the whole set can be scrolled.
    let isLive: Bool

    private static let visibleSeconds = 12.0

    private var duration: Double { Double(movement.curve.count) / movement.samplesPerSecond }
    private var start: Double { isLive ? max(0, duration - Self.visibleSeconds) : 0 }

    var body: some View {
        let rate = movement.samplesPerSecond
        let first = Int(start * rate)
        Chart {
            // Every third sample is plenty for movements this slow.
            ForEach(Array(stride(from: first, to: movement.curve.count, by: 3)), id: \.self) { i in
                LineMark(x: .value("Time", Double(i) / rate), y: .value("Movement", movement.curve[i]))
            }
            ForEach(Array(movement.reps.enumerated()).filter { $0.element >= first }, id: \.element) { number, i in
                PointMark(x: .value("Time", Double(i) / rate), y: .value("Movement", movement.curve[i]))
                    .foregroundStyle(.orange)
                    .annotation(position: .top, spacing: 1) {
                        VStack(spacing: 0) {
                            Text(String(firstRep + number)).font(.caption2.bold())
                            if movement.sizes.indices.contains(number) {
                                let size = movement.sizes[number]
                                Text(size, format: .percent.precision(.fractionLength(0)))
                                    .font(.system(size: 10))
                                    .foregroundStyle(size < 0.8 ? .red : .secondary)
                            }
                        }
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
        .frame(height: 72)
        #else
        .frame(minHeight: 60, maxHeight: 160)
        #endif
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Movement chart, \(movement.reps.count) reps"))
    }
}
