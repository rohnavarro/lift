import Charts
import Core
import SwiftUI

/// How steady the training has been: the last weeks, and how much each muscle got.
struct ConsistencyView: View {
    @Environment(Library.self) private var library

    var body: some View {
        let today = Days.key(Date())
        let weeks = library.workouts.weeks(today: today)
        let count = weeks.reduce(0) { $0 + $1.workouts }
        ScrollView {
            if library.workouts.isEmpty {
                ContentUnavailableView("No workouts yet", systemImage: "calendar", description: Text("What you finish shows up here."))
            } else {
                VStack(spacing: 12) {
                    HStack {
                        // Weeks from before the first workout would drag the average down.
                        let active = max(weeks.drop { $0.workouts == 0 }.count, 1)
                        Stat(
                            title: "Workouts per week",
                            value: Text((Double(count) / Double(active)).formatted(.number.precision(.fractionLength(0...1)))),
                            font: .number(.title)
                        )
                        Stat(
                            title: "Average duration",
                            value: Text(count == 0 ? "–" : (weeks.reduce(0) { $0 + $1.duration } / Double(count)).hoursAndMinutes),
                            font: .number(.title)
                        )
                    }
                    .card()
                    chart("Workouts, last 12 weeks", weeks) { $0.workouts }
                    chart("Sets per week", weeks) { $0.sets }
                    muscles(library.workouts.weeklyMuscleVolume(today: today, catalog: library.catalog))
                }
                .padding()
            }
        }
        .screen()
        .navigationTitle("Consistency")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func chart(_ title: LocalizedStringKey, _ weeks: [TrainingWeek], _ value: @escaping (TrainingWeek) -> Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            Chart(weeks) { week in
                BarMark(x: .value("Week", Days.noon(week.day), unit: .weekOfYear), y: .value("Total", value(week)), width: .ratio(0.6))
                    .foregroundStyle(Color.done)
                    .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .weekOfYear, count: 3)) { AxisValueLabel(format: .dateTime.day().month(.abbreviated)) }
            }
            .frame(height: 140)
        }
        .card()
    }

    private func muscles(_ volume: [MuscleVolume]) -> some View {
        // The goal is the full width until a muscle goes past it.
        let top = max(volume.first?.sets ?? 0, MuscleVolume.weeklyGoal)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Muscles, last 4 weeks").font(.headline)
            ForEach(volume, id: \.muscle) { item in
                HStack(spacing: 8) {
                    Text(item.muscle.title).font(.subheadline).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: 100, alignment: .leading)
                    GeometryReader { area in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(item.isLow ? Color.partial : .done)
                            .frame(width: area.size.width * item.sets / top)
                    }
                    .frame(height: 10)
                    // Not only the color says a muscle is low.
                    Image(systemName: "arrow.down").font(.caption2.bold()).foregroundStyle(Color.partial)
                        .opacity(item.isLow ? 1 : 0)
                        .accessibilityHidden(!item.isLow)
                        .accessibilityLabel(Text("Under 10 sets a week"))
                    Text(item.sets.formatted(.number.precision(.fractionLength(0...1))))
                        .font(.number(.subheadline))
                        .frame(width: 40, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
            Text("Average sets per week, without warm-ups. A set counts half for a muscle it only helps. The arrow marks under 10.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .card()
    }
}
