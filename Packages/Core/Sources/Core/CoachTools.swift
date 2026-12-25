import Foundation

/// What Kilo can look up, taken from the app's stores when a message is sent.
public struct CoachRecords: Sendable {
    public var now: Date
    public var workouts: [CompletedWorkout]
    public var plans: [Plan]
    /// Hevy's exercises, to fill in a new exercise of a proposed plan.
    public var catalog: [CatalogExercise]
    public var food: FoodLog
    public var weighings: [Weighing]
    public var days: [String: CommitmentDay]
    public var rules: CommitmentRules
    public var oath: String?

    public init(
        now: Date = Date(), workouts: [CompletedWorkout] = [], plans: [Plan] = [], catalog: [CatalogExercise] = [], food: FoodLog = FoodLog(),
        weighings: [Weighing] = [], days: [String: CommitmentDay] = [:], rules: CommitmentRules, oath: String? = nil
    ) {
        self.now = now
        self.workouts = workouts
        self.plans = plans
        self.catalog = catalog
        self.food = food
        self.weighings = weighings
        self.days = days
        self.rules = rules
        self.oath = oath
    }

    var today: String { Days.key(now) }
}

/// A change Kilo proposes. The app shows it as a card and applies it only after the user taps Confirm.
public enum CoachChange: Equatable, Sendable {
    case oath(String)
    /// A new plan, or a new version of one with the same id.
    case plan(Plan, isNew: Bool)
    /// A new entry, or a new version of one with the same id.
    case meal(FoodEntry, isNew: Bool)
    /// Bottles of water drunk now.
    case water(Int)
    /// A workout to start right away; the plan is not saved.
    case start(Plan)
}

public struct CoachProposal: Identifiable, Equatable, Sendable {
    /// The tool_use id.
    public var id: String
    public var change: CoachChange
}

/// Kilo's tools. Reading runs at once; writing only proposes. There is deliberately no tool for the commitment's rules
/// (days, goal, radius, vacations), the apps let through, unlocking the phone or the PC, or deleting anything.
public enum CoachTools {
    /// Fixed order: the list is part of the cached prefix.
    public static let all: [ClaudeClient.Tool] = [
        tool("get_workouts", "The user's recorded workouts in detail, newest first: exercises and every set (weight × reps, set type, what the sensor counted when it differs, and how big the last rep was compared to the first, a sign of fatigue). Filter by days and by exercise name.", #"""
        {"type":"object","properties":{"from":{"type":"string","description":"First day, yyyy-MM-dd"},"to":{"type":"string","description":"Last day, yyyy-MM-dd"},"exercise":{"type":"string","description":"Part of an exercise name; only matching exercises are listed"},"limit":{"type":"integer","description":"Most workouts to list, 1 to 20; default 5"}},"additionalProperties":false}
        """#),
        tool("get_workout_plans", "The user's workout plans (routines): id, name, and each exercise with its target sets (reps × weight) and rest.", #"""
        {"type":"object","properties":{},"additionalProperties":false}
        """#),
        tool("get_meals", "What the user ate and drank: the daily goal, each day's totals (kcal, protein, carbs, fat in g), its bottles of water and the entries with their ids. Defaults to today.", #"""
        {"type":"object","properties":{"from":{"type":"string","description":"First day, yyyy-MM-dd"},"to":{"type":"string","description":"Last day, yyyy-MM-dd; at most 31 days after from"}},"additionalProperties":false}
        """#),
        tool("get_body", "Weighings from the user's bathroom scale, newest first: weight and body composition from bioimpedance. Defaults to the last 90 days.", #"""
        {"type":"object","properties":{"from":{"type":"string","description":"First day, yyyy-MM-dd"},"to":{"type":"string","description":"Last day, yyyy-MM-dd"}},"additionalProperties":false}
        """#),
        tool("get_commitment", "The commitment: its rules in force today and any change waiting (read only), the oath, and each day in the range with its proof, emergencies and miss report. Defaults to the last 28 days.", #"""
        {"type":"object","properties":{"from":{"type":"string","description":"First day, yyyy-MM-dd"},"to":{"type":"string","description":"Last day, yyyy-MM-dd; at most 92 days after from"}},"additionalProperties":false}
        """#),
        tool("propose_oath", "Proposes saving the oath, new or renewed. The user sees it on a card and decides; nothing changes until they tap Confirm.", #"""
        {"type":"object","properties":{"text":{"type":"string","description":"The whole oath, 4 to 8 short lines"}},"required":["text"],"additionalProperties":false}
        """#),
        tool("propose_workout_plan", "Proposes a new workout plan, or a new version of one (pass its plan_id; the exercises listed replace the old ones). The user sees it on a card and decides; nothing changes until they tap Confirm.", #"""
        {"type":"object","properties":{"plan_id":{"type":"string","description":"The id from get_workout_plans, to change that plan; leave out for a new one"},"name":{"type":"string"},"exercises":{"type":"array","items":{"type":"object","properties":{"name":{"type":"string"},"rest_seconds":{"type":"integer"},"sets":{"type":"array","items":{"type":"object","properties":{"reps":{"type":"integer"},"weight_kg":{"type":"number"}},"required":["reps"],"additionalProperties":false}}},"required":["name","sets"],"additionalProperties":false}}},"required":["name","exercises"],"additionalProperties":false}
        """#),
        tool("propose_meal", "Proposes logging a food the user ate, with your estimate of its nutrients, or adjusting an entry from get_meals (pass entry_id with the new grams or meal). The user sees it on a card and decides; nothing changes until they tap Confirm.", #"""
        {"type":"object","properties":{"entry_id":{"type":"string","description":"To adjust an entry; leave out to log a new one"},"meal":{"type":"string","enum":["breakfast","lunch","snack","dinner"]},"day":{"type":"string","description":"yyyy-MM-dd; default today"},"food":{"type":"string","description":"Name, in the user's language"},"grams":{"type":"number"},"kcal":{"type":"number","description":"For the grams given"},"protein":{"type":"number"},"carbs":{"type":"number"},"fat":{"type":"number"}},"additionalProperties":false}
        """#),
        tool("propose_water", "Proposes logging water the user drank just now. The app counts only whole bottles of 2 L: for less than one, tell them to log it when the bottle is finished instead of calling this. The user sees it on a card and decides; nothing changes until they tap Confirm.", #"""
        {"type":"object","properties":{"bottles":{"type":"integer","description":"1 to 3"}},"required":["bottles"],"additionalProperties":false}
        """#),
        tool("propose_start_workout", "Proposes starting a workout right now: one of the user's plans as it is (only plan_id), or one made for the moment (name and exercises; add plan_id to adapt that plan just for today). It is not saved as a plan. Confirm opens it on screen, ready to log the sets.", #"""
        {"type":"object","properties":{"plan_id":{"type":"string","description":"The id from get_workout_plans"},"name":{"type":"string"},"exercises":{"type":"array","items":{"type":"object","properties":{"name":{"type":"string"},"rest_seconds":{"type":"integer"},"sets":{"type":"array","items":{"type":"object","properties":{"reps":{"type":"integer"},"weight_kg":{"type":"number"}},"required":["reps"],"additionalProperties":false}}},"required":["name","sets"],"additionalProperties":false}}},"additionalProperties":false}
        """#),
    ]

    private static let writes: Set = ["propose_oath", "propose_workout_plan", "propose_meal", "propose_water", "propose_start_workout"]

    /// Most list items in one result, so a wide range can't flood the chat's context.
    static let maxItems = 60

    private static func tool(_ name: String, _ description: String, _ schema: String) -> ClaudeClient.Tool {
        ClaudeClient.Tool(name: name, description: description, schema: JSON(parsing: schema)!)
    }

    /// The valid proposals in a reply, by tool_use id, in order. Invalid ones get an error result instead of a card.
    public static func proposals(in message: ClaudeClient.Message, records: CoachRecords) -> [CoachProposal] {
        message.toolUses.compactMap { use in
            guard let id = use["id"]?.string, case .success(let change)? = proposal(use, records: records) else { return nil }
            return CoachProposal(id: id, change: change)
        }
    }

    /// One tool_result per tool_use of `message`. A proposal's result tells what the user decided: `decisions[id]`
    /// true when confirmed (and applied by the app), false for "Not now", missing when they never answered.
    public static func results(for message: ClaudeClient.Message, records: CoachRecords, decisions: [String: Bool] = [:]) -> [JSON] {
        message.toolUses.map { use in
            let id = use["id"]?.string ?? ""
            switch proposal(use, records: records) {
            case .success(let change)?:
                let answer = switch decisions[id] {
                case true?:
                    if case .start = change { "The user tapped Confirm: the workout is open on their screen." } else { "The user tapped Confirm: it is saved." }
                case false?: "The user tapped Not now: nothing changed."
                case nil: "The user did not answer the card: nothing changed."
                }
                return .toolResult(id, answer)
            case .failure(let problem)?: return .toolResult(id, problem.text, isError: true)
            case nil: return .toolResult(id, read(use["name"]?.string ?? "", use["input"] ?? .object([:]), records: records))
            }
        }
    }

    struct Problem: Error { let text: String }

    /// nil for a reading tool.
    static func proposal(_ use: JSON, records: CoachRecords) -> Result<CoachChange, Problem>? {
        let name = use["name"]?.string ?? ""
        guard writes.contains(name) else { return nil }
        let input = use["input"] ?? .object([:])
        return Result {
            switch name {
            case "propose_oath": try oath(input)
            case "propose_workout_plan": try plan(input, id: use["id"]?.string ?? "", records: records)
            case "propose_water": try water(input)
            case "propose_start_workout": try start(input, id: use["id"]?.string ?? "", records: records)
            default: try meal(input, records: records)
            }
        }.mapError { $0 as? Problem ?? Problem(text: "\($0)") }
    }

    // MARK: Reading

    static func read(_ name: String, _ input: JSON, records: CoachRecords) -> String {
        let from = input["from"]?.string, to = input["to"]?.string
        for day in [from, to].compactMap({ $0 }) where !isDay(day) { return #"{"error":"days are yyyy-MM-dd"}"# }
        let value: JSON = switch name {
        case "get_workouts": workouts(from: from, to: to, exercise: input["exercise"]?.string, limit: input["limit"]?.number, records)
        case "get_workout_plans": .object(["plans": .array(records.plans.map(plan))])
        case "get_meals": meals(from: from, to: to, records)
        case "get_body": body(from: from, to: to, records)
        case "get_commitment": commitment(from: from, to: to, records)
        default: .object(["error": "unknown tool"])
        }
        return value.text
    }

    private static func workouts(from: String?, to: String?, exercise: String?, limit: Double?, _ records: CoachRecords) -> JSON {
        let limit = min(20, max(1, Int(limit ?? 5)))
        let found = records.workouts
            .filter { (from ?? "") <= Days.key($0.startedAt) && Days.key($0.startedAt) <= (to ?? "9999") }
            .sorted { $0.startedAt > $1.startedAt }
            .compactMap { workout -> (CompletedWorkout, [CompletedExercise])? in
                let exercises = workout.exercises.filter { done in exercise.map { fold(done.name).contains(fold($0)) } ?? true }
                return exercises.isEmpty ? nil : (workout, exercises)
            }
        var listed: [JSON] = [], sets = 0
        for (workout, exercises) in found.prefix(limit) where sets < maxItems * 2 {
            sets += exercises.reduce(0) { $0 + $1.sets.count }
            listed.append(.object([
                "day": .string(Days.key(workout.startedAt)), "title": .string(workout.title),
                "minutes": .number((workout.endedAt.timeIntervalSince(workout.startedAt) / 60).rounded()),
                "exercises": .array(exercises.map { .object(["name": .string($0.name), "sets": .array($0.sets.map(set))]) }),
            ]))
        }
        return .object(["workouts": .array(listed), "more": .number(Double(found.count - listed.count))])
    }

    /// "60kg×8", then the set type, what the sensor counted and the last rep's size when there is something to say.
    private static func set(_ set: CompletedSet) -> JSON {
        var text = (set.weightKg.map { "\(number($0))kg×" } ?? "") + "\(set.reps)"
        if let type = set.type, type != .normal { text += " \(type.rawValue)" }
        if let counted = set.counted, counted != set.reps { text += ", sensor counted \(counted)" }
        if let last = set.repSizes?.last, (set.repSizes?.count ?? 0) > 1 { text += ", last rep \(Int((last * 100).rounded()))% of the first" }
        return .string(text)
    }

    private static func plan(_ plan: Plan) -> JSON {
        .object([
            "id": .string(plan.id), "name": .string(plan.name),
            "exercises": .array(plan.exercises.map { exercise in
                .object([
                    "name": .string(exercise.name), "rest_seconds": .number(Double(exercise.restSeconds)),
                    "sets": .array(exercise.sets.map { set in
                        .string("\(set.reps.map(String.init) ?? "?")" + (set.weightKg.map { "×\(number($0))kg" } ?? "")
                            + (set.type.map { $0 == .normal ? "" : " \($0.rawValue)" } ?? ""))
                    }),
                ])
            }),
        ])
    }

    private static func meals(from: String?, to: String?, _ records: CoachRecords) -> JSON {
        let first = from ?? to ?? records.today
        let last = min(to ?? from ?? records.today, Days.adding(31, to: first))
        var days: [JSON] = [], listed = 0
        var day = last
        while day >= first {
            let entries = records.food.entries(on: day)
            let bottles = records.food.bottles(on: day).count
            if !entries.isEmpty || bottles > 0 {
                var item: [String: JSON] = [
                    "day": .string(day), "total": nutrients(records.food.total(on: day)), "water_bottles": .number(Double(bottles)),
                ]
                if listed + entries.count <= maxItems {
                    listed += entries.count
                    item["entries"] = .array(entries.map { entry in
                        .object([
                            "id": .string(entry.id.uuidString), "meal": .string(entry.meal.rawValue), "food": .string(entry.food.name),
                            "grams": .number(entry.grams.rounded()), "kcal": .number(entry.nutrients.kcal.rounded()),
                        ])
                    })
                }
                days.append(.object(item))
            }
            day = Days.adding(-1, to: day)
        }
        return .object(["goal": records.food.goal.map { nutrients($0.daily) } ?? .null, "days": .array(days)])
    }

    private static func nutrients(_ n: Nutrients) -> JSON {
        .object(["kcal": .number(n.kcal.rounded()), "protein": .number(n.protein.rounded()), "carbs": .number(n.carbs.rounded()), "fat": .number(n.fat.rounded())])
    }

    private static func body(from: String?, to: String?, _ records: CoachRecords) -> JSON {
        let first = from ?? Days.adding(-90, to: records.today)
        let found = records.weighings.filter { first <= Days.key($0.date) && Days.key($0.date) <= (to ?? "9999") }.sorted { $0.date > $1.date }
        return .object([
            "weighings": .array(found.prefix(maxItems).map { weighing in
                var item: [String: JSON] = ["day": .string(Days.key(weighing.date)), "kg": .number(weighing.weightKg)]
                if let c = weighing.composition {
                    item["fat_percent"] = .number(round1(c.fatPercent))
                    item["muscle_kg"] = .number(round1(c.muscleKg))
                    item["water_percent"] = .number(round1(c.waterPercent))
                    item["visceral_fat"] = .number(Double(c.visceralFat))
                    item["bmr_kcal"] = .number(Double(c.bmrKcal))
                }
                return .object(item)
            }),
            "more": .number(Double(max(0, found.count - maxItems))),
        ])
    }

    private static func commitment(from: String?, to: String?, _ records: CoachRecords) -> JSON {
        let rules = records.rules
        let last = to ?? records.today
        let first = max(from ?? Days.adding(-27, to: last), Days.adding(-91, to: last))
        var days: [JSON] = []
        var day = last
        while day >= first {
            let record = records.days[day] ?? CommitmentDay()
            var item: [String: JSON] = [
                "day": .string(day),
                "plan": .string(rules.isVacation(day) ? "vacation" : rules.isTrainingDay(day) ? "training" : "rest"),
                "proof": .string(["none", "left home", "at the gym", "workout"][record.counted.rawValue]),
            ]
            if !record.emergencies.isEmpty {
                item["emergencies"] = .array(record.emergencies.map { .string("\($0.reason) (\($0.approved ? "approved" : "refused"))") })
            }
            if let review = record.review {
                item["miss_report"] = .object(["triggers": .string(review.triggers), "what_happened": .string(review.whatHappened), "plan": .string(review.plan)])
            }
            days.append(.object(item))
            day = Days.adding(-1, to: day)
        }
        let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        return .object([
            "rules": .object([
                "weekly_goal": .number(Double(rules.weeklyGoal(on: records.today))),
                "training_days": .array(rules.trainingDays(on: records.today).sorted().map { .string(names[$0 - 1]) }),
                "home_radius_m": .number(rules.homeRadiusMeters),
                "vacations": .array(rules.vacations(on: records.today).map { .string("\($0.lowerBound) to \($0.upperBound)") }),
                "changes_waiting": CoachBrief.pendingRules(rules, today: records.today).map(JSON.string) ?? .null,
            ]),
            "oath": records.oath.map(JSON.string) ?? .null,
            "days": .array(days),
        ])
    }

    // MARK: Proposals

    private static func oath(_ input: JSON) throws -> CoachChange {
        let text = (input["text"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 1000 else { throw Problem(text: "The oath must have text, at most 1000 characters.") }
        return .oath(text)
    }

    /// `id` is the tool_use id: a new plan's ids come from it, so the card shows the same plan on every redraw.
    private static func plan(_ input: JSON, id: String, records: CoachRecords) throws -> CoachChange {
        let old = try input["plan_id"]?.string.map { id in
            guard let plan = records.plans.first(where: { $0.id == id }) else { throw Problem(text: "No plan has id \(id): see get_workout_plans.") }
            return plan
        }
        let name = (input["name"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let items = input["exercises"]?.array ?? []
        guard !name.isEmpty, (1...20).contains(items.count) else { throw Problem(text: "A plan needs a name and 1 to 20 exercises.") }
        let planID = old?.id ?? "kilo-\(id)"
        let exercises = try items.enumerated().map { index, item in
            let exerciseName = (item["name"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let sets = try (item["sets"]?.array ?? []).map { set in
                guard let reps = set["reps"]?.number, (1...100).contains(reps) else { throw Problem(text: "Reps go from 1 to 100.") }
                let weight = set["weight_kg"]?.number
                guard (0...500).contains(weight ?? 0) else { throw Problem(text: "Weights go from 0 to 500 kg.") }
                return PlannedSet(reps: Int(reps), weightKg: weight)
            }
            guard !exerciseName.isEmpty, (1...10).contains(sets.count) else { throw Problem(text: "Each exercise needs a name and 1 to 10 sets.") }
            let rest = item["rest_seconds"]?.number.map { min(600, max(0, Int($0))) }
            // An exercise already in the plan keeps what the app knows about it: its Hevy id, movement and warm-up rest.
            if var kept = old?.exercises.first(where: { fold($0.name) == fold(exerciseName) }) {
                kept.sets = sets
                kept.restSeconds = rest ?? kept.restSeconds
                return kept
            }
            let known = records.catalog.first { fold($0.title) == fold(exerciseName) }
            return PlannedExercise(
                id: "\(planID)-\(index)", name: known?.title ?? exerciseName, pattern: known?.pattern, placement: Placement(for: known?.pattern),
                hevyTemplateID: known?.hevyTemplateID, restSeconds: rest ?? 90, sets: sets)
        }
        return .plan(
            Plan(id: planID, name: name, exercises: exercises, unsupported: old?.unsupported, updatedAt: records.now,
                weekdays: old?.weekdays),
            isNew: old == nil)
    }

    private static func water(_ input: JSON) throws -> CoachChange {
        guard let bottles = input["bottles"]?.number, (1...3).contains(bottles), bottles == bottles.rounded() else {
            throw Problem(text: "bottles is a whole number, 1 to 3.")
        }
        return .water(Int(bottles))
    }

    private static func start(_ input: JSON, id: String, records: CoachRecords) throws -> CoachChange {
        if input["exercises"] == nil {
            guard let plan = records.plans.first(where: { $0.id == input["plan_id"]?.string }) else {
                throw Problem(text: "Give a plan_id from get_workout_plans, or a name and exercises.")
            }
            return .start(plan)
        }
        guard case .plan(let plan, _) = try plan(input, id: id, records: records) else { throw Problem(text: "Not a workout.") }
        return .start(plan)
    }

    private static func meal(_ input: JSON, records: CoachRecords) throws -> CoachChange {
        let meal = try input["meal"]?.string.map { raw in
            guard let meal = Meal(rawValue: raw) else { throw Problem(text: "meal is breakfast, lunch, snack or dinner.") }
            return meal
        }
        let grams = input["grams"]?.number
        if let grams, !(1...5000).contains(grams) { throw Problem(text: "Grams go from 1 to 5000.") }
        if let id = input["entry_id"]?.string {
            guard var entry = records.food.entries.first(where: { $0.id.uuidString == id }) else {
                throw Problem(text: "No entry has id \(id): see get_meals.")
            }
            guard grams != nil || meal != nil else { throw Problem(text: "Give the new grams or meal.") }
            if let grams {
                entry.grams = grams
                entry.portion = nil
            }
            entry.meal = meal ?? entry.meal
            return .meal(entry, isNew: false)
        }
        let food = (input["food"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !food.isEmpty, let grams, let meal, let kcal = input["kcal"]?.number, (0...5000).contains(kcal) else {
            throw Problem(text: "A new entry needs food, meal, grams and kcal.")
        }
        let day = input["day"]?.string ?? records.today
        guard isDay(day), day <= records.today else { throw Problem(text: "day is yyyy-MM-dd, today or before.") }
        let per100g = Nutrients(
            kcal: kcal, protein: input["protein"]?.number ?? 0, carbs: input["carbs"]?.number ?? 0, fat: input["fat"]?.number ?? 0
        ).scaled(100 / grams)
        return .meal(FoodEntry(
            food: Food(id: UUID().uuidString, name: food, source: .estimate, per100g: per100g),
            grams: grams, meal: meal, at: date(day, meal: meal, now: records.now)), isNew: true)
    }

    /// Now for today; another day gets the meal's usual hour, as the Meals tab does.
    private static func date(_ day: String, meal: Meal, now: Date) -> Date {
        guard day != Days.key(now) else { return now }
        let hour = switch meal {
        case .breakfast: "08:00"
        case .lunch: "12:30"
        case .snack: "16:00"
        case .dinner: "20:00"
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: "\(day) \(hour)") ?? now
    }

    // MARK: Helpers

    private static func isDay(_ text: String) -> Bool { text.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil }
    private static func fold(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
    private static func round1(_ value: Double) -> Double { (value * 10).rounded() / 10 }
    private static func number(_ value: Double) -> String { value == value.rounded() ? String(Int(value)) : String(round1(value)) }
}

extension Coach {
    /// Most requests in one turn; the last one may only write, so a turn always ends in words.
    public static let maxToolRounds = 6

    /// One turn of the chat with tools. `history` ends with the user's message (text, tool results, or both).
    /// Returns the messages to append: Claude's, with the results of what it read in between. It stops early when Claude
    /// proposes a change: the last message then holds the proposals, waiting for the user's taps (`CoachTools.proposals`).
    /// Thinking blocks are left out of what is returned: the next turn has a new time in its prompt, which would
    /// invalidate them, and dropping all of them is always allowed.
    public static func converse(
        client: ClaudeClient, system: String, context: String?, history: [ClaudeClient.Message], records: CoachRecords
    ) async throws -> [ClaudeClient.Message] {
        var sent = history
        var added: [ClaudeClient.Message] = []
        for round in 1...maxToolRounds {
            let reply = try await client.reply(
                system: system, context: context, messages: sent, tools: CoachTools.all, toolsOff: round == maxToolRounds, maxTokens: 4000)
            let message = ClaudeClient.Message(.assistant, reply.content)
            let kept = ClaudeClient.Message(.assistant, reply.content.filter { !["thinking", "redacted_thinking"].contains($0["type"]?.string) })
            guard !kept.content.isEmpty else { throw ClaudeError.invalidResponse }
            sent.append(message)
            added.append(kept)
            guard reply.stop_reason == "tool_use", !message.toolUses.isEmpty,
                  CoachTools.proposals(in: message, records: records).isEmpty
            else { break }
            let results = ClaudeClient.Message(.user, CoachTools.results(for: message, records: records))
            sent.append(results)
            added.append(results)
        }
        return added
    }
}
