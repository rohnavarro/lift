import Core
import Foundation
import Observation
import UIKit

/// Sends a copy of everything stored here to a server of the user's, when there is one. See server/.
@MainActor
@Observable
final class ServerSync {
    private(set) var hasAddress = Keychain.read(.serverAddress) != nil
    private(set) var waiting = 0
    private(set) var failed = false

    /// When each sent file had last changed, so one that changes is sent again.
    @ObservationIgnored private var sent = UserDefaults.standard.dictionary(forKey: "sentToServer") as? [String: Date] ?? [:] {
        didSet { UserDefaults.standard.set(sent, forKey: "sentToServer") }
    }
    /// The body last sent for each commitment day and change of place, so one that changes is sent again.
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
            // The password is the path. Without https, iOS would refuse every request.
            guard let url = URL(string: new), url.scheme == "https", url.host() != nil, url.path().count > 1 else { return false }
        }
        guard Keychain.write(new, to: .serverAddress) else { return false }
        hasAddress = new != nil
        failed = false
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
        failed = false
        // Looks again after each one, as more may have arrived.
        while true {
            let days = unsentDays()
            let files = unsent()
            waiting = days.count + files.count
            // Days first: they are small, and the PC waits for today's.
            let day = days.first { !refused.contains($0.name) }
            let file = day == nil ? files.first(where: { !refused.contains($0.url.lastPathComponent) }) : nil
            guard let name = day?.name ?? file?.url.lastPathComponent else { break }
            var request = URLRequest(url: address.appending(path: name), timeoutInterval: 30)
            request.httpMethod = "PUT"
            let response: HTTPURLResponse?
            if let day {
                response = try? await URLSession.shared.upload(for: request, from: day.body).1 as? HTTPURLResponse
            } else {
                response = try? await URLSession.shared.upload(for: request, fromFile: file!.url).1 as? HTTPURLResponse
            }
            guard Keychain.read(.serverAddress).flatMap(URL.init(string:)) == address else { break }
            switch response?.statusCode {
            case .some(200..<300):
                if let day { sentDays[day.key] = day.body } else if let file { sent[name] = file.changed }
            case 400, 413, 422:  // only this file
                refused.insert(name)
                failed = true
            default:
                failed = true
                return
            }
        }
        await fetchFoods(from: address)
    }

    /// Brings `my-foods.json`, which the user put on their server (server/README.md), into "your foods", at most daily.
    /// A server without it answers 404, and the next sync asks again.
    private func fetchFoods(from address: URL) async {
        if let fetchedFoods, Date.now.timeIntervalSince(fetchedFoods) < 86_400 { return }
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

    /// Each day as `commitment-yyyy-MM-dd.json` and each change of home or gym as `place-<milliseconds>.json`,
    /// the way the server reads them (server/lift_server.py). One file per change, so none is ever overwritten.
    private func unsentDays() -> [(key: String, name: String, body: Data)] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let days = CommitmentStore.shared.days.sorted { $0.key > $1.key }.compactMap { key, day in
            (try? encoder.encode(day)).map { (key: key, name: "commitment-\(key).json", body: $0) }
        }
        let places = CommitmentStore.shared.placeChanges.compactMap { change in
            let name = "place-\(Int(change.at.timeIntervalSince1970 * 1000)).json"
            return (try? encoder.encode(change)).map { (key: name, name: name, body: $0) }
        }
        return (days + places).filter { sentDays[$0.key] != $0.body }
    }

    private func unsent() -> [(url: URL, changed: Date)] {
        (LocalFiles.all() + [WatchPayload.url, BathroomScale.url]).compactMap { url in
            guard let changed = try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date,
                  sent[url.lastPathComponent] != changed else { return nil }
            return (url, changed)
        }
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
