import Core
import SwiftUI

/// What a block of Home opens into: its last days as a line, a number for the day under the finger, and one thing to do about it.
struct DayStory: Identifiable {
    struct Day: Identifiable {
        /// "2026-12-25".
        let id: String
        let value: Double
    }

    enum Way { case tab(AppTab), body }

    let subject: Subject
    let title: LocalizedStringKey
    var unit = ""
    /// Oldest first, two at least.
    let days: [Day]
    let format: (Double) -> String
    let note: LocalizedStringKey?
    let way: Way
    let action: LocalizedStringKey

    var id: String { "\(subject)" }
}

/// The block grown out of its place on Home. Kilo rides the line.
struct StoryBlock: View {
    let story: DayStory
    let from: CGRect
    let close: () -> Void
    let open: (DayStory.Way) -> Void
    @Environment(KiloLife.self) private var life
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isOpen = false
    @State private var isDrawn = false
    @State private var picked: Int
    @State private var chart = CGRect.zero

    init(story: DayStory, from: CGRect, close: @escaping () -> Void, open: @escaping (DayStory.Way) -> Void) {
        self.story = story
        self.from = from
        self.close = close
        self.open = open
        _picked = State(initialValue: story.days.count - 1)
    }

    private var still: Bool { reduceMotion || Moving.isFrozen }

    var body: some View {
        GeometryReader { screen in
            let area = screen.frame(in: .global)
            let to = CGRect(x: 12, y: screen.safeAreaInsets.top + 12, width: area.width - 24, height: 520)
            let now = isOpen ? to : from.offsetBy(dx: -area.minX, dy: -area.minY)
            content
                .padding(20)
                .frame(width: to.width, height: to.height, alignment: .top)
                .opacity(isOpen ? 1 : 0)
                .frame(width: now.width, height: now.height, alignment: .top)
                .block(story.subject, cornerRadius: isOpen ? 44 : 32)
                .position(x: now.midX, y: now.midY)
        }
        .onAppear {
            withAnimation(still ? nil : .spring(duration: 0.5, bounce: 0.18)) { isOpen = true }
            withAnimation(still ? nil : .easeOut(duration: 0.8).delay(0.25)) { isDrawn = true }
        }
        .task {
            // Once the block stands still, so the line's end is where it will be.
            if !still { try? await Task.sleep(for: .milliseconds(480)) }
            guard !Task.isCancelled else { return }
            ride()
            life.say(String(localized: "Drag me."), for: 1.5)
        }
        .onDisappear { life.release() }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, leave)
    }

    private func leave() {
        life.release()
        withAnimation(still ? nil : .spring(duration: 0.38, bounce: 0.1)) { isOpen = false } completion: { close() }
    }

    private var content: some View {
        let day = story.days[picked]
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(story.title).font(.headline)
                Spacer()
                Button(action: leave) {
                    Label("Close", systemImage: "xmark").labelStyle(.iconOnly).font(.headline)
                        .frame(width: 44, height: 44).background(.white.opacity(0.16), in: .circle)
                }
            }
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Dots(story.format(day.value), size: 10)
                if !story.unit.isEmpty { Text(verbatim: story.unit).font(.headline) }
            }
            .padding(.top, 18)
            Text(Days.noon(day.id), format: .dateTime.weekday(.wide).day().month(.wide))
                .font(.subheadline.weight(.semibold)).padding(.top, 10)
            line.frame(height: 150).padding(.top, 34)
            HStack(spacing: 0) {
                ForEach(Array(story.days.enumerated()), id: \.element.id) { index, item in
                    Button { pick(index) } label: {
                        Text(Days.noon(item.id), format: .dateTime.weekday(.narrow))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(index == picked ? Color.ink : .white)
                            .frame(width: 34, height: 34)
                            .background(index == picked ? .white : .white.opacity(0.12), in: .circle)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .accessibilityLabel(Text(Days.noon(item.id), format: .dateTime.weekday(.wide).day()))
                    .accessibilityValue(Text(verbatim: story.format(item.value) + story.unit))
                }
            }
            .padding(.top, 14)
            if let note = story.note { Text(note).font(.subheadline.weight(.semibold)).padding(.top, 12) }
            Spacer(minLength: 0)
            Button(story.action) { open(story.way) }.buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: picked)
    }

    private var line: some View {
        GeometryReader { box in
            let points = points(in: box.size)
            ZStack(alignment: .topLeading) {
                Curve(points: points).trim(from: 0, to: isDrawn ? 1 : 0)
                    .stroke(.white, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                Path {
                    $0.move(to: points[picked])
                    $0.addLine(to: CGPoint(x: points[picked].x, y: box.size.height + 10))
                }
                .stroke(.white.opacity(0.5), lineWidth: 1)
                Circle().fill(.white).frame(width: 12, height: 12)
                    .background { Circle().fill(.white.opacity(0.28)).frame(width: 30, height: 30) }
                    .position(points[picked])
                    .animation(still ? nil : .spring(duration: 0.3), value: picked)
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let nearest = points.indices.min { abs(points[$0].x - drag.location.x) < abs(points[$1].x - drag.location.x) }
                if let nearest { pick(nearest) }
            })
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { chart = $0 }
        .accessibilityHidden(true)
    }

    private func pick(_ index: Int) {
        guard index != picked else { return }
        picked = index
        ride()
    }

    private func ride() {
        guard chart.width > 0 else { return }
        let point = points(in: chart.size)[picked]
        life.ride(CGPoint(x: chart.minX + point.x, y: chart.minY + point.y - 6))
    }

    /// The columns of the days under the line.
    private func points(in size: CGSize) -> [CGPoint] {
        let values = story.days.map(\.value)
        let low = values.min() ?? 0, high = values.max() ?? 0
        let column = size.width / Double(values.count)
        return values.enumerated().map { index, value in
            CGPoint(
                x: column * (Double(index) + 0.5),
                y: high > low ? 8 + (size.height - 16) * (high - value) / (high - low) : size.height / 2)
        }
    }

    private struct Curve: Shape {
        let points: [CGPoint]

        func path(in rect: CGRect) -> Path {
            Path { path in
                guard let first = points.first else { return }
                path.move(to: first)
                for (from, to) in zip(points, points.dropFirst()) {
                    let half = (to.x - from.x) / 2
                    path.addCurve(to: to, control1: CGPoint(x: from.x + half, y: from.y), control2: CGPoint(x: to.x - half, y: to.y))
                }
            }
        }
    }
}
