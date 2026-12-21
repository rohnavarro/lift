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

    public let rules: CommitmentRules
    public let url: URL
    private let lock = NSLock()
    private var stored = Contents()

    /// The JSON file.
    private struct Contents: Codable, Equatable {
        var days: [String: CommitmentDay] = [:]
        var home: Place?
        var gym: Place?
    }

    public init(url: URL, rules: CommitmentRules = CommitmentRules()) {
        self.url = url
        self.rules = rules
        stored = Self.load(url)
    }

    /// Keyed by "yyyy-MM-dd". Sent to the server as is.
    public var days: [String: CommitmentDay] { lock.withLock { stored.days } }

    /// Where leaving counts as leaving home; nil until it is set.
    public var home: Place? { lock.withLock { stored.home } }
    public var gym: Place { lock.withLock { stored.gym } ?? .redFitVilaMatilde }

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
    public func record(_ proof: Proof, on day: String, at: Date) {
        change { contents in
            var entry = contents.days[day] ?? CommitmentDay()
            entry.proof = max(entry.proof, proof)
            if proof == .leftHome || proof == .atGym {
                entry.leftHomeAt = min(entry.leftHomeAt ?? at, at)
            }
            contents.days[day] = entry
        }
    }

    public func recordEmergency(reason: String, approved: Bool, at: Date) {
        change { $0.days[Days.key(at), default: CommitmentDay()].emergencies.append(Emergency(reason: reason, approved: approved, at: at)) }
    }

    public func recordReview(_ review: MissReview, on day: String) { change { $0.days[day, default: CommitmentDay()].review = review } }

    /// From `rules.checkInHour` on a training day you haven't left: the coach starts talking, and the review can be written already.
    public func checkInDue(at now: Date = Date(), calendar: Calendar = .current) -> Bool {
        let today = Days.key(now, in: calendar.timeZone)
        return calendar.component(.hour, from: now) >= rules.checkInHour && rules.isTrainingDay(today)
            && proof(on: today) < rules.minimumProof && days[today]?.review == nil
    }

    /// The missed day whose review is still unwritten: yesterday after a miss. Nothing else unlocks until it is written.
    public func reviewDue(at now: Date = Date(), calendar: Calendar = .current) -> String? {
        let today = Days.key(now, in: calendar.timeZone)
        let yesterday = Days.adding(-1, to: today)
        return status(today: today).missedYesterday && days[yesterday]?.review == nil ? yesterday : nil
    }

    /// Planned training days missed in the last `weeks` full weeks before this one. From `limit` on the coach asks
    /// what keeps getting in the way and whether the routine should change.
    public func routineMisses(today: String = Days.key(Date()), weeks: Int = 3) -> Int {
        let monday = Days.week(of: today)[0]
        let first = days.keys.min() ?? monday
        return (1...weeks * 7).map { Days.adding(-$0, to: monday) }
            .filter { $0 >= first && rules.isTrainingDay($0) && proof(on: $0) < rules.minimumProof }.count
    }

    public static let routineMissLimit = 4

    /// The plan written after the last miss before `today`, to read in the morning.
    public func lastPlan(before today: String = Days.key(Date())) -> String? {
        days.filter { $0.key < today && $0.value.review != nil }.max { $0.key < $1.key }?.value.review?.plan
    }

    public func setHome(_ place: Place) { change { $0.home = place } }
    public func setGym(_ place: Place) { change { $0.gym = place } }

    /// Reads the file again, for a process that kept the store open while another one wrote.
    public func reload() {
        let contents = Self.load(url)
        let changed = lock.withLock {
            defer { stored = contents }
            return stored != contents
        }
        if changed { NotificationCenter.default.post(name: Self.didChange, object: self) }
    }

    private func change(_ body: (inout Contents) -> Void) {
        let changed = lock.withLock {
            // A file that exists but cannot be read (locked before the first unlock, damaged) is never overwritten.
            let old: Contents
            if FileManager.default.fileExists(atPath: url.path) {
                guard let read = try? JSONDecoder().decode(Contents.self, from: Data(contentsOf: url)) else { return false }
                old = read
            } else {
                old = Contents()
            }
            var contents = old
            body(&contents)
            let changed = contents != old
            if changed {
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                // shortcut: a failed write (disk full) loses this change, which is not worth more than a retry by the caller.
                try? JSONEncoder().encode(contents).write(to: url, options: .atomic)
            }
            stored = contents
            return changed
        }
        if changed { NotificationCenter.default.post(name: Self.didChange, object: self) }
    }

    private static func load(_ url: URL) -> Contents {
        (try? JSONDecoder().decode(Contents.self, from: Data(contentsOf: url))) ?? Contents()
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

    /// The day the visit counts for, once it lasted long enough by `now`.
    public func countedDay(at now: Date, in zone: TimeZone = .current) -> String? {
        now.timeIntervalSince(enteredAt) >= Self.minimumStay ? Days.key(enteredAt, in: zone) : nil
    }
}
