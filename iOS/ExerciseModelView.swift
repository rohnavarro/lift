import ExercisePlayer
import SwiftUI

/// The exercise in 3D: a drag turns it, a pinch zooms, a tap on a muscle leaves only that one. Below it, what people get wrong.
struct ExerciseModelView: View {
    let id: String
    @State private var exercise: Exercise?
    @State private var mistake: Exercise.Mistake?
    @State private var isWrong = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private nonisolated static let library = ExerciseLibrary(folder: Bundle.main.bundleURL.appending(path: "exercises3d"))
    private nonisolated static let all = Dictionary(
        uniqueKeysWithValues: ((try? library.exercises()) ?? []).map { ($0.id, $0) })

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                if let exercise {
                    ExercisePlayer(exercise, library: Self.library, playing: !reduceMotion && !Moving.isFrozen,
                                   mistake: mistake, wrong: isWrong, theme: .darkest, accent: Subject.training.color)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 300)
            // With no edge at the top, where the screen has its light, nor at the bottom.
            .mask(LinearGradient(
                stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2),
                        .init(color: .black, location: 0.85), .init(color: .clear, location: 1)],
                startPoint: .top, endPoint: .bottom))
            .accessibilityHidden(true)
            if let exercise, !exercise.mistakes.isEmpty { mistakes(exercise.mistakes) }
        }
        .task(id: id) {
            mistake = nil
            // The catalog is read once, off the main actor.
            exercise = await Task.detached { [id] in Self.all[id] }.value
        }
    }

    @ViewBuilder private func mistakes(_ all: [Exercise.Mistake]) -> some View {
        Text("Common mistakes").font(.headline).padding(.horizontal, 16)
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(all) { item in
                    Button {
                        mistake = item == mistake ? nil : item
                        isWrong = true
                    } label: {
                        // In Mistakes.xcstrings: the texts come from the package.
                        Text(LocalizedStringKey(item.label), tableName: "Mistakes")
                    }
                    .buttonStyle(PillButtonStyle(isPrimary: item == mistake))
                    .accessibilityAddTraits(item == mistake ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        if mistake != nil {
            Button(isWrong ? "Show it done right" : "Show the mistake") { isWrong.toggle() }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.sky)
                .padding(.vertical, 4).padding(.horizontal, 16)
        }
    }
}
