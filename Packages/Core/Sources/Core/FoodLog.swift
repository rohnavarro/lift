import Foundation

extension Nutrients {
    public static func + (l: Nutrients, r: Nutrients) -> Nutrients {
        Nutrients(kcal: l.kcal + r.kcal, protein: l.protein + r.protein, carbs: l.carbs + r.carbs, fat: l.fat + r.fat)
    }

    public func scaled(_ f: Double) -> Nutrients { Nutrients(kcal: kcal * f, protein: protein * f, carbs: carbs * f, fat: fat * f) }
}

extension Food {
    public func nutrients(grams: Double) -> Nutrients { per100g.scaled(grams / 100) }
}

extension FoodEntry {
    public var nutrients: Nutrients { food.nutrients(grams: grams) }
}

extension NutritionGoal {
    /// Mifflin-St Jeor × activity + delta; protein 2 g/kg, fat 0.8 g/kg, carbs the rest.
    public static func suggested(weightKg: Double, heightCm: Double, age: Int, male: Bool, activity: Double = 1.4, deltaKcal: Double = 0) -> NutritionGoal {
        let rest = 10 * weightKg + 6.25 * heightCm - 5 * Double(age) + (male ? 5 : -161)
        let kcal = (rest * activity + deltaKcal).rounded()
        let protein = (2 * weightKg).rounded(), fat = (0.8 * weightKg).rounded()
        let carbs = max(0, (kcal - 4 * protein - 9 * fat) / 4).rounded()
        return NutritionGoal(daily: Nutrients(kcal: kcal, protein: protein, carbs: carbs, fat: fat))
    }

    /// The numbers to keep over `suggestion` because the user typed them; nil when the goal follows it.
    /// A goal without the flag counts as typed when it differs from the suggestion, so nothing is overwritten.
    public func typed(over suggestion: Nutrients) -> Nutrients? { custom ?? (daily != suggestion) ? daily : nil }
}

extension Nutrients {
    /// Two AI reads of the same dish, per 100 g: energy within 15% (10 kcal for very light foods) and each macro within 5 g.
    /// Wide enough for the estimate to wobble, narrow enough to tell fried from grilled, whole milk from skimmed or soda from diet soda.
    func isClose(to other: Nutrients) -> Bool {
        abs(kcal - other.kcal) <= max(10, 0.15 * kcal) && abs(protein - other.protein) <= 5 && abs(carbs - other.carbs) <= 5 && abs(fat - other.fat) <= 5
    }
}

/// A food eaten often, with the amount usually eaten.
public struct UsualFood: Equatable, Sendable {
    /// The latest copy logged.
    public var food: Food
    public var grams: Double
    public var portion: Portion?
    /// Times it was logged.
    public var count: Int
}

/// Everything eaten, the goal and the foods the user made, kept in one JSON file.
public struct FoodLog: Codable, Equatable, Sendable {
    public var entries: [FoodEntry] = []
    public var goal: NutritionGoal?
    /// Foods that are not in the bundled list (estimates, typed, scanned labels), so they can be found again.
    public var myFoods: [Food] = []
    /// Optional, so files saved before water tracking still decode.
    public var water: [WaterBottle]?

    public init() {}

    /// Oldest first.
    public func entries(on day: String) -> [FoodEntry] { entries.filter { Days.key($0.at) == day }.sorted { $0.at < $1.at } }

    public func total(on day: String) -> Nutrients { entries(on: day).reduce(.zero) { $0 + $1.nutrients } }

    /// How long until an entry counts half as much.
    private static let halfLife: TimeInterval = 30 * 86_400

    private struct Amount: Hashable {
        var grams: Double
        var portion: Portion?
    }

    /// Most eaten first, recent entries weighing more; the amount is the one used most, the latest on a tie.
    public func usual(limit: Int = 30, meal: Meal? = nil, now: Date = .now) -> [UsualFood] {
        let eaten = entries.filter { meal == nil || $0.meal == meal }.sorted { $0.at < $1.at }
        return Dictionary(grouping: eaten, by: \.food.id).values
            .map { group -> (usual: UsualFood, weight: Double) in
                let amounts = Dictionary(grouping: group) { Amount(grams: $0.grams, portion: $0.portion) }
                let amount = amounts.max { ($0.value.count, $0.value.last!.at) < ($1.value.count, $1.value.last!.at) }!.key
                let weight = group.reduce(0) { $0 + pow(0.5, max(0, now.timeIntervalSince($1.at)) / Self.halfLife) }
                return (UsualFood(food: group.last!.food, grams: amount.grams, portion: amount.portion, count: group.count), weight)
            }
            .sorted { $0.weight != $1.weight ? $0.weight > $1.weight : $0.usual.food.name < $1.usual.food.name }
            .prefix(limit).map(\.usual)
    }

    /// A new estimate of a dish estimated before takes that food's id, so it becomes a usual one. The numbers are the new ones.
    /// Matched here, not when the estimate arrives, so the name the user corrected in the review is the one compared.
    public mutating func log(_ entry: FoodEntry) {
        var entry = entry
        if let known = estimatedBefore(entry.food) {
            entry.food.id = known.id
            if entry.food.portions.isEmpty { entry.food.portions = known.portions }
        }
        entries.append(entry)
        keep(entry.food)
    }

    private func estimatedBefore(_ food: Food) -> Food? {
        guard food.source == .estimate, !myFoods.contains(where: { $0.id == food.id }) else { return nil }
        let name = FoodCatalog.Key.words(food.name)
        return myFoods.first { $0.source == .estimate && FoodCatalog.Key.words($0.name) == name && $0.per100g.isClose(to: food.per100g) }
    }

    /// Adds the foods not here yet, by id. One already here stays, with any correction made on the phone.
    public mutating func merge(_ foods: [Food]) {
        var known = Set(myFoods.map(\.id))
        myFoods += foods.filter { known.insert($0.id).inserted }
    }

    public mutating func update(_ entry: FoodEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index] = entry
        keep(entry.food)
    }

    public mutating func remove(_ id: UUID) { entries.removeAll { $0.id == id } }

    /// Table foods are always in the bundled list; any other food is kept, latest version wins.
    private mutating func keep(_ food: Food) {
        guard food.source != .table else { return }
        if let index = myFoods.firstIndex(where: { $0.id == food.id }) { myFoods[index] = food } else { myFoods.append(food) }
    }
}

/// The food log, kept in one JSON file in the App Group, like `CommitmentStore`.
/// Every change reads the file again first, so writes from other processes are kept.
public final class FoodLogStore: @unchecked Sendable {
    /// Posted on the thread that made the change; the object is the store.
    public static let didChange = Notification.Name("FoodLogStore.didChange")
    public static let shared = FoodLogStore(url: defaultURL)

    public let url: URL
    private let lock = NSLock()
    private var stored: FoodLog

    public init(url: URL) {
        self.url = url
        stored = Self.load(url)
    }

    public var log: FoodLog { lock.withLock { stored } }

    public func change(_ body: (inout FoodLog) -> Void) {
        let changed = lock.withLock {
            // A file that exists but cannot be read (locked before the first unlock, damaged) is never overwritten.
            let old: FoodLog
            if FileManager.default.fileExists(atPath: url.path) {
                guard let read = try? JSONDecoder().decode(FoodLog.self, from: Data(contentsOf: url)) else { return false }
                old = read
            } else {
                old = FoodLog()
            }
            var log = old
            body(&log)
            let changed = log != old
            if changed {
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                // shortcut: a failed write (disk full) loses this change, which is not worth more than a retry by the caller.
                try? JSONEncoder().encode(log).write(to: url, options: .atomic)
            }
            stored = log
            return changed
        }
        if changed { NotificationCenter.default.post(name: Self.didChange, object: self) }
    }

    private static func load(_ url: URL) -> FoodLog {
        (try? JSONDecoder().decode(FoodLog.self, from: Data(contentsOf: url))) ?? FoodLog()
    }

    /// The App Group container, or the app's own folder where the group is missing (unsigned builds, Linux).
    private static var defaultURL: URL {
        #if canImport(Darwin)
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: CommitmentStore.appGroup) {
            return group.appending(path: "food-log.json")
        }
        #endif
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "food-log.json")
    }
}

/// The bundled foods, searched the way people type: no accents, no capitals, the start of each word.
public struct FoodCatalog: Sendable {
    public var foods: [Food] { didSet { keys = foods.map(Key.init) } }
    /// Folded once, so each keystroke only folds the query.
    private var keys: [Key]

    public init(foods: [Food]) {
        self.foods = foods
        keys = foods.map(Key.init)
    }

    public static func load(_ url: URL) throws -> FoodCatalog {
        FoodCatalog(foods: try JSONDecoder().decode([Food].self, from: Data(contentsOf: url)))
    }

    public func food(id: String) -> Food? { foods.first { $0.id == id } }
    public func food(barcode: String) -> Food? { foods.first { $0.barcode == barcode } }

    /// Usual foods first (most logged), then the user's, then names starting with the query, then shorter names.
    /// An empty query gives the usual foods.
    public func search(_ query: String, mine: [Food] = [], usual: [UsualFood] = [], limit: Int = 40) -> [Food] {
        let words = Key.words(query)
        // Mine come first so they win on the same id; a usual food's own copy only when it is nowhere else.
        var seen = Set<String>()
        var candidates = mine.map { ($0, Key($0)) } + zip(foods, keys) + usual.map { ($0.food, Key($0.food)) }
        candidates.removeAll { !seen.insert($0.0.id).inserted }
        let counts = Dictionary(usual.map { ($0.food.id, $0.count) }, uniquingKeysWith: max)
        if words.isEmpty {
            let byID = Dictionary(uniqueKeysWithValues: candidates.map { ($0.0.id, $0.0) })
            return usual.compactMap { byID[$0.food.id] }.prefix(limit).map { $0 }
        }
        let mineIDs = Set(mine.map(\.id)), phrase = words.joined(separator: " ")
        func rank(_ food: Food, _ key: Key) -> (Int, Int, Int, Int, Int, String) {
            (-(counts[food.id] ?? 0), mineIDs.contains(food.id) ? 0 : 1, key.name.hasPrefix(phrase) ? 0 : 1, food.name.count,
             food.source == .table ? 0 : food.source == .label ? 1 : 2, food.name)
        }
        return candidates.filter { $0.1.matches(words) }.sorted { rank($0.0, $0.1) < rank($1.0, $1.1) }.prefix(limit).map(\.0)
    }

    fileprivate struct Key: Sendable {
        /// The name's words joined by spaces.
        var name: String
        /// Words of the name and the brand.
        var words: [String]

        init(_ food: Food) {
            name = Self.words(food.name).joined(separator: " ")
            words = Self.words(food.name + " " + (food.brand ?? ""))
        }

        static func words(_ text: String) -> [String] {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
                .split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }

        func matches(_ query: [String]) -> Bool { query.allSatisfy { q in words.contains { $0.hasPrefix(q) } } }
    }
}
