import Core
import Foundation
import HealthKit

/// Logged food in Apple Health, one food correlation per entry. Failures are silent: Health is a copy, the app keeps the record.
enum HealthFood {
    private static let store = HKHealthStore()

    private static func amounts(_ entry: FoodEntry) -> [(HKQuantityTypeIdentifier, HKUnit, Double)] {
        let n = entry.food.per100g
        let f = entry.grams / 100
        return [
            (.dietaryEnergyConsumed, .kilocalorie(), n.kcal * f),
            (.dietaryProtein, .gram(), n.protein * f),
            (.dietaryCarbohydrates, .gram(), n.carbs * f),
            (.dietaryFatTotal, .gram(), n.fat * f),
        ]
    }

    private static let identifiers: [HKQuantityTypeIdentifier] = [.dietaryEnergyConsumed, .dietaryProtein, .dietaryCarbohydrates, .dietaryFatTotal]

    /// Asks only the first time; later calls return at once.
    private static func authorize() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        do {
            // Correlation types can't be requested (HealthKit raises): the food correlation rides on its quantity types.
            try await store.requestAuthorization(
                toShare: Set(identifiers.map { HKQuantityType($0) }), read: [HKQuantityType(.bodyMass)])
            return true
        } catch {
            return false
        }
    }

    /// Saving again with the same entry replaces the earlier copy, through the sync identifiers.
    static func save(_ entry: FoodEntry) async {
        guard await authorize() else { return }
        let id = entry.id.uuidString
        let version = Int(Date.now.timeIntervalSince1970 * 1000)
        // Each sample gets its own sync identifier too, so a replaced correlation doesn't leave its old samples behind.
        let samples = Set(amounts(entry).map { identifier, unit, value -> HKSample in
            HKQuantitySample(
                type: HKQuantityType(identifier), quantity: HKQuantity(unit: unit, doubleValue: value),
                start: entry.at, end: entry.at,
                metadata: [
                    HKMetadataKeyFoodType: entry.food.name,
                    HKMetadataKeySyncIdentifier: "\(id)-\(identifier.rawValue)",
                    HKMetadataKeySyncVersion: version,
                ])
        })
        let food = HKCorrelation(
            type: HKCorrelationType(.food), start: entry.at, end: entry.at, objects: samples,
            metadata: [HKMetadataKeyFoodType: entry.food.name, HKMetadataKeySyncIdentifier: id, HKMetadataKeySyncVersion: version])
        try? await store.save(food)
    }

    static func delete(_ id: UUID) async {
        guard await authorize() else { return }
        let id = id.uuidString
        let types: [HKObjectType] = [HKCorrelationType(.food)] + identifiers.map { HKQuantityType($0) }
        let predicate = HKQuery.predicateForObjects(
            withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: [id] + identifiers.map { "\(id)-\($0.rawValue)" })
        for type in types {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                store.deleteObjects(of: type, predicate: predicate) { _, _, _ in done.resume() }
            }
        }
    }

    static func latestWeight() async -> (kg: Double, at: Date)? {
        guard await authorize() else { return nil }
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.bodyMass))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        guard let sample = try? await query.result(for: store).first else { return nil }
        return (sample.quantity.doubleValue(for: .gramUnit(with: .kilo)), sample.endDate)
    }
}
