import Foundation

/// The morning verdict: how hard to train today, from last night's sleep, the body at night and the last days of training.
/// The workout always happens; this only says how heavy. See docs/sono.md.
public struct Readiness: Equatable, Sendable {
    public enum Level: String, Sendable { case push, normal, easy }

    public enum Reason: Equatable, Sendable {
        case slept(TimeInterval)
        case score(Int)
        case debt(TimeInterval)
        case vitals([VitalNote.Kind])
        case trainedInARow(Int)
    }

    public var level: Level
    /// What weighed on the verdict, worst first; empty when everything is fine.
    public var reasons: [Reason]

    /// nil without a night for `day`. `nights` holds every night known, `workouts` the recent ones.
    public static func of(day: String, nights: [Night], workouts: [CompletedWorkout], in zone: TimeZone = .current) -> Readiness? {
        guard let night = nights.first(where: { $0.day == day }) else { return nil }
        let score = SleepScore(night, previous: nights, in: zone)
        let notes = VitalNote.notes(for: night, previous: nights)
        let debt = Sleep.debt(nights, until: day)
        let trained = Set(workouts.map { Days.key($0.startedAt, in: zone) })
        let inARow = (1...7).prefix { trained.contains(Days.adding(-$0, to: day)) }.count

        var easy: [Reason] = [], normal: [Reason] = []
        switch VitalNote.advice(notes) {
        case .rest: easy.append(.vitals(notes.map(\.kind)))
        case .watch: normal.append(.vitals(notes.map(\.kind)))
        case .good: break
        }
        if night.asleep < 5 * 3600 { easy.append(.slept(night.asleep)) } else if night.asleep < 6.5 * 3600 { normal.append(.slept(night.asleep)) }
        if score.total < 50 { easy.append(.score(score.total)) } else if score.total < 75 { normal.append(.score(score.total)) }
        if debt > 4 * 3600 { easy.append(.debt(debt)) } else if debt > 2 * 3600 { normal.append(.debt(debt)) }
        if inARow >= 4 { easy.append(.trainedInARow(inARow)) } else if inARow == 3 { normal.append(.trainedInARow(inARow)) }

        let level: Level = !easy.isEmpty ? .easy : !normal.isEmpty ? .normal : .push
        return Readiness(level: level, reasons: easy + normal)
    }
}
