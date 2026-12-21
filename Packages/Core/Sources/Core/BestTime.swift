import Foundation

public struct HourForecast: Equatable, Sendable {
    /// 0...23, local.
    public var hour: Int
    /// 0...1.
    public var precipitationChance: Double
    public var temperatureC: Double

    public init(hour: Int, precipitationChance: Double, temperatureC: Double) {
        self.hour = hour
        self.precipitationChance = precipitationChance
        self.temperatureC = temperatureC
    }
}

/// The evening before, tomorrow's best hour to train (always in the morning) and when to sleep to wake at the window's start.
public struct BestTime: Equatable, Sendable {
    public enum Bedtime: String, Sendable { case earlier, same, later }

    public let trainingHour: Int
    /// Minutes after midnight.
    public let wake: Int
    /// Minutes after midnight; may be the evening before (23*60+15) or after midnight (30).
    public let bedtime: Int
    /// Compared with the user's usual bedtime.
    public let change: Bedtime
}

extension CommitmentRules {
    /// `weekday` is 1 for Monday ... 7 for Sunday. `usualBedtime` is minutes after midnight (values below 12*60 mean after midnight), nil without sleep data. `mustGo` is tomorrow's must-go.
    public func bestTime(forecast: [HourForecast], weekday: Int, streak: Int, mustGo: Bool, usualBedtime: Int?) -> BestTime {
        let first = wakeWindow.lowerBound / 60 + 1
        let weekend = weekday >= 6
        // Going early leaves less room for excuses.
        let lateness = (mustGo || streak == 0) ? 0.3 : 0.15
        func score(_ hour: Int) -> Double {
            let late = weekend ? abs(hour - 10) : hour - first
            var score = lateness * Double(late)
            if let hourly = forecast.first(where: { $0.hour == hour }) {
                score += 3 * hourly.precipitationChance
                score += 0.1 * max(0, 15 - hourly.temperatureC, hourly.temperatureC - 28)
            }
            return score
        }
        // Always the morning: he leaves before noon, never trains in the afternoon or evening.
        // min(by:) keeps the first of equal scores, so ties go to the earliest hour.
        let hour = (first...max(first, min(11, checkInHour - 1))).min { score($0) < score($1) }!

        // Same wake time every day: the weather moves the workout, not the alarm.
        let wake = wakeWindow.lowerBound
        // Five 90-minute sleep cycles plus 15 minutes to fall asleep.
        let bedtime = ((wake - (7 * 60 + 45)) % 1440 + 1440) % 1440

        // Hours below 12 are after midnight, so they come after the evening ones.
        func onTimeline(_ minutes: Int) -> Int { minutes < 12 * 60 ? minutes + 1440 : minutes }
        var change = BestTime.Bedtime.same
        if let usualBedtime {
            let difference = onTimeline(usualBedtime) - onTimeline(bedtime)
            if difference > 30 { change = .earlier } else if difference < -30 { change = .later }
        }
        return BestTime(trainingHour: hour, wake: wake, bedtime: bedtime, change: change)
    }
}
