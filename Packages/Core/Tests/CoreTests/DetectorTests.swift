import Foundation
import Testing
@testable import Core

private let folder = Bundle.module.url(forResource: "fixtures", withExtension: nil)!
private let fixtureNames = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
    .filter { $0.hasSuffix(".csv") }.map { String($0.dropLast(4)) }.sorted()
private let truth = try! JSONDecoder().decode(
    [String: Truth].self, from: Data(contentsOf: folder.appending(path: "truth.json")))

private struct Truth: Decodable {
    struct Set: Decodable { var reps: Int, ends: [Double] }
    var sets: [Set]
}

private func recording(_ name: String) throws -> SetRecording {
    try SetRecording(csv: String(contentsOf: folder.appending(path: "\(name).csv"), encoding: .utf8))
}

private func replay(
    _ recording: SetRecording, rate: Double = 50, parameters: DetectorParameters = .defaults(for: .push)
) -> [(t: Double, event: SetDetector.Event)] {
    var detector = SetDetector(parameters: parameters, rate: rate)
    return recording.motion.compactMap { s in detector.append(s).map { (s.t, $0) } }
}

/// What one fixture produced, set by set.
private struct Outcome {
    var sets: [(live: Int, ended: Int, maxLag: Double)] = []
    var problems: [String] = []
    var exact: Bool { problems.isEmpty && sets.map(\.ended) == expected }
    var expected: [Int]

    /// `maxLag` is how long after a rep's movement ended its event arrived, in seconds.
    init(_ name: String) throws {
        let want = truth[name]!.sets
        expected = want.map(\.reps)
        var open: (live: Int, maxLag: Double)?
        for (t, event) in replay(try recording(name)) {
            switch event {
            case .started:
                if open != nil { problems.append("started inside a set at \(t)") }
                open = (0, 0)
            case .rep(let n):
                // The count may drop when a mark turns out not to be a rep.
                guard var set = open, n == set.live + 1 || n < set.live else { problems.append("rep(\(n)) out of order at \(t)"); continue }
                if sets.count < want.count, n <= want[sets.count].ends.count {
                    set.maxLag = max(set.maxLag, t - want[sets.count].ends[n - 1])
                }
                set.live = n
                open = set
            case .ended(let reps):
                guard let set = open else { problems.append("ended without started at \(t)"); continue }
                sets.append((set.live, reps, set.maxLag))
                open = nil
            }
        }
        if open != nil { problems.append("never ended") }
    }
}

@Test func fixturesAreThere() {
    #expect(fixtureNames.count >= 20)
    #expect(Set(truth.keys) == Set(fixtureNames))
}

@Test(arguments: fixtureNames) func replayCountsTheSets(name: String) throws {
    let outcome = try Outcome(name)
    let ends = truth[name]!.sets.map(\.ends)
    #expect(outcome.problems.isEmpty, "\(outcome.problems)")
    #expect(outcome.sets.count == outcome.expected.count)
    for (set, reps) in zip(outcome.sets, outcome.expected) {
        // The wobble recordings guard against counting every rep twice; their first or last rep can be off.
        #expect(abs(set.ended - reps) <= (name.contains("wobble") ? 1 : 0), "wanted \(reps), got \(set.ended)")
    }
    for (set, ends) in zip(outcome.sets, ends) {
        #expect(abs(set.live - set.ended) <= 1, "live \(set.live), final \(set.ended)")
        let rep = (ends.last! - ends.first!) / Double(ends.count - 1)
        #expect(set.maxLag <= rep, "a rep arrived \(set.maxLag) s late, a rep takes \(rep) s")
    }
}

@Test func summary() throws {
    for (title, heldOut) in [("tuned", false), ("held out", true)] {
        let outcomes = try fixtureNames.filter { $0.contains("heldout") == heldOut }.map { ($0, try Outcome($0)) }
        let sets = outcomes.flatMap { $0.1.sets }
        let live = zip(sets, outcomes.flatMap { truth[$0.0]!.sets }).filter { $0.0.live == $0.1.reps }.count
        print("\(title): \(outcomes.filter { $0.1.exact }.count)/\(outcomes.count) recordings exact, "
            + "live total right in \(live)/\(sets.count) sets, worst lag \(sets.map(\.maxLag).max() ?? 0) s")
        for (name, outcome) in outcomes where !outcome.exact {
            print("  \(name): wanted \(outcome.expected), got \(outcome.sets.map { "\($0.live)->\($0.ended)" }) \(outcome.problems)")
        }
    }
}

@Test func garbageSamplesAreIgnored() throws {
    var detector = SetDetector(parameters: .defaults(for: .squat))
    let good = [Double](repeating: 0, count: 13)
    for sample in [
        MotionSample(t: .nan, values: good), MotionSample(t: 1, values: [1, 2]),
        MotionSample(t: 2, values: good), MotionSample(t: 2, values: good), MotionSample(t: 1, values: good),
        MotionSample(t: 3, values: [Double.infinity] + good.dropFirst()), MotionSample(t: 1e12, values: good),
    ] {
        #expect(detector.append(sample) == nil)
    }
    #expect(detector.end() == nil)
}

@Test func recordingEndingMidSetIsEndedByEnd() throws {
    let rec = try recording("synthetic-curl-fast")
    var detector = SetDetector(parameters: .defaults(for: .pull), rate: 50)
    for sample in rec.motion.prefix(while: { $0.t < truth["synthetic-curl-fast"]!.sets[0].ends.last! + 1.5 }) { _ = detector.append(sample) }
    #expect(detector.end() == .ended(reps: 6))
    let movement = try #require(detector.movement)
    #expect(movement.reps.count == 6)
    #expect(movement.reps.allSatisfy { movement.curve.indices.contains($0) })
}

@Test func sizesShowIncompleteReps() throws {
    let shares = [1, 1, 0.9, 0.6, 1, 0.75]
    var detector = SetDetector(parameters: .defaults(for: .pull))
    for i in 0..<2000 {
        let t = Double(i) / 100 - 2, phase = 2 * Double.pi * t / 2.5, rep = Int(t / 2.5)
        let share = t >= 0 && rep < shares.count ? shares[rep] : 0
        let angle = share * (1 - cos(phase)), speed = share * sin(phase) * 2 * Double.pi / 2.5
        _ = detector.append(MotionSample(t: t, values: [0, 0, 0, speed, 0, 0, 0, sin(angle), -cos(angle)]))
    }
    _ = detector.end()
    let sizes = try #require(detector.movement).sizes
    try #require(sizes.count == shares.count)
    for (size, share) in zip(sizes, shares) { #expect(abs(size - share) < 0.08, "\(size), expected \(share)") }
}

/// Without rests, and stopped halfway, the marks can land at the bottom of the movement, between two reps.
@Test func sizesDoNotDependOnWhereTheMarkIs() throws {
    for stop in stride(from: 10.5, through: 13, by: 0.25) {
        var detector = SetDetector(parameters: .defaults(for: .pull))
        for i in 0..<Int(stop * 100) {
            let t = Double(i) / 100, phase = 2 * Double.pi * t / 2.5
            let share = Int(t / 2.5) == 3 ? 0.6 : 1
            let angle = share * (1 - cos(phase)), speed = share * sin(phase) * 2 * Double.pi / 2.5
            _ = detector.append(MotionSample(t: t, values: [0, 0, 0.1 * cos(phase), speed, 0, 0, 0, sin(angle), -cos(angle)]))
        }
        _ = detector.end()
        let sizes = try #require(detector.movement).sizes
        #expect(sizes.contains { abs($0 - 0.6) < 0.1 }, "stopped at \(stop): \(sizes)")
    }
}

/// Bringing the arm into position and putting the weight down also make a peak each.
@Test func gettingIntoPositionIsNotARep() throws {
    var detector = SetDetector(parameters: .defaults(for: .push))
    var live: [Int] = [], ended: [Int] = []
    for i in 0..<3400 {
        let t = Double(i) / 100
        // 1 s to raise the arm, 10 presses of 2.5 s, 1 s to lower it.
        let pressing = t >= 3 && t < 28
        let raised = t < 2 ? 0 : t < 3 ? (1 - cos(Double.pi * (t - 2))) / 2 : t < 28 ? 1 : t < 29 ? (1 + cos(Double.pi * (t - 28))) / 2 : 0
        let turning = (t >= 2 && t < 3) || (t >= 28 && t < 29)
        let phase = 2 * Double.pi * (pressing ? t - 3 : 0) / 2.5
        let angle = raised * 1.8 + (pressing ? 0.1 * (1 - cos(phase)) : 0)
        let lift = pressing ? 0.2 * cos(phase) : turning ? 0.3 * sin(2 * Double.pi * t) : 0
        let turn = turning ? (t < 3 ? 1 : -1) * 0.9 * Double.pi * sin(Double.pi * (t - t.rounded(.down))) : pressing ? 0.25 * sin(phase) : 0
        switch detector.append(MotionSample(t: t, values: [lift, 0, 0, turn, 0, 0, 0, sin(angle), -cos(angle)])) {
        case .rep(let count): live.append(count)
        case .ended(let reps): ended.append(reps)
        default: break
        }
    }
    #expect(ended == [10])
    #expect(live.last == 10, "\(live)")
}

/// Presses that start and end at the same point as the marks: grabbing and letting go make one extra mark each.
@Test func grabbingAndReleasingAreNotReps() throws {
    let reps = 10, rep = 3.4, start = 3.0, end = start + Double(reps) * rep
    let motion = (0..<4600).map { i -> MotionSample in
        let t = Double(i) / 100
        func bump(_ center: Double, _ width: Double) -> Double { exp(-pow((t - center) / width, 2)) }
        let turns = (0...reps).reduce(0) { $0 + bump(start + Double($1) * rep, 0.25) }
        let pressing = t >= start && t < end
        let phase = 2 * Double.pi * (t - start) / rep
        let angle = pressing ? 0.1 * (1 - cos(phase)) : 0
        let grab = bump(start - 1, 0.4), release = bump(end + rep, 0.3)
        return MotionSample(t: t, values: [
            0.05 - 0.25 * turns - 0.25 * release, 0, 0.3 * release,
            2 * release, (pressing ? 0.3 * sin(phase) : 0) + 1.5 * grab, 0,
            sin(angle), 0, -cos(angle), 1, 0, 0, 0,
        ])
    }
    let recording = SetRecording(
        info: .init(exercise: .benchPress, reps: reps, placement: .wrist, startedAt: .now, device: "Watch"),
        motion: motion, heartRate: [])
    let defaults = DetectorParameters.defaults(for: .push)
    #expect(defaults.repCount(in: recording) == reps + 1, "only the release is recognizable without calibration")
    let calibrated = defaults.calibrated(with: [recording])
    #expect(calibrated.maxSetup != nil)
    #expect(calibrated.repCount(in: recording) == reps)
}

/// Arm raised while it starts, then shaky presses that are all a bit different from each other.
@Test func unevenRepsAreAllCounted() throws {
    let reps = 9, rep = 3.6, start = 2.0, end = start + Double(reps) * rep
    let motion = (0..<Int((end + 5) * 100)).map { i -> MotionSample in
        let t = Double(i) / 100, pressing = t >= start && t < end
        let phase = 2 * Double.pi * (t - start) / rep
        let shake = pressing ? (0..<4).reduce(0.0) { $0 + sin(t * [1.9, 2.9, 3.7, 4.7][$1] + Double($1)) } : 0
        let raise = t < 0.5 ? 0 : t < 1.5 ? (1 - cos(Double.pi * (t - 0.5))) / 2 : 1
        let tilt = pressing ? 0.1 * (1 - cos(phase)) : 0
        return MotionSample(t: t, values: [
            pressing ? 0.05 * cos(phase) + 0.03 * shake : 0, 0, 0,
            (pressing ? 0.2 * sin(phase) : 0) + 0.13 * shake, 0, 0,
            sin(tilt), -0.65 * (1 - raise), -cos(tilt), 1, 0, 0, 0,
        ])
    }
    let recording = SetRecording(
        info: .init(exercise: .benchPress, reps: reps, placement: .wrist, startedAt: .now, device: "Watch"),
        motion: motion, heartRate: [])
    #expect(DetectorParameters.defaults(for: .push).repCount(in: recording) == reps)
}

/// Eight curls of 2.5 s, one `odd` movement after the fifth, then fidgeting without ever pausing.
@Test func setEndsWhenThePatternBreaks() throws {
    var detector = SetDetector(parameters: DetectorParameters.defaults(for: .pull).endingByPattern), ends: [(t: Double, reps: Int)] = []
    for i in 0..<4000 {
        let t = Double(i) / 100
        let isOdd = t >= 12.5 && t < 15, isRep = t < 22.5 && !isOdd
        let phase = 2 * Double.pi * t / 2.5, quick = 2 * Double.pi * t / 0.7
        let angle = isRep ? 1 - cos(phase) : 0, speed = isRep ? sin(phase) * 2 * Double.pi / 2.5 : 0
        let fidget = isRep ? 0 : 0.12 * sin(quick) * (1 + sin(t * 1.7))
        if case .ended(let reps)? = detector.append(MotionSample(
            t: t, values: [fidget, 0, 0, speed, 4 * fidget, 0, 0, sin(angle), -cos(angle)])) { ends.append((t, reps)) }
    }
    let first = try #require(ends.first)
    #expect(first.t > 22.5 && first.t < 32, "ended at \(first.t)")
    #expect(abs(first.reps - 8) <= 1, "\(first.reps)")
}

/// Ten presses of 3.8 s, then the arm comes down and keeps fidgeting there, as when reading the screen.
@Test func setEndsSoonAfterTheArmComesDown() throws {
    let rep = 3.8, end = 10 * rep
    var detector = SetDetector(parameters: DetectorParameters.defaults(for: .push).endingByPattern), ends: [(t: Double, reps: Int)] = []
    for i in 0..<5500 {
        let t = Double(i) / 100, pressing = t < end
        let phase = 2 * Double.pi * t / rep
        let down = min(max(t - end, 0), 1), angle = 0.15 * (1 - cos(pressing ? phase : 0)) + 1.4 * down
        let fidget = pressing ? 0 : 0.08 * sin(2 * Double.pi * t / 0.9)
        if case .ended(let reps)? = detector.append(MotionSample(t: t, values: [
            pressing ? 0.15 * cos(phase) : fidget, 0, 0,
            pressing ? 0.15 * sin(phase) * 2 * Double.pi / rep : down < 1 ? 1.4 : 0, 2 * fidget, 0, sin(angle), 0, -cos(angle),
        ])) { ends.append((t, reps)) }
    }
    let first = try #require(ends.first)
    #expect(first.t > end && first.t < end + 4, "ended at \(first.t), the arm came down at \(end)")
    #expect(abs(first.reps - 10) <= 1, "\(first.reps)")
}

@Test func theCurveSentToTheIPhoneIsSmallAndKeepsItsMarks() throws {
    let curve = (0..<2500).map { sin(Double($0) / 12) / 3 }
    let full = SetDetector.Movement(curve: curve, samplesPerSecond: 25, reps: [0, 1204, 2499], sizes: [1, 0.9, 1])
    let sent = full.compact, data = try JSONEncoder().encode(sent)
    #expect(data.count < 20_000, "\(data.count) bytes; a message can have 65 KB")
    #expect(sent.reps.allSatisfy(sent.curve.indices.contains))
    #expect(abs(Double(sent.reps[1]) / sent.samplesPerSecond - 1204 / 25) < 0.15)
    #expect(try JSONDecoder().decode(SetDetector.Movement.self, from: data) == sent)
}

@Test func parametersSavedByOlderVersionsStillLoad() throws {
    let old = #"{"cutoffHz":1.2,"enter":0.045,"exit":0.03,"maxPause":3,"minSet":3,"minRep":1,"maxRep":8,"peakHeight":0.5,"peakDistance":0.7}"#
    let p = try JSONDecoder().decode(DetectorParameters.self, from: Data(old.utf8))
    #expect(p.peakHeight == 0.5 && p.maxSetup == nil)
}

@Test func csvRoundTrips() throws {
    let info = SetRecording.Info(
        id: UUID(), exercise: .squat, reps: 5, placement: .phonePocket,
        startedAt: try Date("2026-03-04T05:06:07Z", strategy: .iso8601), device: "iPhone")
    let motion = (0..<30).map { MotionSample(t: Double($0) * 0.01, values: (0..<13).map { Double($0 + $0 % 3) * 0.01234 - 0.05 }) }
    let original = SetRecording(
        info: info, motion: motion, heartRate: [HeartRateSample(t: 0.1, bpm: 90), HeartRateSample(t: 0.2, bpm: 93)])
    let text = try original.csv()
    let parsed = try SetRecording(csv: text)
    #expect(parsed.info == info)
    #expect(parsed.motion.count == 30)
    #expect(parsed.heartRate == original.heartRate)
    #expect(try parsed.csv() == text)
}

@Test func readsTheGoldenFile() throws {
    let url = try #require(Bundle.module.url(forResource: "golden", withExtension: "csv"))
    let recording = try SetRecording(csv: String(contentsOf: url, encoding: .utf8))
    #expect(recording.info.exercise == .benchPress)
    #expect(recording.motion.count == 3)
    #expect(recording.motion[0].values == [0.1, -0.2, 0.3, 1, 2, 3, 0, 0, -1, 1, 0, 0, 0])
    #expect(recording.heartRate == [HeartRateSample(t: 0.01, bpm: 121)])
}

@Test(arguments: [
    "",
    "t,ax\n",
    "# not json\nt,ax,ay,az,rx,ry,rz,gx,gy,gz,qw,qx,qy,qz,hr\n",
    "# {\"schema\":1}\nt,ax,ay,az,rx,ry,rz,gx,gy,gz,qw,qx,qy,qz,hr\n",
    "# {\"device\":\"Watch\",\"exercise\":\"squat\",\"id\":\"00000000-0000-0000-0000-000000000001\",\"placement\":\"wrist\",\"reps\":1,\"schema\":2,\"startedAt\":\"2026-01-02T03:04:05Z\"}\n" + SetRecording.columns + "\n",
    "# {\"device\":\"Watch\",\"exercise\":\"squat\",\"id\":\"00000000-0000-0000-0000-000000000001\",\"placement\":\"wrist\",\"reps\":1,\"schema\":1,\"startedAt\":\"2026-01-02T03:04:05Z\"}\nt,ax\n",
    "# {\"device\":\"Watch\",\"exercise\":\"squat\",\"id\":\"00000000-0000-0000-0000-000000000001\",\"placement\":\"wrist\",\"reps\":1,\"schema\":1,\"startedAt\":\"2026-01-02T03:04:05Z\"}\n" + SetRecording.columns + "\n0,1,2\n",
    "# {\"device\":\"Watch\",\"exercise\":\"squat\",\"id\":\"00000000-0000-0000-0000-000000000001\",\"placement\":\"wrist\",\"reps\":1,\"schema\":1,\"startedAt\":\"2026-01-02T03:04:05Z\"}\n" + SetRecording.columns + "\n0,x,0,0,0,0,0,0,0,0,0,0,0,0,\n",
    "# {\"device\":\"Watch\",\"exercise\":\"squat\",\"id\":\"00000000-0000-0000-0000-000000000001\",\"placement\":\"wrist\",\"reps\":1,\"schema\":1,\"startedAt\":\"2026-01-02T03:04:05Z\"}\n" + SetRecording.columns + "\n0,nan,0,0,0,0,0,0,0,0,0,0,0,0,\n",
    "# {\"device\":\"Watch\",\"exercise\":\"squat\",\"id\":\"00000000-0000-0000-0000-000000000001\",\"placement\":\"wrist\",\"reps\":1,\"schema\":1,\"startedAt\":\"2026-01-02T03:04:05Z\"}\n" + SetRecording.columns + "\n0,0,0,0,0,0,0,0,0,0,0,0,0,0,heartbeat\n",
]) func malformedCSVThrows(text: String) {
    #expect(throws: CSVError.self) { try SetRecording(csv: text) }
}

@Test func calibrationRepairsBadParametersAndLeavesGoodOnes() throws {
    // The defaults can be one rep off on the wobble recordings, so calibration would rightly change them.
    let recordings = try fixtureNames.filter { !$0.contains("heldout") && !$0.contains("wobble") }.map(recording)
    let good = DetectorParameters.defaults(for: .push)
    #expect(good.calibrated(with: recordings) == good)

    var bad = good
    bad.peakHeight = 0.95
    let errors = { (p: DetectorParameters) in recordings.reduce(0) { $0 + abs(p.repCount(in: $1) - $1.info.reps) } }
    let repaired = bad.calibrated(with: recordings)
    print("calibration: error \(errors(bad)) -> \(errors(repaired)) reps over \(recordings.count) recordings, peakHeight \(repaired.peakHeight)")
    #expect(errors(bad) > 0)
    #expect(errors(repaired) < errors(bad))
    #expect(errors(repaired) <= errors(good))
    #expect(bad.calibrated(with: []) == bad)
}

@Test func parametersRoundTripThroughJSON() throws {
    let p = DetectorParameters.defaults(for: .legMachine)
    #expect(try JSONDecoder().decode(DetectorParameters.self, from: JSONEncoder().encode(p)) == p)
}
