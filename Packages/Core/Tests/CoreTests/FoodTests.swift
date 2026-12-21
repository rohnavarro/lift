import Foundation
import Testing
@testable import Core

private let rice = Food(id: "taco:arroz-tipo-1-cozido", name: "Arroz, tipo 1, cozido", source: .table,
                        per100g: Nutrients(kcal: 128, protein: 2.5, carbs: 28, fat: 0.2), portions: [Portion(label: "1 colher de servir", grams: 45)])
private let bean = Food(id: "taco:feijao-preto-caseiro", name: "Feijão preto caseiro (com caldo e óleo)", source: .table,
                        per100g: Nutrients(kcal: 73, protein: 4.4, carbs: 14, fat: 1.7))
private let beanRaw = Food(id: "taco:feijao-preto-cru", name: "Feijão, preto, cru", source: .table, per100g: Nutrients(kcal: 324, protein: 21, carbs: 58, fat: 1.2))
private let coke = Food(id: "mfp:1", name: "Coca-Cola", brand: "Coca-Cola", source: .label, per100g: Nutrients(kcal: 42, protein: 0, carbs: 10.6, fat: 0))
private let pasta = Food(id: UUID().uuidString, name: "Macarrão da vó", source: .estimate, per100g: Nutrients(kcal: 180, protein: 6, carbs: 30, fat: 4))

private func at(_ day: String, hour: Int = 12) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    let parts = day.split(separator: "-").map { Int($0)! }
    return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: hour))!
}

@Test func nutrientsScaleWithGrams() {
    #expect(rice.nutrients(grams: 150).kcal == 192 && rice.nutrients(grams: 150).carbs == 42)
    #expect(Nutrients(kcal: 1, protein: 2, carbs: 3, fat: 4) + .zero == Nutrients(kcal: 1, protein: 2, carbs: 3, fat: 4))
    #expect(FoodEntry(food: bean, grams: 200, meal: .lunch, at: .now).nutrients.kcal == 146)
}

@Test func totalsAreKeptPerDay() {
    var log = FoodLog()
    log.log(FoodEntry(food: rice, grams: 100, meal: .lunch, at: at("2026-12-20")))
    log.log(FoodEntry(food: bean, grams: 100, meal: .lunch, at: at("2026-12-20", hour: 13)))
    log.log(FoodEntry(food: rice, grams: 50, meal: .dinner, at: at("2026-12-21")))
    #expect(log.entries(on: "2026-12-20").map(\.food.id) == [rice.id, bean.id])
    #expect(log.total(on: "2026-12-20").kcal == 201)
    #expect(log.total(on: "2026-12-21").kcal == 64)
    #expect(log.total(on: "2026-12-22") == .zero)
}

@Test func usualFoodsAreTheMostEatenWithTheirUsualAmount() {
    var log = FoodLog()
    let now = at("2026-12-21")
    let spoon = Portion(label: "1 colher de servir", grams: 45)
    for days in 0..<3 { log.log(FoodEntry(food: rice, grams: 90, portion: spoon, meal: .lunch, at: now.addingTimeInterval(Double(-days) * 86_400))) }
    log.log(FoodEntry(food: rice, grams: 200, meal: .dinner, at: now))
    // Eaten more often, but long ago.
    for days in 200..<206 { log.log(FoodEntry(food: bean, grams: 140, meal: .lunch, at: now.addingTimeInterval(Double(-days) * 86_400))) }
    log.log(FoodEntry(food: coke, grams: 350, meal: .snack, at: now))

    let usual = log.usual(now: now)
    #expect(usual.map(\.food.id) == [rice.id, coke.id, bean.id])
    #expect(usual[0].count == 4 && usual[0].grams == 90 && usual[0].portion == spoon)
    #expect(log.usual(limit: 1, meal: .snack, now: now).map(\.food.id) == [coke.id])
}

@Test func foodsThatAreNotInTheTableAreKept() {
    var log = FoodLog()
    let entry = FoodEntry(food: pasta, grams: 300, meal: .dinner, at: .now)
    log.log(entry)
    log.log(FoodEntry(food: rice, grams: 100, meal: .lunch, at: .now))
    #expect(log.myFoods == [pasta])
    var fixed = entry
    fixed.food.per100g.kcal = 150
    fixed.food.source = .user
    log.update(fixed)
    #expect(log.myFoods == [fixed.food])
    #expect(log.entries.count == 2)
    log.remove(entry.id)
    #expect(log.entries.map(\.food.id) == [rice.id])
    #expect(log.myFoods.count == 1)
}

@Test func theSameDishEstimatedAgainIsTheSameFood() {
    var log = FoodLog()
    func estimate(_ name: String, kcal: Double, protein: Double = 6, portions: [Portion] = []) -> Food {
        Food(id: UUID().uuidString, name: name, source: .estimate, per100g: Nutrients(kcal: kcal, protein: protein, carbs: 30, fat: 4), portions: portions)
    }
    func add(_ food: Food) { log.log(FoodEntry(food: food, grams: 300, meal: .dinner, at: .now)) }
    let plate = Portion(label: "1 prato", grams: 300)
    let first = estimate("Macarrão da vó", kcal: 180, portions: [plate])
    add(first)
    add(estimate("macarrao  DA VO", kcal: 200))
    #expect(log.entries.map(\.food.id) == [first.id, first.id])
    #expect(log.myFoods.count == 1 && log.myFoods[0].per100g.kcal == 200 && log.myFoods[0].portions == [plate])
    #expect(log.usual().map(\.count) == [2])
    // Too different in energy or in a macro, or another name: another food.
    add(estimate("Macarrão da vó", kcal: 260))
    add(estimate("Macarrão da vó", kcal: 200, protein: 14))
    add(estimate("Macarrão", kcal: 200))
    #expect(log.myFoods.count == 4)
}

@Test func theGoalFollowsTheSuggestionUntilTyped() {
    let suggestion = NutritionGoal.suggested(weightKg: 80, heightCm: 180, age: 30, male: true).daily
    let other = Nutrients(kcal: 2000, protein: 150, carbs: 200, fat: 60)
    #expect(NutritionGoal(daily: other, custom: false).typed(over: suggestion) == nil)
    #expect(NutritionGoal(daily: suggestion, custom: true).typed(over: other) == suggestion)
    // Saved without the flag.
    #expect(NutritionGoal(daily: suggestion).typed(over: suggestion) == nil)
    #expect(NutritionGoal(daily: other).typed(over: suggestion) == other)
}

@Test func theStoreKeepsTheLogOnDisk() {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/food-log.json")
    let store = FoodLogStore(url: url)
    let goal = NutritionGoal(daily: Nutrients(kcal: 2000, protein: 150, carbs: 200, fat: 60))
    store.change {
        $0.log(FoodEntry(food: pasta, grams: 300, meal: .dinner, at: Date(timeIntervalSince1970: 1_800_000_000)))
        $0.goal = goal
    }
    let reopened = FoodLogStore(url: url).log
    #expect(reopened == store.log)
    #expect(reopened.goal == goal && reopened.myFoods == [pasta] && reopened.entries.count == 1)
}

@Test func searchIsLikeTyping() {
    let catalog = FoodCatalog(foods: [beanRaw, bean, rice, coke])
    #expect(catalog.search("feijao preto").map(\.id) == [beanRaw.id, bean.id])
    #expect(catalog.search("FEIJÃO pre").count == 2)
    #expect(catalog.search("arr coz").map(\.id) == [rice.id])
    #expect(catalog.search("eijao").isEmpty)
    #expect(catalog.search("coca").map(\.id) == [coke.id])

    let log = { var log = FoodLog(); log.log(FoodEntry(food: bean, grams: 140, meal: .lunch, at: .now)); return log }()
    #expect(catalog.search("feijao", usual: log.usual()).map(\.id) == [bean.id, beanRaw.id])
    #expect(catalog.search("", usual: log.usual()).map(\.id) == [bean.id])
    #expect(catalog.search("").isEmpty)

    var mine = rice
    mine.name = "Arroz da casa"
    #expect(catalog.search("arroz", mine: [mine, pasta]).map(\.name) == ["Arroz da casa"])
    #expect(catalog.search("macarrao", mine: [mine, pasta]).map(\.id) == [pasta.id])
}

@Test func suggestedGoal() {
    // 80 kg, 180 cm, 30 years: 1780 kcal at rest.
    let goal = NutritionGoal.suggested(weightKg: 80, heightCm: 180, age: 30, male: true, deltaKcal: -500)
    #expect(goal.daily == Nutrients(kcal: 1992, protein: 160, carbs: 194, fat: 64))
    #expect(NutritionGoal.suggested(weightKg: 60, heightCm: 165, age: 30, male: false, activity: 1).daily.kcal == 1320)
}

@Test func theBundledFoodsDecode() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../../Shared/Foods/foods.json").standardizedFileURL
    let catalog = try FoodCatalog.load(url)
    #expect(catalog.foods.count > 500)
    #expect(catalog.food(id: "taco:feijao-preto-caseiro")?.portions.first?.label == "1 concha média")
    #expect(catalog.search("pao frances").first?.id == "taco:pao-trigo-frances")
    // Branded foods are personal: they come from the owner's server, never from the public list.
    #expect(catalog.foods.allSatisfy { $0.source == .table })
}

@Test func mergingFoodsSkipsTheOnesAlreadyHere() {
    var log = FoodLog()
    var corrected = coke
    corrected.name = "Coca"
    log.merge([corrected])
    var other = coke
    other.id = "mfp:2"
    log.merge([coke, other, other])
    #expect(log.myFoods == [corrected, other])
}
