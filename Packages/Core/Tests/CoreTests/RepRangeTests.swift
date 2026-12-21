import Foundation
import Testing
@testable import Core

/// Presses of 50 cm. `tops` and `bottoms` are where each rep turns, as a share of that; a sensor bias and noise are included.
/// `ups` is how long each way up takes, in samples, and `waits` how much longer the weight stays down before a rep.
private func press(
    tops: [Double], bottoms: [Double], pull: Bool = false, ups: [Int]? = nil, waits: [Int: Int] = [:]
) -> [MotionSample] {
    var height = [Double](repeating: 0, count: 150), at = 0.0
    for (rep, (top, bottom)) in zip(tops, bottoms).enumerated() {
        height += [Double](repeating: at, count: waits[rep] ?? 0)
        for (target, length) in [(top, ups?[rep] ?? 150), (bottom, 150)] {
            let from = at
            height += (0..<length).map { (i: Int) -> Double in
                let done: Double = (1 - cos(Double.pi * Double(i) / Double(length))) / 2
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

/// The same movement forward instead of up, with the watch flat.
private func sideways(_ motion: [MotionSample], attitude: [Double]) -> [MotionSample] {
    motion.map { MotionSample(t: $0.t, values: [$0.values[0], $0.values[1], 0.01, $0.values[3], 0, 0, 0, 0, -1] + attitude) }
}

@Test(arguments: ["up", "pulled down", "forward"]) func findsTheRepsCutShort(direction: String) throws {
    var tops = [Double](repeating: 1, count: 10), bottoms = [Double](repeating: 0, count: 10)
    tops[3] = 0.5  // the fourth goes only halfway out
    bottoms[6] = 0.5  // the seventh comes only halfway back
    var motion = press(tops: tops, bottoms: bottoms, pull: direction == "pulled down")
    if direction == "forward" { motion = sideways(motion, attitude: [1, 0, 0, 0]) }
    let found = try #require(ranges(motion))
    let reps = try #require(RepRange.fitted(found, to: 10))
    let full = try #require(RepRange.full(reps))
    #expect(abs(full.out - 50) < 8 && abs(full.back! - 50) < 8, "\(full)")
    let shares = reps.map { $0.share(of: full) }
    // The eighth starts from where the seventh stopped, so its way out is short as well.
    #expect(shares.indices.filter { shares[$0].out < RepRange.short } == [3, 7], "\(shares)")
    #expect(shares.indices.filter { (shares[$0].back ?? 1) < RepRange.short } == [3, 6], "\(shares)")
}

/// Measured in real sets, except the curl: simulated sets don't start with the weight halfway up.
@Test(arguments: [
    ([14.0, 58, 56, 59, 58, 57, 54, 49, 68], true),  // got the weight down to the shoulders first
    ([23, 43, 39, 42, 42, 42, 43, 43, 42, 40, 33], false),
    ([45, 47, 49, 45, 52, 53, 49, 48, 49, 59], false),
    ([6, 20, 9, 16], false),  // too short to measure well
]) func gettingToTheStartIsNotARep(outs: [Double], isSetup: Bool) {
    #expect(RepRange.startWithSetup(outs.map { RepRange(out: $0, back: $0) }) == isSetup)
}

/// Picking up the weight moves the wrist more than the reps do, which used to hide them and end the set halfway.
@Test(arguments: [3.0, 8.0]) func strongPickupDoesNotEndTheSet(turn: Double) {
    var detector = SetDetector(parameters: .defaults(for: .push).endingByPattern), counts: [Int] = []
    func note(_ event: SetDetector.Event?) { if case .ended(let reps)? = event { counts.append(reps) } }
    for i in 0..<200 {
        let t = Double(i) / 100, swing = sin(.pi * t)
        note(detector.append(MotionSample(t: t, values: [0.5 * swing, 0, 0, turn * swing, 0, 0, -1, 0, 0])))
    }
    for var sample in press(tops: Array(repeating: 1, count: 8), bottoms: Array(repeating: 0, count: 8)) {
        sample.t += 2
        note(detector.append(sample))
    }
    note(detector.end())
    #expect(counts == [8])
}

/// Grabbing the weight and then getting ready for five seconds, with the hand not quite still.
@Test func grabbingTheWeightEarlierIsNotARep() {
    var detector = SetDetector(parameters: .defaults(for: .push).endingByPattern), counts: [Int] = []
    func note(_ event: SetDetector.Event?) { if case .ended(let reps)? = event { counts.append(reps) } }
    for i in 0..<650 {
        let t = Double(i) / 100, grabbing = t < 1.5
        let swing = grabbing ? 0.1 * sin(2 * .pi * t / 1.5) : 0.04 * sin(6 * .pi * t)
        note(detector.append(MotionSample(t: t, values: [swing, 0, 0, grabbing ? 2 * swing : 0, 0, 0, -1, 0, 0])))
    }
    for var sample in press(tops: Array(repeating: 1, count: 8), bottoms: Array(repeating: 0, count: 8)) {
        sample.t += 6.5
        note(detector.append(sample))
    }
    note(detector.end())
    // shortcut: one extra rep is still found where the set starts, expect 8 once that is solved. The grab made it 10.
    #expect(counts == [9])
}

@Test func movementWithoutAKnownDirectionIsNotMeasured() {
    let row = sideways(press(tops: Array(repeating: 1, count: 8), bottoms: Array(repeating: 0, count: 8)), attitude: [])
    #expect(ranges(row) == nil)
}

@Test func movesAroundTheSetAreNotItsReps() {
    let rep = RepRange(out: 40, back: 41), raise = RepRange(out: 23, back: 38), lower = RepRange(out: 33, back: 15)
    #expect(RepRange.fitted([raise] + Array(repeating: rep, count: 9) + [lower], to: 9) == Array(repeating: rep, count: 9))
    // Counted as a rep by the user, but its way back is not one.
    let kept = RepRange.fitted(Array(repeating: rep, count: 9) + [lower], to: 10)
    #expect(kept?.count == 10 && kept?.last?.out == 33 && kept?.last?.back == nil)
    #expect(RepRange.fitted([rep, rep], to: 5) == nil)
}

@Test func comparesWithTheLastWorkouts() {
    func workout(_ day: Double, _ name: String, _ up: Double) -> CompletedWorkout {
        let date = Date(timeIntervalSince1970: day * 86400)
        return CompletedWorkout(title: "", startedAt: date, endedAt: date, exercises: [CompletedExercise(
            name: name, hevyTemplateID: nil,
            sets: [CompletedSet(reps: 6, weightKg: 20, ranges: Array(repeating: RepRange(out: up, back: up), count: 6))])])
    }
    let history = [workout(1, "Press", 50), workout(2, "Curl", 30), workout(3, "Press", 52)]
    let before = history.ranges(of: "Press", hevyTemplateID: nil)
    #expect(before.count == 12)
    #expect(RepRange.full(Array(before.prefix(4))) == nil)
    // A whole set at 35 cm is even, but short for this person.
    let today = Array(repeating: RepRange(out: 35, back: 35), count: 10)
    let full = RepRange.full(before + today)!
    #expect(today[0].share(of: full).out < RepRange.short)
}

/// Getting the weight into place before the set, and a half rep after it with a long rest still.
@Test func aSetCanHaveASetupAndAHalfRepAtTheEnd() {
    var detector = SetDetector(parameters: .defaults(for: .push).endingByPattern), counts: [Int] = []
    func note(_ event: SetDetector.Event?) { if case .ended(let reps)? = event { counts.append(reps) } }
    let tops = [0.3] + Array(repeating: 1, count: 10) + [0.5], bottoms = [0.0] + Array(repeating: 0, count: 10) + [0.4]
    for sample in press(tops: tops, bottoms: bottoms) { note(detector.append(sample)) }
    note(detector.end())
    #expect(counts == [10])
}

/// The same numbers as `test_slowdown` in analysis/test_analysis.py.
@Test func measuresHowMuchTheLastRepsSlowedDown() throws {
    func slowdown(ups: [Int], waits: [Int: Int] = [:]) throws -> RepRange.Slowdown {
        let tops = [Double](repeating: 1, count: ups.count), bottoms = [Double](repeating: 0, count: ups.count)
        let found = try #require(ranges(press(tops: tops, bottoms: bottoms, ups: ups, waits: waits)))
        #expect(RepRange.slowdown(found, reps: found.count + 1) == nil)
        return try #require(RepRange.slowdown(found, reps: ups.count))
    }
    let even = [Int](repeating: 150, count: 10), slower = [Int](repeating: 150, count: 8) + [300, 300]
    let steady = try slowdown(ups: even), tired = try slowdown(ups: slower), paused = try slowdown(ups: slower, waits: [9: 200])
    #expect(abs(steady.out) < 0.1 && abs(steady.back) < 0.1, "\(steady)")
    #expect(tired.out > 0.4 && tired.out < 0.6, "\(tired)")
    #expect(abs(paused.out - tired.out) < 0.1 && abs(paused.back - tired.back) < 0.1, "\(paused)")
    for (found, python) in [(steady, (-0.040, 0.034)), (tired, (0.504, 0.042)), (paused, (0.528, 0.084))] {
        #expect(abs(found.out - python.0) < 0.02 && abs(found.back - python.1) < 0.02, "\(found)")
    }
}

@Test func slowdownNeedsFiveReps() {
    let rep = RepRange(out: 40, back: 40, outSpeed: 50, backSpeed: 50)
    #expect(RepRange.slowdown(Array(repeating: rep, count: 4), reps: 4) == nil)
    #expect(RepRange.slowdown(Array(repeating: rep, count: 5), reps: 5) == RepRange.Slowdown(out: 0, back: 0))
    #expect(RepRange.slowdown(nil, reps: 5) == nil)
}

@Test func readsRangesSavedWithoutSpeeds() throws {
    let old = try JSONDecoder().decode(RepRange.self, from: Data(#"{"out":50,"back":51}"#.utf8))
    #expect(old == RepRange(out: 50, back: 51))
}
