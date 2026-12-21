import Foundation

// Calorie tracking: the shared model. The phone UI, the capture code and the server all speak these types.

/// Energy and macros, for some amount of a food.
public struct Nutrients: Codable, Equatable, Hashable, Sendable {
    public var kcal: Double
    public var protein: Double
    public var carbs: Double
    public var fat: Double

    public init(kcal: Double, protein: Double, carbs: Double, fat: Double) {
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
    }

    public static let zero = Nutrients(kcal: 0, protein: 0, carbs: 0, fat: 0)
}

/// A household measure of a food, such as "1 fatia" or "1 concha".
public struct Portion: Codable, Equatable, Hashable, Sendable {
    public var label: String
    public var grams: Double

    public init(label: String, grams: Double) {
        self.label = label
        self.grams = grams
    }
}

/// A food that can be logged. Values are per 100 g (or 100 ml for drinks).
public struct Food: Codable, Equatable, Hashable, Identifiable, Sendable {
    public enum Source: String, Codable, Sendable {
        /// TACO/TBCA: home food, the most trusted.
        case table
        /// A branded product, from its label (MyFitnessPal history or Open Food Facts).
        case label
        /// Made up by the AI from a photo or a description.
        case estimate
        /// Typed or corrected by the user.
        case user
    }

    /// Stable: "taco:<n>", "off:<barcode>", "mfp:<id>" or a UUID for the user's own.
    public var id: String
    public var name: String
    public var brand: String?
    public var barcode: String?
    public var source: Source
    public var per100g: Nutrients
    /// Household measures, most used first. Grams are always available as well.
    public var portions: [Portion]

    public init(id: String, name: String, brand: String? = nil, barcode: String? = nil, source: Source, per100g: Nutrients, portions: [Portion] = []) {
        self.id = id
        self.name = name
        self.brand = brand
        self.barcode = barcode
        self.source = source
        self.per100g = per100g
        self.portions = portions
    }
}

public enum Meal: String, Codable, CaseIterable, Sendable {
    case breakfast, lunch, snack, dinner
}

/// One food eaten: a copy of the food, so later edits to it don't rewrite history.
public struct FoodEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var food: Food
    public var grams: Double
    /// The measure it was logged in, to show "2 fatias" instead of "40 g".
    public var portion: Portion?
    public var meal: Meal
    public var at: Date

    public init(id: UUID = UUID(), food: Food, grams: Double, portion: Portion? = nil, meal: Meal, at: Date) {
        self.id = id
        self.food = food
        self.grams = grams
        self.portion = portion
        self.meal = meal
        self.at = at
    }
}

/// The daily target.
public struct NutritionGoal: Codable, Equatable, Sendable {
    public var daily: Nutrients
    /// Typed over the suggestion; nil in goals saved before this was recorded.
    public var custom: Bool?

    public init(daily: Nutrients, custom: Bool? = nil) {
        self.daily = daily
        self.custom = custom
    }
}

/// What the server answers to a photo or a description: POST <server address, which ends in the secret>/food/estimate.
/// Request JSON: {"text": "...", "image": "<base64 jpeg>", "meal": "lunch"}; either text or image, or both.
public struct FoodEstimate: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        /// The food as eaten, in Portuguese: "Feijão preto com caldo".
        public var name: String
        public var grams: Double
        /// Household measure the AI saw, if any: "1 concha".
        public var portion: String?
        /// Per 100 g.
        public var per100g: Nutrients
        /// The id of the matching food in the bundled list ("taco:…", "mfp:…"), when there is one: its numbers win.
        public var match: String?
        /// 0…1: how sure the AI is about what and how much.
        public var confidence: Double

        public init(name: String, grams: Double, portion: String? = nil, per100g: Nutrients, match: String? = nil, confidence: Double) {
            self.name = name
            self.grams = grams
            self.portion = portion
            self.per100g = per100g
            self.match = match
            self.confidence = confidence
        }
    }

    public var items: [Item]
    /// One short line, only when something needs the user's attention: "Não deu para ver se tem óleo".
    public var note: String?

    public init(items: [Item], note: String? = nil) {
        self.items = items
        self.note = note
    }
}
