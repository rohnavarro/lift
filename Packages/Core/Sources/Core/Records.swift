import Foundation

/// A record set by one workout.
public struct PersonalRecord: Equatable, Sendable {
    public enum Kind: CaseIterable, Sendable {
        case weight, oneRepMax, reps, setVolume
    }

    public var exercise: String
    public var kind: Kind
    /// Kilograms, or repetitions when `kind` is `.reps`.
    public var value: Double
    /// The best before it, in the same unit.
    public var previous: Double
    /// The load of the set that did it.
    public var weightKg: Double
}

/// The best sets of every exercise, with when each was done, so that any past day can be compared with what came before.
public struct RecordBook: Codable, Equatable, Sendable {
    /// A set that nothing before it had matched in weight and in reps at once. Every record can be read from these.
    struct Mark: Codable, Equatable, Sendable {
        var date: Date
        var weightKg: Double
        var reps: Int
    }

    struct Entry: Codable, Equatable, Sendable {
        var name: String
        var hevyTemplateID: String?
        var marks: [Mark] = []
    }

    private(set) var entries: [Entry] = []

    public init(_ workouts: [CompletedWorkout] = []) {
        add(workouts)
    }

    public mutating func add(_ workouts: [CompletedWorkout]) {
        for workout in workouts.sorted(by: { $0.startedAt < $1.startedAt }) {
            for exercise in workout.exercises {
                let i = index(of: exercise) ?? entries.endIndex
                if i == entries.endIndex { entries.append(Entry(name: exercise.name, hevyTemplateID: exercise.hevyTemplateID)) }
                for set in exercise.workingSets {
                    let mark = Mark(date: workout.startedAt, weightKg: max(set.weightKg ?? 0, 0), reps: set.reps)
                    let beaten = entries[i].marks.contains {
                        $0.date <= mark.date && $0.weightKg >= mark.weightKg && $0.reps >= mark.reps
                    }
                    if !beaten { entries[i].marks.append(mark) }
                }
            }
        }
    }

    /// What `workout` did better than everything before it, at most one record of each kind per exercise.
    /// An exercise done for the first time has nothing to beat.
    public func records(in workout: CompletedWorkout) -> [PersonalRecord] {
        // A copy of this same workout imported from Hevy starts at the same second, without the fraction.
        let cutoff = workout.startedAt.addingTimeInterval(-60)
        // The same exercise can be in a workout twice.
        let exercises = workout.exercises.reduce(into: [CompletedExercise]()) { all, exercise in
            if let i = all.firstIndex(where: { exercise.isSame(name: $0.name, hevyTemplateID: $0.hevyTemplateID) }) {
                all[i].sets += exercise.sets
            } else {
                all.append(exercise)
            }
        }
        return exercises.flatMap { exercise -> [PersonalRecord] in
            // More weight makes an assisted exercise easier, so none of these records would mean anything.
            guard !exercise.name.localizedCaseInsensitiveContains("assist"), let i = index(of: exercise) else { return [] }
            let past = entries[i].marks.filter { $0.date < cutoff }
            let sets = exercise.workingSets.map { (weight: max($0.weightKg ?? 0, 0), reps: $0.reps) }
            return PersonalRecord.Kind.allCases.compactMap { kind in
                func record(_ value: Double, _ previous: Double, _ weight: Double) -> PersonalRecord {
                    PersonalRecord(exercise: exercise.name, kind: kind, value: value, previous: previous, weightKg: weight)
                }
                if kind == .reps {
                    // More reps than ever with this load or a heavier one. The heaviest such set is shown.
                    return sets.sorted { ($0.weight, $0.reps) > ($1.weight, $1.reps) }.lazy.compactMap { set in
                        past.filter { $0.weightKg >= set.weight }.map(\.reps).max().flatMap {
                            set.reps > $0 ? record(Double(set.reps), Double($0), set.weight) : nil
                        }
                    }.first
                }
                let value = { (weight: Double, reps: Int) -> Double in
                    switch kind {
                    case .weight: weight
                    case .oneRepMax: estimatedOneRepMax(weightKg: weight, reps: reps)
                    default: weight * Double(reps)
                    }
                }
                guard let previous = past.map({ value($0.weightKg, $0.reps) }).max(), previous > 0,
                      let best = sets.max(by: { value($0.weight, $0.reps) < value($1.weight, $1.reps) }),
                      value(best.weight, best.reps) > previous + 0.01
                else { return nil }
                return record(value(best.weight, best.reps), previous, best.weight)
            }
        }
    }

    func marks(name: String, hevyTemplateID: String?) -> [Mark] {
        index(of: CompletedExercise(name: name, hevyTemplateID: hevyTemplateID, sets: [])).map { entries[$0].marks } ?? []
    }

    /// The sets of a workout in progress that beat everything before it and the sets done before them today.
    public func recordSets(in log: WorkoutLog) -> Set<UUID> {
        var found: Set<UUID> = []
        for exercise in log.exercises.map(\.completed) {
            var best: [PersonalRecord] = []
            for (index, set) in exercise.sets.enumerated() {
                var soFar = exercise
                soFar.sets = Array(exercise.sets[...index])
                let records = self.records(in: CompletedWorkout(
                    title: log.title, startedAt: log.startedAt, endedAt: log.startedAt, exercises: [soFar]))
                if records != best, let id = set.id { found.insert(id) }
                best = records
            }
        }
        return found
    }

    private func index(of exercise: CompletedExercise) -> Int? {
        entries.firstIndex { exercise.isSame(name: $0.name, hevyTemplateID: $0.hevyTemplateID) }
    }
}

/// Epley's formula. One rep is the weight itself.
public func estimatedOneRepMax(weightKg: Double, reps: Int) -> Double {
    reps <= 1 ? weightKg : weightKg * (1 + Double(reps) / 30)
}

extension CompletedExercise {
    /// Warm-ups don't count, for records or for volume per muscle.
    var workingSets: [CompletedSet] { sets.filter { $0.type != .warmup && $0.reps > 0 } }

    /// By Hevy's id when both have one, else by name, as `lastTime` does.
    public func isSame(name other: String, hevyTemplateID otherID: String?) -> Bool {
        if let hevyTemplateID, let otherID { hevyTemplateID == otherID } else { name == other }
    }
}
