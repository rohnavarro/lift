import HealthKit

/// Active calories and steps of one day, from Apple Health. nil when there are none, or reading them is not allowed:
/// Health does not tell the two apart.
struct HealthDay {
    var activeKcal: Double?
    var steps: Double?

    private static let store = HKHealthStore()

    static func read(_ date: Date) async -> HealthDay {
        guard HKHealthStore.isHealthDataAvailable(), !CommandLine.arguments.contains("-uiTest") else { return HealthDay() }
        let energyType = HKQuantityType(.activeEnergyBurned), stepType = HKQuantityType(.stepCount)
        // Asks only the first time.
        try? await store.requestAuthorization(toShare: [], read: [energyType, stepType])
        let start = Calendar.current.startOfDay(for: date)
        let day = HKQuery.predicateForSamples(
            withStart: start, end: Calendar.current.date(byAdding: .day, value: 1, to: start), options: .strictStartDate)
        func sum(_ type: HKQuantityType, _ unit: HKUnit) async -> Double? {
            let query = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: type, predicate: day), options: .cumulativeSum)
            return try? await query.result(for: store)?.sumQuantity()?.doubleValue(for: unit)
        }
        return HealthDay(activeKcal: await sum(energyType, .kilocalorie()), steps: await sum(stepType, .count()))
    }
}
