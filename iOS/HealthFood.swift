import Core
import Foundation
import HealthKit

/// Logged food, water, weighings and the workouts the watch didn't record, in Apple Health: one food correlation per entry, one water sample per bottle, weight and body fat per weighing, one strength session per workout. Failures are silent: Health is a copy, the app keeps the record.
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

    private static let body: [HKQuantityTypeIdentifier] = [.bodyMass, .bodyFatPercentage]

    private static let written = identifiers + [.dietaryWater] + body

    /// Asks only the first time; later calls return at once.
    @discardableResult
    static func authorize() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        do {
            // Correlation types can't be requested (HealthKit raises): the food correlation rides on its quantity types.
            try await store.requestAuthorization(
                toShare: Set(written.map { HKQuantityType($0) as HKSampleType } + [HKObjectType.workoutType()]),
                read: [HKQuantityType(.bodyMass)])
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

    static func save(_ bottle: WaterBottle) async {
        guard await authorize() else { return }
        try? await store.save(HKQuantitySample(
            type: HKQuantityType(.dietaryWater), quantity: HKQuantity(unit: .liter(), doubleValue: WaterBottle.liters),
            start: bottle.at, end: bottle.at,
            metadata: [HKMetadataKeySyncIdentifier: bottle.id.uuidString, HKMetadataKeySyncVersion: 1]))
    }

    static func save(_ weighing: Weighing) async {
        guard await authorize() else { return }
        var values: [(HKQuantityTypeIdentifier, HKUnit, Double)] = [(.bodyMass, .gramUnit(with: .kilo), weighing.weightKg)]
        if let fat = weighing.composition?.fatPercent { values.append((.bodyFatPercentage, .percent(), fat / 100)) }
        // One at a time: a type the user didn't allow must not take the other with it.
        for (identifier, unit, value) in values {
            try? await store.save(HKQuantitySample(
                type: HKQuantityType(identifier), quantity: HKQuantity(unit: unit, doubleValue: value),
                start: weighing.date, end: weighing.date,
                metadata: [HKMetadataKeySyncIdentifier: syncIdentifier(weighing, identifier), HKMetadataKeySyncVersion: 1]))
        }
    }

    private static func syncIdentifier(_ weighing: Weighing, _ identifier: HKQuantityTypeIdentifier) -> String {
        "weighing-\(Int(weighing.date.timeIntervalSince1970 * 1000))-\(identifier.rawValue)"
    }

    /// Start and end only: there is no heart rate, and the app doesn't estimate calories.
    static func save(_ workout: CompletedWorkout) async {
        // Not for UI tests: the sheet would cover the screen.
        guard !CommandLine.arguments.contains("-uiTest"), await authorize() else { return }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: workout.startedAt)
            try await builder.addMetadata(
                [HKMetadataKeySyncIdentifier: workout.id.uuidString, HKMetadataKeySyncVersion: 1])
            try await builder.endCollection(at: workout.endedAt)
            _ = try await builder.finishWorkout()
        } catch {
            builder.discardWorkout()
        }
    }

    static func delete(_ workout: CompletedWorkout) async {
        guard !CommandLine.arguments.contains("-uiTest") else { return }
        await delete([workout.id.uuidString], of: [HKObjectType.workoutType()])
    }

    /// A food entry or a bottle of water.
    static func delete(_ id: UUID) async {
        let id = id.uuidString
        await delete(
            [id] + identifiers.map { "\(id)-\($0.rawValue)" },
            of: [HKCorrelationType(.food)] + (identifiers + [.dietaryWater]).map { HKQuantityType($0) })
    }

    static func delete(_ weighing: Weighing) async {
        await delete(body.map { syncIdentifier(weighing, $0) }, of: body.map { HKQuantityType($0) })
    }

    private static func delete(_ syncIdentifiers: [String], of types: [HKObjectType]) async {
        guard await authorize() else { return }
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: syncIdentifiers)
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
