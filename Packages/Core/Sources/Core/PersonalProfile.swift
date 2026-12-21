import Foundation

/// What the user said about themselves that is kept in UserDefaults, as one file for their server (server/README.md).
public struct PersonalProfile: Codable, Equatable, Sendable {
    /// Where Kilo's summary of the older chat is kept.
    public static let memoryKey = "coachMemory"

    /// What the daily goal is suggested from.
    public struct Goal: Codable, Equatable, Sendable {
        public var weightKg, heightCm, age, deltaKcal: Double?
        public var male: Bool?
    }

    /// What the scale measures with.
    public struct Body: Codable, Equatable, Sendable {
        public var heightCm, birthYear: Int?
        public var male: Bool?
    }

    public var oath: String?
    public var memory: String?
    public var goal = Goal()
    public var body = Body()

    /// Only what was set; nil when nothing was. Sorted keys, so the same answers give the same bytes.
    public static func encoded(_ defaults: UserDefaults, shared: UserDefaults?) -> Data? {
        func number(_ key: String) -> Double? { defaults.object(forKey: key) == nil ? nil : defaults.double(forKey: key) }
        func int(_ key: String) -> Int? { defaults.object(forKey: key) == nil ? nil : defaults.integer(forKey: key) }
        func bool(_ key: String) -> Bool? { defaults.object(forKey: key) == nil ? nil : defaults.bool(forKey: key) }
        var profile = PersonalProfile()
        profile.oath = shared?.string(forKey: "oath")
        profile.memory = defaults.string(forKey: memoryKey)
        profile.goal = Goal(weightKg: number("goal.weightKg"), heightCm: number("goal.heightCm"), age: number("goal.age"),
                            deltaKcal: number("goal.deltaKcal"), male: bool("goal.male"))
        profile.body = Body(heightCm: int(ScaleProfile.heightKey), birthYear: int(ScaleProfile.birthYearKey), male: bool(ScaleProfile.maleKey))
        guard profile != PersonalProfile() else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(profile)
    }
}
