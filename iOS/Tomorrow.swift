import Core
import CoreLocation
import Foundation
import HealthKit
import WeatherKit

/// The evening before: tomorrow's best time to train, from the weather at home, the weekday, the streak and the user's sleep.
enum Tomorrow {
    /// Read by the alarm as its fallback: a contract with another team, exactly this key in `CommitmentStore.appGroup`.
    static let wakeKey = "suggestedWakeTime"

    /// Computes tomorrow's best time and saves the wake time (a `Date`) in the App Group.
    static func plan(store: CommitmentStore = .shared) async -> BestTime {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date()))!
        let todayKey = Days.key(Date())
        let weekday = (calendar.component(.weekday, from: tomorrow) + 5) % 7 + 1

        let status = store.status(today: Days.key(tomorrow))
        let best = store.rules.bestTime(
            forecast: await forecast(store.home, on: tomorrow),
            weekday: weekday,
            streak: store.rules.streak(today: todayKey, proofs: store.days.mapValues(\.counted)),
            mustGo: status.mustGoToday || !status.penalty.isEmpty,
            usualBedtime: await usualBedtime()
        )
        let wake = tomorrow.addingTimeInterval(TimeInterval(best.wake * 60))
        UserDefaults(suiteName: CommitmentStore.appGroup)?.set(wake, forKey: wakeKey)
        return best
    }

    /// "Tomorrow: train at 9:00, wake up at 8:00, go to bed at 0:15." plus the bedtime change.
    static func describe(_ best: BestTime) -> String {
        let train = clock(best.trainingHour * 60)
        let wake = clock(best.wake)
        let bed = clock(best.bedtime)
        var text = String(localized: "Tomorrow: train at \(train), wake up at \(wake), go to bed at \(bed).")
        switch best.change {
        case .earlier: text += " " + String(localized: "Go to bed earlier than usual.")
        case .later: text += " " + String(localized: "You can go to bed a bit later.")
        case .same: break
        }
        return text
    }

    private static func clock(_ minutes: Int) -> String {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date()))!
        return tomorrow.addingTimeInterval(TimeInterval(minutes * 60)).formatted(date: .omitted, time: .shortened)
    }

    private static func forecast(_ home: Place?, on tomorrow: Date) async -> [HourForecast] {
        guard let home,
              let hourly = try? await WeatherService.shared.weather(
                  for: CLLocation(latitude: home.latitude, longitude: home.longitude), including: .hourly)
        else { return [] }
        let calendar = Calendar.current
        return hourly.forecast
            .filter { calendar.isDate($0.date, inSameDayAs: tomorrow) }
            .map {
                HourForecast(
                    hour: calendar.component(.hour, from: $0.date),
                    precipitationChance: $0.precipitationChance,
                    temperatureC: $0.temperature.converted(to: .celsius).value)
            }
    }

    static func askForSleep() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        try? await HKHealthStore().requestAuthorization(toShare: [], read: [HKCategoryType(.sleepAnalysis)])
    }

    /// nil when Health has nothing for last night, or the app may not read it. It never leaves the iPhone.
    static func lastNight() async -> LastNight? {
        LastNight(asleep: await asleep(since: Date().addingTimeInterval(-2 * 24 * 3600)), today: Days.key(Date()))
    }

    /// The times asleep that Health holds since `start`, oldest first.
    private static func asleep(since start: Date) async -> [DateInterval] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(
                type: HKCategoryType(.sleepAnalysis), predicate: HKQuery.predicateForSamples(withStart: start, end: Date()))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await descriptor.result(for: HKHealthStore()) else { return [] }

        let asleep: Set<Int> = [
            HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
            HKCategoryValueSleepAnalysis.asleepCore.rawValue,
            HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
            HKCategoryValueSleepAnalysis.asleepREM.rawValue,
        ]
        return samples.filter { asleep.contains($0.value) }.map { DateInterval(start: $0.startDate, end: $0.endDate) }
    }

    /// The median start of the last nights' sleep, in minutes after midnight; nil with fewer than 3 nights.
    private static func usualBedtime() async -> Int? {
        let calendar = Calendar.current
        // Samples are sorted, so the first one of each night is its earliest. Shifting 12 h makes 1:00 belong to the night before.
        var firstOfNight: [String: Date] = [:]
        for sleep in await asleep(since: Date().addingTimeInterval(-8 * 24 * 3600)) {
            let night = Days.key(sleep.start.addingTimeInterval(-12 * 3600))
            if firstOfNight[night] == nil { firstOfNight[night] = sleep.start }
        }
        guard firstOfNight.count >= 3 else { return nil }
        // After midnight counts as later than 23:00, so the median is taken on a line that continues past 24 h.
        let minutes = firstOfNight.values.map { date -> Int in
            let m = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
            return m < 12 * 60 ? m + 1440 : m
        }.sorted()
        return minutes[minutes.count / 2] % 1440
    }
}
