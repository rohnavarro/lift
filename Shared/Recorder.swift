import Core
import Observation
import SwiftUI
#if os(watchOS)
import WatchKit
#endif

/// Records one labeled set at a time.
@MainActor
@Observable
final class Recorder {
    enum State: Equatable { case idle, preparing, countdown(Int), recording, labeling }

    /// shortcut: samples live in memory, so a forgotten recording stops here; stream to disk if sets get longer.
    private static let maxDuration = 600.0

    private(set) var state = State.idle
    private(set) var startedAt: Date?
    /// Reps the detector found so far; after stopping, its final count.
    private(set) var counted = 0
    /// The current or last set, as the detector sees it.
    private(set) var movement: SetDetector.Movement?

    @ObservationIgnored private let sensors: Sensors
    @ObservationIgnored private var motion: [MotionSample] = []
    @ObservationIgnored private var heartRate: [(date: Date, bpm: Double)] = []
    @ObservationIgnored private var firstTimestamp: TimeInterval?
    @ObservationIgnored private var detector: SetDetector?
    /// Reps of a short set that ended before this one, most likely from getting into position.
    @ObservationIgnored private var countedEarlier = 0

    init(sensors: Sensors) {
        self.sensors = sensors
    }

    func start(_ parameters: DetectorParameters) async {
        guard state == .idle else { return }
        state = .preparing
        motion = []
        heartRate = []
        firstTimestamp = nil
        startedAt = nil
        detector = SetDetector(parameters: parameters.endingByPattern, rate: Sensors.sampleRate)
        counted = 0
        countedEarlier = 0
        movement = nil
        sensors.onHeartRate = { [weak self] date, bpm in
            if self?.state == .recording { self?.heartRate.append((date, bpm)) }
        }
        guard await sensors.start(onMotion: { [weak self] in self?.append($0) }) else {
            state = .idle
            return
        }
        // Time to get into position: that movement looks like a rep.
        for second in stride(from: 3, to: 0, by: -1) {
            state = .countdown(second)
            #if os(watchOS)
            WKInterfaceDevice.current().play(.click)
            #endif
            try? await Task.sleep(for: .seconds(1))
        }
        state = .recording
        #if os(watchOS)
        WKInterfaceDevice.current().play(.start)
        #else
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    func stop() {
        guard state == .recording else { return }
        state = .labeling
        sensors.stop()
        count(detector?.end())
        movement = detector?.movement
        detector = nil
        #if os(watchOS)
        WKInterfaceDevice.current().play(.stop)
        #endif
    }

    /// Keeps the samples when writing fails, so the user can try again.
    func save(exercise: Exercise, placement: Placement, reps: Int) -> Bool {
        guard state == .labeling else { return false }
        guard let startedAt, !motion.isEmpty else {
            sensors.warning = "No motion data was recorded."
            return false
        }
        let recording = SetRecording(
            info: .here(exercise: exercise, reps: reps, placement: placement, startedAt: startedAt),
            motion: motion,
            heartRate: heartRate.map { HeartRateSample(t: $0.date.timeIntervalSince(startedAt), bpm: $0.bpm) }
        )
        do {
            try LocalFiles.write(recording)
            discard()
            return true
        } catch {
            sensors.warning = "Could not save the recording. Free up some space and try again."
            return false
        }
    }

    func discard() {
        guard state == .labeling else { return }
        motion = []
        heartRate = []
        sensors.warning = nil
        state = .idle
    }

    private func append(_ sample: MotionSample) {
        guard state == .recording else { return }
        if firstTimestamp == nil {
            firstTimestamp = sample.t
            // Motion timestamps count from boot; anchor them to the clock used by heart rate samples.
            startedAt = Date(timeIntervalSinceNow: sample.t - ProcessInfo.processInfo.systemUptime)
        }
        let t = sample.t - (firstTimestamp ?? sample.t)
        motion.append(MotionSample(t: t, values: sample.values))
        count(detector?.append(sample))
        if motion.count % 50 == 0, let detector { movement = detector.movement }
        if t >= Self.maxDuration { stop() }
    }

    private func count(_ event: SetDetector.Event?) {
        switch event {
        case .rep(let reps): counted = max(countedEarlier, reps)
        case .ended(let reps):
            countedEarlier = max(countedEarlier, reps)
            counted = countedEarlier
            // What moves after the set is not a rep.
            if reps >= SetDetector.fewestReps { stop() }
        case .started, nil: break
        }
    }
}

extension SetRecording.Info {
    /// Recorded by this device.
    @MainActor
    static func here(exercise: Exercise? = nil, name: String? = nil, reps: Int, placement: Placement, startedAt: Date) -> Self {
        #if os(watchOS)
        let wrist = WKInterfaceDevice.current().wristLocation == .left ? "left" : "right"
        return Self(exercise: exercise, name: name, reps: reps, placement: placement, startedAt: startedAt, device: "Watch", wrist: wrist)
        #else
        return Self(exercise: exercise, name: name, reps: reps, placement: placement, startedAt: startedAt, device: "iPhone")
        #endif
    }
}
