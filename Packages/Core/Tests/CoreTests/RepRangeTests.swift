import Foundation
import Testing
@testable import Core

/// Presses of 50 cm. `tops` and `bottoms` are where each rep turns, as a share of that; a sensor bias and noise are included.
private func press(tops: [Double], bottoms: [Double], pull: Bool = false) -> [MotionSample] {
    var height = [Double](repeating: 0, count: 150), at = 0.0
    for (top, bottom) in zip(tops, bottoms) {
        for target in [top, bottom] {
            let from = at
            height += (0..<150).map { (i: Int) -> Double in
                let done: Double = (1 - cos(Double.pi * Double(i) / 150)) / 2
                return from + (target - from) * done
            }
            height += [Double](repeating: target, count: 20)
            at = target
        }
    }
    height += [Double](repeating: at, count: 400)
    // Rounded corners: no arm stops at once.
    for _ in 0..<3 {
        let sharp = height
        height = sharp.indices.map { (i: Int) -> Double in
            let nearby = sharp[max(i - 5, 0)...min(i + 5, sharp.count - 1)]
            return nearby.reduce(0, +) / Double(nearby.count)
        }
    }
    return (1..<(height.count - 1)).map { i in
        let bend: Double = height[i + 1] - 2 * height[i] + height[i - 1]
        let lift: Double = (pull ? -0.5 : 0.5) * bend * 1e4 / 9.81
        let t = Double(i) / 100, noise = 0.02 * sin(t * 17) + 0.01 * sin(t * 31)
        // The watch reports gravity, and acceleration along it as positive when going up.
        return MotionSample(t: t, values: [-lift + 0.004 + noise, noise, 0, 0.5 * lift, 0, 0, -1, 0, 0])
    }
}

private func ranges(_ motion: [MotionSample]) -> [RepRange]? {
    var detector = SetDetector(parameters: .defaults(for: .push))
    for sample in motion { _ = detector.append(sample) }
    _ = detector.end()
    return detector.movement?.ranges
}

@Test(arguments: [false, true]) func findsTheRepsCutShort(pull: Bool) throws {
    var tops = [Double](repeating: 1, count: 10), bottoms = [Double](repeating: 0, count: 10)
    tops[3] = 0.5  // the fourth goes only halfway out
    bottoms[6] = 0.5  // the seventh comes only halfway back
    let reps = try #require(ranges(press(tops: tops, bottoms: bottoms, pull: pull)))
    let full = try #require(RepRange.full(reps))
    #expect(abs(full.up - 50) < 8 && abs(full.down - 50) < 8, "\(full)")
    let out = reps.map { pull ? $0.share(of: full).down : $0.share(of: full).up }
    let back = reps.map { pull ? $0.share(of: full).up : $0.share(of: full).down }
    // The eighth starts from where the seventh stopped, so its way out is short as well.
    #expect(out.indices.filter { out[$0] < RepRange.short } == [3, 7], "\(out)")
    #expect(back.indices.filter { back[$0] < RepRange.short } == [3, 6], "\(back)")
}

@Test func movementThatIsNotVerticalIsNotMeasured() {
    let row = press(tops: Array(repeating: 1, count: 8), bottoms: Array(repeating: 0, count: 8)).map { sample in
        var sideways = sample
        sideways.values[1] = sample.values[0]
        sideways.values[0] = 0
        return sideways
    }
    #expect(ranges(row) == nil)
}

@Test func comparesWithTheLastWorkouts() {
    func workout(_ day: Double, _ name: String, _ up: Double) -> CompletedWorkout {
        let date = Date(timeIntervalSince1970: day * 86400)
        return CompletedWorkout(title: "", startedAt: date, endedAt: date, exercises: [CompletedExercise(
            name: name, hevyTemplateID: nil,
            sets: [CompletedSet(reps: 6, weightKg: 20, ranges: Array(repeating: RepRange(up: up, down: up), count: 6))])])
    }
    let history = [workout(1, "Press", 50), workout(2, "Curl", 30), workout(3, "Press", 52)]
    let before = history.ranges(of: "Press", hevyTemplateID: nil)
    #expect(before.count == 12)
    #expect(RepRange.full(Array(before.prefix(4))) == nil)
    // A whole set at 35 cm is even, but short for this person.
    let today = Array(repeating: RepRange(up: 35, down: 35), count: 10)
    let full = RepRange.full(before + today)!
    #expect(today[0].share(of: full).up < RepRange.short)
}
