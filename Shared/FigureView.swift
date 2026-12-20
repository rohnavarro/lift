import Core
import SwiftUI

/// A figure doing the exercise, between the start and the end of a rep.
struct FigureView: View {
    enum Size: String { case large, small }

    let images: [String]
    let size: Size
    /// Where the user is in the rep. nil moves by itself.
    var isFar: Bool?
    var moves = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loaded: [UIImage] = []

    private static let secondsPerFrame = 1.2

    var body: some View {
        Group {
            if let isFar {
                frame(isFar ? loaded.count - 1 : 0)
            } else if moves, !reduceMotion, images.count > 1 {
                TimelineView(.periodic(from: .now, by: Self.secondsPerFrame)) { context in
                    frame(Int(context.date.timeIntervalSinceReferenceDate / Self.secondsPerFrame) % max(loaded.count, 1))
                }
            } else {
                frame(0)
            }
        }
        .aspectRatio(4 / 3, contentMode: .fit)
        .task(id: images) {
            loaded = images.compactMap { name in
                Bundle.main.path(forResource: name, ofType: "webp", inDirectory: size.rawValue).flatMap(UIImage.init(contentsOfFile:))
            }
        }
        // The name of the exercise is always next to it.
        .accessibilityHidden(true)
    }

    private func frame(_ current: Int) -> some View {
        ZStack {
            Color.black
            ForEach(Array(loaded.enumerated()), id: \.offset) { index, image in
                // The first stays under the others, so nothing dims halfway.
                Image(uiImage: image).resizable().opacity(index == 0 || index == current ? 1 : 0)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: current)
    }
}

extension ExerciseFigures {
    static let shared = Bundle.main.url(forResource: "figures", withExtension: "json")
        .flatMap { try? ExerciseFigures(json: Data(contentsOf: $0)) }

    static func images(for exercise: String) -> [String] { shared?.images(for: exercise) ?? [] }
}
