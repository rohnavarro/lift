import Foundation

public struct Plan: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var exercises: [PlannedExercise]
    /// Names of imported exercises left out because they have no reps to count, such as cardio.
    public var unsupported: [String]?
    /// When it was last changed, here or in Hevy. nil when unknown.
    public var updatedAt: Date?
    /// The days it is trained on, numbered as `CommitmentRules.trainingDays(on:)`. nil until chosen.
    public var weekdays: Set<Int>?

    public init(
        id: String, name: String, exercises: [PlannedExercise], unsupported: [String]? = nil, updatedAt: Date? = nil,
        weekdays: Set<Int>? = nil
    ) {
        self.id = id
        self.name = name
        self.exercises = exercises
        self.unsupported = unsupported
        self.updatedAt = updatedAt
        self.weekdays = weekdays
    }

    /// Hevy has no weekdays and no separate rest for warm-ups, so importing a routine again must not lose those set here.
    public func keepingLocalSettings(of old: Plan?) -> Plan {
        var new = self
        new.weekdays = new.weekdays ?? old?.weekdays
        for i in new.exercises.indices where new.exercises[i].warmupRestSeconds == nil {
            let id = new.exercises[i].hevyTemplateID
            new.exercises[i].warmupRestSeconds = old?.exercises.first { $0.hevyTemplateID == id }?.warmupRestSeconds
        }
        return new
    }
}

extension [Plan] {
    /// The routine set for the weekday of `day`; nil on the other days, and when no routine has days.
    public func scheduled(on day: String) -> Plan? { first { $0.weekdays?.contains(Days.weekday(day)) == true } }
}

public struct PlannedExercise: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// nil when the movement is unknown.
    public var pattern: MovementPattern?
    public var placement: Placement
    public var hevyTemplateID: String?
    public var restSeconds: Int
    /// nil until chosen: see `warmupRest`.
    public var warmupRestSeconds: Int?
    public var sets: [PlannedSet]

    public init(
        id: String, name: String, pattern: MovementPattern?, placement: Placement,
        hevyTemplateID: String? = nil, restSeconds: Int, warmupRestSeconds: Int? = nil, sets: [PlannedSet]
    ) {
        self.id = id
        self.name = name
        self.pattern = pattern
        self.placement = placement
        self.hevyTemplateID = hevyTemplateID
        self.restSeconds = restSeconds
        self.warmupRestSeconds = warmupRestSeconds
        self.sets = sets
    }

    public func rest(after type: SetType?) -> Int { type == .warmup ? warmupRest(warmupRestSeconds, normal: restSeconds) : restSeconds }
}

/// Warm-ups are light: a minute, or less when the exercise itself has less.
func warmupRest(_ chosen: Int?, normal: Int) -> Int { chosen ?? min(60, normal) }

/// Raw values match the Hevy API.
public enum SetType: String, Codable, Sendable {
    case warmup, normal, failure, dropset
}

public struct PlannedSet: Codable, Equatable, Hashable, Sendable {
    public var reps: Int?
    public var weightKg: Double?
    /// nil means a normal set.
    public var type: SetType?

    public init(reps: Int?, weightKg: Double?, type: SetType? = nil) {
        self.reps = reps
        self.weightKg = weightKg
        self.type = type
    }
}

public struct CompletedWorkout: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var startedAt: Date
    public var endedAt: Date
    public var exercises: [CompletedExercise]
    /// This iPhone writes it to Apple Health: done on the iPhone, with no workout session on the watch.
    /// nil for those the watch writes itself.
    public var writesHealth: Bool?

    public var setCount: Int { exercises.reduce(0) { $0 + $1.sets.count } }
    public var volumeKg: Double { exercises.flatMap(\.sets).reduce(0) { $0 + ($1.weightKg ?? 0) * Double($1.reps) } }

    public init(id: UUID = UUID(), title: String, startedAt: Date, endedAt: Date, exercises: [CompletedExercise]) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.exercises = exercises
    }
}

extension CompletedWorkout {
    /// A workout proves the day with at least 3 sets counted by a sensor. It is the strongest proof (it unlocks even a
    /// penalty day), so sets checked or typed by hand don't count: ticking boxes at home is free, moving three sets is not.
    /// A real workout has far more than 3, so a set the sensor missed here and there costs nothing.
    public var isProof: Bool {
        exercises.flatMap(\.sets).filter { ($0.counted ?? 0) >= SetDetector.fewestReps }.count >= 3
    }
}

extension CommitmentStore {
    /// Records the day the workout started, if the workout counts as proof and the day already has the proof that
    /// unlocks it (left home, or the gym on a penalty day): it strengthens a day, never replaces getting out.
    /// Otherwise three sets waved at home would beat leaving.
    public func record(_ workout: CompletedWorkout) {
        let day = Days.key(workout.startedAt)
        guard workout.isProof, proof(on: day) >= Wake.unlockingProof(penalty: status(today: day).penalty, rules: rules) else { return }
        record(.workout, on: day, at: workout.startedAt)
    }
}

public struct CompletedExercise: Codable, Equatable, Sendable {
    public var name: String
    public var hevyTemplateID: String?
    public var sets: [CompletedSet]

    public init(name: String, hevyTemplateID: String?, sets: [CompletedSet]) {
        self.name = name
        self.hevyTemplateID = hevyTemplateID
        self.sets = sets
    }
}

public struct CompletedSet: Codable, Equatable, Sendable {
    /// The set of the iPhone's workout, which its recording points to. nil from the watch alone or from Hevy.
    public var id: UUID?
    public var reps: Int
    public var weightKg: Double?
    public var type: SetType?
    /// Size of each rep compared to the first. nil when no sensor counted the set.
    public var repSizes: [Double]?
    public var ranges: [RepRange]?
    /// What the sensor counted, kept after the reps are corrected. nil when no sensor counted the set.
    public var counted: Int?
    public var confirmed: Bool?
    /// As in `LoggedSet`.
    public var reserve: Int?

    public init(
        reps: Int, weightKg: Double?, type: SetType? = nil, repSizes: [Double]? = nil, ranges: [RepRange]? = nil,
        counted: Int? = nil, confirmed: Bool? = nil, reserve: Int? = nil, id: UUID? = nil
    ) {
        self.reserve = reserve
        self.id = id
        self.counted = counted
        self.confirmed = confirmed
        self.reps = reps
        self.weightKg = weightKg
        self.type = type
        self.repSizes = repSizes
        self.ranges = ranges
    }
}
