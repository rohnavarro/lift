import Core
import Foundation

extension Double {
    /// "62.5 kg", always in kilograms because plans are stored in kilograms.
    var kilograms: String {
        Measurement(value: self, unit: UnitMass.kilograms)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...2))))
    }
}

extension SetChange {
    /// "+2.5 kg", "−1 rep".
    var text: String {
        switch self {
        case .heavier(let kg): "+\(kg.kilograms)"
        case .lighter(let kg): "−\(kg.kilograms)"
        case .moreReps(let count): "+\(Self.reps(count))"
        case .fewerReps(let count): "−\(Self.reps(count))"
        case .same: String(localized: "Same as last time")
        }
    }

    private static func reps(_ count: Int) -> String { count == 1 ? "1 rep" : String(localized: "\(count) reps") }
}

extension Bundle {
    /// "0.1.0 (7)"; the number in parentheses is the TestFlight build.
    var version: String {
        let value = { (key: String) in self.infoDictionary?[key] as? String ?? "?" }
        return value("CFBundleShortVersionString") + " (" + value("CFBundleVersion") + ")"
    }
}
