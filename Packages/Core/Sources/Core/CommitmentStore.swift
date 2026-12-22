import Foundation

/// A request to skip the lock before leaving home.
public struct Emergency: Codable, Equatable, Sendable {
    public var reason: String
    public var approved: Bool
    public var at: Date
    /// The local day it was asked on.
    public var day: String { Days.key(at) }

    public init(reason: String, approved: Bool, at: Date) {
        self.reason = reason
        self.approved = approved
        self.at = at
    }
}

/// A point on the map, in degrees.
public struct Place: Codable, Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var name: String?

    public init(latitude: Double, longitude: Double, name: String? = nil) {
        self.latitude = latitude
        self.longitude = longitude
        self.name = name
    }

    /// Av. Waldemar Carlos Pereira, 1435, São Paulo.
    public static let redFitVilaMatilde = Place(latitude: -23.5458458, longitude: -46.5132166, name: "RedFit Vila Matilde")
}

/// A change of home or gym. It is recorded when asked and counts from `day`, so a place can't be moved to where you are.
public struct PlaceChange: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case home, gym }
    public var kind: Kind
    public var place: Place
    /// When it was asked.
    public var at: Date
    /// The local day it counts from.
    public var day: String
    /// Drops a pending change by going back to the place of that day.
    public var cancel: Bool
}

/// Written after a missed day, so the next one goes differently.
public struct MissReview: Codable, Equatable, Sendable {
    /// What pulled you away: the triggers.
    public var triggers: String
    public var whatHappened: String
    /// What you will do so tomorrow doesn't go the same way.
    public var plan: String
    public var at: Date

    public init(triggers: String, whatHappened: String, plan: String, at: Date) {
        self.triggers = triggers
        self.whatHappened = whatHappened
        self.plan = plan
        self.at = at
    }
}

/// What is known about one day.
public struct CommitmentDay: Codable, Equatable, Sendable {
    /// The best proof recorded that day.
    public var proof = Proof.none
    /// The first time you left home that day.
    public var leftHomeAt: Date?
    public var emergencies: [Emergency] = []
    /// Written after missing this day.
    public var review: MissReview?

    public init() {}

    /// An approved emergency makes the day a miss, whatever else happened.
    public var counted: Proof { emergencies.contains(where: \.approved) ? .none : proof }
}

/// The commitment's days, kept in one JSON file in the App Group so the app, its extensions and the widgets share it.
/// Every change reads the file again first, so writes from other processes are kept.
public final class CommitmentStore: @unchecked Sendable {
    public static let appGroup = "group.dev.rodrigonava.lift"
    /// Posted on the thread that made the change; the object is the store.
    public static let didChange = Notification.Name("CommitmentStore.didChange")
    public static let shared = CommitmentStore(url: defaultURL)

    /// The rules as they stand now, with the changes made so far. Follows `reload()`.
    public var rules: CommitmentRules { lock.withLock { stored.rules(over: base) } }
    private let base: CommitmentRules
    public let url: URL
    private let lock = NSLock()
    private var stored = Contents()

    /// The JSON file.
    private struct Contents: Codable, Equatable {
        var days: [String: CommitmentDay] = [:]
        /// The places set before changes were recorded; `changes` applies on top of them.
        var home: Place?
        var gym: Place?
        /// Append-only, oldest first. Optional so files written before it still load.
        var changes: [PlaceChange]?
        /// Changes of the training days and the vacations, append-only, oldest first. Optional so older files still load.
        var ruleChanges: [RuleChange]?

        func rules(over base: CommitmentRules) -> CommitmentRules {
            var rules = base
            rules.changes += ruleChanges ?? []
            return rules
        }

        /// The last change whose day has arrived wins.
        func place(_ kind: PlaceChange.Kind, on day: String) -> Place? {
            changes?.last { $0.kind == kind && $0.day <= day }?.place ?? (kind == .home ? home : gym)
        }

        func pending(_ kind: PlaceChange.Kind, on day: String) -> PlaceChange? {
            changes?.last { $0.kind == kind }.flatMap { $0.day > day ? $0 : nil }
        }

        mutating func add(_ proven: Proven) {
            var entry = days[proven.day] ?? CommitmentDay()
            entry.proof = max(entry.proof, proven.proof)
            if proven.proof == .leftHome || proven.proof == .atGym {
                entry.leftHomeAt = min(entry.leftHomeAt ?? proven.at, proven.at)
            }
            days[proven.day] = entry
        }
    }

    /// A proof recorded while the file couldn't be read. Kept apart in a file with no protection, which can be written
    /// before the first unlock; it says nothing about where you were.
    private struct Proven: Codable {
        var proof: Proof
        var day: String
        var at: Date
    }

    public init(url: URL, rules: CommitmentRules = CommitmentRules()) {
        self.url = url
        base = rules
        stored = read() ?? Contents()
    }

    /// Keyed by "yyyy-MM-dd". Sent to the server as is.
    public var days: [String: CommitmentDay] { lock.withLock { stored.days } }

    /// Where leaving counts as leaving home today; nil until it is set.
    public var home: Place? { home(on: Days.key(Date())) }
    public var gym: Place { gym(on: Days.key(Date())) }
    public func home(on day: String) -> Place? { lock.withLock { stored.place(.home, on: day) } }
    public func gym(on day: String) -> Place { lock.withLock { stored.place(.gym, on: day) } ?? .redFitVilaMatilde }

    /// Every change of home and gym, oldest first. Sent to the server.
    public var placeChanges: [PlaceChange] { lock.withLock { stored.changes ?? [] } }

    /// Every change of the training days and the vacations, oldest first. Sent to the server.
    public var ruleChanges: [RuleChange] { lock.withLock { stored.ruleChanges ?? [] } }

    /// The change of `kind` that doesn't count yet.
    public func pendingChange(_ kind: PlaceChange.Kind, on day: String = Days.key(Date())) -> PlaceChange? {
        lock.withLock { stored.pending(kind, on: day) }
    }

    /// Every emergency, oldest first.
    public var emergencies: [Emergency] { days.values.flatMap(\.emergencies).sorted { $0.at < $1.at } }

    /// What counts for `day`: `.none` after an approved emergency.
    public func proof(on day: String) -> Proof { days[day]?.counted ?? .none }

    public func status(today: String = Days.key(Date())) -> WeekStatus {
        rules.status(today: today, proofs: days.mapValues(\.counted))
    }

    /// Today's status.
    public var status: WeekStatus { status() }

    /// Keeps the best proof of the day; leaving home or reaching the gym also keeps the first time you left.
    /// While the file can't be read, the proof is queued and counts from the next successful read.
    public func record(_ proof: Proof, on day: String, at: Date) {
        let proven = Proven(proof: proof, day: day, at: at)
        if !change({ $0.add(proven) }) { lock.withLock { enqueue(proven) } }
    }

    public func recordEmergency(reason: String, approved: Bool, at: Date) {
        change { $0.days[Days.key(at), default: CommitmentDay()].emergencies.append(Emergency(reason: reason, approved: approved, at: at)) }
    }

    public func recordReview(_ review: MissReview, on day: String) { change { $0.days[day, default: CommitmentDay()].review = review } }

    /// The miss report of `day` is written: for today, the day is a miss and nothing asks you to leave anymore.
    public func reportFiled(on day: String) -> Bool { days[day]?.review != nil }

    /// From `rules.checkInHour` on a training day you haven't left: the coach starts talking, and the review can be written already.
    public func checkInDue(at now: Date = Date(), calendar: Calendar = .current) -> Bool {
        let today = Days.key(now, in: calendar.timeZone)
        return calendar.component(.hour, from: now) >= rules.checkInHour && rules.isTrainingDay(today)
            && proof(on: today) < rules.minimumProof && !reportFiled(on: today)
    }

    /// The missed day whose review is still unwritten: yesterday after a miss. Nothing else unlocks until it is written.
    public func reviewDue(at now: Date = Date(), calendar: Calendar = .current) -> String? {
        let today = Days.key(now, in: calendar.timeZone)
        let yesterday = Days.adding(-1, to: today)
        // A miss on the test's last day is not collected once it is over.
        guard yesterday != CommitmentRules.testUntil else { return nil }
        return status(today: today).missedYesterday && days[yesterday]?.review == nil ? yesterday : nil
    }

    /// Planned training days missed in the last `weeks` full weeks before this one. From `limit` on the coach asks
    /// what keeps getting in the way and whether the routine should change.
    public func routineMisses(today: String = Days.key(Date()), weeks: Int = 3) -> Int {
        let monday = Days.week(of: today)[0]
        let first = days.keys.min() ?? monday
        let rules = self.rules
        return (1...weeks * 7).map { Days.adding(-$0, to: monday) }
            .filter { $0 >= first && rules.isTrainingDay($0) && proof(on: $0) < rules.minimumProof }.count
    }

    public static let routineMissLimit = 4

    /// The plan written after the last miss before `today`, to read in the morning.
    public func lastPlan(before today: String = Days.key(Date())) -> String? {
        days.filter { $0.key < today && $0.value.review != nil }.max { $0.key < $1.key }?.value.review?.plan
    }

    public func setHome(_ place: Place, at: Date = Date()) { set(.home, place, at: at) }
    public func setGym(_ place: Place, at: Date = Date()) { set(.gym, place, at: at) }

    public func cancelChange(_ kind: PlaceChange.Kind, at: Date = Date()) {
        let today = Days.key(at)
        if let current = kind == .home ? home(on: today) : gym(on: today) { set(kind, current, at: at) }
    }

    /// The training days from the next Monday on, since the goal is weekly: that is the weekly goal too. At least one stays.
    /// Asking for what is in force today drops a pending change. false when `days` is empty or isn't weekdays.
    @discardableResult public func setTrainingDays(_ days: Set<Int>, at: Date = Date()) -> Bool {
        guard !days.isEmpty, days.isSubset(of: Set(1...7)) else { return false }
        return change { contents in
            let rules = contents.rules(over: base), today = Days.key(at), monday = CommitmentRules.nextMonday(after: today)
            guard days != rules.trainingDays(on: monday) else { return }
            contents.ruleChanges = (contents.ruleChanges ?? []) + [RuleChange(
                kind: .trainingDays, at: at, day: monday, cancel: days == rules.trainingDays(on: today), trainingDays: days.sorted())]
        }
    }

    /// The whole list of vacations from tomorrow on. Today and the days before never change (`CommitmentRules.allowsVacations`).
    /// Asking for what is in force today drops a pending change. false when it isn't allowed.
    @discardableResult public func setVacations(_ list: [ClosedRange<String>], at: Date = Date()) -> Bool {
        let list = CommitmentRules.merged(list), today = Days.key(at)
        var allowed = false
        change { contents in
            let rules = contents.rules(over: base)
            allowed = rules.allowsVacations(list, today: today)
            guard allowed, list != rules.vacations(on: Days.adding(1, to: today)) else { return }
            contents.ruleChanges = (contents.ruleChanges ?? []) + [RuleChange(
                kind: .vacations, at: at, day: Days.adding(1, to: today), cancel: list == rules.vacations(on: today), vacations: list)]
        }
        return allowed
    }

    private func set(_ kind: PlaceChange.Kind, _ place: Place, at: Date) {
        change { contents in
            let today = Days.key(at)
            let unset: Place? = kind == .gym ? .redFitVilaMatilde : nil
            let current = contents.place(kind, on: today) ?? unset
            guard place != contents.pending(kind, on: today)?.place ?? current else { return }
            // Setting up counts at once, or a new user could not start, only for a place not set yet and only on the day the home is first set:
            // after that, even leaving the default gym waits a day, or it could be moved to where you are.
            let firstHome = contents.home != nil ? "" : (contents.changes ?? []).first { $0.kind == .home }?.day
            let now = place == current || current == unset && (firstHome == nil || firstHome == today)
            contents.changes = (contents.changes ?? []) + [PlaceChange(
                kind: kind, place: place, at: at, day: now ? today : Days.adding(1, to: today), cancel: place == current)]
        }
    }

    /// Reads the file again, for a process that kept the store open while another one wrote.
    /// false while the file can't be read (before the first unlock, damaged): what was read before is kept.
    @discardableResult public func reload() -> Bool {
        let (readable, changed) = lock.withLock {
            guard let contents = read() else { return (false, false) }
            defer { stored = contents }
            return (true, stored != contents)
        }
        if changed { NotificationCenter.default.post(name: Self.didChange, object: self) }
        return readable
    }

    /// false when the file can't be read: it is never overwritten then, and nothing changes.
    @discardableResult private func change(_ body: (inout Contents) -> Void) -> Bool {
        let (readable, changed) = lock.withLock {
            guard let old = read() else { return (false, false) }
            var contents = old
            body(&contents)
            // shortcut: a failed write (disk full) loses this change, which is not worth more than a retry by the caller.
            if contents != old { try? write(contents) }
            // Against what was in memory: the read may have brought in queued proofs or another process's writes.
            defer { stored = contents }
            return (true, contents != stored)
        }
        if changed { NotificationCenter.default.post(name: Self.didChange, object: self) }
        return readable
    }

    /// The file plus the queued proofs, which move into it; nil when the file exists but can't be read.
    private func read() -> Contents? {
        var contents = Contents()
        if FileManager.default.fileExists(atPath: url.path) {
            guard let read = try? JSONDecoder().decode(Contents.self, from: Data(contentsOf: url)) else { return nil }
            contents = read
        }
        let queued = queued()
        if !queued.isEmpty {
            queued.forEach { contents.add($0) }
            // The queue goes only once the file has its proofs.
            if (try? write(contents)) != nil { try? FileManager.default.removeItem(at: queueURL) }
        }
        return contents
    }

    private func write(_ contents: Contents) throws {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(contents).write(to: url, options: .atomic)
    }

    private var queueURL: URL { url.appendingPathExtension("queue") }

    private func queued() -> [Proven] {
        (try? JSONDecoder().decode([Proven].self, from: Data(contentsOf: queueURL))) ?? []
    }

    private func enqueue(_ proven: Proven) {
        var options: Data.WritingOptions = .atomic
        #if canImport(Darwin)
        options.insert(.noFileProtection)
        #endif
        try? JSONEncoder().encode(queued() + [proven]).write(to: queueURL, options: options)
    }

    /// The App Group container, or the app's own folder where the group is missing (unsigned builds, Linux).
    private static var defaultURL: URL {
        #if canImport(Darwin)
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            return group.appending(path: "commitment.json")
        }
        #endif
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "commitment.json")
    }
}

/// Reaching the gym counts only after staying a while, so walking past it does not.
public struct GymVisit: Equatable, Sendable {
    public static let minimumStay: TimeInterval = 20 * 60
    public var enteredAt: Date

    public init(enteredAt: Date) { self.enteredAt = enteredAt }

    /// The visit going on when you are seen inside at `date`: the one that began at `entered`, or a new one
    /// when there is none or it began on another day.
    public static func seenInside(at date: Date, since entered: Date?, in zone: TimeZone = .current) -> GymVisit {
        guard let entered, Days.key(entered, in: zone) == Days.key(date, in: zone) else { return GymVisit(enteredAt: date) }
        return GymVisit(enteredAt: entered)
    }

    /// The day the visit counts for, once it lasted long enough by `now`.
    public func countedDay(at now: Date, in zone: TimeZone = .current) -> String? {
        now.timeIntervalSince(enteredAt) >= Self.minimumStay ? Days.key(enteredAt, in: zone) : nil
    }
}
