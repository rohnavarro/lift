import Foundation

/// A workout being done on the iPhone. Unlike `WorkoutRun`, every set can be edited, added or done in any order.
/// Also the draft of a routine while it is edited.
public struct WorkoutLog: Codable, Equatable, Sendable {
    /// No rest lasts this long: a workout with no new set for this many seconds was left open.
    public static let forgottenAfter: TimeInterval = 30 * 60

    /// Also the id of the finished workout, so that saving twice does not duplicate it.
    public private(set) var id = UUID()
    public var title: String
    public let startedAt: Date
    public var exercises: [LoggedExercise]
    public var restEndsAt: Date?
    /// When the last set was done, which is when a workout left open really ended.
    public private(set) var lastSetAt: Date?
    /// The exercise whose sets come next.
    public var focus: UUID?
    /// The watch's workout session is recording this one, so it reaches Apple Health from there.
    public var watchRecords: Bool?

    public init(title: String, startedAt: Date = Date(), exercises: [LoggedExercise] = []) {
        self.title = title
        self.startedAt = startedAt
        self.exercises = exercises
    }

    /// Loads come from the last time each exercise was done, unless the routine was changed after that.
    public init(plan: Plan, history: [CompletedWorkout] = [], startedAt: Date = Date()) {
        self.init(title: plan.name, startedAt: startedAt, exercises: plan.exercises.map { planned in
            var exercise = LoggedExercise(
                name: planned.name, pattern: planned.pattern, placement: planned.placement,
                hevyTemplateID: planned.hevyTemplateID, restSeconds: planned.restSeconds,
                warmupRestSeconds: planned.warmupRestSeconds,
                sets: planned.sets.map { LoggedSet(type: $0.type, weightKg: $0.weightKg, reps: $0.reps) }
            )
            guard let last = history.lastTime(exercise) else { return exercise }
            let planIsNewer = (plan.updatedAt ?? .distantPast) > last.date
            for i in exercise.sets.indices {
                guard let previous = exercise.previous(i, in: last.sets) else { continue }
                if !planIsNewer || exercise.sets[i].weightKg == nil {
                    exercise.sets[i].weightKg = previous.weightKg ?? exercise.sets[i].weightKg
                }
                exercise.sets[i].reps = exercise.sets[i].reps ?? previous.reps
            }
            return exercise
        })
    }

    public var doneSets: Int { exercises.reduce(0) { $0 + $1.sets.filter(\.isDone).count } }
    public var totalSets: Int { exercises.reduce(0) { $0 + $1.sets.count } }
    public var volumeKg: Double {
        exercises.flatMap(\.sets).filter(\.isDone).reduce(0) { $0 + ($1.weightKg ?? 0) * Double($1.reps ?? 0) }
    }

    /// Sets still to do, starting with the exercise in focus.
    public var upcoming: [RemoteWorkout.NextSet] {
        let start = exercises.firstIndex { $0.id == focus } ?? 0
        return (exercises[start...] + exercises[..<start]).flatMap { exercise in
            exercise.sets.enumerated().filter { !$1.isDone }.map { index, set in
                RemoteWorkout.NextSet(
                    id: set.id, exercise: exercise.name, pattern: exercise.pattern, placement: exercise.placement,
                    number: index + 1, count: exercise.sets.count, reps: set.reps, weightKg: set.weightKg,
                    restSeconds: exercise.rest(after: set.type)
                )
            }
        }
    }

    /// The exercise to do now: the one with the set being counted, or else with the next set to do.
    public func current(live set: UUID? = nil) -> UUID? {
        let next = set ?? upcoming.first?.id
        return exercises.first { $0.sets.contains { $0.id == next } }?.id
    }

    /// What the watch gets. `history` says which sets ask how many reps were left.
    public func remote(history: [CompletedWorkout] = []) -> RemoteWorkout {
        var sets = upcoming
        let last = exercises.map { history.lastTime($0)?.sets ?? [] }
        for i in sets.indices {
            guard let (e, s) = find(sets[i].id) else { continue }
            if !exercises[e].name.isAssisted, let previous = exercises[e].previous(s, in: last[e]) {
                (sets[i].lastReps, sets[i].lastWeightKg) = (previous.reps, previous.weightKg)
            }
            if history.asksReserve(s, of: exercises[e]) { sets[i].asksReserve = true }
        }
        return RemoteWorkout(startedAt: startedAt, status: .active, sets: sets, restEndsAt: restEndsAt, doneSets: doneSets)
    }

    /// Ignored when the set has no reps yet.
    public mutating func setDone(_ id: UUID, _ isDone: Bool, at now: Date = Date()) {
        guard let (e, s) = find(id), !isDone || (exercises[e].sets[s].reps ?? 0) > 0 else { return }
        exercises[e].sets[s].isDone = isDone
        if !isDone {
            (exercises[e].sets[s].repSizes, exercises[e].sets[s].ranges) = (nil, nil)
            (exercises[e].sets[s].counted, exercises[e].sets[s].confirmed) = (nil, nil)
            exercises[e].sets[s].reserve = nil
        }
        if isDone { lastSetAt = now }
        focus = exercises[e].id
        let rest = exercises[e].rest(after: exercises[e].sets[s].type)
        restEndsAt = isDone && rest > 0 && !upcoming.isEmpty ? now.addingTimeInterval(Double(rest)) : nil
    }

    /// The load of a set, which the ones after it take too: it is typed once per exercise.
    public mutating func setWeight(_ id: UUID, to weightKg: Double) {
        guard let (e, s) = find(id) else { return }
        let followers = exercises[e].followers(of: id)
        exercises[e].sets[s].weightKg = weightKg
        for i in exercises[e].sets.indices where followers.contains(exercises[e].sets[i].id) {
            exercises[e].sets[i].weightKg = weightKg
        }
    }

    /// A set counted by a sensor, or a correction of one. A set checked by hand is left alone.
    public mutating func apply(_ result: SetResult, at now: Date = Date()) {
        guard let (e, s) = find(result.setID) else { return }
        let set = exercises[e].sets[s]
        if set.isDone {
            guard set.repSizes != nil else { return }
            guard result.reps > 0 else { return setDone(result.setID, false, at: now) }
            exercises[e].sets[s].reps = result.reps
            if result.confirmed == true { exercises[e].sets[s].confirmed = true }
            // A late copy of the count has no answer, and must not erase the one given since.
            if let reserve = result.reserve { exercises[e].sets[s].reserve = reserve }
            if let weight = result.weightKg { setWeight(result.setID, to: weight) }
        } else if result.reps > 0 {
            exercises[e].sets[s].reps = result.reps
            // Reps the user confirmed were not counted by a sensor: the watch's Done with nothing detected.
            exercises[e].sets[s].counted = result.confirmed == true ? nil : result.reps
            exercises[e].sets[s].repSizes = result.sizes
            exercises[e].sets[s].ranges = result.ranges
            // Rest started when the set ended, even when the news arrived later.
            setDone(result.setID, true, at: min(now, result.endedAt))
        }
    }

    /// The user says a counted set has the right reps.
    public mutating func confirm(_ id: UUID) {
        guard let (e, s) = find(id), exercises[e].sets[s].counted != nil else { return }
        exercises[e].sets[s].confirmed = true
    }

    /// The user says how many more reps they could have done, 4 meaning 4 or more. It confirms the count too.
    public mutating func answer(_ id: UUID, reserve: Int) {
        guard let (e, s) = find(id), exercises[e].sets[s].counted != nil else { return }
        exercises[e].sets[s].confirmed = true
        exercises[e].sets[s].reserve = reserve
    }

    /// Only what was done. nil when nothing was.
    public func finished(at date: Date = Date()) -> CompletedWorkout? {
        let done = exercises.map(\.completed).filter { !$0.sets.isEmpty }
        guard !done.isEmpty else { return nil }
        var workout = CompletedWorkout(
            id: id, title: title, startedAt: startedAt, endedAt: workoutEnd(at: date, lastSetAt: lastSetAt), exercises: done)
        if watchRecords != true { workout.writesHealth = true }
        return workout
    }

    /// The routine being edited, as a plan.
    public func plan(id: String, unsupported: [String]?, updatedAt: Date = Date()) -> Plan {
        Plan(id: id, name: title, exercises: exercises.map { exercise in
            PlannedExercise(
                id: exercise.id.uuidString, name: exercise.name, pattern: exercise.pattern, placement: exercise.placement,
                hevyTemplateID: exercise.hevyTemplateID, restSeconds: exercise.restSeconds,
                warmupRestSeconds: exercise.warmupRestSeconds,
                sets: exercise.sets.map { PlannedSet(reps: $0.reps, weightKg: $0.weightKg, type: $0.type) }
            )
        }, unsupported: unsupported, updatedAt: updatedAt)
    }

    private func find(_ id: UUID) -> (Int, Int)? {
        for (e, exercise) in exercises.enumerated() {
            if let s = exercise.sets.firstIndex(where: { $0.id == id }) { return (e, s) }
        }
        return nil
    }
}

/// When a workout ended. Finished long after its last set, it had been forgotten open, and the last set was the end.
func workoutEnd(at date: Date, lastSetAt: Date?) -> Date {
    guard let lastSetAt, date.timeIntervalSince(lastSetAt) > WorkoutLog.forgottenAfter else { return date }
    return lastSetAt
}

public struct LoggedExercise: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String
    public var pattern: MovementPattern?
    public var placement: Placement
    public var hevyTemplateID: String?
    public var restSeconds: Int
    /// nil until chosen.
    public var warmupRestSeconds: Int?
    public var sets: [LoggedSet]

    public init(
        name: String, pattern: MovementPattern?, placement: Placement, hevyTemplateID: String?,
        restSeconds: Int = 90, warmupRestSeconds: Int? = nil, sets: [LoggedSet]
    ) {
        self.name = name
        self.pattern = pattern
        self.placement = placement
        self.hevyTemplateID = hevyTemplateID
        self.restSeconds = restSeconds
        self.warmupRestSeconds = warmupRestSeconds
        self.sets = sets
    }

    public func rest(after type: SetType?) -> Int { type == .warmup ? warmupRest(warmupRestSeconds, normal: restSeconds) : restSeconds }

    public var isDone: Bool { !sets.isEmpty && sets.allSatisfy(\.isDone) }

    /// Done, and no count of a sensor waits for the user's word: nothing is left to look at.
    public var isSettled: Bool { isDone && sets.allSatisfy { $0.counted == nil || $0.confirmed == true } }

    /// An exercise added during a workout, with the same sets as the last time.
    public init(_ exercise: CatalogExercise, history: [CompletedWorkout]) {
        self.init(
            name: exercise.title, pattern: exercise.pattern, placement: Placement(for: exercise.pattern),
            hevyTemplateID: exercise.hevyTemplateID, sets: [LoggedSet()]
        )
        if let last = history.lastTime(self) {
            sets = last.sets.map { LoggedSet(type: $0.type, weightKg: $0.weightKg, reps: $0.reps) }
        }
    }

    /// The same set the last time: the second warm-up is compared to the second warm-up.
    public func previous(_ index: Int, in last: [CompletedSet]) -> CompletedSet? {
        let type = sets[index].type ?? .normal
        let position = sets[..<index].filter { ($0.type ?? .normal) == type }.count
        let same = last.filter { ($0.type ?? .normal) == type }
        return same.indices.contains(position) ? same[position] : nil
    }

    /// The sets that take the load typed for this one: the next of the same type, not done, up to one that had another load.
    public func followers(of id: UUID) -> [UUID] {
        guard let index = sets.firstIndex(where: { $0.id == id }) else { return [] }
        let set = sets[index]
        return sets[(index + 1)...]
            .filter { !$0.isDone && ($0.type ?? .normal) == (set.type ?? .normal) }
            .prefix { $0.weightKg == set.weightKg }.map(\.id)
    }

    /// The sets done so far.
    var completed: CompletedExercise {
        CompletedExercise(name: name, hevyTemplateID: hevyTemplateID, sets: sets.filter(\.isDone).map {
            CompletedSet(
                reps: $0.reps ?? 0, weightKg: $0.weightKg, type: $0.type, repSizes: $0.repSizes, ranges: $0.ranges,
                counted: $0.counted, confirmed: $0.confirmed, reserve: $0.reserve, id: $0.id)
        })
    }

    /// Copies the last set, which is what the next one usually is.
    public mutating func addSet() {
        let last = sets.last
        sets.append(LoggedSet(type: last?.type == .warmup ? nil : last?.type, weightKg: last?.weightKg, reps: last?.reps))
    }
}

public struct LoggedSet: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    /// nil means a normal set.
    public var type: SetType?
    public var weightKg: Double?
    public var reps: Int?
    public var isDone = false
    /// Size of each rep compared to the first. nil when no sensor counted the set.
    public var repSizes: [Double]?
    public var ranges: [RepRange]?
    /// What the sensor counted, kept after the reps are corrected. nil when no sensor counted the set.
    public var counted: Int?
    /// The user said the reps are right, or corrected them.
    public var confirmed: Bool?
    /// How many more reps the user says they could have done, 0 to 4; 4 is 4 or more. nil when not answered.
    public var reserve: Int?

    public init(type: SetType? = nil, weightKg: Double? = nil, reps: Int? = nil) {
        self.type = type
        self.weightKg = weightKg
        self.reps = reps
    }
}

/// Sets in a row with the same type, load and reps.
public struct SetGroup: Equatable, Sendable {
    public var count: Int
    public var type: SetType?
    public var weightKg: Double?
    public var reps: Int?
}

extension LoggedExercise {
    /// For a short description such as "3 × 10 · 60 kg".
    public var setGroups: [SetGroup] {
        sets.reduce(into: []) { groups, set in
            let group = SetGroup(count: 1, type: set.type, weightKg: set.weightKg, reps: set.reps)
            if let last = groups.last, last.type == group.type, last.weightKg == group.weightKg, last.reps == group.reps {
                groups[groups.count - 1].count += 1
            } else {
                groups.append(group)
            }
        }
    }
}

extension [CompletedWorkout] {
    /// The sets of this exercise the last time it was done.
    public func lastTime(_ exercise: LoggedExercise) -> (date: Date, sets: [CompletedSet])? {
        for workout in sorted(by: { $0.startedAt > $1.startedAt }) {
            let match = workout.exercises.first {
                if let id = $0.hevyTemplateID, let other = exercise.hevyTemplateID { id == other } else { $0.name == exercise.name }
            }
            if let match { return (workout.startedAt, match.sets) }
        }
        return nil
    }
}

extension [CompletedWorkout] {
    /// Whether to ask how many reps were left after this set, if a sensor counts it. While learning, after the first
    /// and the last normal set, which leave different amounts; later only after the last, so it is still checked.
    /// See docs/app/esforco.md.
    public func asksReserve(_ index: Int, of exercise: LoggedExercise) -> Bool {
        let normal = exercise.sets.indices.filter { (exercise.sets[$0].type ?? .normal) == .normal }
        guard index == normal.first || index == normal.last else { return false }
        let times = sorted { $0.startedAt > $1.startedAt }.compactMap { workout -> [CompletedSet]? in
            let same = workout.exercises.filter { $0.isSame(name: exercise.name, hevyTemplateID: exercise.hevyTemplateID) }
            return same.isEmpty ? nil : same.flatMap(\.sets)
        }
        if times.joined().filter(\.teachesEffort).count < 20 { return true }
        return index == normal.last && !times.prefix(3).joined().contains { $0.answer != nil }
    }
}

private extension CompletedSet {
    /// A confirmed set to failure had nothing left, without asking.
    var answer: Int? { reserve ?? (type == .failure && confirmed == true ? 0 : nil) }
    /// An answer about a set the sensor counted right and measured.
    var teachesEffort: Bool {
        answer != nil && confirmed == true && counted == reps && RepRange.slowdown(ranges, reps: reps) != nil
    }
}

/// What the watch needs to follow a workout led by the iPhone. It has every set left, so it can go on while out of reach.
public struct RemoteWorkout: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable { case active, saved, discarded }

    public struct NextSet: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        public var exercise: String
        public var pattern: MovementPattern?
        public var placement: Placement
        public var number: Int
        public var count: Int
        public var reps: Int?
        public var weightKg: Double?
        public var restSeconds: Int
        /// Ask how many reps were left. nil from an older iPhone.
        public var asksReserve: Bool?
        /// The same set the last time. nil when there was none, or from an older iPhone.
        public var lastReps: Int?
        public var lastWeightKg: Double?
    }

    public var startedAt: Date
    public var status: Status
    public var sets: [NextSet]
    public var restEndsAt: Date?
    /// Finishing needs at least one. Optional so that an older Kilo on the other device is still understood.
    public var doneSets: Int?

    public init(startedAt: Date, status: Status, sets: [NextSet] = [], restEndsAt: Date? = nil, doneSets: Int? = nil) {
        self.startedAt = startedAt
        self.status = status
        self.sets = sets
        self.restEndsAt = restEndsAt
        self.doneSets = doneSets
    }
}

/// A set counted by a sensor. Sent again with other reps to correct it, or with zero when it was not a set.
public struct SetResult: Codable, Equatable, Sendable {
    public var setID: UUID
    public var reps: Int
    public var sizes: [Double]
    public var ranges: [RepRange]?
    public var endedAt: Date
    /// The user set or confirmed these reps, instead of the sensor.
    public var confirmed: Bool?
    /// The answer to how many reps were left.
    public var reserve: Int?
    /// The load the user set on the watch. nil when it was not touched.
    public var weightKg: Double?

    public init(
        setID: UUID, reps: Int, sizes: [Double], ranges: [RepRange]? = nil, endedAt: Date = Date(), confirmed: Bool? = nil,
        reserve: Int? = nil, weightKg: Double? = nil
    ) {
        self.weightKg = weightKg
        self.confirmed = confirmed
        self.reserve = reserve
        self.setID = setID
        self.reps = reps
        self.sizes = sizes
        self.ranges = ranges
        self.endedAt = endedAt
    }
}

/// An exercise that can be added to a workout.
public struct CatalogExercise: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var title: String
    /// Hevy's name for the main muscle, such as "upper_back".
    public var muscle: String?
    /// Hevy's names for the other muscles it works. nil in a catalog saved before they were kept.
    public var otherMuscles: [String]?
    public var pattern: MovementPattern?
    public var hevyTemplateID: String?

    public var id: String { hevyTemplateID ?? title }

    public init(
        title: String, muscle: String? = nil, otherMuscles: [String]? = nil, pattern: MovementPattern?,
        hevyTemplateID: String? = nil
    ) {
        self.title = title
        self.muscle = muscle
        self.otherMuscles = otherMuscles
        self.pattern = pattern
        self.hevyTemplateID = hevyTemplateID
    }
}
