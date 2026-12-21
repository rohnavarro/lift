import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum HevyError: Error, Equatable, Sendable {
    /// Wrong api key, or the account has no Hevy Pro.
    case unauthorized
    case rateLimited
    /// Free accounts can only have a few routines.
    case routineLimit
    case server(Int)
    case invalidResponse
    /// These exercises are not linked to Hevy, so the workout was not sent.
    case missingTemplate([String])
}

/// Official spec: https://developers.hevy.com/openapi.json
public struct HevyClient: Sendable {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private let apiKey: String
    private let transport: Transport

    public init(
        apiKey: String,
        transport: @escaping Transport = { try await URLSession.shared.data(for: $0) }
    ) {
        self.apiKey = apiKey
        self.transport = transport
    }

    public func routines() async throws -> [Plan] {
        let routines = try await allPages("routines", size: 10) { (page: RoutinesPage) in (page.routines, page.page_count) }
        guard !routines.isEmpty else { return [] }
        let templates = try await allPages("exercise_templates", size: 100) { (page: TemplatesPage) in
            (page.exercise_templates, page.page_count)
        }
        let byID = Dictionary(templates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return routines.map { $0.plan(templates: byID) }
    }

    /// Exercises with reps, sorted by name.
    public func exercises() async throws -> [CatalogExercise] {
        try await allPages("exercise_templates", size: 100) { (page: TemplatesPage) in (page.exercise_templates, page.page_count) }
            .filter(\.hasReps)
            .map {
                CatalogExercise(
                    title: $0.title, muscle: $0.primary_muscle_group, otherMuscles: $0.secondary_muscle_groups,
                    pattern: $0.pattern(title: $0.title), hevyTemplateID: $0.id
                )
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Every workout in the account, only as much of each as records need. 10 a page is Hevy's limit.
    public func workouts() async throws -> [CompletedWorkout] {
        try await allPages("workouts", size: 10) { (page: WorkoutsPage) in (page.workouts, page.page_count) }
            .compactMap(\.completed)
    }

    /// Creates the routine and returns its id there. Never retried, like `send`.
    public func create(_ plan: Plan) async throws -> String {
        let missing = plan.exercises.filter { $0.hevyTemplateID == nil }.map(\.name)
        guard missing.isEmpty else { throw HevyError.missingTemplate(missing) }
        let data = try await load(post("routines", RoutineBody(plan)))
        guard let created = try? JSONDecoder().decode(CreatedRoutine.self, from: data) else { throw HevyError.invalidResponse }
        return created.id
    }

    /// Never retried here: if the connection drops after Hevy saved the workout, a retry would duplicate it.
    public func send(_ workout: CompletedWorkout) async throws {
        let missing = workout.exercises.filter { $0.hevyTemplateID == nil }.map(\.name)
        guard missing.isEmpty else { throw HevyError.missingTemplate(missing) }

        _ = try await load(post("workouts", WorkoutBody(workout)))
    }

    private func post(_ path: String, _ body: some Encodable) throws -> URLRequest {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var request = request(path)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(body)
        return request
    }

    private func request(_ path: String, query: [URLQueryItem] = []) -> URLRequest {
        var url = URL(string: "https://api.hevyapp.com/v1/")!.appendingPathComponent(path)
        if !query.isEmpty {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            components.queryItems = query
            url = components.url!
        }
        var request = URLRequest(url: url)
        request.setValue(apiKey, forHTTPHeaderField: "api-key")
        return request
    }

    private func load(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await transport(request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw HevyError.invalidResponse }
        switch status {
        case 200..<300: return data
        case 403 where String(decoding: data, as: UTF8.self).contains("routine-limit-exceeded"): throw HevyError.routineLimit
        case 401, 403: throw HevyError.unauthorized
        case 429: throw HevyError.rateLimited
        default: throw HevyError.server(status)
        }
    }

    private func allPages<Page: Decodable, Item>(
        _ path: String, size: Int, unpack: (Page) -> ([Item], Int)
    ) async throws -> [Item] {
        var items: [Item] = []
        var page = 1
        while true {
            let query = [URLQueryItem(name: "page", value: "\(page)"), URLQueryItem(name: "pageSize", value: "\(size)")]
            let data = try await load(request(path, query: query))
            guard let decoded = try? JSONDecoder().decode(Page.self, from: data) else { throw HevyError.invalidResponse }
            let (new, pageCount) = unpack(decoded)
            items += new
            if new.isEmpty || page >= pageCount { return items }
            page += 1
        }
    }
}

// MARK: Wire format. Property names match the JSON.

private struct RoutinesPage: Decodable {
    let page_count: Int
    let routines: [Routine]
}

private struct WorkoutsPage: Decodable {
    let page_count: Int
    let workouts: [ImportedWorkout]
}

private struct ImportedWorkout: Decodable {
    struct Exercise: Decodable {
        let title: String
        let exercise_template_id: String?
        let sets: [Set]
    }

    struct Set: Decodable {
        let type: String?
        let weight_kg: Double?
        /// null in timed and distance exercises.
        let reps: Double?
    }

    let title: String?
    let start_time: String
    let end_time: String?
    let exercises: [Exercise]

    var completed: CompletedWorkout? {
        guard let start = date(start_time) else { return nil }
        return CompletedWorkout(
            title: title ?? "", startedAt: start, endedAt: end_time.flatMap(date) ?? start,
            exercises: exercises.map { exercise in
                CompletedExercise(
                    name: exercise.title, hevyTemplateID: exercise.exercise_template_id,
                    sets: exercise.sets.compactMap { set in
                        set.reps.flatMap { Int(exactly: $0.rounded()) }.map {
                            CompletedSet(reps: $0, weightKg: set.weight_kg, type: set.type.flatMap(SetType.init))
                        }
                    })
            })
    }
}

private struct TemplatesPage: Decodable {
    let page_count: Int
    let exercise_templates: [Template]
}

private struct Template: Decodable {
    let id: String
    let title: String
    let type: String?
    let primary_muscle_group: String?
    let secondary_muscle_groups: [String]?
    let equipment: String?

    /// Custom exercises and new API values we don't know count as having reps.
    var hasReps: Bool {
        !["duration", "weight_duration", "distance_duration", "short_distance_weight"].contains(type)
    }

    func pattern(title: String) -> MovementPattern? {
        switch primary_muscle_group {
        case "chest", "shoulders", "triceps": .push
        case "lats", "upper_back", "biceps", "traps", "forearms": .pull
        case "quadriceps", "hamstrings", "calves", "glutes", "abductors", "adductors":
            if equipment == "machine" { .legMachine } else if title.lowercased().contains("squat") { .squat } else { nil }
        default: nil
        }
    }
}

private struct Routine: Decodable {
    struct Exercise: Decodable {
        let title: String
        let rest_seconds: Int?
        let exercise_template_id: String
        let sets: [RoutineSet]
    }

    struct RoutineSet: Decodable {
        struct RepRange: Decodable { let start: Double? }
        let type: String?
        let weight_kg: Double?
        let reps: Double?
        let rep_range: RepRange?
    }

    let id: String
    let title: String
    let updated_at: String?
    let exercises: [Exercise]

    func plan(templates: [String: Template]) -> Plan {
        var planned: [PlannedExercise] = []
        var unsupported: [String] = []
        for (index, exercise) in exercises.enumerated() {
            let template = templates[exercise.exercise_template_id]
            guard template?.hasReps ?? true else {
                unsupported.append(exercise.title)
                continue
            }
            let pattern = template?.pattern(title: exercise.title)
            planned.append(PlannedExercise(
                id: "\(id)-\(index)", name: exercise.title, pattern: pattern, placement: Placement(for: pattern),
                hevyTemplateID: exercise.exercise_template_id, restSeconds: exercise.rest_seconds ?? 90,
                sets: exercise.sets.map { set in
                    PlannedSet(
                        reps: (set.reps ?? set.rep_range?.start).flatMap { Int(exactly: $0.rounded()) },
                        weightKg: set.weight_kg, type: set.type.flatMap(SetType.init)
                    )
                }
            ))
        }
        return Plan(
            id: id, name: title, exercises: planned, unsupported: unsupported.isEmpty ? nil : unsupported,
            updatedAt: updated_at.flatMap(date)
        )
    }
}

/// With or without fractions of a second: the documentation shows none, but says only "ISO 8601".
private func date(_ text: String) -> Date? {
    (try? Date(text, strategy: .iso8601)) ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
}

private struct RoutineBody: Encodable {
    struct Routine: Encodable {
        let title: String
        let exercises: [Exercise]
    }

    struct Exercise: Encodable {
        let exercise_template_id: String?
        let rest_seconds: Int
        let sets: [Set]
    }

    struct Set: Encodable {
        let type: SetType
        let weight_kg: Double?
        let reps: Int?
    }

    let routine: Routine

    init(_ plan: Plan) {
        routine = Routine(title: plan.name, exercises: plan.exercises.map { exercise in
            Exercise(exercise_template_id: exercise.hevyTemplateID, rest_seconds: exercise.restSeconds, sets: exercise.sets.map {
                Set(type: $0.type ?? .normal, weight_kg: $0.weightKg, reps: $0.reps)
            })
        })
    }
}

/// Documented as an object, but workouts come back inside an array, so both are accepted.
private struct CreatedRoutine: Decodable {
    private enum Key: String, CodingKey { case routine }
    private struct Routine: Decodable { let id: String }

    let id: String

    init(from decoder: Decoder) throws {
        let body = try decoder.container(keyedBy: Key.self)
        if let one = try? body.decode(Routine.self, forKey: .routine) {
            id = one.id
        } else if let first = try body.decode([Routine].self, forKey: .routine).first {
            id = first.id
        } else {
            throw DecodingError.valueNotFound(String.self, .init(codingPath: body.codingPath, debugDescription: "no routine"))
        }
    }
}

private struct WorkoutBody: Encodable {
    struct Workout: Encodable {
        let title: String
        let start_time: Date
        let end_time: Date
        let exercises: [Exercise]
    }

    struct Exercise: Encodable {
        let exercise_template_id: String?
        let sets: [Set]
    }

    struct Set: Encodable {
        let type: SetType
        let weight_kg: Double?
        let reps: Int
    }

    let workout: Workout

    init(_ completed: CompletedWorkout) {
        workout = Workout(
            title: completed.title, start_time: completed.startedAt, end_time: completed.endedAt,
            exercises: completed.exercises.map { exercise in
                Exercise(exercise_template_id: exercise.hevyTemplateID, sets: exercise.sets.map {
                    Set(type: $0.type ?? .normal, weight_kg: $0.weightKg, reps: $0.reps)
                })
            }
        )
    }
}
