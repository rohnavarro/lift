import Foundation
import Testing
@testable import Core

@Test func theProfileHoldsOnlyWhatWasSet() throws {
    let name = "profile-test-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(PersonalProfile.encoded(defaults, shared: nil) == nil)

    defaults.set("I go.", forKey: "oath")
    defaults.set("Trains in the evening.", forKey: PersonalProfile.memoryKey)
    defaults.set(70.5, forKey: "goal.weightKg")
    defaults.set(false, forKey: "goal.male")
    defaults.set(180, forKey: ScaleProfile.heightKey)
    let data = try #require(PersonalProfile.encoded(defaults, shared: defaults))
    #expect(String(decoding: data, as: UTF8.self)
        == #"{"body":{"heightCm":180},"goal":{"male":false,"weightKg":70.5},"memory":"Trains in the evening.","oath":"I go."}"#)
    // The same answers must give the same bytes, or the file would go again at every sync.
    #expect(PersonalProfile.encoded(defaults, shared: defaults) == data)
}

/// The `meals` and `water` views of server/lift_server.py read these names.
@Test func theFoodLogIsWrittenAsTheServerReadsIt() throws {
    var log = FoodLog()
    let food = Food(id: "user:1", name: "Bread", brand: "Home", source: .user, per100g: Nutrients(kcal: 250, protein: 9, carbs: 50, fat: 3))
    log.log(FoodEntry(food: food, grams: 40, meal: .breakfast, at: Date(timeIntervalSinceReferenceDate: 800_000_000)))
    log.drink(WaterBottle(at: Date(timeIntervalSinceReferenceDate: 800_000_060)))
    let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(log)) as? [String: Any])
    let entry = try #require((json["entries"] as? [[String: Any]])?.first)
    #expect(entry["at"] as? Double == 800_000_000)
    #expect(entry["meal"] as? String == "breakfast")
    #expect(entry["grams"] as? Double == 40)
    let written = try #require(entry["food"] as? [String: Any])
    #expect(written["name"] as? String == "Bread" && written["brand"] as? String == "Home" && written["source"] as? String == "user")
    #expect(Set((written["per100g"] as? [String: Any] ?? [:]).keys) == ["kcal", "protein", "carbs", "fat"])
    #expect((json["water"] as? [[String: Any]])?.first?["at"] as? Double == 800_000_060)
}
