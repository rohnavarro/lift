import Core
import Foundation
import HealthKit
import Observation

/// The last nights from Apple Health, with how the body did in each, and what the watch saw each morning.
/// The stages come from the Apple Watch itself: they are validated against sleep labs, and nothing here recomputes them.
@MainActor
@Observable
final class SleepData {
    /// What the server receives (`nights` view) and what the coach reads without asking Health again.
    struct Saved: Codable, Equatable {
        var night: Night
        var score: Int
    }

    nonisolated static let url = URL.documentsDirectory.appending(path: "sleep.json")
    static let keptNights = 30

    private(set) var nights: [Night] = SleepData.saved().map(\.night)
    private(set) var mornings: [WakeRecord] = SleepData.wakeRecords()
    private(set) var isLoading = false
    /// Health has nothing yet: no permission, or no night slept with the watch.
    private(set) var isEmpty = false

    private let health = HKHealthStore()

    nonisolated static func saved() -> [Saved] {
        (try? JSONDecoder().decode([Saved].self, from: Data(contentsOf: url))) ?? []
    }

    nonisolated static func wakeRecords() -> [WakeRecord] {
        LocalFiles.all("json").filter { WakeRecord.isFile($0.lastPathComponent) }
            .compactMap { try? JSONDecoder().decode(WakeRecord.self, from: Data(contentsOf: $0)) }
            .sorted { $0.day < $1.day }
    }

    /// The median heart rate asleep over the last week, for the watch to tell a sleeping heart from an awake one.
    nonisolated static func sleepingHeartRate() -> Double? {
        let rates = saved().suffix(7).compactMap { $0.night.vitals?.heartRate }.sorted()
        return rates.isEmpty ? nil : rates[rates.count / 2]
    }

    private static let vitalTypes: [HKQuantityTypeIdentifier] = [
        .heartRate, .heartRateVariabilitySDNN, .respiratoryRate, .appleSleepingWristTemperature, .oxygenSaturation,
    ]

    static func authorize() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        var types: Set<HKObjectType> = [HKCategoryType(.sleepAnalysis)]
        for id in vitalTypes { types.insert(HKQuantityType(id)) }
        try? await HKHealthStore().requestAuthorization(toShare: [], read: types)
    }

    func load() async {
        mornings = Self.wakeRecords()
        guard HKHealthStore.isHealthDataAvailable(), !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        await Self.authorize()

        let start = Date.now.addingTimeInterval(-Double(Self.keptNights + 2) * 86400)
        let query = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await query.result(for: health) else { return }
        let segments = samples.compactMap { sample -> SleepSegment? in
            guard let stage = Self.stage(sample.value) else { return nil }
            return SleepSegment(start: sample.startDate, end: sample.endDate, stage: stage, source: sample.sourceRevision.source.bundleIdentifier)
        }
        var found = Array(Sleep.nights(from: segments).suffix(Self.keptNights))
        isEmpty = found.isEmpty
        // A night's body doesn't change once it is over, so only the newest two are asked again.
        let known = Dictionary(nights.map { ($0.day, $0.vitals) }, uniquingKeysWith: { a, _ in a })
        let recent = Days.adding(-1, to: Days.key(.now))
        for i in found.indices {
            if found[i].day < recent, let vitals = known[found[i].day] ?? nil {
                found[i].vitals = vitals
            } else {
                found[i].vitals = await vitals(from: found[i].bedtime, to: found[i].wake)
            }
        }
        nights = found
        save()
    }

    private func save() {
        let saved = nights.map { Saved(night: $0, score: SleepScore($0, previous: nights).total) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(saved), data != (try? Data(contentsOf: Self.url)) else { return }
        // Writing only on change keeps the server from receiving the same file again.
        try? data.write(to: Self.url, options: .atomic)
    }

    private static func stage(_ value: Int) -> SleepStage? {
        switch HKCategoryValueSleepAnalysis(rawValue: value) {
        case .inBed: .inBed
        case .awake: .awake
        case .asleepCore: .core
        case .asleepDeep: .deep
        case .asleepREM: .rem
        case .asleepUnspecified: .asleep
        default: nil
        }
    }

    private func vitals(from start: Date, to end: Date) async -> NightVitals? {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let heart = await statistics(.heartRate, start, end, [.discreteAverage, .discreteMin])
        // The wrist temperature is one sample per night, dated around it.
        let temperature = await statistics(.appleSleepingWristTemperature, start.addingTimeInterval(-3600), end.addingTimeInterval(3600), .discreteAverage)
        let vitals = NightVitals(
            heartRate: heart?.averageQuantity()?.doubleValue(for: bpm),
            lowestHeartRate: heart?.minimumQuantity()?.doubleValue(for: bpm),
            hrv: await statistics(.heartRateVariabilitySDNN, start, end, .discreteAverage)?.averageQuantity()?.doubleValue(for: .secondUnit(with: .milli)),
            respiratoryRate: await statistics(.respiratoryRate, start, end, .discreteAverage)?.averageQuantity()?.doubleValue(for: bpm),
            wristTemperature: temperature?.averageQuantity()?.doubleValue(for: .degreeCelsius()),
            oxygen: await statistics(.oxygenSaturation, start, end, .discreteAverage)?.averageQuantity()?.doubleValue(for: .percent()))
        return vitals == NightVitals() ? nil : vitals
    }

    private func statistics(_ id: HKQuantityTypeIdentifier, _ start: Date, _ end: Date, _ options: HKStatisticsOptions) async -> HKStatistics? {
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: start, end: end)),
            options: options)
        return try? await descriptor.result(for: health)
    }
}
