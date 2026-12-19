import Foundation

extension Double {
    /// "62.5 kg", always in kilograms because plans are stored in kilograms.
    var kilograms: String {
        Measurement(value: self, unit: UnitMass.kilograms)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...2))))
    }
}

extension Bundle {
    /// "0.1.0 (7)"; the number in parentheses is the TestFlight build.
    var version: String {
        let value = { (key: String) in self.infoDictionary?[key] as? String ?? "?" }
        return value("CFBundleShortVersionString") + " (" + value("CFBundleVersion") + ")"
    }
}
