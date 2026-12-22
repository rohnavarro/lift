import Core
import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings

/// What the app and its extensions share about the wake-up, through the App Group.
enum WakeShared {
    static let group = CommitmentStore.appGroup
    /// The demo keeps its state apart, so other UI tests never see the lock.
    static let defaults = UserDefaults(suiteName: isDemo ? "\(group).demo" : group) ?? .standard
    /// The demo writes to its own file, so UI tests never leave days, emergencies or reviews in the real one.
    static let store = isDemo ? CommitmentStore(url: demoStore) : .shared
    private static let demoStore = FileManager.default.temporaryDirectory.appending(path: "demo-commitment.json")

    static var rules: CommitmentRules {
        var rules = store.rules
        if isDemo { rules.changes.append(RuleChange(kind: .vacations, at: .distantPast, day: "0000-01-01", vacations: [])) }
        rules.wakeWindow = wakeWindow
        return rules
    }

    /// The wake window chosen in Settings, in minutes after midnight; 8:00 to 8:30 by default.
    static var wakeWindow: ClosedRange<Int> {
        get {
            let start = defaults.object(forKey: "wake.windowStart") as? Int ?? CommitmentRules().wakeWindow.lowerBound
            let length = defaults.object(forKey: "wake.windowLength") as? Int ?? 30
            return start...start + length
        }
        set {
            defaults.set(newValue.lowerBound, forKey: "wake.windowStart")
            defaults.set(newValue.upperBound - newValue.lowerBound, forKey: "wake.windowLength")
        }
    }

    /// UI tests in the simulator: the alarm rang a minute ago, with no vacation, so the oath and the lock show on any date.
    static let isDemo: Bool = {
        #if targetEnvironment(simulator)
        CommandLine.arguments.contains("-demoWake")
        #else
        false
        #endif
    }()

    static func startDemo() {
        defaults.removePersistentDomain(forName: "\(group).demo")
        try? FileManager.default.removeItem(at: demoStore)
        alarm = .now - 60
    }

    static let emergencyRules = EmergencyRules()
    /// Only the wake-up writes to this store, so clearing it never touches other restrictions.
    static let shield = ManagedSettingsStore(named: .init("wake"))
    static let activity = DeviceActivityName("wake")

    /// When the next alarm rings, written by the app each time it schedules one.
    static var alarm: Date? {
        get { defaults.object(forKey: "wake.alarm") as? Date }
        set { defaults.set(newValue, forKey: "wake.alarm") }
    }

    static var alarmID: UUID? {
        get { defaults.string(forKey: "wake.alarmID").flatMap(UUID.init) }
        set { defaults.set(newValue?.uuidString, forKey: "wake.alarmID") }
    }

    /// The day whose oath was read to the end.
    static var oathDay: String? {
        get { defaults.string(forKey: "wake.oathDay") }
        set { defaults.set(newValue, forKey: "wake.oathDay") }
    }

    /// The day an accepted report lifted the block.
    static var releasedDay: String? {
        get { defaults.string(forKey: "wake.releasedDay") }
        set { defaults.set(newValue, forKey: "wake.releasedDay") }
    }

    /// The report waiting to count, if any.
    static var pending: PendingReport? {
        get { defaults.data(forKey: "wake.pending").flatMap { try? JSONDecoder().decode(PendingReport.self, from: $0) } }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "wake.pending") }
    }

    /// The report being written for `day`, kept until it is accepted.
    static func draft(_ day: String) -> MissReview? {
        defaults.data(forKey: "wake.draft.\(day)").flatMap { try? JSONDecoder().decode(MissReview.self, from: $0) }
    }

    static func setDraft(_ review: MissReview?, for day: String) {
        defaults.set(review.flatMap { try? JSONEncoder().encode($0) }, forKey: "wake.draft.\(day)")
    }

    /// The apps that stay open during the block, chosen once in the FamilyActivityPicker.
    static var allowed: FamilyActivitySelection {
        get { defaults.data(forKey: "wake.allowed").flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) } ?? .init() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "wake.allowed") }
    }

    /// Written by the coach (front C); paragraphs are separated by a blank line.
    static var oath: String? { defaults.string(forKey: "oath").flatMap { $0.isEmpty ? nil : $0 } }

    static func today(_ now: Date = .now) -> String { Days.key(now) }

    /// Why today is a penalty day, empty on a normal day. The demo makes one with -demoPenalty.
    static func penalty(_ now: Date = .now) -> [PenaltyReason] {
        if isDemo && CommandLine.arguments.contains("-demoPenalty") { return [.twoInARow] }
        return store.status(today: today(now)).penalty
    }

    /// Whether today lifts the block already: leaving home, or only the gym on a penalty day.
    /// Reads the file again, since an extension's process may outlive many changes.
    static func doneToday(_ now: Date = .now) -> Bool {
        store.reload()
        return store.proof(on: today(now)) >= Wake.unlockingProof(penalty: penalty(now), rules: rules)
    }

    /// An approved one makes the day a miss and goes to the server with the store.
    static func recordEmergency(reason: String, approved: Bool, at date: Date) {
        store.recordEmergency(reason: reason, approved: approved, at: date)
    }

    /// Today's alarm rang and its oath is still unread.
    static func oathDue(_ now: Date = .now) -> Bool {
        Wake.oathDue(now: now, alarm: alarm, oathDay: oathDay, isVacation: rules.isVacation(today(now)), doneToday: doneToday(now))
    }

    /// The missed day whose review must be written once today's alarm rang. Not even leaving home skips it: only a report Claude accepts.
    static func reviewDue(_ now: Date = .now) -> String? {
        let day = today(now)
        guard Wake.rang(alarm, by: now) else { return nil }
        // The demo misses yesterday on any date, until the review is written.
        if isDemo { return store.days[Days.adding(-1, to: day)]?.review == nil ? Days.adding(-1, to: day) : nil }
        store.reload()
        return store.reviewDue(at: now)
    }

    /// The commitment is only being tested: nothing locks, the app just says what would. The demo locks unless it has -demoTest.
    static func isTest(_ now: Date = .now) -> Bool {
        isDemo ? CommandLine.arguments.contains("-demoTest") : CommitmentRules.isTest(today(now))
    }

    /// The review that takes the whole screen. In the test it is only asked for.
    static func forcedReview(_ now: Date = .now) -> String? { isTest(now) ? nil : reviewDue(now) }

    /// What the rules ask for; in the test it is only shown (`refresh`).
    static func shouldBlock(_ now: Date = .now) -> Bool {
        if reviewDue(now) != nil { return true }
        return Wake.shouldBlock(
            now: now, alarm: alarm, doneToday: doneToday(now), isVacation: rules.isVacation(today(now)), releasedDay: releasedDay)
    }

    /// Puts the shield up or takes it down to match the day. Safe to call from the app and the extensions at any time.
    static func refresh(_ now: Date = .now) {
        if shouldBlock(now) && !isTest(now) {
            let allowed = allowed
            shield.shield.applicationCategories = .all(except: allowed.applicationTokens)
            shield.shield.webDomainCategories = .all(except: allowed.webDomainTokens)
        } else {
            shield.clearAllSettings()
        }
    }
}
