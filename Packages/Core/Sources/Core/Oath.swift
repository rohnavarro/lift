import Foundation

/// Shows an oath word by word, only while the reader looks at it.
public struct OathReader: Equatable, Sendable {
    public var wordsPerSecond = 2.5
    public private(set) var shown: Double
    private let text: String
    private let ends: [String.Index]

    public init(text: String) {
        self.text = text
        shown = 0
        ends = text.split(whereSeparator: \.isWhitespace).map(\.endIndex)
    }

    public mutating func advance(by seconds: Double, looking: Bool) {
        guard looking, seconds > 0 else { return }
        shown = min(shown + seconds * wordsPerSecond, Double(wordCount))
    }

    public var wordCount: Int { ends.count }
    public var visibleWords: Int { min(Int(shown), wordCount) }
    /// The text up to and including the last visible word, line breaks kept.
    public var visible: String { visibleWords == 0 ? "" : String(text[..<ends[visibleWords - 1]]) }
    public var isDone: Bool { visibleWords >= wordCount }
    public var progress: Double { wordCount == 0 ? 1 : Double(visibleWords) / Double(wordCount) }
}

/// How the oath moves: with the gaze, or by time alone when there is no gaze to follow.
public enum OathMode: Equatable, Sendable {
    case gaze, cameraOff, noFaceTracking

    public init(faceTracking: Bool, cameraDenied: Bool) {
        // Without face tracking, allowing the camera changes nothing, so it wins.
        self = !faceTracking ? .noFaceTracking : cameraDenied ? .cameraOff : .gaze
    }
}

public enum Gaze {
    /// shortcut: limits picked without real hardware; tune them on the iPhone.
    public static let headLimit: Float = 0.35
    public static let eyeLimit: Float = 0.30
    /// Angles in radians, 0 when facing the screen.
    public static func isLooking(faceFound: Bool, headYaw: Float, headPitch: Float, eyeYaw: Float, eyePitch: Float) -> Bool {
        faceFound && abs(headYaw) <= headLimit && abs(headPitch) <= headLimit && abs(eyeYaw) <= eyeLimit && abs(eyePitch) <= eyeLimit
    }
}
