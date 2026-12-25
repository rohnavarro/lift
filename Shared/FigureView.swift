import Core
import SwiftUI

/// A figure doing the exercise, between the start and the end of a rep. Marble on black; on paper, the drawing of its 3D model,
/// when it has one, with nothing behind it.
struct FigureView: View {
    /// `light` is one size for all, only in the iPhone app.
    enum Size: String { case large, small, light }

    let images: [String]
    let size: Size
    /// Where the user is in the rep. nil moves by itself.
    var isFar: Bool?
    var moves = true
    /// The pictures for paper; empty when there are none.
    var light: [String] = []

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loaded: [UIImage] = []

    private static let secondsPerFrame = 1.2

    init(images: [String], size: Size, isFar: Bool? = nil, moves: Bool = true) {
        self.images = images
        self.size = size
        self.isFar = isFar
        self.moves = moves
    }

    #if os(iOS)
    /// The pictures of an exercise, for paper and for black.
    init(_ exercise: String, size: Size, isFar: Bool? = nil, moves: Bool = true) {
        self.init(images: ExerciseFigures.images(for: exercise), size: size, isFar: isFar, moves: moves)
        light = ExerciseFigures.light(for: exercise)
    }

    /// Whether there is something to show on paper.
    static func has(_ exercise: String) -> Bool {
        !ExerciseFigures.light(for: exercise).isEmpty || !ExerciseFigures.images(for: exercise).isEmpty
    }
    #endif

    private var isLight: Bool { colorScheme == .light && !light.isEmpty }

    var body: some View {
        let images = isLight ? light : images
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
        .task(id: images) { loaded = await Self.load(images, isLight ? .light : size) }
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
            if !isLight { Color.black }
            ForEach(Array(loaded.enumerated()), id: \.offset) { index, image in
                // The first stays under the others, so nothing dims halfway. Without a ground it would show through them.
                Image(uiImage: image).resizable().opacity(index == current || index == 0 && !isLight ? 1 : 0)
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
    /// Made from the 3D model by Figures/README.md.
    static func light(for exercise: String) -> [String] { model(for: exercise).map { ["\($0)-0", "\($0)-1"] } ?? [] }
}
