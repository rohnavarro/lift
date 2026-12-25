import Foundation

/// Which pictures show an exercise. Found by the words of its name, in any order: a near match could show another exercise.
public struct ExerciseFigures: Decodable, Sendable {
    let names: [String: String]
    /// Only for those that don't just have a start and an end.
    let frames: [String: [String]]
    /// The same exercise in 3D, only in the iPhone app.
    let models: [String: String]

    public init(json: Data) throws {
        self = try JSONDecoder().decode(Self.self, from: json)
    }

    /// File names without extension, from the start of a rep to its end. Empty when there is no picture.
    public func images(for exercise: String) -> [String] {
        guard let id = names[Self.key(exercise)] else { return [] }
        return (frames[id] ?? ["start", "end"]).map { "\(id)-\($0)" }
    }

    /// The id of its 3D model. nil when there is none.
    public func model(for exercise: String) -> String? { models[Self.key(exercise)] }

    static func key(_ name: String) -> String {
        let plain = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
            .lowercased().replacingOccurrences(of: "-", with: " ")
            .filter { $0 == " " || ($0.isASCII && ($0.isLetter || $0.isNumber)) }
        let words = plain.split(separator: " ").map { word in
            word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : String(word)
        }
        return Set(words).sorted().joined(separator: " ")
    }
}
