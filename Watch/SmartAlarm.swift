import Core
import CoreMotion
import HealthKit
import Observation
import WatchKit

/// The morning on the watch. Up to 30 minutes before the iPhone's alarm, a smart alarm session feels the wrist and the
/// heart and vibrates at the first light sleep (`SmartWake`). Then a short workout session checks that the user got up
/// and stays up (`WakeCheck`); only that calls off the iPhone's alarm, which is the loud backup.
@MainActor
@Observable
final class SmartAlarm: NSObject {
    enum Phase: Equatable {
        case idle
        /// Inside the window, feeling for light sleep.
        case watching
        case ringing
        case checking(WakeCheck.State)
        /// Got up, and the iPhone knows.
        case done
    }

    static let shared = SmartAlarm()

    private(set) var phase = Phase.idle
    private(set) var plan: WakePlan? = SmartAlarm.savedPlan
    /// The alarm a session is scheduled for.
    private(set) var armedFor: Date? = UserDefaults.standard.object(forKey: "wake.armedFor") as? Date {
        didSet { UserDefaults.standard.set(armedFor, forKey: "wake.armedFor") }
    }
    private(set) var check: WakeCheck?
    /// The last morning the user proved getting up.
    private(set) var upDay: String? = UserDefaults.standard.string(forKey: "wake.upDay") {
        didSet { UserDefaults.standard.set(upDay, forKey: "wake.upDay") }
    }
    @ObservationIgnored weak var link: WatchLink?

    @ObservationIgnored private var session: WKExtendedRuntimeSession?
    @ObservationIgnored private var record: WakeRecord?
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private let pedometer = CMPedometer()
    @ObservationIgnored private let health = HKHealthStore()
    @ObservationIgnored private var heartQuery: HKAnchoredObjectQuery?
    @ObservationIgnored private var workout: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var ticker: Timer?
    /// The current second's accelerometer samples and the current minute's tallies.
    @ObservationIgnored private var second: [(x: Double, y: Double, z: Double)] = []
    @ObservationIgnored private var secondStart: TimeInterval = 0
    @ObservationIgnored private var minute = WakeEpoch(start: .now, movingSeconds: 0)
    @ObservationIgnored private var minuteHeart: [Double] = []

    private static var savedPlan: WakePlan? {
        UserDefaults.standard.data(forKey: "wake.plan").flatMap { try? JSONDecoder().decode(WakePlan.self, from: $0) }
    }

    /// The morning this plan is for. Mornings are named after the local day the alarm rings.
    var day: String? { plan.map { Days.key($0.alarm) } }

    /// From the iPhone; nil means no alarm coming.
    func update(_ new: WakePlan?) {
        guard new != plan else { return }
        plan = new
        UserDefaults.standard.set(new.flatMap { try? JSONEncoder().encode($0) }, forKey: "wake.plan")
        arm()
    }

    /// Schedules the session for the plan. Safe to call any time; the app calls it whenever it opens.
    func arm() {
        guard phase == .idle else { return }
        guard let plan, plan.alarm > .now, plan.alarm.timeIntervalSinceNow < 36 * 3600 else {
            if plan == nil { disarm() }
            return
        }
        if armedFor == plan.alarm, session?.state == .scheduled || session?.state == .running { return }
        disarm()
        let session = WKExtendedRuntimeSession()
        session.delegate = self
        self.session = session
        // Without the smart window the watch still rings, a minute early, and still checks.
        let start = plan.alarm.addingTimeInterval(-max(plan.window, 60))
        if start <= .now { session.start() } else { session.start(at: start) }
        armedFor = plan.alarm
        link?.sendArmed(plan.alarm)
    }

    private func disarm() {
        if session?.state == .scheduled || session?.state == .running { session?.invalidate() }
        session = nil
        armedFor = nil
    }

    /// The system starts a scheduled session even with the app closed, and hands it over here.
    func adopt(_ session: WKExtendedRuntimeSession) {
        self.session = session
        session.delegate = self
    }

    // MARK: Watching for light sleep

    private func startWatching() {
        guard let plan else {
            session?.invalidate()
            return
        }
        // The iPhone moved the alarm after this session was scheduled: its 30 minutes would end before the alarm.
        if plan.alarm.timeIntervalSinceNow > SmartWake.longestWindow + 120 {
            session?.invalidate()
            return
        }
        phase = .watching
        var record = WakeRecord(day: Days.key(plan.alarm), alarm: plan.alarm)
        record.windowStart = .now
        self.record = record
        minute = WakeEpoch(start: .now, movingSeconds: 0)
        startMotion { [weak self] variation in self?.addToMinute(variation) }
        startHeartRate()
        ticker = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickWatching() }
        }
    }

    private func addToMinute(_ variation: Double) {
        if variation >= WakeTuning.moving { minute.movingSeconds += 1 }
    }

    private func tickWatching() {
        guard phase == .watching, let plan else { return }
        let now = Date.now
        if now.timeIntervalSince(minute.start) >= 60 {
            minute.heartRate = minuteHeart.isEmpty ? nil : minuteHeart.reduce(0, +) / Double(minuteHeart.count)
            record?.epochs.append(minute)
            minute = WakeEpoch(start: now, movingSeconds: 0)
            minuteHeart = []
        }
        let smart = SmartWake(alarm: plan.alarm, window: plan.window)
        if let reason = smart.decide(record?.epochs ?? [], now: now) { ring(reason) }
    }

    private func ring(_ reason: SmartWake.Reason) {
        ticker?.invalidate()
        record?.rangAt = .now
        record?.reason = reason
        phase = .ringing
        // Starts gentle, then grows: a rising tap, then the alert, then the stronger failure buzz every second.
        // The system may call this off the main thread, so it only touches its own counter.
        let rings = Counter()
        session?.notifyUser(hapticType: .directionUp) { haptic in
            rings.value += 1
            switch rings.value {
            case ..<10:
                haptic.pointee = .directionUp
                return 3
            case ..<30:
                haptic.pointee = .notification
                return 2
            default:
                haptic.pointee = .failure
                return 1
            }
        }
    }

    // MARK: Getting up

    /// The user stopped the vibration, or said they are up before the alarm. Called with the app on screen,
    /// which is what lets a workout session start.
    func stop() {
        ticker?.invalidate()
        stopMotion()
        stopHeartRate()
        if record == nil, let plan { record = WakeRecord(day: Days.key(plan.alarm), alarm: plan.alarm) }
        record?.stoppedAt = .now
        let sleeping = WakeRecord.sleepingHeartRate(record?.epochs ?? []) ?? plan?.sleepingHeartRate
        record?.sleepingHeartRate = sleeping
        session?.invalidate()
        session = nil
        guard plan?.checks ?? true else { return finish(up: .now) }
        check = WakeCheck(startedAt: .now, sleepingHeartRate: sleeping)
        phase = .checking(.waiting)
        Task { await startCheck() }
    }

    private func startCheck() async {
        do {
            try await health.requestAuthorization(toShare: [HKQuantityType.workoutType()], read: [HKQuantityType(.heartRate)])
            let configuration = HKWorkoutConfiguration()
            configuration.activityType = .walking
            configuration.locationType = .indoor
            let workout = try HKWorkoutSession(healthStore: health, configuration: configuration)
            let builder = workout.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: configuration)
            builder.delegate = self
            self.workout = workout
            self.builder = builder
            workout.startActivity(with: .now)
            try await builder.beginCollection(at: .now)
        } catch {
            // Without a workout session it only runs with the screen on; steps and the wrist still work.
        }
        if CMPedometer.isStepCountingAvailable() {
            pedometer.startUpdates(from: .now) { data, _ in
                guard let steps = data?.numberOfSteps.intValue else { return }
                Task { @MainActor in self.check?.add(steps: steps, at: .now) }
            }
        }
        startMotion { [weak self] variation in self?.check?.add(motion: variation, at: .now) }
        ticker = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickChecking() }
        }
    }

    private func tickChecking() {
        guard var check else { return }
        let now = Date.now
        let state = check.update(at: now)
        self.check = check
        let before = phase
        phase = .checking(state)
        switch state {
        case .up:
            if before != .checking(.up) {
                WKInterfaceDevice.current().play(.success)
                let up = check.upAt ?? now
                record?.upAt = up
                link?.sendWake(WakeNews(day: record?.day ?? Days.key(now), rangAt: record?.rangAt, upAt: up))
            }
            if let up = check.upAt, now.timeIntervalSince(up) >= WakeCheck.staysUp { finish(up: up) }
        case .dozing, .waiting where !check.dozed.isEmpty:
            // Back in bed: buzz until walking again.
            WKInterfaceDevice.current().play(.notification)
            record?.dozed = check.dozed
        case .offWrist:
            record?.offWrist = true
        case .waiting:
            break
        }
        // The iPhone's alarm takes over after half an hour without getting up.
        if check.upAt == nil, now.timeIntervalSince(check.startedAt) > 30 * 60 { finish(up: nil) }
    }

    private func finish(up: Date?) {
        ticker?.invalidate()
        pedometer.stopUpdates()
        stopMotion()
        if up != nil { upDay = record?.day ?? Days.key(.now) }
        if let up, record?.upAt == nil {
            record?.upAt = up
            link?.sendWake(WakeNews(day: record?.day ?? Days.key(up), rangAt: record?.rangAt, upAt: up))
        }
        if let check { record?.dozed = check.dozed }
        if let record, let data = try? JSONEncoder().encode(record) {
            try? LocalFiles.write(data, name: record.fileName)
            link?.sendPending()
        }
        record = nil
        check = nil
        workout?.end()
        builder?.discardWorkout()
        workout = nil
        builder = nil
        armedFor = nil
        phase = up == nil ? .idle : .done
    }

    /// Back to the home screen after the morning.
    func dismiss() {
        if case .checking = phase { finish(up: check?.upAt) }
        phase = .idle
        arm()
    }

    // MARK: Sensors

    private func startMotion(_ onSecond: @escaping (Double) -> Void) {
        guard motion.isAccelerometerAvailable else { return }
        motion.stopAccelerometerUpdates()
        second = []
        secondStart = 0
        motion.accelerometerUpdateInterval = 0.1
        motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            MainActor.assumeIsolated {
                guard let self, let data else { return }
                if self.secondStart == 0 { self.secondStart = data.timestamp }
                self.second.append((data.acceleration.x, data.acceleration.y, data.acceleration.z))
                if data.timestamp - self.secondStart >= 1 {
                    onSecond(Motion.variation(self.second))
                    self.second = []
                    self.secondStart = data.timestamp
                }
            }
        }
    }

    private func stopMotion() { motion.stopAccelerometerUpdates() }

    private func startHeartRate() {
        let type = HKQuantityType(.heartRate)
        let query = HKAnchoredObjectQuery(
            type: type, predicate: HKQuery.predicateForSamples(withStart: .now.addingTimeInterval(-300), end: nil),
            anchor: nil, limit: HKObjectQueryNoLimit
        ) { [weak self] _, samples, _, _, _ in self?.receive(samples) }
        query.updateHandler = { [weak self] _, samples, _, _, _ in self?.receive(samples) }
        heartQuery = query
        health.execute(query)
    }

    private nonisolated func receive(_ samples: [HKSample]?) {
        let bpm = (samples as? [HKQuantitySample] ?? []).map { $0.quantity.doubleValue(for: .count().unitDivided(by: .minute())) }
        guard !bpm.isEmpty else { return }
        Task { @MainActor in self.minuteHeart += bpm }
    }

    private func stopHeartRate() {
        if let heartQuery { health.stop(heartQuery) }
        heartQuery = nil
    }
}

extension SmartAlarm: WKExtendedRuntimeSessionDelegate {
    nonisolated func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        Task { @MainActor in
            guard extendedRuntimeSession === self.session else { return }
            self.startWatching()
        }
    }

    nonisolated func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        // The 30 minutes are up: ring now if it hasn't yet, the last chance to vibrate.
        Task { @MainActor in
            guard extendedRuntimeSession === self.session, self.phase == .watching else { return }
            self.ring(.deadline)
        }
    }

    nonisolated func extendedRuntimeSession(
        _ extendedRuntimeSession: WKExtendedRuntimeSession, didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason, error: (any Error)?
    ) {
        Task { @MainActor in
            guard extendedRuntimeSession === self.session else { return }
            self.session = nil
            self.ticker?.invalidate()
            self.stopMotion()
            self.stopHeartRate()
            // Ended by the system while watching or ringing: keep what was seen, the iPhone's alarm takes over.
            if self.phase == .watching || self.phase == .ringing {
                if let record = self.record, let data = try? JSONEncoder().encode(record) {
                    try? LocalFiles.write(data, name: record.fileName)
                    self.link?.sendPending()
                }
                self.record = nil
                self.phase = .idle
            }
            self.armedFor = nil
        }
    }
}

extension SmartAlarm: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let type = HKQuantityType(.heartRate)
        guard collectedTypes.contains(type), let quantity = workoutBuilder.statistics(for: type)?.mostRecentQuantity() else { return }
        let bpm = quantity.doubleValue(for: .count().unitDivided(by: .minute()))
        Task { @MainActor in self.check?.add(heartRate: bpm, at: .now) }
    }
}

private final class Counter: @unchecked Sendable {
    var value = 0
}
