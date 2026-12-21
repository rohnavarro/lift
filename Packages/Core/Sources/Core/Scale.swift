// The protocol and the body composition below follow openScale's RelaxmedicHandler and
// Wla25BodyComposition (https://github.com/oliexdev/openScale), GPL-3.0-or-later, like this repository.
import Foundation

/// One weighing on the bathroom scale, kept raw so the composition can be computed again later.
public struct Weighing: Codable, Equatable, Sendable {
    public var date: Date
    public var weightKg: Double
    /// Ten values in ohms, as the scale sends them.
    public var impedances: [Double]
    /// nil when the impedances failed the algorithm's check, as with shoes on: the weight still counts.
    public var composition: BodyComposition?

    public init(date: Date, weightKg: Double, impedances: [Double], composition: BodyComposition?) {
        self.date = date
        self.weightKg = weightKg
        self.impedances = impedances
        self.composition = composition
    }
}

public extension [Weighing] {
    /// Kilograms gained (or lost, negative) from the first weighing in the `days` before the last one, to the last.
    /// nil without an earlier weighing in that window. Weighings are in the order they were taken.
    func change(days: Int = 30) -> Double? {
        guard let last else { return nil }
        let start = last.date.addingTimeInterval(-Double(days) * 86_400)
        guard let first = first(where: { $0.date >= start && $0.date < last.date }) else { return nil }
        return ((last.weightKg - first.weightKg) * 10).rounded() / 10
    }
}

/// Who steps on the scale, as the Body screen stores it. The scale shows nothing until it gets these.
public enum ScaleProfile {
    public static let heightKey = "scaleHeightCm"
    public static let birthYearKey = "scaleBirthYear"
    public static let maleKey = "scaleMale"
    /// What the screen shows, and so what the scale and the formula get, until the user picks.
    public static let maleDefault = true

    public static var heightCm: Int { UserDefaults.standard.integer(forKey: heightKey) }
    public static var male: Bool { male(in: .standard) }
    static func male(in defaults: UserDefaults) -> Bool { defaults.object(forKey: maleKey) as? Bool ?? maleDefault }
    public static var age: Int? {
        let year = UserDefaults.standard.integer(forKey: birthYearKey)
        return year > 0 ? Calendar.current.component(.year, from: .now) - year : nil
    }
}

/// What the scale's own app (Fitdays) shows, computed from weight, height and impedances.
public struct BodyComposition: Codable, Equatable, Sendable {
    public var bmi: Double
    public var fatPercent: Double
    public var waterPercent: Double
    public var musclePercent: Double
    public var muscleKg: Double
    public var boneKg: Double
    public var subcutaneousFatPercent: Double
    /// A 1...20 level, not a percentage.
    public var visceralFat: Int
    public var proteinPercent: Double
    public var skeletalMusclePercent: Double
    public var bmrKcal: Int
    public var leanMassKg: Double
    public var metabolicAge: Int?
}

/// Fitdays' `WLA25` algorithm. openScale checked it against the vendor library: equal on every field.
public enum Wla25 {
    /// The library's one-decimal rounding: half-up, in single precision. Each detail moves results by a tenth.
    static func round1(_ value: Double) -> Double {
        let v = Float(value)
        let whole = Int(v)
        let tenths = v.truncatingRemainder(dividingBy: 1) * 10
        let carried = tenths.truncatingRemainder(dividingBy: 1) > 0.5 ? tenths + 1 : tenths
        return Double(Float(Int(carried)) / 10 + Float(whole))
    }

    static func bmi(heightCm: Int, weightKg: Double) -> Double {
        weightKg * 10000 / Double(heightCm * heightCm)
    }

    /// Slots 0 and 5 hold the small leading value of each group; the others are around 300 ohms.
    static func impedancesValid(_ imps: [Double]) -> Bool {
        imps.count == 10 && imps[0] >= 1 && imps[5] >= 1
            && [1, 2, 3, 4, 6, 7, 8, 9].allSatisfy { imps[$0] >= 100 }
    }

    /// Weight is rounded first, as the scale does. Sex only changes the metabolic age.
    public static func compute(heightCm: Int, weightKg rawWeight: Double, impedances imps: [Double], age: Int, male: Bool) -> BodyComposition? {
        guard heightCm > 0, impedancesValid(imps) else { return nil }
        let weight = round1(rawWeight)
        let scaled0 = imps[0] * 0.826
        let scaled5 = imps[5] <= imps[0] ? imps[5] * 0.826 : scaled0 - 3
        var fatMass = weight * -0.138 + Double(heightCm) * 0.164 + round1(bmi(heightCm: heightCm, weightKg: weight)) * 2.657
        fatMass += imps[2] * -0.053 + imps[1] * -0.000491 + scaled0 * -0.03 + imps[4] * -0.127 + imps[3] * -0.052
        fatMass += imps[7] * 0.07 + imps[6] * 0.019 + scaled5 * 0.439 + imps[9] * 0.153 + imps[8] * 0.07 - 88.052
        let percent = min(max(fatMass / weight * 100, 3), 60)

        let roundedFat = round1(percent / 100 * weight)
        let ffm = weight - roundedFat
        let waterMass = ffm * 0.733
        let musclePercent = round1((ffm * 0.733 + ffm * 0.2) / weight * 100)
        let bfr = round1(percent)
        return BodyComposition(
            bmi: round1(bmi(heightCm: heightCm, weightKg: weight)),
            fatPercent: bfr,
            waterPercent: round1(waterMass / weight * 100),
            musclePercent: musclePercent,
            muscleKg: round1(musclePercent / 100 * weight),
            boneKg: round1(ffm * 0.067),
            subcutaneousFatPercent: round1((bfr * -0.0002 + 0.72) * bfr),
            visceralFat: min(max(Int(ffm * -0.029 + roundedFat * 0.502 - 0.477), 1), 20),
            proteinPercent: round1(ffm * 0.2 / weight * 100),
            skeletalMusclePercent: round1((waterMass * 0.834 - 2.627) / weight * 100),
            bmrKcal: Int(ffm * 21.6 + 370),
            leanMassKg: ffm,
            metabolicAge: age >= 10 ? bodyAge(age: age, fatPercent: bfr, male: male) : nil)
    }

    /// The age nudged by a body-fat band per sex. The female band at 45..<46 giving +0 is the vendor's, not a slip.
    static func bodyAge(age: Int, fatPercent: Double, male: Bool) -> Int {
        let bands: [(Double, Int)] = male
            ? [(14, -3), (19, -2), (24, -1), (27, 1), (30, 2), (33, 3), (36, 4)]
            : [(24, -3), (28, -2), (32, -1), (35, 1), (38, 2), (42, 3), (45, 4), (46, 0)]
        return age + (bands.first { fatPercent < $0.0 }?.1 ?? 5)
    }
}

/// The Relaxmedic scale (Fitdays app, icomon protocol 107) over Bluetooth LE.
///
/// Frames are 20 bytes both ways: `[seq][len][fragment][16 bytes][checksum]`, where `len` counts the whole
/// message after its command byte and the checksum is `sum(bytes 3...18) & 0x1F`. The scale drops writes
/// with a wrong checksum without saying so, and shows nothing until it gets the user's profile.
public struct RelaxmedicProtocol: Sendable {
    public static let service = "FFB0"
    /// Profile and acknowledgements go here.
    public static let write = "FFB1"
    /// Live weight, notified.
    public static let live = "FFB2"
    /// Device info, the result and requests for an ack, indicated.
    public static let result = "FFB3"

    public enum Message: Equatable, Sendable {
        case liveWeight(kg: Double)
        /// Weight and ten impedances. The scale repeats it until acknowledged.
        case result(kg: Double, impedances: [Double], ack: [UInt8])
        /// The scale asks for an ack of this frame.
        case ackRequest(ack: [UInt8])
    }

    private var outgoing: UInt8 = 0
    private var stream: [UInt8] = []
    private var expected = 0

    public init() {}

    static func checksum(_ frame: [UInt8]) -> UInt8 {
        UInt8(frame[3...18].reduce(0) { $0 + Int($1) } & 0x1F)
    }

    /// A message (command byte first) in one frame. Only 16 bytes fit: the profile's last byte falls off,
    /// with `len` still counting it, which is what the vendor app sends and the scale accepts.
    mutating func frame(_ message: [UInt8]) -> [UInt8] {
        var frame = [UInt8](repeating: 0, count: 20)
        frame[0] = outgoing
        outgoing &+= 1
        frame[1] = UInt8(message.count - 1)
        frame.replaceSubrange(3..<(3 + min(message.count, 16)), with: message.prefix(16))
        frame[19] = Self.checksum(frame)
        return frame
    }

    /// Who is standing on it. Sex and age ride in one byte, the only place they are sent.
    public mutating func profile(now: Date, timeZone: TimeZone, heightCm: Int, weightKg: Double, age: Int, male: Bool) -> [UInt8] {
        func be(_ value: UInt32, _ bytes: Int) -> [UInt8] { (0..<bytes).reversed().map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }
        let offset = timeZone.secondsFromGMT(for: now) / 60
        let encodedOffset = UInt32(abs(offset) & 0x7FFF) | (offset < 0 ? 0x8000 : 0)
        var message: [UInt8] = [0xBA]
        message += be(UInt32(now.timeIntervalSince1970), 4) + be(encodedOffset, 2) + be(0, 4)  // user id 0
        message += [UInt8(clamping: heightCm)] + be(UInt32(max(weightKg, 0) * 100), 2)
        message += [(male ? 0x80 : 0) | UInt8(clamping: age) & 0x7F]
        message += [0x2F, 0x0F]  // feature bits and trailer, verbatim from a capture the scale accepted
        return frame(message)
    }

    public mutating func ack(_ ack: [UInt8]) -> [UInt8] {
        frame([0xB0] + ack + [0])
    }

    /// Feed every notified frame; returns a message once all its fragments arrived.
    public mutating func receive(_ frame: [UInt8]) -> Message? {
        guard frame.count == 20, frame[19] == Self.checksum(frame) else { return nil }
        let chunk = Array(frame[3...18])
        if frame[2] == 0 {
            stream = chunk
            expected = Int(frame[1])
        } else {
            guard !stream.isEmpty else { return nil }
            stream += chunk
        }
        guard stream.count >= expected + 1 else { return nil }
        let message = Array(stream[0...expected])
        stream = []
        let payload = Array(message.dropFirst())
        func u32(_ i: Int) -> UInt32 { payload[i..<(i + 4)].reduce(0) { $0 << 8 | UInt32($1) } }
        let ack = [frame[0]]
        switch message[0] {
        case 0xA2 where payload.count >= 5:
            return .liveWeight(kg: Double(u32(1) & 0x3FFFF) / 1000)
        case 0xA3 where payload.count >= 5:
            let impedances = stride(from: 5, to: payload.count - 1, by: 2).map { Double(UInt16(payload[$0]) << 8 | UInt16(payload[$0 + 1])) / 10 }
            return .result(kg: Double(u32(0) & 0x3FFFF) / 1000, impedances: impedances, ack: ack)
        case 0xA0:
            return .ackRequest(ack: ack)
        default:
            return nil
        }
    }
}
