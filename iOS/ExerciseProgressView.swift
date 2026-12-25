import Charts
import Core
import SwiftUI

/// Whether one exercise is moving: a verdict in words, the best set of each day, and what was done day by day.
struct ExerciseProgressView: View {
    let name: String
    let hevyTemplateID: String?
    @Environment(Library.self) private var library
    @State private var load: SetLoad?

    var body: some View {
        let progress = library.progress(name: name, hevyTemplateID: hevyTemplateID)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                let images = ExerciseFigures.images(for: name)
                if let model = ExerciseFigures.model(for: name) {
                    ExerciseModelView(id: model).padding(.horizontal, -16)
                } else if !images.isEmpty {
                    // From side to side, and with no edge at the top, where the screen has its light.
                    ExerciseHero(images: images)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.25)], startPoint: .top, endPoint: .bottom))
                        .padding(.horizontal, -16)
                }
                if let progress {
                    if let trend = progress.trend { TrendCard(trend: trend) }
                    if progress.compared.count > 1 { BestSetsCard(sessions: progress.compared) }
                    days(progress)
                } else {
                    ContentUnavailableView(
                        "Not done yet", systemImage: "chart.line.uptrend.xyaxis",
                        description: Text("After the first workout with it, how it goes shows up here."))
                }
            }
            .padding()
        }
        .screen(.training)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .loadAlert($load)
    }

    private func days(_ progress: ExerciseProgress) -> some View {
        // A zero is the user saying that it is done with the body alone.
        let isBodyweight = progress.sessions.contains { $0.sets.contains { $0.weightKg == 0 } }
        return VStack(alignment: .leading, spacing: 16) {
            Text("Day by day").font(.headline)
            ForEach(progress.sessions.reversed()) { session in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(session.date, format: .dateTime.day().month().year()).font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        if let change = progress.change(on: session.date) { ChangeText(change: change) }
                    }
                    Text(verbatim: session.sets.map(\.short).joined(separator: "  ·  ")).font(.figure(.body))
                    if session.workoutID == nil {
                        Text("Best set, from Hevy").font(.footnote).foregroundStyle(.secondary)
                    } else if !isBodyweight, let missing = missingLoad(session) {
                        Button("Set the load") { load = missing }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.sky)
                            .padding(.vertical, 4)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// The first set of the day that has no load.
    private func missingLoad(_ session: ExerciseProgress.Session) -> SetLoad? {
        guard let workout = library.workouts.first(where: { $0.id == session.workoutID }) else { return nil }
        for (e, exercise) in workout.exercises.enumerated() where exercise.isSame(name: name, hevyTemplateID: hevyTemplateID) {
            if let s = exercise.sets.firstIndex(where: { $0.weightKg == nil && $0.type != .warmup }) {
                return SetLoad(workout: workout, exercise: e, set: s)
            }
        }
        return nil
    }
}

private struct TrendCard: View {
    let trend: ExerciseProgress.Trend

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label { Text(trend.title) } icon: { Image(systemName: trend.symbol) }
                .font(.title3.bold()).foregroundStyle(trend.color)
            Text(details)
        }
        .accessibilityElement(children: .combine)
    }

    private var details: LocalizedStringKey {
        switch trend {
        case .first(let only): "Your best set was \(only.best.described). From the next workout on, the comparison shows here."
        case .up(let from, let to): "Your best set went from \(from.best.described) to \(to.best.described) in \(span(from.date, to.date))."
        case .early(let best): "Your best set is still \(best.best.described), on \(day(best.date)). Too few workouts since then to say more."
        case .stalled(_, let best): "Your best set is still \(best.best.described), on \(day(best.date)). Go for one more rep in the first set."
        }
    }

    private func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.wide)) }

    /// "3 weeks", or days when less than one.
    private func span(_ start: Date, _ end: Date) -> String {
        let days = max(1, (end.timeIntervalSince(start) / 86400).rounded())
        return Duration.seconds(days * 86400).formatted(.units(allowed: [.weeks, .days], width: .wide, maximumUnitCount: 1))
    }
}

/// The best set of each day. The line has no scale: a finger on it tells the set.
private struct BestSetsCard: View {
    let sessions: [ExerciseProgress.Session]
    @State private var scrubbed: Date?
    @State private var isDrawn = false

    var body: some View {
        let picked = scrubbed.flatMap { date in
            sessions.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        }
        let shown = picked ?? sessions.last!
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Best set").font(.headline)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(verbatim: shown.best.described).font(.poster(34)).contentTransition(.numericText())
                    Text(shown.date, format: .dateTime.day().month().year()).font(.footnote).foregroundStyle(.secondary)
                }
            }
            BestSetsChart(sessions: sessions, picked: picked)
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) }
                }
                .chartXSelection(value: $scrubbed)
                .sensoryFeedback(trigger: picked?.date) { _, new in new == nil ? nil : .selection }
                .frame(height: 150)
                // The line is drawn from the first day to the last.
                .mask { Rectangle().padding(-8).scaleEffect(x: isDrawn ? 1 : 0, anchor: .leading) }
                .entering($isDrawn, delay: 0.15)
                .accessibilityHidden(true)
        }
        .card()
    }
}

struct BestSetsChart: View {
    let sessions: [ExerciseProgress.Session]
    var picked: ExerciseProgress.Session?
    /// In a list: just the line and where it is now.
    var isSmall = false

    var body: some View {
        let scores = sessions.compactMap(\.score)
        let low = scores.min() ?? 0, high = scores.max() ?? 1
        let margin = max((high - low) * 0.25, high * 0.02)
        Chart(sessions) { session in
            let day = PlottableValue.value("Day", session.date), score = PlottableValue.value("Best set", session.score ?? 0)
            AreaMark(x: day, yStart: .value("Best set", low - margin), yEnd: score)
                .foregroundStyle(LinearGradient(colors: [.done.opacity(0.35), .done.opacity(0)], startPoint: .top, endPoint: .bottom))
            LineMark(x: day, y: score)
                .foregroundStyle(Color.done)
                .lineStyle(StrokeStyle(lineWidth: isSmall ? 2 : 3, lineCap: .round, lineJoin: .round))
            if !isSmall || session.date == sessions.last?.date {
                PointMark(x: day, y: score)
                    .foregroundStyle(session.date == picked?.date ? Color.plate : .done)
                    .symbolSize(isSmall ? 24 : session.date == picked?.date ? 110 : 50)
            }
        }
        .chartYScale(domain: low - margin...high + margin)
        .chartYAxis(.hidden)
    }
}

/// "+2.5 kg", in violet only when it is better.
struct ChangeText: View {
    let change: SetChange

    var body: some View {
        Text(verbatim: change.text).font(.subheadline.weight(.semibold)).foregroundStyle(change.isBetter ? Color.done : .secondary)
    }
}

/// Every exercise done, the latest first, each with where it is going.
struct ExerciseList: View {
    let rows: [(exercise: CompletedExercise, progress: ExerciseProgress)]

    var body: some View {
        ForEach(Array(rows.enumerated()), id: \.offset) { _, item in
            NavigationLink { ExerciseProgressView(name: item.exercise.name, hevyTemplateID: item.exercise.hevyTemplateID) } label: {
                row(item.exercise, item.progress)
            }
        }
        .listRowBackground(Color.clear)
    }

    @ViewBuilder private func row(_ exercise: CompletedExercise, _ progress: ExerciseProgress) -> some View {
        if let last = progress.sessions.last {
            HStack(spacing: 12) {
                FigureThumbnail(exercise: exercise.name)
                VStack(alignment: .leading, spacing: 4) {
                    Text(exercise.name).font(.headline)
                    Text(verbatim: last.best.described).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    if let trend = progress.trend {
                        HStack(spacing: 4) {
                            Image(systemName: trend.symbol)
                            Text(trend.title)
                        }
                        .font(.footnote.weight(.semibold)).foregroundStyle(trend.color)
                    }
                }
                Spacer(minLength: 0)
                if progress.compared.count > 1 {
                    BestSetsChart(sessions: progress.compared, isSmall: true).chartXAxis(.hidden).frame(width: 64, height: 36)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
    }
}

private extension ExerciseProgress.Trend {
    var title: LocalizedStringKey {
        switch self {
        case .first: "Starting point"
        case .up: "Going up"
        case .early: "Too soon to tell"
        case .stalled(let workouts, _): "No gain in \(workouts) workouts"
        }
    }

    var symbol: String {
        switch self {
        case .first: "flag.fill"
        case .up: "arrow.up.right"
        case .early: "hourglass"
        case .stalled: "equal"
        }
    }

    var color: Color {
        if case .up = self { .done } else { .secondary }
    }
}

private extension CompletedSet {
    /// "60 kg × 10", or "10 reps" with no load. Never split between two lines.
    var described: String {
        let text = if let weightKg, weightKg > 0 { "\(weightKg.kilograms) × \(reps)" } else { String(localized: "\(reps) reps") }
        return text.replacing(" ", with: "\u{A0}")
    }

    /// "60 × 10", as in the table of a workout.
    var short: String {
        if let weightKg, weightKg > 0 { "\(weightKg.formatted()) × \(reps)" } else { String(localized: "\(reps) reps") }
    }
}

// MARK: The load of a set already saved

struct SetLoad: Equatable {
    let workout: CompletedWorkout
    let exercise: Int
    let set: Int

    var weightKg: Double? { workout.exercises[exercise].sets[set].weightKg }
}

extension View {
    /// Asks for the load of a set of a saved workout, and saves it.
    func loadAlert(_ load: Binding<SetLoad?>) -> some View { modifier(LoadAlert(load: load)) }
}

private struct LoadAlert: ViewModifier {
    @Binding var load: SetLoad?
    @Environment(Library.self) private var library
    @State private var text = ""

    func body(content: Content) -> some View {
        content
            .onChange(of: load) { _, new in
                if let new { text = new.weightKg.map { $0.formatted(.number.grouping(.never)) } ?? "" }
            }
            .alert("Load in kg", isPresented: Binding { load != nil } set: { if !$0 { load = nil } }, presenting: load) { load in
                TextField("Load in kg", text: $text).keyboardType(.decimalPad)
                Button("Save") { save(load) }
                Button("Cancel", role: .cancel) {}
            } message: { load in
                if library.sentToHevy.contains(load.workout.id.uuidString) {
                    Text("The next sets with the same load change too. Hevy keeps the old number.")
                } else {
                    Text("The next sets with the same load change too. With the body alone, use 0.")
                }
            }
    }

    private func save(_ load: SetLoad) {
        guard let weight = Double(text.replacing(",", with: ".")), weight.isFinite, weight >= 0 else { return }
        var workout = load.workout
        workout.exercises[load.exercise].setWeight(load.set, to: min(weight, 9999))
        library.correct(workout)
    }
}
