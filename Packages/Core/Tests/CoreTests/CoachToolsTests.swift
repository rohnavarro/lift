import Foundation
import Testing
@testable import Core
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Answers each request with the next reply, and keeps the bodies sent.
private actor ScriptedClaude {
    private var replies: [String]
    private(set) var sent: [Data] = []

    init(_ replies: [String]) { self.replies = replies }

    func handle(_ request: URLRequest) throws -> (Data, URLResponse) {
        sent.append(request.httpBody!)
        let body = replies.removeFirst()
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    nonisolated var bodies: [NSDictionary] { get async { await self.sent.map { try! JSONSerialization.jsonObject(with: $0) as! NSDictionary } } }

    nonisolated var client: ClaudeClient { ClaudeClient(apiKey: "k") { try await self.handle($0) } }
}

private let now = ISO8601DateFormatter().date(from: "2026-12-21T12:00:00Z")!

private let records = CoachRecords(
    now: now,
    workouts: [
        CompletedWorkout(
            title: "Push", startedAt: now.addingTimeInterval(-86_400), endedAt: now.addingTimeInterval(-86_400 + 3000),
            exercises: [
                CompletedExercise(name: "Supino reto", hevyTemplateID: nil, sets: [
                    CompletedSet(reps: 8, weightKg: 60, repSizes: [1, 0.9, 0.8]),
                    CompletedSet(reps: 6, weightKg: 62.5, counted: 7),
                ]),
                CompletedExercise(name: "Tríceps corda", hevyTemplateID: nil, sets: [CompletedSet(reps: 12, weightKg: 20)]),
            ]),
    ],
    plans: [
        Plan(id: "p1", name: "Push", exercises: [
            PlannedExercise(
                id: "e1", name: "Supino reto", pattern: .push, placement: .wrist, hevyTemplateID: "H1", restSeconds: 120,
                warmupRestSeconds: 45, sets: [PlannedSet(reps: 8, weightKg: 60)]),
        ], weekdays: [1]),
    ],
    catalog: [CatalogExercise(title: "Leg Press", pattern: .legMachine, hevyTemplateID: "H9")], rules: CommitmentRules())

private func toolUse(_ id: String, _ name: String, _ input: String) -> String {
    #"{"type":"tool_use","id":"\#(id)","name":"\#(name)","input":\#(input)}"#
}

private func reply(_ blocks: String..., stop: String) -> String {
    #"{"content":[\#(blocks.joined(separator: ","))],"stop_reason":"\#(stop)"}"#
}

private let thinking = #"{"type":"thinking","thinking":"","signature":"sig"}"#

@Test func sendsTheToolsInAFixedOrder() async throws {
    let claude = ScriptedClaude([reply(#"{"type":"text","text":"Oi"}"#, stop: "end_turn")])
    _ = try await Coach.converse(client: claude.client, system: "S", context: "Now", history: [.init(.user, "Oi")], records: records)

    let body = try #require(await claude.bodies.first)
    let tools = try #require(body["tools"] as? [NSDictionary])
    #expect(tools.map { $0["name"] as? String } == [
        "get_workouts", "get_workout_plans", "get_meals", "get_body", "get_commitment",
        "propose_oath", "propose_workout_plan", "propose_meal", "propose_water", "propose_start_workout",
    ])
    for tool in tools {
        let schema = try #require(tool["input_schema"] as? NSDictionary)
        #expect(schema["type"] as? String == "object")
        #expect(tool["description"] as? String != nil)
    }
    #expect(body["tool_choice"] == nil)
    #expect((body["output_config"] as? NSDictionary)?["effort"] as? String == "low")
    #expect(body["fallbacks"] as? String == "default")
    #expect(body["max_tokens"] as? Int == 4000)
    // A plain line still goes as a string, as before tools.
    #expect((body["messages"] as? [NSDictionary])?.first?["content"] as? String == "Oi")
}

@Test func nothingOutOfReachIsATool() {
    let names = CoachTools.all.map(\.name)
    for forbidden in ["rule", "goal", "radius", "vacation", "day", "app", "unlock", "lock", "delete", "remove", "emergency", "report"] {
        #expect(!names.contains { $0.contains(forbidden) }, "\(forbidden)")
    }
    // Every tool that changes something only proposes.
    #expect(names.allSatisfy { $0.hasPrefix("get_") || $0.hasPrefix("propose_") })
    #expect(CoachBrief(today: "2026-12-21", time: "10:00", language: "pt-BR", rules: CommitmentRules()).system.contains("Out of your reach"))
}

@Test func readsThenAnswers() async throws {
    let claude = ScriptedClaude([
        reply(thinking, #"{"type":"text","text":"Deixa eu ver."}"#, toolUse("t1", "get_workouts", #"{"exercise":"supino"}"#), stop: "tool_use"),
        reply(thinking, #"{"type":"text","text":"Ontem: 60×8 e 62,5×6."}"#, stop: "end_turn"),
    ])
    let added = try await Coach.converse(
        client: claude.client, system: "S", context: "Now", history: [.init(.user, "Meu supino?")], records: records)

    #expect(added.map(\.role) == [.assistant, .user, .assistant])
    #expect(added.last?.text == "Ontem: 60×8 e 62,5×6.")
    // Thinking is kept within the turn, and left out of what is stored.
    #expect(added.allSatisfy { !$0.content.contains { $0["type"] == "thinking" } })
    let second = try #require(await claude.bodies.last?["messages"] as? [NSDictionary])
    #expect(second.count == 3)
    let assistant = try #require(second[1]["content"] as? [NSDictionary])
    #expect(assistant.first?["type"] as? String == "thinking")
    let result = try #require((second[2]["content"] as? [NSDictionary])?.first)
    #expect(result["type"] as? String == "tool_result")
    #expect(result["tool_use_id"] as? String == "t1")
    let content = try #require(JSON(parsing: result["content"] as! String))
    let exercises = try #require(content["workouts"]?.array?.first?["exercises"]?.array)
    #expect(exercises.count == 1)
    #expect(exercises[0]["sets"] == .array(["60kg×8, last rep 80% of the first", "62.5kg×6, sensor counted 7"]))
}

@Test func aProposalWaitsForTheTap() async throws {
    let proposal = toolUse("w1", "propose_oath", #"{"text":"Eu vou."}"#)
    let claude = ScriptedClaude([
        reply(#"{"type":"text","text":"Que tal assim?"}"#, proposal, stop: "tool_use"),
        reply(#"{"type":"text","text":"Salvo!"}"#, stop: "end_turn"),
    ])
    let history = [ClaudeClient.Message(.user, "Salva meu juramento")]
    let added = try await Coach.converse(client: claude.client, system: "S", context: nil, history: history, records: records)

    // One request only: the turn stops at the proposal and nothing is applied.
    #expect(await claude.bodies.count == 1)
    let waiting = try #require(added.last)
    #expect(added.count == 1)
    #expect(CoachTools.proposals(in: waiting, records: records).map(\.change) == [.oath("Eu vou.")])

    // Before the tap the result says nothing changed; after Confirm, that it is saved.
    #expect(CoachTools.results(for: waiting, records: records).first?["content"]?.string?.contains("nothing changed") == true)
    let confirmed = ClaudeClient.Message(.user, CoachTools.results(for: waiting, records: records, decisions: ["w1": true]))
    #expect(confirmed.content.first?["content"]?.string == "The user tapped Confirm: it is saved.")
    let after = try await Coach.converse(
        client: claude.client, system: "S", context: nil, history: history + added + [confirmed], records: records)
    #expect(after.last?.text == "Salvo!")
}

@Test func anInvalidProposalIsAnErrorNotACard() {
    let message = ClaudeClient.Message(.assistant, [
        JSON(parsing: toolUse("a", "propose_workout_plan", #"{"plan_id":"nope","name":"X","exercises":[]}"#))!,
        JSON(parsing: toolUse("b", "propose_meal", #"{"entry_id":"nope","grams":100}"#))!,
        JSON(parsing: toolUse("c", "propose_oath", #"{"text":"  "}"#))!,
    ])
    #expect(CoachTools.proposals(in: message, records: records).isEmpty)
    #expect(CoachTools.results(for: message, records: records).allSatisfy { $0["is_error"] == .bool(true) })
}

@Test func editingAPlanKeepsWhatTheAppKnows() throws {
    let use = JSON(parsing: toolUse("p", "propose_workout_plan", #"""
    {"plan_id":"p1","name":"Push B","exercises":[{"name":"supino reto","sets":[{"reps":6,"weight_kg":65},{"reps":6,"weight_kg":65}]},{"name":"leg press","rest_seconds":150,"sets":[{"reps":12}]}]}
    """#))!
    guard case .plan(let plan, let isNew)? = CoachTools.proposals(in: .init(.assistant, [use]), records: records).first?.change else {
        Issue.record("no plan")
        return
    }
    #expect(!isNew)
    #expect(plan.id == "p1")
    #expect(plan.name == "Push B")
    #expect(plan.weekdays == [1])
    #expect(plan.exercises[0].id == "e1")
    #expect(plan.exercises[0].hevyTemplateID == "H1")
    #expect(plan.exercises[0].warmupRestSeconds == 45)
    #expect(plan.exercises[0].restSeconds == 120)
    #expect(plan.exercises[0].sets == [PlannedSet(reps: 6, weightKg: 65), PlannedSet(reps: 6, weightKg: 65)])
    #expect(plan.exercises[1].name == "Leg Press")
    #expect(plan.exercises[1].pattern == .legMachine)
    #expect(plan.exercises[1].placement == .phoneMachine)
    #expect(plan.exercises[1].restSeconds == 150)
}

@Test func logsAndAdjustsMeals() throws {
    var food = FoodLog()
    let rice = FoodEntry(food: Food(id: "taco:1", name: "Arroz", source: .table, per100g: Nutrients(kcal: 130, protein: 2.5, carbs: 28, fat: 0.2)),
                         grams: 150, meal: .lunch, at: now)
    food.log(rice)
    var withFood = records
    withFood.food = food

    let read = try #require(JSON(parsing: CoachTools.read("get_meals", .object([:]), records: withFood)))
    #expect(read["days"]?.array?.first?["total"]?["kcal"] == .number(195))
    #expect(read["days"]?.array?.first?["entries"]?.array?.first?["id"]?.string == rice.id.uuidString)

    let adjust = JSON(parsing: toolUse("m", "propose_meal", #"{"entry_id":"\#(rice.id.uuidString)","grams":200}"#))!
    let new = JSON(parsing: toolUse("n", "propose_meal", #"{"meal":"snack","food":"Banana","grams":120,"kcal":107,"carbs":27}"#))!
    let changes = CoachTools.proposals(in: .init(.assistant, [adjust, new]), records: withFood).map(\.change)
    guard case .meal(let adjusted, false) = changes[0], case .meal(let logged, true) = changes[1] else {
        Issue.record("\(changes)")
        return
    }
    #expect(adjusted.id == rice.id)
    #expect(adjusted.nutrients.kcal == 260)
    #expect(logged.food.source == .estimate)
    #expect(abs(logged.nutrients.kcal - 107) < 0.001)
    #expect(logged.at == now)
}

@Test func logsWaterAndStartsAWorkout() throws {
    func change(_ name: String, _ input: String) -> CoachChange? {
        CoachTools.proposals(in: .init(.assistant, [JSON(parsing: toolUse("u", name, input))!]), records: records).first?.change
    }
    #expect(change("propose_water", #"{"bottles":1}"#) == .water(1))
    #expect(change("propose_water", #"{"bottles":0.25}"#) == nil)
    #expect(change("propose_start_workout", #"{"plan_id":"p1"}"#) == .start(records.plans[0]))
    #expect(change("propose_start_workout", "{}") == nil)
    guard case .start(let hotel)? = change("propose_start_workout", #"{"name":"Hotel","exercises":[{"name":"Flexão","sets":[{"reps":15}]}]}"#) else {
        Issue.record("no workout")
        return
    }
    #expect(hotel.name == "Hotel" && hotel.exercises.count == 1)

    let use = ClaudeClient.Message(.assistant, [JSON(parsing: toolUse("u", "propose_start_workout", #"{"plan_id":"p1"}"#))!])
    #expect(CoachTools.results(for: use, records: records, decisions: ["u": true]).first?["content"]?.string?.contains("open on their screen") == true)

    var watered = records
    watered.food.drink(WaterBottle(at: now))
    let read = try #require(JSON(parsing: CoachTools.read("get_meals", .object([:]), records: watered)))
    #expect(read["days"]?.array?.first?["water_bottles"] == .number(1))
}

@Test func resultsStaySmall() {
    var many = records
    let workout = records.workouts[0]
    many.workouts = (0..<200).map { i in
        var copy = workout
        copy.startedAt = workout.startedAt.addingTimeInterval(Double(-i) * 86_400)
        copy.exercises = Array(repeating: workout.exercises[0], count: 10)
        return copy
    }
    let text = CoachTools.read("get_workouts", .object(["limit": .number(500)]), records: many)
    let listed = JSON(parsing: text)?["workouts"]?.array?.count ?? 0
    #expect(listed > 0 && listed <= 20)
    #expect(text.count < 12_000)
    let commitment = CoachTools.read("get_commitment", .object(["from": "2020-01-01"]), records: many)
    #expect((JSON(parsing: commitment)?["days"]?.array?.count ?? 0) == 92)
}
