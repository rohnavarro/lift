import Foundation

/// How one exercise has gone, workout by workout, to tell whether it is moving.
public struct ExerciseProgress: Equatable, Sendable {
    public struct Session: Equatable, Identifiable, Sendable {
        public var date: Date
        /// Without warm-ups. Only the best one when all that is left of the day is a record from Hevy.
        public var sets: [CompletedSet]
        public var best: CompletedSet
        /// The workout saved here. nil for a record from Hevy.
        public var workoutID: UUID?
        /// To compare days with one another; never shown. nil when the day can't be compared, for lack of a load.
        public var score: Double?
        public var id: Date { date }
    }

    public enum Trend: Equatable, Sendable {
        case first(Session)
        /// Better than ever, not long ago. `from` is where it was, up to three months before.
        case up(from: Session, to: Session)
        /// Nothing beat the first time, and it is too soon to say more.
        case early(best: Session)
        /// The last `workouts` did not beat `best`.
        case stalled(workouts: Int, best: Session)
    }

    /// Workouts without a better set until it counts as standing still.
    static let patience = 3

    /// Oldest first. Never empty.
    public let sessions: [Session]
    public var compared: [Session] { sessions.filter { $0.score != nil } }

    /// nil when the exercise was never done. `records` has what Hevy knew before this app.
    public init?(name: String, hevyTemplateID: String?, workouts: [CompletedWorkout], records: RecordBook? = nil) {
        var days: [(date: Date, id: UUID?, sets: [CompletedSet])] = workouts.compactMap { workout in
            // The same exercise can be in a workout twice.
            let sets = workout.exercises.filter { $0.isSame(name: name, hevyTemplateID: hevyTemplateID) }.flatMap(\.workingSets)
            return sets.isEmpty ? nil : (workout.startedAt, workout.id, sets)
        }
        let marks = Dictionary(grouping: records?.marks(name: name, hevyTemplateID: hevyTemplateID) ?? [], by: \.date)
        for (date, marks) in marks where !days.contains(where: { abs($0.date.timeIntervalSince(date)) < 60 }) {
            days.append((date, nil, marks.map { CompletedSet(reps: $0.reps, weightKg: $0.weightKg) }))
        }
        guard !days.isEmpty else { return nil }
        let hasLoads = days.contains { $0.sets.contains { ($0.weightKg ?? 0) > 0 } }
        func score(_ set: CompletedSet) -> Double? {
            guard !name.isAssisted else { return nil }
            guard hasLoads else { return Double(set.reps) }
            return set.weightKg.flatMap { $0 > 0 ? estimatedOneRepMax(weightKg: $0, reps: set.reps) : nil }
        }
        sessions = days.sorted { $0.date < $1.date }.map { day in
            let best = day.sets.max { (score($0) ?? 0, $0.reps) < (score($1) ?? 0, $1.reps) }!
            return Session(date: day.date, sets: day.id == nil ? [best] : day.sets, best: best, workoutID: day.id, score: score(best))
        }
    }

    /// nil when no day can be compared.
    public var trend: Trend? {
        let days = compared
        guard let first = days.first else { return nil }
        guard days.count > 1 else { return .first(first) }
        var best = 0
        for i in days.indices where days[i].score! > days[best].score! + 0.01 { best = i }
        let since = days.count - 1 - best
        if since >= Self.patience { return .stalled(workouts: since, best: days[best]) }
        guard best > 0 else { return .early(best: first) }
        let from = days[..<best].first { days[best].date.timeIntervalSince($0.date) <= 90 * 86400 }
        return .up(from: from ?? days[best - 1], to: days[best])
    }

    /// How the best set of a day changed since the time before.
    public func change(on date: Date) -> SetChange? {
        guard let i = sessions.firstIndex(where: { $0.date == date }), i > 0, sessions[i].score != nil else { return nil }
        return SetChange(sessions[i].best, since: sessions[i - 1].best)
    }
}

extension String {
    /// The name of an exercise where more weight makes it easier.
    var isAssisted: Bool { localizedCaseInsensitiveContains("assist") }
}

/// One set beside the one of the last time: by load, or by reps with the same load.
public enum SetChange: Equatable, Sendable {
    case heavier(Double), lighter(Double), moreReps(Int), fewerReps(Int), same

    public var isBetter: Bool {
        switch self {
        case .heavier, .moreReps: true
        case .lighter, .fewerReps, .same: false
        }
    }

    /// nil when only one of them has a load.
    public init?(weightKg: Double?, reps: Int, lastWeightKg: Double?, lastReps: Int) {
        let weight = max(weightKg ?? 0, 0), last = max(lastWeightKg ?? 0, 0)
        guard (weight > 0) == (last > 0) else { return nil }
        if weight > last {
            self = .heavier(weight - last)
        } else if weight < last {
            self = .lighter(last - weight)
        } else if reps != lastReps {
            self = reps > lastReps ? .moreReps(reps - lastReps) : .fewerReps(lastReps - reps)
        } else {
            self = .same
        }
    }

    init?(_ set: CompletedSet, since last: CompletedSet) {
        self.init(weightKg: set.weightKg, reps: set.reps, lastWeightKg: last.weightKg, lastReps: last.reps)
    }
}

extension [CompletedWorkout] {
    /// Every exercise done, the latest first.
    public var exercisesDone: [CompletedExercise] {
        sorted { $0.startedAt > $1.startedAt }.flatMap(\.exercises).reduce(into: []) { all, exercise in
            guard !exercise.workingSets.isEmpty,
                  !all.contains(where: { $0.isSame(name: exercise.name, hevyTemplateID: exercise.hevyTemplateID) }) else { return }
            all.append(exercise)
        }
    }
}

extension CompletedExercise {
    /// The load of a set, after the workout. The next ones of the same type that had the same load change with it, as during it.
    public mutating func setWeight(_ index: Int, to weightKg: Double) {
        guard sets.indices.contains(index) else { return }
        let old = sets[index]
        let changed = sets.indices[index...]
            .filter { (sets[$0].type ?? .normal) == (old.type ?? .normal) }
            .prefix { sets[$0].weightKg == old.weightKg }
        for i in changed { sets[i].weightKg = weightKg }
    }
}
