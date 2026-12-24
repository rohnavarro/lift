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

    private(set) var nights: [Night] = [] {
        didSet { scores = Dictionary(nights.map { ($0.day, SleepScore($0, previous: nights)) }, uniquingKeysWith: { a, _ in a }) }
    }
    /// Of `nights`, by day, worked out once when they change.
    private(set) var scores: [String: SleepScore] = [:]
    private(set) var mornings: [WakeRecord] = []
    /// The files and Health were read once: before that nothing is shown as missing.
    private(set) var hasLoaded = false
    private(set) var isLoading = false
    /// Health has nothing yet: no permission, or no night slept with the watch.
    private(set) var isEmpty = false

    private let health = HKHealthStore()
    @ObservationIgnored private var reading: Task<Void, Never>?

    init() {
        reading = Task {
            let (saved, records) = await Task.detached { (Self.saved(), Self.wakeRecords()) }.value
            nights = saved.map(\.night)
            mornings = records
        }
    }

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
        await reading?.value
        mornings = await Task.detached { Self.wakeRecords() }.value
        guard !isLoading else { return }
        defer { hasLoaded = true }
        #if targetEnvironment(simulator)
        if CommandLine.arguments.contains("-demoSleep") { return showDemo() }
        #endif
        // UI tests ask for no permissions.
        guard HKHealthStore.isHealthDataAvailable(), !CommandLine.arguments.contains("-uiTest") else { return }
        isLoading = true
        defer { isLoading = false }
        await Self.authorize()

        let start = Date.now.addingTimeInterval(-Double(Self.keptNights + 2) * 86400)
        guard let segments = await Self.segments(since: start) else { return }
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
        let saved = nights.map { Saved(night: $0, score: scores[$0.day]?.total ?? 0) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(saved), data != (try? Data(contentsOf: Self.url)) else { return }
        // Writing only on change keeps the server from receiving the same file again.
        try? data.write(to: Self.url, options: .atomic)
    }

    /// What Health holds of sleep since `start`; nil when it can't be read.
    nonisolated static func segments(since start: Date) async -> [SleepSegment]? {
        guard HKHealthStore.isHealthDataAvailable() else { return nil }
        let query = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await query.result(for: HKHealthStore()) else { return nil }
        return samples.compactMap { sample -> SleepSegment? in
            guard let stage = stage(sample.value) else { return nil }
            return SleepSegment(start: sample.startDate, end: sample.endDate, stage: stage, source: sample.sourceRevision.source.bundleIdentifier)
        }
    }

    private nonisolated static func stage(_ value: Int) -> SleepStage? {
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

    #if targetEnvironment(simulator)
    /// Two weeks of made-up nights for the UI tests' screenshots: the simulator has no watch and no sleep.
    private func showDemo() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let today = calendar.startOfDay(for: .now)
        var segments: [SleepSegment] = []
        for back in 1...14 {
            let morning = calendar.date(byAdding: .day, value: -back + 1, to: today)!
            let late = back % 4 == 0 ? 75.0 : Double(back % 3) * 10
            var t = morning.addingTimeInterval((-45 + late) * 60)
            // Five cycles of core, deep, core and REM, deep early in the night and REM late, with one short awakening.
            for cycle in 0..<5 {
                let deep = Double(max(5, 35 - cycle * 8)), rem = Double(10 + cycle * 6)
                for (stage, minutes) in [(SleepStage.core, 25.0), (.deep, deep), (.core, 25 - deep / 2), (.rem, rem)] {
                    segments.append(SleepSegment(start: t, end: t.addingTimeInterval(minutes * 60), stage: stage, source: "demo"))
                    t = t.addingTimeInterval(minutes * 60)
                }
                if cycle == 2 {
                    segments.append(SleepSegment(start: t, end: t.addingTimeInterval(6 * 60), stage: .awake, source: "demo"))
                    t = t.addingTimeInterval(6 * 60)
                }
            }
        }
        nights = Sleep.nights(from: segments).enumerated().map { i, night in
            var night = night
            night.vitals = NightVitals(
                heartRate: i == 13 ? 58 : 51 + Double(i % 3), lowestHeartRate: 46, hrv: i == 13 ? 44 : 58 + Double(i % 5),
                respiratoryRate: 14.2, wristTemperature: 34.6, oxygen: 0.97)
            return night
        }
        isEmpty = false
    }
    #endif
}
