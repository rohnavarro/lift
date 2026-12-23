import Core
import Foundation
import Observation
import SwiftUI
import UIKit

/// The food log as the Meals tab sees it: the shared store, the bundled food list and the day on screen.
@MainActor
@Observable
final class Nutrition {
    private(set) var log = FoodLogStore.shared.log {
        didSet {
            usuals = [:]
            refresh()
        }
    }
    /// nil until the bundled list is read, once, off the main thread.
    private(set) var catalog: FoodCatalog?
    /// The day on screen, "yyyy-MM-dd".
    var day = Days.key(.now) {
        didSet { refresh() }
    }
    /// The day on screen's entries (oldest first) and bottles: worked out when the log or the day changes, not in every body.
    private(set) var dayEntries: [FoodEntry] = []
    private(set) var bottles = 0
    @ObservationIgnored private var usuals: [Meal: [UsualFood]] = [:]

    /// An estimated item before it is logged.
    struct Draft: Identifiable {
        var entry: FoodEntry
        /// 0…1, from the AI.
        var confidence: Double
        var id: UUID { entry.id }
        var isUnsure: Bool { confidence < 0.6 }
    }

    init() {
        refresh()
        NotificationCenter.default.addObserver(forName: FoodLogStore.didChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.log = FoodLogStore.shared.log }
        }
        Task {
            catalog = await Task.detached(priority: .userInitiated) {
                guard let url = Bundle.main.url(forResource: "foods", withExtension: "json"), let catalog = try? FoodCatalog.load(url) else {
                    return FoodCatalog(foods: [])
                }
                return catalog
            }.value
        }
    }

    var today: String { Days.key(.now) }
    var isToday: Bool { day == today }
    var total: Nutrients { dayEntries.reduce(.zero) { $0 + $1.nutrients } }

    private func refresh() {
        dayEntries = log.entries(on: day)
        bottles = log.bottles(on: day).count
    }

    func entries(_ meal: Meal, on day: String? = nil) -> [FoodEntry] {
        (day.map(log.entries(on:)) ?? dayEntries).filter { $0.meal == meal }
    }

    func usual(for meal: Meal) -> [UsualFood] {
        // Read before the cache, so the view still follows the log.
        let log = self.log
        if let known = usuals[meal] { return known }
        let usual = log.usual(meal: meal)
        usuals[meal] = usual
        return usual
    }

    /// Off the main thread, so typing never waits for the food table.
    func search(_ query: String, meal: Meal) async -> [Food] {
        let mine = log.myFoods, usual = usual(for: meal)
        guard let catalog else { return mine.filter { $0.name.localizedStandardContains(query) } }
        return await Task.detached(priority: .userInitiated) { catalog.search(query, mine: mine, usual: usual) }.value
    }

    /// When a new entry for `meal` on the day on screen happened: now for today, the meal's usual hour for another day.
    func time(for meal: Meal) -> Date {
        if isToday { return .now }
        return switch meal {
        case .breakfast: Self.date(of: day, hour: 8)
        case .lunch: Self.date(of: day, hour: 12, minute: 30)
        case .snack: Self.date(of: day, hour: 16)
        case .dinner: Self.date(of: day, hour: 20)
        }
    }

    // MARK: Changes. Each one also goes to Apple Health.

    func add(_ entries: [FoodEntry]) {
        guard !entries.isEmpty else { return }
        FoodLogStore.shared.change { log in entries.forEach { log.log($0) } }
        log = FoodLogStore.shared.log
        for entry in entries { Task { await HealthFood.save(entry) } }
    }

    func update(_ entry: FoodEntry) {
        FoodLogStore.shared.change { $0.update(entry) }
        log = FoodLogStore.shared.log
        // Saving the same id again replaces the copy in Health.
        Task { await HealthFood.save(entry) }
    }

    func remove(_ ids: [UUID]) {
        FoodLogStore.shared.change { log in ids.forEach { log.remove($0) } }
        log = FoodLogStore.shared.log
        for id in ids { Task { await HealthFood.delete(id) } }
    }

    /// One bottle on the day on screen: now for today, noon for another day.
    func addBottle() {
        let bottle = WaterBottle(at: isToday ? .now : Self.date(of: day, hour: 12))
        FoodLogStore.shared.change { $0.drink(bottle) }
        log = FoodLogStore.shared.log
        Task { await HealthFood.save(bottle) }
    }

    func removeBottle() {
        var removed: UUID?
        FoodLogStore.shared.change { removed = $0.removeLastBottle(on: day) }
        log = FoodLogStore.shared.log
        if let removed { Task { await HealthFood.delete(removed) } }
    }

    func setGoal(_ goal: NutritionGoal) {
        FoodLogStore.shared.change { $0.goal = goal }
        log = FoodLogStore.shared.log
    }

    /// Logs a past day's meal again, now.
    func copyToToday(_ meal: Meal, from day: String) {
        add(entries(meal, on: day).map { FoodEntry(food: $0.food, grams: $0.grams, portion: $0.portion, meal: meal, at: .now) })
    }

    func logAgain(_ entry: FoodEntry) {
        add([FoodEntry(food: entry.food, grams: entry.grams, portion: entry.portion, meal: entry.meal, at: .now)])
    }

    // MARK: Capture

    /// The user's own foods first, then the bundled list, then the server (Open Food Facts).
    func food(barcode: String) async throws -> Food? {
        if let food = log.myFoods.first(where: { $0.barcode == barcode }) ?? catalog?.food(barcode: barcode) { return food }
        guard let food = try await FoodAPI.product(barcode: barcode) else { return nil }
        // Kept, so the next scan works offline and search finds it.
        FoodLogStore.shared.change { $0.myFoods.append(food) }
        log = FoodLogStore.shared.log
        return food
    }

    /// Items the AI saw, ready to review. A match in the bundled list or in the user's foods keeps those numbers.
    func estimate(text: String?, image: UIImage?, meal: Meal) async throws -> (drafts: [Draft], note: String?) {
        let estimate = try await FoodAPI.estimate(text: text, image: image, meal: meal)
        let at = time(for: meal)
        let drafts = estimate.items.map { item -> Draft in
            if let match = item.match, let food = catalog?.food(id: match) ?? log.myFoods.first(where: { $0.id == match }) {
                let portion = item.portion.flatMap { label in food.portions.first { $0.label == label } }
                return Draft(entry: FoodEntry(food: food, grams: item.grams, portion: portion, meal: meal, at: at), confidence: item.confidence)
            }
            let portion = item.portion.map { Portion(label: $0, grams: item.grams) }
            let food = Food(id: UUID().uuidString, name: item.name, source: .estimate, per100g: item.per100g, portions: portion.map { [$0] } ?? [])
            return Draft(entry: FoodEntry(food: food, grams: item.grams, portion: portion, meal: meal, at: at), confidence: item.confidence)
        }
        return (drafts, estimate.note)
    }

    // MARK: Days

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// A local time on a "yyyy-MM-dd" day.
    static func date(of day: String, hour: Int = 12, minute: Int = 0) -> Date {
        let start = dayFormatter.date(from: day) ?? .now
        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: start) ?? start
    }
}

extension Meal {
    var title: LocalizedStringKey {
        switch self {
        case .breakfast: "Breakfast"
        case .lunch: "Lunch"
        case .snack: "Snack"
        case .dinner: "Dinner"
        }
    }
}

// For the sheet that adds to a meal.
extension Meal: @retroactive Identifiable {
    public var id: Self { self }
}

extension FoodEntry {
    /// "2 fatias · 40 g", or "40 g".
    var amount: String { Amount.text(grams: grams, portion: portion) }
}

/// How an amount reads. Portion labels come in Portuguese from the food list ("1 fatia", "1 colher de sopa").
enum Amount {
    static func text(grams: Double, portion: Portion?) -> String {
        let weight = "\(Int(grams.rounded())) g"
        guard let portion, portion.grams > 0 else { return weight }
        let count = grams / portion.grams
        guard abs(count - 1) > 0.01 else { return portion.label == weight ? weight : "\(portion.label) · \(weight)" }
        // "1 fatia" becomes "2 fatias"; a label such as "100 ml" becomes "2 × 100 ml".
        guard portion.label.hasPrefix("1 ") else { return "\(Self.count(count)) × \(portion.label) · \(weight)" }
        let noun = String(portion.label.dropFirst(2))
        return "\(Self.count(count)) \(count > 1 ? plural(noun) : noun) · \(weight)"
    }

    /// "½", "1½", "2", "2.3".
    static func count(_ value: Double) -> String {
        let whole = Int(value)
        if abs(value - Double(whole) - 0.5) < 0.01 { return whole == 0 ? "½" : "\(whole)½" }
        return value.formatted(.number.precision(.fractionLength(0...1)))
    }

    /// Plural of the first word, by the common Portuguese rules: fatia → fatias, colher de sopa → colheres de sopa, porção → porções.
    /// shortcut: irregular words other than "pão" come out wrong; list them here when one shows up.
    static func plural(_ noun: String) -> String {
        var words = noun.split(separator: " ", maxSplits: 1).map(String.init)
        guard var word = words.first, !word.isEmpty else { return noun }
        if word == "pão" {
            word = "pães"
        } else if word.hasSuffix("ão") {
            word = String(word.dropLast(2)) + "ões"
        } else if word.hasSuffix("m") {
            word = String(word.dropLast()) + "ns"
        } else if word.hasSuffix("r") || word.hasSuffix("z") {
            word += "es"
        } else if word.hasSuffix("l") {
            word = String(word.dropLast()) + "is"
        } else if !word.hasSuffix("s") {
            word += "s"
        }
        words[0] = word
        return words.joined(separator: " ")
    }
}

/// "13P 1C 10G" in the user's language; read out in full.
struct MacroText: View {
    let nutrients: Nutrients

    var body: some View {
        let protein = Int(nutrients.protein.rounded()), carbs = Int(nutrients.carbs.rounded()), fat = Int(nutrients.fat.rounded())
        Text("\(protein)P \(carbs)C \(fat)F")
            .monospacedDigit()
            .accessibilityLabel(Text("Protein \(protein) g, carbs \(carbs) g, fat \(fat) g"))
    }
}

/// What a failed estimate or lookup tells the user.
func foodMessage(_ error: Error) -> LocalizedStringKey {
    guard let failure = error as? FoodAPI.Failure else { return "Something went wrong. Try again." }
    switch failure {
    case .noServer: return "Photos and descriptions are read by your server. Add its address in Settings, under Kilo."
    case .offline: return "No connection. Check the internet and try again."
    case .refused("ANTHROPIC_API_KEY is not set"): return "Your server has no Claude key yet, so it can't read meals."
    case .refused: return "The server couldn't answer. Try again in a moment."
    case .notFound: return "No food found."
    }
}

/// A number typed as text, so the value changes with every key and accepts "1,5" as well as "1.5".
struct AmountField: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    @State private var text = ""

    init(title: LocalizedStringKey, value: Binding<Double>) {
        self.title = title
        _value = value
    }

    var body: some View {
        TextField(title, text: $text)
            .keyboardType(.decimalPad)
            .onAppear { text = Self.format(value) }
            // Skips the text this view wrote itself, which is rounded and would otherwise count as an edit.
            .onChange(of: text) { if let parsed = Self.parse(text), text != Self.format(value) { value = parsed } }
            .onChange(of: value) { if Self.parse(text) != value { text = Self.format(value) } }
    }

    private static func format(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1)).grouping(.never)) }
    private static func parse(_ text: String) -> Double? { Double(text.replacingOccurrences(of: ",", with: ".")) }
}
