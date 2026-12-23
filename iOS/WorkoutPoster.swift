import Core
import SwiftUI

/// A preview of the workout as a gym poster, and the button that sends it. The picture is made once, after the screen is up.
struct PosterShare: View {
    let workout: CompletedWorkout
    /// Longer while something is still moving: the picture is drawn on the main actor.
    var delay = 0.3
    @Environment(Library.self) private var library
    @State private var picture: Image?

    var body: some View {
        VStack(spacing: 12) {
            Group {
                if let picture {
                    picture.resizable().accessibilityIdentifier("poster").accessibilityLabel(Text("Workout poster"))
                } else {
                    Color.card
                }
            }
            .aspectRatio(WorkoutPoster.size.width / WorkoutPoster.size.height, contentMode: .fit)
            .frame(height: 320)
            .clipShape(.rect(cornerRadius: 16))
            if let picture {
                ShareLink(item: picture, preview: SharePreview(workout.title, image: picture)) {
                    Label("Share with friends", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(PillButtonStyle(fills: true))
            }
        }
        .task(id: workout) {
            guard (try? await Task.sleep(for: .seconds(delay))) != nil else { return }
            let name = WorkoutPoster.figure(of: workout)
            // Off the main actor: a webp is only decoded when first drawn.
            let figure = await Task.detached {
                name.flatMap { Bundle.main.path(forResource: $0, ofType: "webp", inDirectory: "large") }
                    .flatMap { UIImage(contentsOfFile: $0)?.preparingForDisplay() }
            }.value
            let renderer = ImageRenderer(
                content: WorkoutPoster(workout: workout, records: library.records(in: workout), figure: figure)
                    .environment(\.colorScheme, .dark))
            // 1080 × 1920.
            renderer.scale = 3
            picture = renderer.uiImage.map(Image.init(uiImage:))
        }
    }
}

/// Black and violet, the marble figure, the name and the volume as large as they go. Nothing but the workout itself.
private struct WorkoutPoster: View {
    static let size = CGSize(width: 360, height: 640)

    let workout: CompletedWorkout
    let records: [PersonalRecord]
    let figure: UIImage?

    /// The exercise that moved the most weight, among those with a figure.
    static func figure(of workout: CompletedWorkout) -> String? {
        func load(_ exercise: CompletedExercise) -> Double {
            exercise.sets.reduce(0) { $0 + ($1.weightKg ?? 0) * Double($1.reps) + Double($1.reps) / 1000 }
        }
        return workout.exercises.sorted { load($0) > load($1) }
            .lazy.compactMap { ExerciseFigures.images(for: $0.name).first }.first
    }

    /// One line per exercise, or three records of the same one would repeat its name.
    private var best: [PersonalRecord] {
        records.reduce(into: []) { best, record in
            if !best.contains(where: { $0.exercise == record.exercise }) { best.append(record) }
        }
    }

    /// Clear at both ends, so that no edge of the picture shows.
    private func fade(_ axis: Axis) -> LinearGradient {
        LinearGradient(
            stops: [.init(color: .clear, location: 0.04), .init(color: .black, location: 0.2),
                    .init(color: .black, location: 0.8), .init(color: .clear, location: 0.96)],
            startPoint: axis == .horizontal ? .leading : .top, endPoint: axis == .horizontal ? .trailing : .bottom)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text(workout.startedAt.formatted(.dateTime.day().month(.wide).year()).uppercased())
                    .font(.system(size: 13, weight: .heavy)).kerning(2)
                Spacer()
                Mascot(mood: .happy, animated: false).frame(width: 56)
            }
            // One line, shrunk to fit: a letter alone on a second one reads as a mistake.
            Text(workout.title.uppercased())
                .font(.poster(104)).lineLimit(1).minimumScaleFactor(0.3)
            // The picture is larger than the room left: its black margins spill over the text and don't show.
            Color.clear
                .overlay {
                    if let figure {
                        // Screen: the picture's black lets the violet through, and only the marble stays.
                        Image(uiImage: figure).resizable()
                            .frame(width: 430, height: 430 * 3 / 4)
                            .mask(fade(.horizontal))
                            .mask(fade(.vertical))
                            .blendMode(.screen)
                    }
                }
            Text("Volume").textCase(.uppercase).font(.system(size: 13, weight: .heavy)).kerning(3).opacity(0.7)
            Text(workout.volumeKg.kilograms).font(.poster(116)).lineLimit(1).minimumScaleFactor(0.5)
                .padding(.top, -10)
            HStack(spacing: 32) {
                number(workout.endedAt.timeIntervalSince(workout.startedAt).hoursAndMinutes, "Duration")
                number(String(workout.setCount), "Sets")
            }
            if !records.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Rectangle().fill(Color.record).frame(height: 3).padding(.bottom, 4)
                    Text("Records: \(records.count)").textCase(.uppercase)
                        .font(.system(size: 13, weight: .heavy)).kerning(3)
                    ForEach(Array(best.prefix(3).enumerated()), id: \.offset) { _, record in
                        HStack(alignment: .firstTextBaseline) {
                            Text(record.exercise).font(.system(size: 14, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(record.kind == .reps ? String(localized: "\(Int(record.value)) reps") : record.value.kilograms)
                                .font(.poster(26))
                        }
                    }
                }
                .foregroundStyle(Color.record)
                .padding(.top, 14)
            }
        }
        .foregroundStyle(Color.plate)
        .padding(24)
        .frame(width: Self.size.width, height: Self.size.height)
        .background {
            Color.screen.overlay {
                LinearGradient(
                    stops: [.init(color: Subject.training.fill, location: 0), .init(color: Subject.training.deep, location: 0.55),
                            .init(color: .screen, location: 0.9)],
                    startPoint: .top, endPoint: .bottom)
            }
        }
        .clipped()
    }

    private func number(_ value: String, _ title: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.poster(40))
            Text(title).textCase(.uppercase).font(.system(size: 11, weight: .heavy)).kerning(2).opacity(0.7)
        }
    }
}
