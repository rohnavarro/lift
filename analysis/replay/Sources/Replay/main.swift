// What the app's own detector does with recordings: swift run Replay FILE.csv ...
import Core
import Foundation

for path in CommandLine.arguments.dropFirst() {
    let recording = try SetRecording(csv: String(contentsOfFile: path, encoding: .utf8))
    print("\(path): \(recording.info.reps) reps in the file")
    var detector = SetDetector(parameters: .defaults(for: recording.info.exercise?.pattern ?? .push).endingByPattern)
    func show(_ event: SetDetector.Event?, at t: Double) {
        guard let event else { return }
        print(String(format: "  %6.1f s  ", t), terminator: "")
        switch event {
        case .started: print("started")
        case .rep(let count): print("counting \(count)")
        case .ended(let reps):
            print("ended with \(reps)")
            guard let movement = detector.movement else { return }
            print("    marks (s):", movement.reps.map { String(format: "%.1f", Double($0) / movement.samplesPerSecond) }.joined(separator: " "))
            print("    out/back (cm):", (movement.ranges ?? []).map { String(format: "%.0f/%.0f", $0.out, $0.back ?? .nan) }.joined(separator: " "))
            print("    out/back peak (cm/s):", (movement.ranges ?? []).map {
                String(format: "%.0f/%.0f", $0.outSpeed ?? .nan, $0.backSpeed ?? .nan)
            }.joined(separator: " "))
        }
    }
    for sample in recording.motion { show(detector.append(sample), at: sample.t) }
    show(detector.end(), at: recording.motion.last?.t ?? 0)
}
