import Foundation

/// Raw values are Hevy's muscle group names.
public enum Muscle: String, CaseIterable, Sendable {
    case chest, shoulders, triceps, biceps, forearms, lats, traps, neck, abdominals, glutes, quadriceps, hamstrings, calves,
         abductors, adductors
    case upperBack = "upper_back"
    case lowerBack = "lower_back"
    case fullBody = "full_body"
}

/// What an exercise, or a whole workout, trains.
public struct Muscles: Equatable, Sendable {
    public var primaryMuscles: [Muscle]
    public var secondaryMuscles: [Muscle]

    public init(_ primaryMuscles: [Muscle] = [], _ secondaryMuscles: [Muscle] = []) {
        self.primaryMuscles = primaryMuscles
        self.secondaryMuscles = secondaryMuscles
    }

    public var isEmpty: Bool { primaryMuscles.isEmpty && secondaryMuscles.isEmpty }

    /// Hevy's data when the catalog has the exercise, else a guess from the words of its name. Empty when neither knows.
    public static func of(name: String, hevyTemplateID: String?, catalog: [CatalogExercise] = []) -> Muscles {
        let found = catalog.first { hevyTemplateID != nil && $0.hevyTemplateID == hevyTemplateID }
        if let found, !found.primaryMuscles.isEmpty { return Muscles(found.primaryMuscles, found.secondaryMuscles) }
        return guess(name)
    }

    /// Primary muscles come first by the number of sets that train them; a muscle that is primary anywhere is not secondary.
    public static func combined(_ parts: [(muscles: Muscles, sets: Int)]) -> Muscles {
        var primary: [Muscle: Int] = [:], secondary: [Muscle: Int] = [:]
        for part in parts {
            for muscle in part.muscles.primaryMuscles { primary[muscle, default: 0] += part.sets }
            for muscle in part.muscles.secondaryMuscles { secondary[muscle, default: 0] += part.sets }
        }
        let order = Muscle.allCases
        func sorted(_ counts: [Muscle: Int]) -> [Muscle] {
            counts.keys.sorted { (counts[$1]!, order.firstIndex(of: $0)!) < (counts[$0]!, order.firstIndex(of: $1)!) }
        }
        return Muscles(sorted(primary), sorted(secondary.filter { primary[$0.key] == nil }))
    }

    /// Words in English and Portuguese. The first rule that matches wins, so the narrower ones come first.
    private static let rules: [(words: [String], muscles: Muscles)] = [
        (["calf", "panturrilha", "gemeos"], Muscles([.calves])),
        (["leg curl", "flexora", "nordic"], Muscles([.hamstrings])),
        (["leg extension", "extensora"], Muscles([.quadriceps])),
        (["leg press"], Muscles([.quadriceps], [.glutes, .hamstrings])),
        (["leg raise", "knee raise", "elevacao de pernas", "crunch", "plank", "prancha", "abdominal", "sit up", "abs"], Muscles([.abdominals])),
        (["hip thrust", "elevacao pelvica", "glute", "gluteo"], Muscles([.glutes], [.hamstrings])),
        (["abductor", "abduction", "abdutora", "abducao"], Muscles([.abductors], [.glutes])),
        (["adductor", "adduction", "adutora", "aducao"], Muscles([.adductors])),
        (["romanian", "stiff", "rdl", "good morning"], Muscles([.hamstrings], [.glutes, .lowerBack])),
        (["deadlift", "levantamento terra"], Muscles([.lowerBack, .hamstrings], [.glutes, .traps, .forearms])),
        (["back extension", "hyperextension", "hiperextensao", "extensao lombar"], Muscles([.lowerBack], [.glutes, .hamstrings])),
        (["lunge", "afundo", "passada", "bulgarian", "bulgaro", "step up"], Muscles([.quadriceps], [.glutes, .hamstrings])),
        (["squat", "agachamento", "hack"], Muscles([.quadriceps], [.glutes, .hamstrings])),
        (["face pull", "rear delt", "reverse fly", "crucifixo inverso", "voador inverso"], Muscles([.shoulders], [.upperBack])),
        (["shrug", "encolhimento"], Muscles([.traps])),
        (["upright row", "remada alta"], Muscles([.shoulders], [.traps])),
        (["lateral raise", "front raise", "elevacao lateral", "elevacao frontal"], Muscles([.shoulders])),
        (["shoulder press", "overhead press", "military press", "arnold", "desenvolvimento"], Muscles([.shoulders], [.triceps])),
        (["pulldown", "pull up", "chin up", "puxada", "barra fixa", "pullover"], Muscles([.lats], [.biceps, .upperBack])),
        (["row", "remada"], Muscles([.upperBack], [.lats, .biceps])),
        (["tricep", "triceps", "pushdown", "skullcrusher", "skull crusher"], Muscles([.triceps])),
        (["wrist", "punho", "antebraco", "forearm"], Muscles([.forearms])),
        (["curl", "rosca"], Muscles([.biceps], [.forearms])),
        (["dip", "paralela", "mergulho"], Muscles([.triceps], [.chest, .shoulders])),
        (["fly", "crucifixo", "crossover", "peck deck", "pec deck", "voador"], Muscles([.chest], [.shoulders])),
        (["bench press", "chest press", "incline press", "decline press", "push up", "supino", "flexao de braco"],
         Muscles([.chest], [.triceps, .shoulders])),
    ]

    private static func guess(_ name: String) -> Muscles {
        let text = words(name)
        return rules.first { rule in rule.words.contains { text.contains(words($0)) } }?.muscles ?? Muscles()
    }

    /// " word word ", without accents, case or plurals, so that a rule matches whole words only.
    private static func words(_ text: String) -> String {
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
            .lowercased()
        let words = plain.split { !$0.isLetter && !$0.isNumber }.map { word in
            word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? word.dropLast() : word
        }
        return " \(words.joined(separator: " ")) "
    }
}

extension Exercise {
    private var muscles: Muscles {
        switch self {
        case .benchPress: Muscles([.chest], [.triceps, .shoulders])
        case .overheadPress: Muscles([.shoulders], [.triceps])
        case .latPulldown: Muscles([.lats], [.biceps, .upperBack])
        case .seatedRow: Muscles([.upperBack], [.lats, .biceps])
        case .bicepsCurl: Muscles([.biceps], [.forearms])
        case .tricepsPushdown: Muscles([.triceps])
        case .legPress, .squat: Muscles([.quadriceps], [.glutes, .hamstrings])
        case .legExtension: Muscles([.quadriceps])
        case .legCurl: Muscles([.hamstrings])
        }
    }

    public var primaryMuscles: [Muscle] { muscles.primaryMuscles }
    public var secondaryMuscles: [Muscle] { muscles.secondaryMuscles }
}

extension CatalogExercise {
    public var primaryMuscles: [Muscle] { [muscle].compactMap { $0.flatMap(Muscle.init) } }
    public var secondaryMuscles: [Muscle] { (otherMuscles ?? []).compactMap(Muscle.init) }
}

extension Plan {
    public func muscles(catalog: [CatalogExercise] = []) -> Muscles {
        .combined(exercises.map { (Muscles.of(name: $0.name, hevyTemplateID: $0.hevyTemplateID, catalog: catalog), $0.sets.count) })
    }

    /// A rough guess: 40 seconds to do a set, its rest, and a minute to get each exercise ready.
    public var estimatedDuration: TimeInterval {
        Double(exercises.reduce(0) { total, exercise in
            total + 60 + exercise.sets.reduce(0) { $0 + 40 + exercise.rest(after: $1.type) }
        })
    }
}
