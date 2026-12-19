import Core
import CoreMotion
import HealthKit
import Observation
import SwiftUI
#if os(watchOS)
import WatchKit
#endif

/// Records one set at a time. The workout session stays open between sets so the sensors keep running.
@MainActor
@Observable
final class Recorder: NSObject {
    enum State { case idle, preparing, recording, labeling }

    private static let sampleRate = 100.0
    /// shortcut: samples live in memory, so a forgotten recording stops here; stream to disk if sets get longer.
    private static let maxDuration = 600.0

    private(set) var state = State.idle
    private(set) var startedAt: Date?
    private(set) var bpm: Double?
    private(set) var isWorkoutActive = false
    var warning: LocalizedStringKey?

    @ObservationIgnored private let motionManager = CMMotionManager()
    @ObservationIgnored private let healthStore = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var motion: [MotionSample] = []
    @ObservationIgnored private var heartRate: [(date: Date, bpm: Double)] = []
    @ObservationIgnored private var firstTimestamp: TimeInterval?

    // MARK: Set

    func start() async {
        guard state == .idle else { return }
        guard motionManager.isDeviceMotionAvailable else {
            warning = "Motion sensors are not available on this device."
            return
        }
        state = .preparing
        warning = nil
        await startWorkoutIfNeeded()

        motion = []
        heartRate = []
        firstTimestamp = nil
        startedAt = nil
        motionManager.deviceMotionUpdateInterval = 1 / Self.sampleRate
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] data, error in
            MainActor.assumeIsolated {
                if let data { self?.append(data) }
                if error != nil { self?.warning = "The motion sensors reported an error." }
            }
        }
        state = .recording
        #if os(watchOS)
        WKInterfaceDevice.current().play(.start)
        #else
        UIApplication.shared.isIdleTimerDisabled = true
        #endif
    }

    func stop() {
        guard state == .recording else { return }
        motionManager.stopDeviceMotionUpdates()
        state = .labeling
        #if os(watchOS)
        WKInterfaceDevice.current().play(.stop)
        #else
        UIApplication.shared.isIdleTimerDisabled = false
        #endif
    }

    /// Keeps the samples when writing fails, so the user can try again.
    func save(exercise: Exercise, placement: Placement, reps: Int) -> Bool {
        guard state == .labeling else { return false }
        guard let startedAt, !motion.isEmpty else {
            warning = "No motion data was recorded."
            return false
        }
        var info = SetRecording.Info(
            exercise: exercise, reps: reps, placement: placement, startedAt: startedAt, device: "iPhone"
        )
        #if os(watchOS)
        let watch = WKInterfaceDevice.current()
        info.device = "Watch"
        info.wrist = watch.wristLocation == .left ? "left" : "right"
        #endif
        let recording = SetRecording(
            info: info,
            motion: motion,
            heartRate: heartRate.map { HeartRateSample(t: $0.date.timeIntervalSince(startedAt), bpm: $0.bpm) }
        )
        do {
            try RecordingFiles.write(recording)
            discard()
            return true
        } catch {
            warning = "Could not save the recording. Free up some space and try again."
            return false
        }
    }

    func discard() {
        guard state == .labeling else { return }
        motion = []
        heartRate = []
        warning = nil
        state = .idle
    }

    private func append(_ data: CMDeviceMotion) {
        guard state == .recording else { return }
        if firstTimestamp == nil {
            firstTimestamp = data.timestamp
            // Motion timestamps count from boot; anchor them to the clock used by heart rate samples.
            startedAt = Date(timeIntervalSinceNow: data.timestamp - ProcessInfo.processInfo.systemUptime)
        }
        let t = data.timestamp - (firstTimestamp ?? data.timestamp)
        let a = data.userAcceleration, r = data.rotationRate, g = data.gravity, q = data.attitude.quaternion
        motion.append(MotionSample(t: t, values: [a.x, a.y, a.z, r.x, r.y, r.z, g.x, g.y, g.z, q.w, q.x, q.y, q.z]))
        if t >= Self.maxDuration { stop() }
    }

    // MARK: Workout session

    private func startWorkoutIfNeeded() async {
        guard session == nil else { return }
        do {
            try await healthStore.requestAuthorization(
                toShare: [HKQuantityType.workoutType()], read: [HKQuantityType(.heartRate)]
            )
            let configuration = HKWorkoutConfiguration()
            configuration.activityType = .traditionalStrengthTraining
            configuration.locationType = .indoor
            let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
            session.delegate = self
            builder.delegate = self
            self.session = session
            self.builder = builder
            let now = Date()
            session.startActivity(with: now)
            try await builder.beginCollection(at: now)
            isWorkoutActive = self.session === session
        } catch {
            endWorkout()
            warning = "No workout session: keep the screen on while recording."
        }
    }

    /// Nothing is written to Apple Health yet; the session only keeps the sensors awake.
    func endWorkout() {
        let (oldSession, oldBuilder) = (session, builder)
        session = nil
        builder = nil
        bpm = nil
        isWorkoutActive = false
        oldSession?.end()
        oldBuilder?.discardWorkout()
    }

    private func workoutStopped(_ stopped: HKWorkoutSession) {
        guard stopped === session else { return }
        endWorkout()
        warning = "The workout session ended. Keep the screen on or start again."
    }
}

extension Recorder: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState, date: Date
    ) {
        guard toState == .ended else { return }
        Task { @MainActor in self.workoutStopped(workoutSession) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in self.workoutStopped(workoutSession) }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(
        _ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>
    ) {
        let type = HKQuantityType(.heartRate)
        guard collectedTypes.contains(type),
              let statistics = workoutBuilder.statistics(for: type),
              let quantity = statistics.mostRecentQuantity(),
              let date = statistics.mostRecentQuantityDateInterval()?.end
        else { return }
        let value = quantity.doubleValue(for: .count().unitDivided(by: .minute()))
        Task { @MainActor in
            self.bpm = value
            if self.state == .recording { self.heartRate.append((date, value)) }
        }
    }
}
