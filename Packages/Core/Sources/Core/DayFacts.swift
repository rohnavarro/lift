import Foundation

/// Last night's sleep, for Kilo's word of the day and reminders.
public struct LastNight: Equatable, Sendable {
    /// When sleep began, in minutes after midnight.
    public var bedtime: Int
    public var hours: Double

    /// Asleep only from 1:00 on.
    public var isLate: Bool { (60..<12 * 60).contains(bedtime) }
    public var isShort: Bool { hours < 6 }

    public init(bedtime: Int, hours: Double) {
        self.bedtime = bedtime
        self.hours = hours
    }

    /// The night that ended on `today`, as the Sleep tab counts it (`Sleep.nights`); nil without one.
    public init?(_ nights: [Night], today: String, zone: TimeZone = .current) {
        guard let night = nights.first(where: { $0.day == today }) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.hour, .minute], from: night.bedtime)
        self.init(bedtime: parts.hour! * 60 + parts.minute!, hours: night.asleep / 3600)
    }
}

/// What Kilo reads from the app about one day, to speak first.
public struct DayFacts: Equatable, Sendable {
    /// Protein this far under the goal is worth bringing up.
    public static let proteinGap = 40.0
    /// From this hour what is missing has to come from dinner.
    public static let dinnerHour = 17

    public var day: String
    public var status: WeekStatus
    public var streak: Int
    /// Days of this week, today included unless done, that can still count.
    public var daysLeft: Int
    /// Today's routine: see `todaysPlan`.
    public var plan: String?
    public var proteinEaten: Double
    /// nil when no goal is set, so food is not tracked.
    public var proteinGoal: Double?
    public var lunchLogged: Bool
    /// The hour of each bottle of water drunk.
    public var waterHours: [Int]
    /// nil when never weighed.
    public var daysSinceWeighing: Int?
    public var lastNight: LastNight?
    /// Yesterday was missed and its report is not written.
    public var reviewDue: Bool
    /// This day's own miss report is filed, so nothing asks to leave home for it.
    public var reported: Bool

    public init(
        day: String, rules: CommitmentRules, proofs: [String: Proof] = [:], workouts: [CompletedWorkout] = [],
        plans: [Plan] = [], food: FoodLog = FoodLog(), weighings: [Weighing] = [], lastNight: LastNight? = nil, reviewDue: Bool = false,
        reported: Bool = false
    ) {
        self.day = day
        status = rules.status(today: day, proofs: proofs)
        streak = rules.streak(today: day, proofs: proofs)
        daysLeft = Days.week(of: day).filter { $0 >= day && !rules.isVacation($0) }.count - (status.doneToday && !status.isVacation ? 1 : 0)
        plan = Self.todaysPlan(plans: plans, day: day, rules: rules, after: workouts)?.name
        proteinEaten = food.total(on: day).protein
        proteinGoal = food.goal?.daily.protein
        lunchLogged = food.entries(on: day).contains { $0.meal == .lunch }
        waterHours = food.bottles(on: day).map { Calendar.current.component(.hour, from: $0.at) }
        daysSinceWeighing = weighings.map(\.date).max().map { last in
            var days = 0
            while Days.adding(-days, to: day) > Days.key(last) { days += 1 }
            return days
        }
        self.lastNight = lastNight
        self.reviewDue = reviewDue
        self.reported = reported
    }

    public var toGo: Int { max(0, status.goal - status.done) }
    /// Two or more to go with at most one day to spare.
    public var weekAtRisk: Bool { !status.isVacation && !status.doneToday && toGo >= 2 && daysLeft - toGo <= 1 }
    /// Grams still missing, once the gap is big.
    public var proteinShort: Int? {
        guard let proteinGoal, proteinGoal - proteinEaten >= Self.proteinGap else { return nil }
        return Int((proteinGoal - proteinEaten).rounded())
    }

    /// On a training day of the commitment, the routine marked for that weekday, else the next of the rotation.
    /// None on the other days, even if one is marked: they are for rest.
    public static func todaysPlan(
        plans: [Plan], day: String, rules: CommitmentRules, after workouts: [CompletedWorkout] = []
    ) -> Plan? {
        guard rules.isTrainingDay(day) else { return nil }
        if let marked = plans.scheduled(on: day) { return marked }
        // A routine left without a day, beside others that have one, is not part of the week.
        let marked = plans.filter { !($0.weekdays ?? []).isEmpty }
        let name = nextPlan(marked.isEmpty ? plans : marked, after: workouts, day: day)
        return plans.first { $0.name == name }
    }

    /// The routine trained longest ago among those trained in the six weeks before `day`, so a rotation follows itself; else the first.
    static func nextPlan(_ plans: [Plan], after workouts: [CompletedWorkout], day: String) -> String? {
        let since = Days.adding(-42, to: day)
        let last = plans.compactMap { plan -> (String, Date)? in
            let dates = workouts.filter { $0.title == plan.name && (since..<day).contains(Days.key($0.startedAt)) }.map(\.startedAt)
            return dates.max().map { (plan.name, $0) }
        }
        return last.min { $0.1 < $1.1 }?.0 ?? plans.first?.name
    }
}

/// How hard Kilo pushes: calm in the morning, warm from `stillHomeHour`, hot from `lastCallHour`, until the day is done.
public enum Heat: String, Codable, Sendable { case calm, warm, hot, done }

/// Kilo's word of the day: one or two things to say, and the face to say them with.
public struct KiloWord: Equatable, Sendable {
    public enum Mood: Sendable { case normal, happy, waiting, angry }

    /// One sentence; the app writes it in the user's language.
    public enum Line: Equatable, Sendable {
        case vacation, penalty, missedYesterday, reviewDue, missedToday
        case weekAtRisk(toGo: Int, spare: Bool)
        case done(done: Int, toGo: Int)
        case training(done: Int, toGo: Int)
        /// A training day, still at home at `stillHomeHour`.
        case stillHome
        /// Still at home at `lastCallHour`: the streak that ends today, 0 when there is none to lose.
        case lastCall(streak: Int)
        /// Missed yesterday and still at home at `lastCallHour`.
        case twoInARow
        case rest(done: Int, toGo: Int)
        case weekComplete(done: Int)
        case proteinShort(grams: Int)
        case shortSleep(hours: Double)
        case streak(days: Int)
        case water(bottles: Int, goal: Int)
    }

    public var mood: Mood
    public var lines: [Line]
    /// The routine to name before the lines, when today is for training it.
    public var plan: String?

    public init(mood: Mood, lines: [Line], plan: String? = nil) {
        self.mood = mood
        self.lines = lines
        self.plan = plan
    }
}

extension DayFacts {
    public static let stillHomeHour = 11
    public static let lastCallHour = 14

    public func heat(hour: Int) -> Heat {
        if status.isVacation { return .calm }
        if status.doneToday && !status.gymDue { return .done }
        if reported && !status.unlockedToday { return .calm }
        if !status.penalty.isEmpty { return .hot }
        guard status.plannedToday || status.mustGoToday else { return .calm }
        return hour >= Self.lastCallHour ? .hot : hour >= Self.stillHomeHour || status.missedYesterday ? .warm : .calm
    }

    public func word(hour: Int) -> KiloWord {
        if status.isVacation { return KiloWord(mood: .waiting, lines: [.vacation]) }
        let main: KiloWord.Line
        let mood: KiloWord.Mood
        // Leaving home on a penalty day counts, but the gym is still due.
        let done = status.doneToday && !status.gymDue
        var names = !done
        if done {
            (main, mood) = (toGo == 0 ? .weekComplete(done: status.done) : .done(done: status.done, toGo: toGo), .happy)
        } else if reported && !status.unlockedToday {
            (main, mood) = (.missedToday, .waiting)
            names = false
        } else if !status.penalty.isEmpty {
            (main, mood) = (.penalty, .angry)
        } else if status.missedYesterday {
            (main, mood) = (hour >= Self.lastCallHour && status.plannedToday ? .twoInARow : .missedYesterday, .angry)
        } else if status.mustGoToday || weekAtRisk {
            (main, mood) = (.weekAtRisk(toGo: toGo, spare: daysLeft > toGo), .angry)
        } else if toGo == 0 {
            (main, mood) = (.weekComplete(done: status.done), .happy)
            names = false
        } else if status.plannedToday, hour >= Self.lastCallHour {
            (main, mood) = (.lastCall(streak: streak), .angry)
        } else if status.plannedToday, hour >= Self.stillHomeHour {
            (main, mood) = (.stillHome, .waiting)
        } else if status.plannedToday {
            (main, mood) = (.training(done: status.done, toGo: toGo), .normal)
        } else {
            (main, mood) = (.rest(done: status.done, toGo: toGo), .waiting)
            names = false
        }

        var lines = [main]
        if hour >= Self.dinnerHour, let grams = proteinShort {
            lines.append(.proteinShort(grams: grams))
        } else if !status.doneToday, let lastNight, lastNight.isShort {
            lines.append(.shortSleep(hours: lastNight.hours))
        } else if hour >= 13 && waterHours.count < WaterBottle.dailyGoal {
            lines.append(.water(bottles: waterHours.count, goal: WaterBottle.dailyGoal))
        } else if mood != .angry, streak >= 3 {
            lines.append(.streak(days: streak))
        }
        return KiloWord(mood: mood, lines: lines, plan: names ? plan : nil)
    }

    /// What Kilo brings up without being asked, most pressing first; empty when there is nothing to push on.
    /// A penalty day has its own talk, so its miss is not repeated here.
    public func openings(hour: Int) -> [KiloWord.Line] {
        if status.isVacation { return [] }
        var lines: [KiloWord.Line] = []
        if !reported && !status.doneToday && status.penalty.isEmpty {
            if status.missedYesterday {
                lines.append(.missedYesterday)
            } else if status.mustGoToday || weekAtRisk {
                lines.append(.weekAtRisk(toGo: toGo, spare: daysLeft > toGo))
            }
        }
        if reviewDue { lines.append(.reviewDue) }
        if hour >= Self.dinnerHour, let grams = proteinShort { lines.append(.proteinShort(grams: grams)) }
        return lines
    }
}

extension KiloWord.Line {
    /// The situation, without its numbers, so Kilo raises each once a day.
    public var situation: String { String(describing: self).prefix { $0 != "(" }.description }
}
