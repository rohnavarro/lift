import Foundation
import Testing
@testable import Core

@Test func guessesMusclesFromNamesInBothLanguages() {
    func primary(_ name: String) -> [Muscle] { Muscles.of(name: name, hevyTemplateID: nil).primaryMuscles }
    #expect(primary("Bench Press (Barbell)") == [.chest])
    #expect(primary("Supino reto (barra)") == [.chest])
    #expect(primary("Leg press 45°") == [.quadriceps])
    #expect(primary("Panturrilha no leg press") == [.calves])
    #expect(primary("Mesa flexora") == [.hamstrings])
    #expect(primary("Seated Leg Curl (Machine)") == [.hamstrings])
    #expect(primary("Rosca direta") == [.biceps])
    #expect(primary("Bicep Curls") == [.biceps])
    #expect(primary("Tríceps na polia") == [.triceps])
    #expect(primary("Rear Delt Reverse Fly") == [.shoulders])
    #expect(primary("Elevação lateral") == [.shoulders])
    #expect(primary("Remada curvada") == [.upperBack])
    #expect(primary("Lat Pulldown (Cable)") == [.lats])
    // Whole words only: "throw" is not a row.
    #expect(primary("Medicine ball throw").isEmpty)
}

@Test func hevysDataWinsOverTheName() {
    let catalog = [CatalogExercise(title: "Curl", muscle: "forearms", otherMuscles: ["biceps", "new_one"], pattern: .pull, hevyTemplateID: "T1")]
    #expect(Muscles.of(name: "Curl", hevyTemplateID: "T1", catalog: catalog) == Muscles([.forearms], [.biceps]))
    #expect(Muscles.of(name: "Curl", hevyTemplateID: nil, catalog: catalog).primaryMuscles == [.biceps])
}

@Test func aCatalogSavedBeforeStillDecodes() throws {
    let old = try JSONDecoder().decode(CatalogExercise.self, from: Data(#"{"title":"x","muscle":"chest"}"#.utf8))
    #expect(old.primaryMuscles == [.chest])
    #expect(old.secondaryMuscles.isEmpty)
}

@Test func aWholeRoutineOrdersMusclesBySets() {
    let combined = Muscles.combined([
        (Muscles([.chest], [.triceps]), 3),
        (Muscles([.shoulders], [.triceps]), 4),
        (Muscles([.triceps]), 2),
        (Muscles([.lats], [.biceps]), 1),
    ])
    #expect(combined == Muscles([.shoulders, .chest, .triceps, .lats], [.biceps]))
}

@Test func everyBuiltInExerciseHasAPrimaryMuscle() {
    for exercise in Exercise.allCases { #expect(!exercise.primaryMuscles.isEmpty) }
}

@Test func estimatesTheDurationFromSetsAndRest() {
    let plan = Plan(id: "p", name: "p", exercises: [PlannedExercise(
        id: "e", name: "Squat", pattern: .squat, placement: .phonePocket, restSeconds: 120,
        sets: [PlannedSet(reps: 10, weightKg: nil, type: .warmup), PlannedSet(reps: 8, weightKg: 60)])])
    // 60 to set up, 40 + 60 for the warm-up, 40 + 120 for the set.
    #expect(plan.estimatedDuration == 320)
}

@Test func groupsSetsThatAreTheSame() {
    let exercise = LoggedExercise(name: "x", pattern: nil, placement: .wrist, hevyTemplateID: nil, sets: [
        LoggedSet(type: .warmup, weightKg: 20, reps: 12), LoggedSet(weightKg: 60, reps: 8), LoggedSet(weightKg: 60, reps: 8),
        LoggedSet(weightKg: 60, reps: 6),
    ])
    #expect(exercise.setGroups == [
        SetGroup(count: 1, type: .warmup, weightKg: 20, reps: 12), SetGroup(count: 2, type: nil, weightKg: 60, reps: 8),
        SetGroup(count: 1, type: nil, weightKg: 60, reps: 6),
    ])
}
