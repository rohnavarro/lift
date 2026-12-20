import Foundation

public struct Plan: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var exercises: [PlannedExercise]
    /// Names of imported exercises left out because they have no reps to count, such as cardio.
    public var unsupported: [String]?
    /// When it was last changed, here or in Hevy. nil when unknown.
    public var updatedAt: Date?

    public init(
        id: String, name: String, exercises: [PlannedExercise], unsupported: [String]? = nil, updatedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.exercises = exercises
        self.unsupported = unsupported
        self.updatedAt = updatedAt
    }
}

public struct PlannedExercise: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// nil when the movement is unknown.
    public var pattern: MovementPattern?
    public var placement: Placement
    public var hevyTemplateID: String?
    public var restSeconds: Int
    public var sets: [PlannedSet]

    public init(
        id: String, name: String, pattern: MovementPattern?, placement: Placement,
        hevyTemplateID: String? = nil, restSeconds: Int, sets: [PlannedSet]
    ) {
        self.id = id
        self.name = name
        self.pattern = pattern
        self.placement = placement
        self.hevyTemplateID = hevyTemplateID
        self.restSeconds = restSeconds
        self.sets = sets
    }
}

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
    public var reps: Int
    public var weightKg: Double?
    public var type: SetType?
    /// Size of each rep compared to the first. nil when no sensor counted the set.
    public var repSizes: [Double]?

    public init(reps: Int, weightKg: Double?, type: SetType? = nil, repSizes: [Double]? = nil) {
        self.reps = reps
        self.weightKg = weightKg
        self.type = type
        self.repSizes = repSizes
    }
}
