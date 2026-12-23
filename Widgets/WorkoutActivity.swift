import ActivityKit
import AppIntents
import Core
import Foundation

// The workout's Live Activity, as the app and the widget extension both know it.

/// The workout, plus what only the activity draws.
struct WorkoutContent: Codable, Hashable {
    var workout: WorkoutActivityState
    /// When the rest began, for the ring that empties.
    var restStartedAt: Date?
    /// The last set done beat a record.
    var record = false
}

struct WorkoutAttributes: ActivityAttributes {
    typealias ContentState = WorkoutContent
    /// Which workout this activity follows.
    var startedAt: Date
}

/// Where a tap on the activity goes.
enum WorkoutLink {
    static let url = URL(string: "kilo://workout")!
}

enum WorkoutButton: String { case done, addRest, skipRest }

/// A button of the activity. It runs in the app's process, which may be launched in the background for it.
struct WorkoutButtonIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Set done"
    static var isDiscoverable = false
    /// Set by the app; the extension never runs it.
    @MainActor static var handler: ((WorkoutButton, UUID) async -> Void)?

    @Parameter(title: "Workout") var button: String
    /// The set on screen when tapped, so a late or second tap does nothing to another one.
    @Parameter(title: "Set") var setID: String

    init() {}
    init(_ button: WorkoutButton, set: UUID) {
        self.button = button.rawValue
        setID = set.uuidString
    }

    @MainActor func perform() async throws -> some IntentResult {
        if let button = WorkoutButton(rawValue: button), let set = UUID(uuidString: setID) {
            await Self.handler?(button, set)
        }
        return .result()
    }
}
