import Foundation

extension Double {
    /// "62.5 kg", always in kilograms because plans are stored in kilograms.
    var kilograms: String {
        Measurement(value: self, unit: UnitMass.kilograms)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...2))))
    }
}
