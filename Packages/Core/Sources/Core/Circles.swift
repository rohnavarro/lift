import Foundation

/// The circles watched around home and the gym, and what crossing one means.
public enum Circles {
    public static let gymRadius = 100.0

    public enum Crossing: Equatable, Sendable { case leftHome, enteredGym, leftGym }

    /// The identifiers carry the place, so an event from a circle no longer in effect is told apart.
    public static func home(_ place: Place) -> String { "home \(place.latitude),\(place.longitude)" }
    public static func gym(_ place: Place) -> String { "gym \(place.latitude),\(place.longitude)" }
    public static func isGym(_ identifier: String) -> Bool { identifier.hasPrefix("gym ") }

    /// Among the `armed` circles, those of places no longer in effect.
    public static func stale(_ armed: [String], home place: Place?, gym gymPlace: Place) -> [String] {
        armed.filter { $0 != place.map(home) && $0 != gym(gymPlace) }
    }

    /// What an event means for the places in effect, nil when nothing. While the file can't be read (before the
    /// first unlock) the home is unknown, so any home circle is taken as the one in effect.
    public static func crossing(_ identifier: String, inside: Bool, home place: Place?, gym gymPlace: Place, readable: Bool) -> Crossing? {
        let isHome = readable ? identifier == place.map(home) : identifier.hasPrefix("home ")
        if isHome, !inside { return .leftHome }
        guard identifier == gym(gymPlace) else { return nil }
        return inside ? .enteredGym : .leftGym
    }

    /// A fix `distance` meters from home is surely outside it: farther than the radius even allowing for its error.
    public static func hasLeftHome(distance: Double, accuracy: Double, radius: Double) -> Bool { distance > radius + accuracy }

    public static func isInGym(distance: Double) -> Bool { distance <= gymRadius }
}
