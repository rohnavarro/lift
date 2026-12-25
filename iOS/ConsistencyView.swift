import Charts
import Core
import SwiftUI

/// How steady the training has been: the last weeks, and how much each muscle got.
struct ConsistencyView: View {
    @Environment(Library.self) private var library

    /// Both go over the whole history, so they are made once.
    @State private var weeks: [TrainingWeek] = []
    @State private var volume: [MuscleVolume] = []
    @State private var isDrawn = false

    var body: some View {
        let count = weeks.reduce(0) { $0 + $1.workouts }
        ScrollView {
            if library.workouts.isEmpty {
                ContentUnavailableView("No workouts yet", systemImage: "calendar", description: Text("What you finish shows up here."))
            } else {
                VStack(alignment: .leading, spacing: 24) {
                    // Weeks from before the first workout would drag the average down.
                    let active = max(weeks.drop { $0.workouts == 0 }.count, 1)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Workouts per week").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        Text((Double(count) / Double(active)).formatted(.number.precision(.fractionLength(0...1))))
                            .font(.poster(96))
                    }
                    .accessibilityElement(children: .combine)
                    Stat(
                        title: "Average duration",
                        value: Text(count == 0 ? "–" : (weeks.reduce(0) { $0 + $1.duration } / Double(count)).hoursAndMinutes),
                        font: .figure(.title)
                    )
                    chart("Workouts, last 12 weeks", weeks) { $0.workouts }
                    chart("Sets per week", weeks) { $0.sets }
                    muscles(volume)
                }
                .padding()
                .entering($isDrawn)
            }
        }
        .screen(.training)
        .navigationTitle("Consistency")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: library.workouts, initial: true) {
            let today = Days.key(Date())
            weeks = library.workouts.weeks(today: today)
            volume = library.workouts.weeklyMuscleVolume(today: today, catalog: library.catalog)
        }
    }

    private func chart(_ title: LocalizedStringKey, _ weeks: [TrainingWeek], _ value: @escaping (TrainingWeek) -> Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            Chart(weeks) { week in
                BarMark(x: .value("Week", Days.noon(week.day), unit: .weekOfYear), y: .value("Total", isDrawn ? value(week) : 0), width: .ratio(0.6))
                    // The week going on stands out.
                    .foregroundStyle(week.day == weeks.last?.day ? Subject.training.color : Subject.training.fill)
                    .cornerRadius(4)
            }
            // Fixed, or the scale would grow with the bars and they would not seem to.
            .chartYScale(domain: 0...max(1, weeks.map(value).max() ?? 1))
            .chartXAxis {
                AxisMarks(values: .stride(by: .weekOfYear, count: 3)) { AxisValueLabel(format: .dateTime.day().month(.abbreviated)) }
            }
            .frame(height: 140)
        }
        .padding(16)
        .surface(Subject.training.deep)
        .onSilk()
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
                            .frame(width: isDrawn ? area.size.width * item.sets / top : 0)
                    }
                    .frame(height: 10)
                    // Not only the color says a muscle is low.
                    Image(systemName: "arrow.down").font(.caption2.bold()).foregroundStyle(Color.partial)
                        .opacity(item.isLow ? 1 : 0)
                        .accessibilityHidden(!item.isLow)
                        .accessibilityLabel(Text("Under 10 sets a week"))
                    Text(item.sets.formatted(.number.precision(.fractionLength(0...1))))
                        .font(.figure(.subheadline))
                        .frame(width: 40, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
            Text("Average sets per week, without warm-ups. A set counts half for a muscle it only helps. The arrow marks under 10.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}
