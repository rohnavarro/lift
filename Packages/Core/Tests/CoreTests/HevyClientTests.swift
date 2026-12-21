import Foundation
import Testing
@testable import Core
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private actor FakeHevy {
    private(set) var requests: [URLRequest] = []
    private let reply: @Sendable (URLRequest) -> (Int, String)

    init(_ reply: @escaping @Sendable (URLRequest) -> (Int, String)) { self.reply = reply }

    func handle(_ request: URLRequest) -> (Data, URLResponse) {
        requests.append(request)
        let (status, body) = reply(request)
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    nonisolated var client: HevyClient { HevyClient(apiKey: "secret-key") { await self.handle($0) } }
}

private func routine(_ id: String, exercises: String) -> String {
    #"{"id":"\#(id)","title":"Day \#(id)","folder_id":null,"updated_at":"2021-09-14T12:00:00Z","created_at":"2021-09-14T12:00:00Z","exercises":[\#(exercises)]}"#
}

private func exercise(_ title: String, _ template: String, rest: String = "60", sets: String) -> String {
    #"{"index":0,"title":"\#(title)","rest_seconds":\#(rest),"notes":null,"pinned_notes":[],"exercise_template_id":"\#(template)","superset_id":null,"sets":[\#(sets)]}"#
}

private func template(_ id: String, _ muscle: String, _ equipment: String, type: String = "weight_reps") -> String {
    #"{"id":"\#(id)","title":"x","type":"\#(type)","primary_muscle_group":"\#(muscle)","secondary_muscle_groups":[],"equipment":"\#(equipment)","is_custom":false,"thumbnail_url":null}"#
}

@Test func importsEveryPageOfRoutines() async throws {
    let warmup = #"{"index":0,"type":"warmup","weight_kg":20,"reps":12,"rep_range":null,"distance_meters":null,"duration_seconds":null,"custom_metric":null}"#
    let range = #"{"index":1,"type":"brand_new","weight_kg":62.5,"reps":null,"rep_range":{"start":8,"end":12},"distance_meters":null,"duration_seconds":null,"custom_metric":null}"#
    let open = #"{"index":2,"type":"failure","weight_kg":null,"reps":null,"rep_range":null}"#
    let pages = [
        "1": routine("a", exercises: [
            exercise("Bench Press (Barbell)", "T1", sets: "\(warmup),\(range),\(open)"),
            exercise("Leg Press", "T2", rest: "null", sets: range),
            exercise("Squat (Barbell)", "T3", sets: range),
            exercise("Treadmill", "T4", sets: open),
            exercise("Deadlift (Barbell)", "T5", sets: range),
            exercise("Deleted template", "gone", sets: range),
        ].joined(separator: ",")),
        "2": routine("b", exercises: exercise("Row", "T6", sets: range)),
    ]
    let templates = [
        template("T1", "chest", "barbell"), template("T2", "quadriceps", "machine"),
        template("T3", "quadriceps", "barbell"), template("T4", "cardio", "machine", type: "distance_duration"),
        template("T5", "hamstrings", "barbell"), template("T6", "upper_back", "new_equipment", type: "new_type"),
    ].joined(separator: ",")
    let hevy = FakeHevy { request in
        let page = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "page" }!.value!
        return request.url!.path == "/v1/routines"
            ? (200, #"{"page":\#(page),"page_count":2,"routines":[\#(pages[page]!)]}"#)
            : (200, #"{"page":1,"page_count":1,"exercise_templates":[\#(templates)]}"#)
    }

    let plans = try await hevy.client.routines()

    #expect(plans.map(\.name) == ["Day a", "Day b"])
    #expect(plans[0].updatedAt == Date(timeIntervalSince1970: 1_631_620_800))
    let exercises = plans[0].exercises
    #expect(plans[0].unsupported == ["Treadmill"])
    #expect(exercises.map(\.pattern) == [.push, .legMachine, .squat, nil, nil])
    #expect(exercises.map(\.placement) == [.wrist, .phoneMachine, .phonePocket, .wrist, .wrist])
    #expect(exercises.map(\.restSeconds) == [60, 90, 60, 60, 60])
    #expect(Set(exercises.map(\.id)).count == exercises.count)
    #expect(exercises[0].hevyTemplateID == "T1")
    #expect(exercises[0].sets == [
        PlannedSet(reps: 12, weightKg: 20, type: .warmup),
        PlannedSet(reps: 8, weightKg: 62.5),
        PlannedSet(reps: nil, weightKg: nil, type: .failure),
    ])
    #expect(plans[1].exercises[0].pattern == .pull)

    let requests = await hevy.requests
    #expect(requests.map { $0.url!.absoluteString } == [
        "https://api.hevyapp.com/v1/routines?page=1&pageSize=10",
        "https://api.hevyapp.com/v1/routines?page=2&pageSize=10",
        "https://api.hevyapp.com/v1/exercise_templates?page=1&pageSize=100",
    ])
    #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "api-key") == "secret-key" })
}

private func workout(template: String?) -> CompletedWorkout {
    CompletedWorkout(
        title: "Friday", startedAt: Date(timeIntervalSince1970: 1_723_636_800), endedAt: Date(timeIntervalSince1970: 1_723_638_600),
        exercises: [CompletedExercise(name: "Bench", hevyTemplateID: template, sets: [
            CompletedSet(reps: 12, weightKg: 20, type: .warmup), CompletedSet(reps: 8, weightKg: nil),
        ])]
    )
}

@Test func sendsWorkout() async throws {
    let hevy = FakeHevy { _ in (201, #"{"workout":[]}"#) }
    try await hevy.client.send(workout(template: "D04AC939"))

    let requests = await hevy.requests
    let request = try #require(requests.first)
    #expect(requests.count == 1)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.absoluteString == "https://api.hevyapp.com/v1/workouts")
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    let body = try JSONSerialization.jsonObject(with: try #require(request.httpBody)) as? NSDictionary
    let expected = #"""
    {"workout":{"title":"Friday","start_time":"2024-08-14T12:00:00Z","end_time":"2024-08-14T12:30:00Z",
     "exercises":[{"exercise_template_id":"D04AC939","sets":[{"type":"warmup","weight_kg":20,"reps":12},{"type":"normal","reps":8}]}]}}
    """#
    #expect(body == (try JSONSerialization.jsonObject(with: Data(expected.utf8)) as? NSDictionary))
}

private let routinePlan = Plan(id: "local", name: "Push", exercises: [
    PlannedExercise(id: "1", name: "Bench", pattern: .push, placement: .wrist, hevyTemplateID: "T1", restSeconds: 90, sets: [
        PlannedSet(reps: 12, weightKg: 20, type: .warmup), PlannedSet(reps: nil, weightKg: 62.5),
    ]),
])

@Test(arguments: [#"{"routine":{"id":"new"}}"#, #"{"routine":[{"id":"new"}]}"#])
func createsRoutine(reply: String) async throws {
    let hevy = FakeHevy { _ in (201, reply) }
    #expect(try await hevy.client.create(routinePlan) == "new")
    let request = try #require(await hevy.requests.first)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.absoluteString == "https://api.hevyapp.com/v1/routines")
    let body = try JSONSerialization.jsonObject(with: try #require(request.httpBody)) as? NSDictionary
    let expected = #"""
    {"routine":{"title":"Push","exercises":[{"exercise_template_id":"T1","rest_seconds":90,
     "sets":[{"type":"warmup","weight_kg":20,"reps":12},{"type":"normal","weight_kg":62.5}]}]}}
    """#
    #expect(body == (try JSONSerialization.jsonObject(with: Data(expected.utf8)) as? NSDictionary))
}

@Test func tellsTheRoutineLimitFromAWrongKey() async {
    let hevy = FakeHevy { _ in (403, #"{"error":"routine-limit-exceeded","message":"x"}"#) }
    await #expect(throws: HevyError.routineLimit) { try await hevy.client.create(routinePlan) }
}

@Test func listsExercisesWithReps() async throws {
    let templates = [template("T1", "chest", "barbell"), template("T4", "cardio", "machine", type: "distance_duration")]
    let hevy = FakeHevy { _ in (200, #"{"page":1,"page_count":1,"exercise_templates":[\#(templates.joined(separator: ","))]}"#) }
    #expect(try await hevy.client.exercises() == [CatalogExercise(title: "x", muscle: "chest", otherMuscles: [], pattern: .push, hevyTemplateID: "T1")])
}

@Test func refusesToSendUnlinkedExercises() async {
    let hevy = FakeHevy { _ in (201, "{}") }
    await #expect(throws: HevyError.missingTemplate(["Bench"])) { try await hevy.client.send(workout(template: nil)) }
    #expect(await hevy.requests.isEmpty)
}

@Test(arguments: [
    (401, HevyError.unauthorized), (403, .unauthorized), (429, .rateLimited), (400, .server(400)), (500, .server(500)),
    (200, .invalidResponse),
])
func reportsErrorsWithoutRetrying(status: Int, error: HevyError) async {
    let hevy = FakeHevy { _ in (status, "<html>") }
    await #expect(throws: error) { try await hevy.client.routines() }
    #expect(await hevy.requests.count == 1)
}

@Test func readsHandWrittenPlan() throws {
    let url = try #require(Bundle.module.url(forResource: "plan-example", withExtension: "json"))
    let plan = try JSONDecoder().decode(Plan.self, from: Data(contentsOf: url))
    #expect(plan.exercises[0].sets == [
        PlannedSet(reps: 12, weightKg: 20, type: .warmup), PlannedSet(reps: 8, weightKg: 60), PlannedSet(reps: nil, weightKg: 60),
    ])
    #expect(try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(plan)) == plan)
}
