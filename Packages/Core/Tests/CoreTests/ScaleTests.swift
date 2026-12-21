import Foundation
import Testing
@testable import Core

struct ScaleTests {
    static let imps: [Double] = [20, 300, 320, 310, 305, 18, 300, 315, 308, 302]

    /// Frames the scale would send for one message, split into fragments of 16 bytes.
    static func frames(_ message: [UInt8], seq: UInt8 = 7) -> [[UInt8]] {
        stride(from: 0, to: message.count, by: 16).enumerated().map { index, start in
            var frame = [UInt8](repeating: 0, count: 20)
            frame[0] = seq
            frame[1] = UInt8(message.count - 1)
            frame[2] = UInt8(index)
            let chunk = message[start..<min(start + 16, message.count)]
            frame.replaceSubrange(3..<(3 + chunk.count), with: chunk)
            frame[19] = RelaxmedicProtocol.checksum(frame)
            return frame
        }
    }

    @Test func profileIsTheBytesTheScaleAccepts() {
        var scale = RelaxmedicProtocol()
        let frame = scale.profile(
            now: Date(timeIntervalSince1970: 1_766_000_000), timeZone: TimeZone(secondsFromGMT: -3 * 3600)!,
            heightCm: 178, weightKg: 80, age: 30, male: true)
        let expected: [UInt8] = [0, 16, 0, 0xBA, 0x69, 0x43, 0x05, 0x80, 0x80, 0xB4, 0, 0, 0, 0, 0xB2, 0x1F, 0x40, 0x9E, 0x2F, 0x1D]
        #expect(frame == expected)
        // The next frame has the next sequence number.
        #expect(scale.ack([7]) .prefix(6) == [1, 2, 0, 0xB0, 7, 0])
    }

    @Test func resultArrivesInTwoFragments() {
        var scale = RelaxmedicProtocol()
        let payload = [UInt8]([0x00, 0x01, 0x39, 0x9E, 0]) + Self.imps.flatMap { [UInt8(Int($0 * 10) >> 8), UInt8(Int($0 * 10) & 0xFF)] }
        let parts = Self.frames([0xA3] + payload)
        #expect(parts.count == 2)
        #expect(scale.receive(parts[0]) == nil)
        #expect(scale.receive(parts[1]) == .result(kg: 80.286, impedances: Self.imps, ack: [7]))
    }

    @Test func liveWeightAndAckRequest() {
        var scale = RelaxmedicProtocol()
        #expect(scale.receive(Self.frames([0xA2, 1, 0, 0x01, 0x39, 0x9E, 0, 0])[0]) == .liveWeight(kg: 80.286))
        #expect(scale.receive(Self.frames([0xA0, 1], seq: 3)[0]) == .ackRequest(ack: [3]))
    }

    @Test func dropsFramesWithAWrongChecksum() {
        var scale = RelaxmedicProtocol()
        var frame = Self.frames([0xA2, 1, 0, 0x01, 0x39, 0x9E, 0, 0])[0]
        frame[19] ^= 1
        #expect(scale.receive(frame) == nil)
        #expect(scale.receive(Array(frame.prefix(19))) == nil)
    }

    // The two rounding cases openScale pins: half-up, and in single precision.
    @Test func roundsLikeTheVendorLibrary() {
        #expect(Float(Wla25.round1(26.35)) == 26.4)
        #expect(Float(Wla25.round1(1.95)) == 1.9)
        #expect(Float(Wla25.round1(70.4)) == 70.4)
    }

    @Test func checksTheImpedances() {
        #expect(Wla25.impedancesValid(Self.imps))
        #expect(!Wla25.impedancesValid(Array(Self.imps.prefix(9))))
        var low = Self.imps
        low[3] = 20
        #expect(!Wla25.impedancesValid(low))
        #expect(Wla25.compute(heightCm: 178, weightKg: 80, impedances: Array(repeating: 0, count: 10), age: 30, male: true) == nil)
    }

    @Test func weightChangeOverThirtyDays() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func weighing(daysAgo: Double, _ kg: Double) -> Weighing {
            Weighing(date: now.addingTimeInterval(-daysAgo * 86_400), weightKg: kg, impedances: [], composition: nil)
        }
        #expect([Weighing]().change() == nil)
        #expect([weighing(daysAgo: 0, 80)].change() == nil)
        // The one from 40 days ago is out of the window.
        #expect([weighing(daysAgo: 40, 90), weighing(daysAgo: 20, 82.4), weighing(daysAgo: 5, 81), weighing(daysAgo: 0, 80.9)].change() == -1.5)
        #expect([weighing(daysAgo: 40, 90), weighing(daysAgo: 0, 80.9)].change() == nil)
    }

    @Test func compositionStaysConsistent() throws {
        for weight in [45.0, 70, 80.3, 120] {
            let body = try #require(Wla25.compute(heightCm: 178, weightKg: weight, impedances: Self.imps, age: 30, male: true))
            #expect((3...60).contains(body.fatPercent))
            #expect((1...20).contains(body.visceralFat))
            #expect(body.bmrKcal == Int(body.leanMassKg * 21.6 + 370))
            #expect(abs(body.muscleKg - body.musclePercent / 100 * Wla25.round1(weight)) < 0.051)
        }
    }

    @Test func metabolicAgeFollowsTheBands() {
        #expect(Wla25.bodyAge(age: 30, fatPercent: 13, male: true) == 27)
        #expect(Wla25.bodyAge(age: 30, fatPercent: 25, male: true) == 31)
        #expect(Wla25.bodyAge(age: 30, fatPercent: 40, male: true) == 35)
        #expect(Wla25.bodyAge(age: 30, fatPercent: 45.5, male: false) == 30)
    }
}

@Test func sexStartsAsTheScreenShowsIt() throws {
    let defaults = try #require(UserDefaults(suiteName: "sexStartsAsTheScreenShowsIt"))
    defaults.removeObject(forKey: ScaleProfile.maleKey)
    #expect(ScaleProfile.male(in: defaults) == ScaleProfile.maleDefault)
    defaults.set(false, forKey: ScaleProfile.maleKey)
    #expect(!ScaleProfile.male(in: defaults))
    defaults.removeObject(forKey: ScaleProfile.maleKey)
}

@Test func noCompositionWithoutHeight() {
    let imps: [Double] = [20, 300, 320, 310, 305, 18, 300, 315, 308, 302]
    #expect(Wla25.compute(heightCm: 0, weightKg: 80, impedances: imps, age: 30, male: true) == nil)
    #expect(Wla25.compute(heightCm: 178, weightKg: 80, impedances: imps, age: 30, male: true) != nil)
}
