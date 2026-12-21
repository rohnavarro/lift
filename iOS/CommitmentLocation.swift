import CoreLocation
import Core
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
        Task {
            // The same name every launch: when the system wakes the app for an event, the conditions are already there.
            let monitor = await CLMonitor("commitment")
            self.monitor = monitor
            Task {
                do {
                    for try await event in await monitor.events { handle(event) }
                } catch {}
            }
            // Replacing the conditions on every launch would drop the event that woke the app.
            let identifiers = await monitor.identifiers
            if !identifiers.contains("gym") || (store.home != nil && !identifiers.contains("home")) { await applyConditions() }
        }
    }

    func updateConditions() { Task { await applyConditions() } }

    private func applyConditions() async {
        guard let monitor else { return }
        await monitor.remove("home")
        await monitor.remove("gym")
        if let home = store.home {
            let condition = CLMonitor.CircularGeographicCondition(center: coordinate(home), radius: store.rules.homeRadiusMeters)
            await monitor.add(condition, identifier: "home", assuming: .satisfied)
        }
        let condition = CLMonitor.CircularGeographicCondition(center: coordinate(store.gym), radius: gymRadius)
        await monitor.add(condition, identifier: "gym", assuming: .unsatisfied)
    }

    private func handle(_ event: CLMonitor.Event) {
        let day = Days.key(event.date)
        if event.identifier == "home", event.state == .unsatisfied {
            store.record(.leftHome, on: day, at: event.date)
        } else if event.identifier == "gym", event.state == .satisfied {
            store.record(.atGym, on: day, at: event.date)
        }
    }

    /// For when monitoring missed it: no Always permission, the app was killed before the event, a bad GPS fix.
    func checkNow() async {
        guard !isSample else { return }
        guard let here = await currentLocation() else { return }
        guard let home = store.home else {
            // The first place the app sees you is home; Settings fixes it.
            store.setHome(Place(latitude: here.coordinate.latitude, longitude: here.coordinate.longitude))
            updateConditions()
            return
        }
        let now = Date()
        let day = Days.key(now)
        if here.distance(from: location(home)) > store.rules.homeRadiusMeters + here.horizontalAccuracy {
            store.record(.leftHome, on: day, at: now)
        }
        if here.distance(from: location(store.gym)) <= gymRadius {
            store.record(.atGym, on: day, at: now)
        }
    }

    func setHomeHere() async -> Bool {
        guard let here = await currentLocation() else { return false }
        store.setHome(Place(latitude: here.coordinate.latitude, longitude: here.coordinate.longitude))
        updateConditions()
        return true
    }

    func setGymHere() async -> Bool {
        guard let here = await currentLocation() else { return false }
        store.setGym(Place(latitude: here.coordinate.latitude, longitude: here.coordinate.longitude))
        updateConditions()
        return true
    }

    func useDefaultGym() {
        store.setGym(.redFitVilaMatilde)
        updateConditions()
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
