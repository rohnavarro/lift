import SwiftUI

/// A live number in points of light: a new value changes point by point. For what is measured; names use the poster letter.
struct Dots: View {
    let text: String
    /// The width of a point. It shrinks when there is no room.
    var size = 9.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var old = ""
    @State private var shown = ""
    /// Goes up by one with each new value; between two whole numbers the points are changing.
    @State private var progress = 0.0
    @State private var turn = 0

    init(_ text: String, size: Double = 9) {
        self.text = text
        self.size = size
        // Drawn from the first frame: UI tests and widgets have only one.
        _shown = State(initialValue: Moving.isFrozen ? text : "")
    }

    var body: some View {
        let wide = Glyph.width(of: text), still = reduceMotion || Moving.isFrozen
        Points(old: Glyph.points(old), new: Glyph.points(shown), progress: progress - Double(turn - 1))
            .aspectRatio(wide / Glyph.height, contentMode: .fit)
            .frame(maxWidth: wide * size, maxHeight: Glyph.height * size, alignment: .leading)
            .onAppear { change(to: text, still: still) }
            .onChange(of: text) { change(to: text, still: still) }
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: text))
            .accessibilityAddTraits(.isStaticText)
    }

    private func change(to new: String, still: Bool) {
        guard new != shown else { return }
        // Another number of digits is another drawing: it starts dark.
        old = new.count == shown.count ? shown : ""
        shown = new
        turn += 1
        withAnimation(still ? nil : .linear(duration: 0.6)) { progress = Double(turn) }
    }

    private struct Points: View, Animatable {
        let old: [Glyph.Point]
        let new: [Glyph.Point]
        var progress: Double

        var animatableData: Double {
            get { progress }
            set { progress = newValue }
        }

        var body: some View {
            Canvas { context, size in
                let step = size.height / Glyph.height
                for (index, point) in new.enumerated() {
                    let was = old.indices.contains(index) && old[index].isLit
                    guard was || point.isLit else { continue }
                    // From the top left corner to the bottom right one.
                    let part = min(1, max(0, (progress * 0.6 - point.delay) / 0.3))
                    let lit = point.isLit ? (was ? 1 : part) : 1 - part
                    guard lit > 0 else { continue }
                    let side = step * (0.2 + 0.8 * lit)
                    let center = CGPoint(x: (point.x + 0.5) * step, y: (point.y + 0.5) * step)
                    var dot = context
                    dot.opacity = lit
                    dot.fill(Path(ellipseIn: CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)), with: .foreground)
                }
            }
        }
    }

    /// Letters of 5 by 7 points, in units of a point.
    private enum Glyph {
        struct Point {
            let x: Double
            let y: Double
            let isLit: Bool
            let delay: Double
        }

        static let pitch = 1.2, gap = 1.15
        static let height = 6 * pitch + 1

        private static let letters: [Character: String] = [
            "0": "01110100011000110001100011000101110", "1": "00100011000010000100001000010001110",
            "2": "01110100010000100110010001000011111", "3": "11110000010000101110000010000111110",
            "4": "00010001100101010010111110001000010", "5": "11111100001111000001000011000101110",
            "6": "01110100001000011110100011000101110", "7": "11111000010001000100010000100001000",
            "8": "01110100011000101110100011000101110", "9": "01110100011000101111000010000101110",
            "H": "10001100011000111111100011000110001", "×": "00000000001000101010001000101010001",
            "-": "00000000000000011111000000000000000", "+": "00000001000010011111001000010000000",
        ]
        private static let narrow: [Character: String] = [".": "0000001", ",": "0000011", ":": "0010100"]

        private static func columns(_ letter: Character) -> Int { narrow[letter] == nil ? 5 : 1 }

        static func width(of text: String) -> Double {
            let letters = text.map { Double(columns($0) - 1) * pitch + 1 }.reduce(0, +)
            return max(1, letters + Double(max(0, text.count - 1)) * gap)
        }

        static func points(_ text: String) -> [Point] {
            var left = 0.0
            return text.flatMap { letter in
                let wide = columns(letter)
                let map = narrow[letter] ?? letters[letter] ?? String(repeating: "0", count: 35)
                defer { left += Double(wide - 1) * pitch + 1 + gap }
                return map.enumerated().map { index, bit in
                    let (row, column) = (index / wide, index % wide)
                    return Point(
                        x: left + Double(column) * pitch, y: Double(row) * pitch, isLit: bit == "1",
                        delay: Double(column) * 0.014 + Double(row) * 0.018)
                }
            }
        }
    }
}

/// A sentence whose numbers are lit tags. Read aloud as the sentence it is.
struct TaggedSentence: View {
    let text: String

    var body: some View {
        Flow(spacing: 5, line: 6) {
            ForEach(Array(text.split(separator: " ").enumerated()), id: \.offset) { _, word in
                // "358," keeps its comma out of the tag.
                let number = word.trimmingCharacters(in: .punctuationCharacters)
                if !number.isEmpty, number.allSatisfy({ $0.isNumber || ".,:".contains($0) }) {
                    Dots(number, size: 2.3)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .foregroundStyle(Color.paper).background(Color.ink, in: .capsule)
                } else {
                    Text(verbatim: String(word))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: text))
    }
}

/// Words one after another, on as many lines as they take.
private struct Flow: Layout {
    let spacing: Double
    let line: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in rows(subviews, width: bounds.width) {
            for (index, x, size) in row.items {
                subviews[index].place(
                    at: CGPoint(x: bounds.minX + x, y: bounds.minY + row.y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
            }
        }
    }

    private struct Row {
        var items: [(index: Int, x: Double, size: CGSize)] = []
        var y = 0.0
        var width = 0.0
        var height = 0.0
    }

    private func rows(_ subviews: Subviews, width: Double) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            var row = rows[rows.count - 1]
            if !row.items.isEmpty, row.width + spacing + size.width > width {
                row = Row(y: row.y + row.height + line)
                rows.append(row)
            }
            let x = row.items.isEmpty ? 0 : row.width + spacing
            row.items.append((index, x, size))
            row.width = x + size.width
            row.height = max(row.height, size.height)
            rows[rows.count - 1] = row
        }
        return rows
    }
}
