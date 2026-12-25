import Core
import Foundation
import Observation
import WatchConnectivity

/// Everything stored on the iPhone, and its link to the watch.
@MainActor
@Observable
final class Library: NSObject {
    struct Item: Identifiable, Sendable {
        let url: URL
        let info: SetRecording.Info
        var id: URL { url }
    }

    private(set) var recordings: [Item] = []
    private(set) var workouts: [CompletedWorkout] = []
    private(set) var payload = WatchPayload.load()
    /// Hevy's exercises, kept for choosing one without a connection.
    private(set) var catalog: [CatalogExercise] = (try? JSONDecoder().decode([CatalogExercise].self, from: Data(contentsOf: catalogFile))) ?? []
    private(set) var sentToHevy = Set(UserDefaults.standard.stringArray(forKey: "sentToHevy") ?? [])
    /// The best sets in Hevy. nil until imported.
    private(set) var importedRecords: RecordBook? = try? JSONDecoder().decode(RecordBook.self, from: Data(contentsOf: recordsFile))
    private(set) var isImportingRecords = false
    /// The key already tried by the automatic import, so that a failure isn't repeated until the app opens again.
    @ObservationIgnored private var triedKey: String?
    let server = ServerSync()
    var failedToReceive = false
    var failedToSave = false
    @ObservationIgnored var onWatchNews: ((WatchNews) -> Void)?
    @ObservationIgnored private var remote: RemoteWorkout?

    private static let catalogFile = URL.documentsDirectory.appending(path: "catalog.json")
    static let recordsFile = URL.documentsDirectory.appending(path: "records.json")

    override init() {
        super.init()
        // The workouts now, so the first screen is right from the start; the recordings can come later.
        workouts = Self.readWorkouts()
        reload()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    /// Reads the files again, off the main thread: a year of workouts and recordings takes long enough to freeze a screen.
    func reload() {
        reads += 1
        let read = reads
        Task {
            let (recordings, workouts) = await Task.detached(priority: .userInitiated) {
                let workouts = Self.readWorkouts()
                return (Self.readRecordings(labeledBy: workouts), workouts)
            }.value
            // A newer read is on its way, and this one may not have what was saved since.
            guard read == reads else { return }
            self.recordings = recordings
            self.workouts = workouts
            changed()
        }
    }

    /// Counts the reads asked for, so only the newest lands.
    @ObservationIgnored private var reads = 0

    private func changed() {
        shareWithWidget()
        Task { await server.sync() }
        // A saved workout changes what is worth a reminder.
        Task { await CoachNotifications.refresh() }
    }

    /// Newest first.
    private nonisolated static func readWorkouts() -> [CompletedWorkout] {
        LocalFiles.all("json")
            .compactMap { try? JSONDecoder().decode(CompletedWorkout.self, from: Data(contentsOf: $0)) }
            .sorted { $0.startedAt > $1.startedAt }
    }

    private nonisolated static func readRecordings(labeledBy workouts: [CompletedWorkout]) -> [Item] {
        var recordings = LocalFiles.all("csv")
            .compactMap { url in (try? SetRecording.info(ofFileAt: url)).map { Item(url: url, info: $0) } }
            .sorted { $0.info.startedAt > $1.info.startedAt }
        // Every set of every workout would fill the iPhone, so only the newest stay: about 60 MB.
        let old = Set(recordings.filter { $0.info.exercise == nil }.dropFirst(100).map(\.url))
        for url in old { try? FileManager.default.removeItem(at: url) }
        recordings.removeAll { old.contains($0.url) }
        // What the user said about their sets, however late either one arrived.
        for info in workouts.relabeled(recordings.map(\.info)) {
            guard let i = recordings.firstIndex(where: { $0.info.id == info.id }) else { continue }
            let url = recordings[i].url
            // Atomic: a failure leaves the file as it was, to be tried again at the next reload.
            guard let file = try? Data(contentsOf: url), let new = try? SetRecording.relabel(file, as: info),
                  (try? new.write(to: url, options: .atomic)) != nil else { continue }
            recordings[i] = Item(url: url, info: info)
        }
        return recordings
    }

    /// In memory right away, so the screen that comes next already has it.
    private func keep(_ workout: CompletedWorkout) {
        workouts.removeAll { $0.id == workout.id }
        workouts.insert(workout, at: workouts.firstIndex { $0.startedAt < workout.startedAt } ?? workouts.endIndex)
        reload()
    }

    /// The movement of a set counted by this iPhone during a workout.
    func keep(_ recording: SetRecording?) {
        guard let recording else { return }
        Task {
            await Task.detached { try? LocalFiles.write(recording) }.value
            reload()
        }
    }

    func recordings(of workout: CompletedWorkout) -> [URL] {
        recordings.filter { workout.startedAt <= $0.info.startedAt && $0.info.startedAt <= workout.endedAt }.map(\.url)
    }

    func deleteRecordings(at offsets: IndexSet) {
        for index in offsets { try? FileManager.default.removeItem(at: recordings[index].url) }
        recordings = recordings.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        reload()
    }

    /// Returns false, and tells the user, when there is no space.
    func save(_ workout: CompletedWorkout) -> Bool {
        do { try LocalFiles.write(workout) } catch {
            failedToSave = true
            return false
        }
        CommitmentStore.shared.record(workout)
        if workout.writesHealth == true { Task { await HealthFood.save(workout) } }
        keep(workout)
        return true
    }

    /// A load corrected afterwards. Apple Health and the proof of the day don't have it, so they stay.
    func correct(_ workout: CompletedWorkout) {
        do { try LocalFiles.write(workout) } catch { failedToSave = true; return }
        keep(workout)
    }

    /// The news that the watch records a workout can arrive after this iPhone saved it: then the iPhone's copy in Health goes.
    func watchRecorded(_ startedAt: Date) {
        for var workout in workouts where workout.startedAt == startedAt && workout.writesHealth == true {
            workout.writesHealth = nil
            try? LocalFiles.write(workout)
            Task { [workout] in await HealthFood.delete(workout) }
            reload()
        }
    }

    func save(catalog new: [CatalogExercise]) {
        catalog = new
        // Only a copy of what Hevy has, so losing it is fine.
        try? JSONEncoder().encode(new).write(to: Self.catalogFile, options: .atomic)
    }

    func delete(_ workout: CompletedWorkout) {
        try? FileManager.default.removeItem(at: LocalFiles.directory.appending(path: "\(workout.id.uuidString).json"))
        if workout.writesHealth == true { Task { await HealthFood.delete(workout) } }
        workouts.removeAll { $0.id == workout.id }
        reload()
    }

    func markSentToHevy(_ workout: CompletedWorkout) {
        sentToHevy.insert(workout.id.uuidString)
        UserDefaults.standard.set(Array(sentToHevy), forKey: "sentToHevy")
    }

    // MARK: Records

    /// Personal records set by a workout, compared with what Hevy and this iPhone had before it.
    func records(in workout: CompletedWorkout) -> [PersonalRecord] {
        recordBook.records(in: workout)
    }

    /// How an exercise has gone, here and in what was imported from Hevy. nil when it was never done.
    func progress(name: String, hevyTemplateID: String?) -> ExerciseProgress? {
        ExerciseProgress(name: name, hevyTemplateID: hevyTemplateID, workouts: workouts, records: importedRecords)
    }

    var recordBook: RecordBook {
        var book = importedRecords ?? RecordBook()
        book.add(workouts)
        return book
    }

    /// Reads every workout in Hevy, keeping only the best sets. Returns how many were read.
    func importRecords(key: String) async throws -> Int {
        isImportingRecords = true
        defer { isImportingRecords = false }
        let workouts = try await HevyClient(apiKey: key).workouts()
        let book = RecordBook(workouts)
        try JSONEncoder().encode(book).write(to: Self.recordsFile, options: .atomic)
        importedRecords = book
        return workouts.count
    }

    /// The first import, on its own. Settings has a button that also tells what went wrong.
    func importRecordsIfNeeded() {
        guard importedRecords == nil, !isImportingRecords, let key = Keychain.read(), key != triedKey else { return }
        triedKey = key
        // Not the screen's task: leaving it must not cancel the import.
        Task { _ = try? await importRecords(key: key) }
    }

    // MARK: Plans

    /// Replaces plans with the same id, except those changed here after they were changed in Hevy. Returns how many were kept.
    func add(_ plans: [Plan]) -> Int {
        let mine = Dictionary(payload.plans.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let newer = plans.filter { (mine[$0.id]?.updatedAt ?? .distantPast) <= ($0.updatedAt ?? .distantFuture) }
        update { for plan in newer { $0.plans.replace(plan.keepingLocalSettings(of: mine[plan.id])) } }
        return plans.count - newer.count
    }

    func save(_ plan: Plan) {
        update { $0.plans.replace(plan) }
    }

    func delete(_ plan: Plan) {
        update { $0.plans.removeAll { $0.id == plan.id } }
    }

    /// Puts a deleted routine back where it was.
    func restore(_ plan: Plan, at index: Int) {
        update { $0.plans.insert(plan, at: min(index, $0.plans.count)) }
    }

    /// Returns how many movement patterns improved.
    func calibrate() async -> Int {
        let urls = recordings.map(\.url)
        let parameters = await Task.detached {
            let all = urls.compactMap { try? SetRecording(csv: String(contentsOf: $0, encoding: .utf8)) }
            var result: [MovementPattern: DetectorParameters] = [:]
            // Those of workouts count only once the user confirmed them: else the app would learn from its own count.
            let labeled = all.filter { $0.info.calibrationPattern != nil }
            for (pattern, recordings) in Dictionary(grouping: labeled, by: { $0.info.calibrationPattern! }) {
                let defaults = DetectorParameters.defaults(for: pattern)
                let calibrated = defaults.calibrated(with: recordings)
                if calibrated != defaults { result[pattern] = calibrated }
            }
            return result
        }.value
        update { $0.parameters = parameters }
        return parameters.count
    }

    private func update(_ change: (inout WatchPayload) -> Void) {
        var new = payload
        change(&new)
        do {
            try new.save()
            payload = new
            shareWithWidget()
            sendPayload()
        } catch {
            failedToSave = true
        }
    }

    private func shareWithWidget() { WidgetFacts(plans: payload.plans, workouts: workouts).share() }

    private func sendPayload() {
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated, session.isWatchAppInstalled,
              let url = try? payload.save() else { return }
        // Only the newest plans matter.
        session.outstandingFileTransfers.forEach { $0.cancel() }
        session.transferFile(url, metadata: nil)
    }

    var hasWatchApp: Bool { WCSession.isSupported() && WCSession.default.isWatchAppInstalled }

    /// The context reaches the watch whenever it wakes up; the message, right now.
    func send(_ new: RemoteWorkout) {
        remote = new
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated, session.isWatchAppInstalled,
              let data = try? JSONEncoder().encode(new) else { return }
        session.updateContext("workout", data)
        if session.isReachable { session.sendMessage(["workout": data], replyHandler: nil) }
    }

    /// The watch may have been out of reach, or still installing Kilo, when the workout started.
    private func sendAgain() {
        sendPayload()
        WakeAlarm.tellWatch()
        if let remote { send(remote) }
    }

    /// Live count for the watch. Dropped when the watch is unreachable; the user can still confirm there by hand.
    func sendReps(_ reps: Int, done: Bool) {
        guard WCSession.isSupported(), WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(["reps": reps, "done": done], replyHandler: nil)
    }
}

/// Something the watch saw during a workout led by the iPhone.
struct WatchNews: Sendable {
    var result: SetResult?
    var reps: Int?
    var bpm: Double?
    var movement: SetDetector.Movement?
    /// When the workout to finish started.
    var finish: Date?
    /// When the workout the watch is recording to Apple Health started.
    var records: Date?

    init(_ message: [String: Any]) {
        result = (message["result"] as? Data).flatMap { try? JSONDecoder().decode(SetResult.self, from: $0) }
        reps = message["reps"] as? Int
        bpm = message["bpm"] as? Double
        movement = (message["movement"] as? Data).flatMap { try? JSONDecoder().decode(SetDetector.Movement.self, from: $0) }
        finish = message["finish"] as? Date
        records = message["records"] as? Date
    }
}

private extension [Plan] {
    mutating func replace(_ plan: Plan) {
        if let i = firstIndex(where: { $0.id == plan.id }) { self[i] = plan } else { append(plan) }
    }
}

extension WCSession {
    /// The context is replaced whole on every update, so the workout and the morning's plan are kept side by side.
    func updateContext(_ key: String, _ value: Data) {
        guard WCSession.isSupported(), activationState == .activated, isWatchAppInstalled else { return }
        var context = applicationContext
        guard context[key] as? Data != value else { return }
        context[key] = value
        try? updateApplicationContext(context)
    }
}

extension Library: WCSessionDelegate {
    /// The morning, from the watch: armed for an alarm, or the user got up. Both may arrive with the app in the background.
    private nonisolated func receiveWake(_ message: [String: Any]) {
        if let armed = message["armed"] as? Date {
            Task { @MainActor in WakeAlarm.watchArmedFor = armed }
        }
        if let data = message["wakeUp"] as? Data, let news = try? JSONDecoder().decode(WakeNews.self, from: data) {
            Task { @MainActor in await WakeAlarm.watchSawUp(news) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        receiveWake(message)
        let news = WatchNews(message)
        Task { @MainActor in self.onWatchNews?(news) }
    }

    /// The watch asks for the workout in progress whenever Kilo opens there.
    nonisolated func session(
        _ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void
    ) {
        Task { @MainActor in
            var reply: [String: Any] = ["version": Bundle.main.version]
            if let remote = self.remote { reply["workout"] = try? JSONEncoder().encode(remote) }
            replyHandler(reply)
        }
    }

    /// A set counted while the iPhone was out of reach.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        receiveWake(userInfo)
        let news = WatchNews(userInfo)
        Task { @MainActor in self.onWatchNews?(news) }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // The system deletes the incoming file when this method returns, so move it right here.
        let target = LocalFiles.directory.appending(path: file.fileURL.lastPathComponent)
        var failed = false
        do {
            let files = FileManager.default
            try files.createDirectory(at: LocalFiles.directory, withIntermediateDirectories: true)
            if files.fileExists(atPath: target.path) { try files.removeItem(at: target) }
            try files.moveItem(at: file.fileURL, to: target)
        } catch {
            failed = true
        }
        // A workout done only on the watch. nil for a recording.
        let workout = try? JSONDecoder().decode(CompletedWorkout.self, from: Data(contentsOf: target))
        Task { @MainActor [failed] in
            if failed { self.failedToReceive = true }
            if let workout { CommitmentStore.shared.record(workout) }
            self.reload()
        }
    }

    nonisolated func session(
        _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?
    ) {
        Task { @MainActor in self.sendAgain() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.sendAgain() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
