import CoreLocation
import Core
import UIKit
import WidgetKit

/// Records leaving home and reaching the gym, from region monitoring and from a check when the app opens.
@MainActor
final class CommitmentLocation {
    static let shared = CommitmentLocation()

    private let store = CommitmentStore.shared
    private let gymRadius = 100.0
    private var session: CLServiceSession?
    private var monitor: CLMonitor?
    private var started = false
    /// UI tests show fixed days and never ask for the location.
    private let isSample = CommandLine.arguments.contains("-commitmentSample")

    func start() {
        guard !started else { return }
        started = true
        if isSample { return recordSample() }
        session = CLServiceSession(authorization: .always)
        NotificationCenter.default.addObserver(forName: CommitmentStore.didChange, object: nil, queue: .main) { _ in
            WidgetCenter.shared.reloadAllTimelines()
        }
        // A change of home or gym made yesterday starts counting.
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { _ in
            Task { @MainActor in await CommitmentLocation.shared.applyConditions() }
        }
        // What was queued before the first unlock reaches the file, and so the server, at once.
        NotificationCenter.default.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in await CommitmentLocation.shared.applyConditions() }
        }
        Task {
            // The same name every launch: when the system wakes the app for an event, the conditions are already there.
            let monitor = await CLMonitor("commitment")
            self.monitor = monitor
            Task {
                do {
                    for try await event in await monitor.events {
                        handle(event)
                        await applyConditions()
                    }
                } catch {}
            }
            await applyConditions()
        }
    }

    /// The identifiers carry the place, so an event from a circle no longer in effect is told apart.
    private var homeIdentifier: String? { store.home.map { "home \($0.latitude),\($0.longitude)" } }
    private var gymIdentifier: String { "gym \(store.gym.latitude),\(store.gym.longitude)" }

    /// Moves the circles to the places in effect today. One that didn't move is left alone:
    /// replacing it would drop the event that woke the app.
    func applyConditions() async {
        // Without the file the places look unset, which would drop the circles.
        guard store.reload(), let monitor else { return }
        let armed = await monitor.identifiers
        for old in armed where old != homeIdentifier && old != gymIdentifier {
            // A visit to the gym that no longer counts.
            if old.hasPrefix("gym ") { gymEnteredAt = nil }
            await monitor.remove(old)
        }
        if let home = store.home, let identifier = homeIdentifier, !armed.contains(identifier) {
            let condition = CLMonitor.CircularGeographicCondition(center: coordinate(home), radius: store.rules.homeRadiusMeters)
            await monitor.add(condition, identifier: identifier, assuming: .satisfied)
        }
        if !armed.contains(gymIdentifier) {
            let condition = CLMonitor.CircularGeographicCondition(center: coordinate(store.gym), radius: gymRadius)
            await monitor.add(condition, identifier: gymIdentifier, assuming: .unsatisfied)
        }
    }

    private func handle(_ event: CLMonitor.Event) {
        let day = Days.key(event.date)
        // Before the first unlock the home can't be read, so any home circle is taken as the one in effect.
        let isHome = store.reload() ? event.identifier == homeIdentifier : event.identifier.hasPrefix("home ")
        if isHome, event.state == .unsatisfied {
            store.record(.leftHome, on: day, at: event.date)
        } else if event.identifier == gymIdentifier, event.state == .satisfied {
            enteredGym(at: event.date)
        } else if event.identifier == gymIdentifier, event.state == .unsatisfied {
            leftGym(at: event.date)
        }
    }

    /// When the current gym visit started; in UserDefaults because the system may end the app while you train.
    private var gymEnteredAt: Date? {
        get { UserDefaults.standard.object(forKey: "gymEnteredAt") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "gymEnteredAt") }
    }

    /// Inside the gym: starts a visit, or counts it once it lasted long enough.
    private func enteredGym(at date: Date) {
        guard let entered = gymEnteredAt, Days.key(entered) == Days.key(date) else {
            gymEnteredAt = date
            return
        }
        if let day = GymVisit(enteredAt: entered).countedDay(at: date) { store.record(.atGym, on: day, at: entered) }
    }

    /// The exit event knows when you left, so a long enough visit counts here even if the app never opened.
    private func leftGym(at date: Date) {
        if let entered = gymEnteredAt, let day = GymVisit(enteredAt: entered).countedDay(at: date) {
            store.record(.atGym, on: day, at: entered)
        }
        gymEnteredAt = nil
    }

    /// For when monitoring missed it: no Always permission, the app was killed before the event, a bad GPS fix.
    func checkNow() async {
        guard !isSample else { return }
        await applyConditions()
        guard let here = await currentLocation() else { return }
        guard let home = store.home else {
            // The first place the app sees you is home; Settings fixes it.
            store.setHome(Place(latitude: here.coordinate.latitude, longitude: here.coordinate.longitude))
            await applyConditions()
            return
        }
        let now = Date()
        let day = Days.key(now)
        if here.distance(from: location(home)) > store.rules.homeRadiusMeters + here.horizontalAccuracy {
            store.record(.leftHome, on: day, at: now)
        }
        if here.distance(from: location(store.gym)) <= gymRadius {
            enteredGym(at: now)
        } else {
            // Without the exit event we don't know when you left, so the visit is dropped rather than counted.
            gymEnteredAt = nil
        }
    }

    func setHomeHere() async -> Bool {
        guard let here = await currentLocation() else { return false }
        store.setHome(Place(latitude: here.coordinate.latitude, longitude: here.coordinate.longitude))
        await applyConditions()
        return true
    }

    func setGymHere() async -> Bool {
        guard let here = await currentLocation() else { return false }
        store.setGym(Place(latitude: here.coordinate.latitude, longitude: here.coordinate.longitude))
        await applyConditions()
        return true
    }

    func useDefaultGym() {
        store.setGym(.redFitVilaMatilde)
        Task { await applyConditions() }
    }

    /// The first accurate fix, or nil after 30 seconds.
    private func currentLocation() async -> CLLocation? {
        await withTaskGroup(of: CLLocation?.self) { group in
            group.addTask {
                do {
                    for try await update in CLLocationUpdate.liveUpdates() {
                        if let location = update.location, location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 100 { return location }
                    }
                } catch {}
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(30))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// Out three days before yesterday, so yesterday is a miss and today a must.
    private func recordSample() {
        let today = Days.key(Date())
        for offset in 2...4 {
            let day = Days.adding(-offset, to: today)
            store.record(.leftHome, on: day, at: Date().addingTimeInterval(Double(-offset) * 86_400))
        }
        store.setHome(Place(latitude: -23.55, longitude: -46.51))
    }

    private func coordinate(_ place: Place) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
    }

    private func location(_ place: Place) -> CLLocation {
        CLLocation(latitude: place.latitude, longitude: place.longitude)
    }
}
