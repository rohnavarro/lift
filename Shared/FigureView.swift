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
        .task(id: images) { loaded = await Self.load(images, size) }
        // The name of the exercise is always next to it.
        .accessibilityHidden(true)
    }

    /// Decoded figures, kept: the same ones come back on every page, row and turn of the carousel.
    private nonisolated(unsafe) static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 48 << 20
        return cache
    }()

    /// Off the main actor: a webp is only decoded when first drawn, which would be during a scroll.
    private nonisolated static func load(_ names: [String], _ size: Size) async -> [UIImage] {
        names.compactMap { name in
            let key = "\(size.rawValue)/\(name)" as NSString
            if let hit = cache.object(forKey: key) { return hit }
            guard let path = Bundle.main.path(forResource: name, ofType: "webp", inDirectory: size.rawValue),
                  let file = UIImage(contentsOfFile: path) else { return nil }
            #if os(watchOS)
            let image = file
            #else
            let image = file.preparingForDisplay() ?? file
            #endif
            cache.setObject(image, forKey: key, cost: Int(image.size.width * image.scale * image.size.height * image.scale) * 4)
            return image
        }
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
    static func model(for exercise: String) -> String? { shared?.model(for: exercise) }
}
