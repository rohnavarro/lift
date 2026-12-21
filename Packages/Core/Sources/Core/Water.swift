import Foundation

/// One bottle of water drunk. The app counts bottles, never millilitres.
public struct WaterBottle: Codable, Equatable, Identifiable, Sendable {
    public static let liters = 2.0
    public static let dailyGoal = 2
    /// Due by the midday nudge.
    public static let middayBottles = 2

    public var id: UUID
    public var at: Date

    public init(id: UUID = UUID(), at: Date) {
        self.id = id
        self.at = at
    }
}

extension FoodLog {
    /// Oldest first.
    public func bottles(on day: String) -> [WaterBottle] { (water ?? []).filter { Days.key($0.at) == day }.sorted { $0.at < $1.at } }

    public mutating func drink(_ bottle: WaterBottle) { water = (water ?? []) + [bottle] }

    /// Takes back the latest bottle of `day`; its id, so the copy in Health goes too.
    public mutating func removeLastBottle(on day: String) -> UUID? {
        guard let id = bottles(on: day).last?.id else { return nil }
        water?.removeAll { $0.id == id }
        return id
    }
}

extension CommitmentRules {
    /// The water nudges of a day, given the hour of each bottle drunk on it. Only bottles drunk before a nudge's hour
    /// cancel it: once sent it stays in the plan and keeps its place under the cap.
    public static func waterNudges(hours: [Int], goal: Int = WaterBottle.dailyGoal) -> [PlannedNudge] {
        [(NudgeKind.water, 13, WaterBottle.middayBottles), (.waterLate, 18, goal)].compactMap { kind, hour, due in
            hours.filter { $0 < hour }.count < due ? PlannedNudge(kind: kind, hour: hour, minute: 0) : nil
        }
    }
}
