import Core
import CoreMotion
import HealthKit
import Observation
import SwiftUI

/// Motion updates, plus the workout session that keeps them running on the watch with the screen off.
/// iOS has no workout background mode, so the iPhone keeps its screen on instead.
@MainActor
@Observable
final class Sensors: NSObject {
    static let sampleRate = 100.0

    private(set) var bpm: Double?
    private(set) var isWorkoutActive = false
    var warning: LocalizedStringKey?

    @ObservationIgnored var onHeartRate: ((Date, Double) -> Void)?
    @ObservationIgnored private let motionManager = CMMotionManager()
    @ObservationIgnored private let healthStore = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?

    /// Sample times count from boot. Returns false when the device has no motion sensors.
    func start(onMotion: @escaping (MotionSample) -> Void) async -> Bool {
        warning = nil
        #if targetEnvironment(simulator)
        if CommandLine.arguments.contains("-demoMotion") {
            startDemo(onMotion)
            return true
        }
        #endif
        guard motionManager.isDeviceMotionAvailable else {
            warning = "Motion sensors are not available on this device."
            return false
        }
        await startWorkoutIfNeeded()
        motionManager.deviceMotionUpdateInterval = 1 / Self.sampleRate
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] data, error in
            MainActor.assumeIsolated {
                if let data { onMotion(MotionSample(data)) }
                if error != nil { self?.warning = "The motion sensors reported an error." }
            }
        }
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = true
        #endif
        return true
    }

    func stop() {
        #if targetEnvironment(simulator)
        demo?.invalidate()
        #endif
        motionManager.stopDeviceMotionUpdates()
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        #endif
    }

    #if targetEnvironment(simulator)
    @ObservationIgnored private var demo: Timer?

    /// Endless curls of 2.5 s, every fourth one incomplete: the simulator has no motion sensors, and the UI tests need reps to show.
    private func startDemo(_ onMotion: @escaping (MotionSample) -> Void) {
        var sample = 0.0
        let start = ProcessInfo.processInfo.systemUptime
        demo = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated {
                for _ in 0..<10 {
                    sample += 1
                    let t = sample / Self.sampleRate, phase = 2 * Double.pi * t / 2.5
                    let share = Int(t / 2.5) % 4 == 3 ? 0.6 : 1
                    let angle = share * (1 - cos(phase)), speed = share * sin(phase) * 2 * Double.pi / 2.5
                    onMotion(MotionSample(
                        t: start + t,
                        values: [0, 0, 0.1 * cos(phase), speed, 0, 0, 0, sin(angle), -cos(angle), 1, 0, 0, 0]
                    ))
                }
            }
        }
    }
    #endif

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
            await endWorkout(save: false)
            warning = "No workout session: keep the screen on while recording."
        }
    }

    func endWorkout(save: Bool) async {
        guard let session, let builder else { return }
        self.session = nil
        self.builder = nil
        bpm = nil
        isWorkoutActive = false
        session.end()
        guard save else {
            builder.discardWorkout()
            return
        }
        do {
            try await builder.endCollection(at: Date())
            _ = try await builder.finishWorkout()
        } catch {
            warning = "Could not save the workout to Apple Health."
        }
    }

    private func workoutStopped(_ stopped: HKWorkoutSession) {
        guard stopped === session else { return }
        session = nil
        builder = nil
        bpm = nil
        isWorkoutActive = false
        warning = "The workout session ended. Keep the screen on or start again."
    }
}

extension Sensors: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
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
            self.onHeartRate?(date, value)
        }
    }
}

private extension MotionSample {
    init(_ data: CMDeviceMotion) {
        let a = data.userAcceleration, r = data.rotationRate, g = data.gravity, q = data.attitude.quaternion
        self.init(t: data.timestamp, values: [a.x, a.y, a.z, r.x, r.y, r.z, g.x, g.y, g.z, q.w, q.x, q.y, q.z])
    }
}
