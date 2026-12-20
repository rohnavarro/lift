import Core
import SwiftUI

struct ExercisePicker: View {
    let onPick: (CatalogExercise) -> Void

    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var isLoading = false
    @State private var message: LocalizedStringKey?

    var body: some View {
        NavigationStack {
            List {
                if search.isEmpty, !recent.isEmpty {
                    Section("Recent") { ForEach(recent) { row($0) } }
                }
                Section {
                    ForEach(found) { row($0) }
                    if !search.isEmpty, !found.contains(where: { $0.title.localizedCaseInsensitiveCompare(search) == .orderedSame }) {
                        Button { pick(CatalogExercise(title: search, pattern: nil)) } label: {
                            Label("Create \(search)", systemImage: "plus")
                        }
                    }
                } footer: {
                    if library.catalog.isEmpty {
                        Text("Add your Hevy API key in Settings to choose from all of its exercises.")
                    } else if !search.isEmpty {
                        Text("Exercises created here are not linked to Hevy, so a workout with one can't be sent there.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .screen()
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Exercise or muscle"))
            .navigationTitle("Exercises")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if isLoading { ToolbarItem(placement: .topBarTrailing) { ProgressView() } }
            }
            .refreshable { await load() }
            .task { if library.catalog.isEmpty, Keychain.read() != nil { await load() } }
            .messageAlert($message)
        }
    }

    private var all: [CatalogExercise] {
        library.catalog.isEmpty
            ? Exercise.allCases.map { CatalogExercise(title: String(localized: $0.name), pattern: $0.pattern) }
            : library.catalog
    }

    private var found: [CatalogExercise] {
        guard !search.isEmpty else { return all }
        return all.filter {
            $0.title.localizedStandardContains(search)
                || $0.muscle.flatMap(muscleName).map { String(localized: $0).localizedStandardContains(search) } == true
        }
    }

    private var recent: [CatalogExercise] {
        var names = Set<String>()
        let used = library.workouts.prefix(10).flatMap(\.exercises).filter { names.insert($0.name).inserted }
        return used.prefix(8).map { done in
            all.first { $0.hevyTemplateID != nil ? $0.hevyTemplateID == done.hevyTemplateID : $0.title == done.name }
                ?? CatalogExercise(title: done.name, pattern: nil, hevyTemplateID: done.hevyTemplateID)
        }
    }

    private func row(_ exercise: CatalogExercise) -> some View {
        Button { pick(exercise) } label: {
            HStack(spacing: 12) {
                FigureThumbnail(exercise: exercise.title)
                VStack(alignment: .leading) {
                    Text(exercise.title)
                    if let muscle = exercise.muscle.flatMap(muscleName) {
                        Text(muscle).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .tint(.primary)
        .listRowBackground(Color.card)
    }

    private func pick(_ exercise: CatalogExercise) {
        onPick(exercise)
        dismiss()
    }

    private func load() async {
        guard let key = Keychain.read() else { return }
        isLoading = true
        defer { isLoading = false }
        do { library.save(catalog: try await HevyClient(apiKey: key).exercises()) } catch { message = hevyMessage(for: error) }
    }
}

/// nil for a group that Hevy added after this was written.
private func muscleName(_ group: String) -> LocalizedStringResource? {
    switch group {
    case "abdominals": "Abs"
    case "shoulders": "Shoulders"
    case "biceps": "Biceps"
    case "triceps": "Triceps"
    case "forearms": "Forearms"
    case "quadriceps": "Quadriceps"
    case "hamstrings": "Hamstrings"
    case "calves": "Calves"
    case "glutes": "Glutes"
    case "abductors": "Abductors"
    case "adductors": "Adductors"
    case "lats": "Lats"
    case "upper_back": "Upper back"
    case "traps": "Traps"
    case "lower_back": "Lower back"
    case "chest": "Chest"
    case "neck": "Neck"
    case "full_body": "Full body"
    default: nil
    }
}
