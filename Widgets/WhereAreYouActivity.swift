import ActivityKit
import Foundation

/// "Where are you?" on a training day still at home, as the app and the widget extension both know it.
struct WhereAreYouAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {}

    var day: String
    var routine: String
    /// From when it shows, to the check-in hour it counts down to.
    var from: Date
    var until: Date
}
