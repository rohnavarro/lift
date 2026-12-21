import Core
import CryptoKit
import Foundation
import Observation
import Security
import UIKit

/// Sends a copy of everything stored here to a server of the user's, when there is one. See server/.
@MainActor
@Observable
final class ServerSync {
    private(set) var hasAddress = Keychain.read(.serverAddress) != nil
    private(set) var waiting = 0
    private(set) var failed = false
    /// The server took the key of another iPhone, so it refuses this one's days.
    private(set) var tiedToAnotherPhone = false

    /// When each sent file had last changed, so one that changes is sent again.
    @ObservationIgnored private var sent = UserDefaults.standard.dictionary(forKey: "sentToServer") as? [String: Date] ?? [:] {
        didSet { UserDefaults.standard.set(sent, forKey: "sentToServer") }
    }
    /// The body last sent for each commitment day and change of place or rules, so one that changes is sent again.
    @ObservationIgnored private var sentDays = UserDefaults.standard.dictionary(forKey: "sentDaysToServer") as? [String: Data] ?? [:] {
        didSet { UserDefaults.standard.set(sentDays, forKey: "sentDaysToServer") }
    }
    /// When the user's own foods were last fetched.
    @ObservationIgnored private var fetchedFoods = UserDefaults.standard.object(forKey: "fetchedMyFoods") as? Date {
        didSet { UserDefaults.standard.set(fetchedFoods, forKey: "fetchedMyFoods") }
    }
    @ObservationIgnored private var isSending = false
    @ObservationIgnored private var background = UIBackgroundTaskIdentifier.invalid

    init() {
        // Leaving home must reach the server soon: the PC unlocks with it.
        NotificationCenter.default.addObserver(forName: CommitmentStore.didChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.sync() }
        }
    }

    /// nil removes the address. Returns false when it can't be used.
    func setAddress(_ new: String?) -> Bool {
        if let new {
            guard ServerUpload.isUsable(address: new) else { return false }
        }
        guard Keychain.write(new, to: .serverAddress) else { return false }
        if new == nil { DeviceKey.discardIfBroken() }
        hasAddress = new != nil
        failed = false
        tiedToAnotherPhone = false
        sent = [:]
        sentDays = [:]
        fetchedFoods = nil
        Task { await sync() }
        return true
    }

    func sync() async {
        guard !isSending, let address = Keychain.read(.serverAddress).flatMap(URL.init(string:)) else { return }
        isSending = true
        defer { isSending = false }
        // Closing the app right after a workout must not leave it for tomorrow.
        background = UIApplication.shared.beginBackgroundTask { [weak self] in self?.endBackground() }
        defer { endBackground() }

        var refused: Set<String> = []
        var skipped: Set<String> = []
        writeProfile()
        failed = false
        let key = DeviceKey.load()
        // Every time, before any day: it costs one small request, and covers a new address or a key the server forgot.
        if let key {
            let status = await enrol(key, at: address)
            guard Keychain.read(.serverAddress).flatMap(URL.init(string:)) == address else { return }
            // Without an answer the uploads below fail too, and say so only if something is waiting.
            if let status { tiedToAnotherPhone = status == 409 }
        }
        // Looks again after each one, as more may have arrived.
        while true {
            let days = ServerUpload.unsent(
                days: CommitmentStore.shared.days, places: CommitmentStore.shared.placeChanges,
                rules: CommitmentStore.shared.ruleChanges, sent: sentDays)
            let files = unsent().filter { !skipped.contains($0.url.lastPathComponent) }
            waiting = days.count + files.count
            // Days first: they are small, and the PC waits for today's.
            let day = days.first { !refused.contains($0.name) }
            let file = day == nil ? files.first(where: { !refused.contains($0.url.lastPathComponent) }) : nil
            guard let name = day?.name ?? file?.url.lastPathComponent else { break }
            var request = URLRequest(url: address.appending(path: name), timeoutInterval: 30)
            request.httpMethod = "PUT"
            let response: HTTPURLResponse?
            if let day {
                if let key { sign(&request, day, with: key) }
                response = try? await URLSession.shared.upload(for: request, from: day.body).1 as? HTTPURLResponse
            } else {
                response = try? await URLSession.shared.upload(for: request, fromFile: file!.url).1 as? HTTPURLResponse
            }
            guard Keychain.read(.serverAddress).flatMap(URL.init(string:)) == address else { break }
            switch ServerUpload.answer(
                status: response?.statusCode, isRuleChange: day?.isRuleChange == true,
                isChat: name == CoachSession.file.lastPathComponent) {
            case .stored:
                if let day { sentDays[day.key] = day.body } else if let file { sent[name] = file.changed }
            case .refused:
                refused.insert(name)
                failed = true
            case .skipped:
                skipped.insert(name)
            case .failed:
                failed = true
                return
            }
        }
        await fetchFoods(from: address)
    }

    /// Sends the public key, which the server keeps if it is the first. nil when there was no answer.
    private func enrol(_ key: SecureEnclave.P256.Signing.PrivateKey, at address: URL) async -> Int? {
        var request = URLRequest(url: address.appending(path: "device-key.json"), timeoutInterval: 30)
        request.httpMethod = "PUT"
        guard let body = try? JSONEncoder().encode(["publicKey": key.publicKey.x963Representation.base64EncodedString()]) else { return nil }
        let response = try? await URLSession.shared.upload(for: request, from: body).1 as? HTTPURLResponse
        return response?.statusCode
    }

    /// Signed anew at each try, so the server can tell a resend from a replayed old request.
    private func sign(_ request: inout URLRequest, _ record: ServerUpload.Record, with key: SecureEnclave.P256.Signing.PrivateKey) {
        let now = Int64(Date.now.timeIntervalSince1970 * 1000)
        let bytes = ServerUpload.signedBytes(name: record.name, signedAt: now, body: record.body)
        guard let signature = try? key.signature(for: bytes) else { return }
        request.setValue(String(now), forHTTPHeaderField: "X-Lift-Signed-At")
        request.setValue(signature.rawRepresentation.base64EncodedString(), forHTTPHeaderField: "X-Lift-Signature")
    }

    /// Brings `my-foods.json`, which the user put on their server (server/README.md), into "your foods", at most daily.
    /// A server without it answers 404, and the next sync asks again.
    private func fetchFoods(from address: URL) async {
        guard ServerUpload.foodsDue(fetched: fetchedFoods, now: .now) else { return }
        let request = URLRequest(url: address.appending(path: "my-foods.json"), timeoutInterval: 30)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let foods = try? JSONDecoder().decode([Food].self, from: data),
              Keychain.read(.serverAddress).flatMap(URL.init(string:)) == address else { return }
        FoodLogStore.shared.change { $0.merge(foods) }
        fetchedFoods = .now
    }

    private func endBackground() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    private static let profileFile = URL.documentsDirectory.appending(path: "profile.json")

    /// Written only when it changes, so it is resent like any other file.
    private func writeProfile() {
        let shared = UserDefaults(suiteName: CommitmentStore.appGroup)
        guard let data = PersonalProfile.encoded(.standard, shared: shared),
              data != (try? Data(contentsOf: Self.profileFile)) else { return }
        try? data.write(to: Self.profileFile, options: .atomic)
    }

    /// No file holds a photo or a key: a meal keeps only its food and amount.
    private func unsent() -> [(url: URL, changed: Date)] {
        let others = [
            WatchPayload.url, BathroomScale.url, SleepData.url,
            FoodLogStore.shared.url, CoachSession.file, Library.recordsFile, Self.profileFile,
        ]
        return (LocalFiles.all() + others).compactMap { url in
            guard let changed = try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date,
                  sent[url.lastPathComponent] != changed else { return nil }
            return (url, changed)
        }
    }
}

/// The key that never leaves the Secure Enclave. No biometry: a geofence wakes the app with the phone locked.
private enum DeviceKey {
    /// nil in the simulator, or when the key can't be read or made now; what is sent then goes unsigned.
    static func load() -> SecureEnclave.P256.Signing.PrivateKey? {
        guard SecureEnclave.isAvailable else { return nil }
        if let stored = Keychain.read(.deviceKey) {
            return Data(base64Encoded: stored).flatMap { try? SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: $0) }
        }
        // Only when there never was one: a failed read must not make a second key, which the server would refuse.
        guard Keychain.isMissing(.deviceKey),
              let access = SecAccessControlCreateWithFlags(
                  nil, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, .privateKeyUsage, nil),
              let key = try? SecureEnclave.P256.Signing.PrivateKey(accessControl: access),
              Keychain.write(key.dataRepresentation.base64EncodedString(), to: .deviceKey) else { return nil }
        return key
    }

    /// A stored key the Secure Enclave no longer opens (an erased and restored iPhone) would leave every day unsigned.
    /// Only when the user removes the address: a passing failure must not cost a good key.
    static func discardIfBroken() {
        guard SecureEnclave.isAvailable, Keychain.read(.deviceKey) != nil, load() == nil else { return }
        _ = Keychain.write(nil, to: .deviceKey)
    }
}

extension ClaudeClient {
    /// With the key from Settings when there is one, else through the user's server, which keeps the key (server/README.md).
    static func configured(transport: @escaping Transport = { try await URLSession.shared.data(for: $0) }) -> ClaudeClient? {
        if let key = Keychain.read(.claudeAPIKey) { return ClaudeClient(apiKey: key, transport: transport) }
        guard let server = Keychain.read(.serverAddress).flatMap(URL.init(string:)) else { return nil }
        return ClaudeClient(apiKey: nil, url: server.appending(path: "claude"), transport: transport)
    }
}
