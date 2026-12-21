import Foundation
import Testing
@testable import Core

/// golden.csv is also read by analysis/test_analysis.py, so both sides agree on the format.
@Test func csvMatchesGoldenFile() throws {
    let url = try #require(Bundle.module.url(forResource: "golden", withExtension: "csv"))
    let info = SetRecording.Info(
        id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001")),
        exercise: .benchPress, reps: 8, placement: .wrist,
        startedAt: try Date("2026-01-02T03:04:05Z", strategy: .iso8601), device: "Watch", wrist: "left"
    )
    let values = [0.1, -0.2, 0.3, 1, 2, 3, 0, 0, -1, 1, 0, 0, 0]
    let recording = SetRecording(
        info: info,
        motion: [0, 0.01, 0.02].map { MotionSample(t: $0, values: values) },
        heartRate: [HeartRateSample(t: 0.005, bpm: 121)]
    )
    #expect(try recording.csv() == String(contentsOf: url, encoding: .utf8))
    #expect(try SetRecording.info(ofFileAt: url) == info)
    #expect(recording.fileName == "bench_press_8reps_wrist_00000000.csv")
}

@Test func setsOfAWorkoutAreNamedAfterTheirExercise() throws {
    let info = SetRecording.Info(
        id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001")), exercise: nil, name: "Elevação lateral (máquina)",
        reps: 12, placement: .wrist, startedAt: try Date("2026-01-02T03:04:05Z", strategy: .iso8601), device: "Watch", wrist: "left")
    let recording = SetRecording(info: info, motion: [MotionSample(t: 0, values: Array(repeating: 0, count: 13))], heartRate: [])
    #expect(recording.fileName == "elevacao_lateral_maquina_12reps_wrist_00000000.csv")
    #expect(try SetRecording(csv: recording.csv()).info == info)
}

@Test func aCorrectionInTheWorkoutRelabelsItsRecording() throws {
    var log = WorkoutLog(title: "A", exercises: [LoggedExercise(
        name: "Supino", pattern: .push, placement: .wrist, hevyTemplateID: nil, sets: [LoggedSet(reps: 10)])])
    let setID = log.exercises[0].sets[0].id
    func recording(at second: Double) -> SetRecording {
        var info = SetRecording.Info(
            exercise: nil, name: "Supino", reps: 8, placement: .wrist, startedAt: Date(timeIntervalSince1970: second), device: "Watch")
        (info.setID, info.pattern) = (setID, .squat)
        return SetRecording(info: info, motion: [MotionSample(t: 0, values: Array(repeating: 0, count: 13))], heartRate: [])
    }
    // The first was "Not a set", so the set was done again.
    let (first, second) = (recording(at: 0), recording(at: 60))

    log.apply(SetResult(setID: setID, reps: 8, sizes: []))
    let counted = try #require(log.finished())
    #expect([counted].relabeled([first.info, second.info]).isEmpty, "the app's own count is no label")
    #expect(second.info.calibrationPattern == nil)

    log.apply(SetResult(setID: setID, reps: 10, sizes: [], confirmed: true))
    let corrected = try #require(log.finished())
    let changed = [corrected].relabeled([first.info, second.info])
    #expect(changed.map(\.id) == [second.info.id])
    #expect(changed.first?.reps == 10)
    #expect(changed.first?.calibrationPattern == .squat)

    let file = try SetRecording.relabel(Data(second.csv().utf8), as: try #require(changed.first))
    let read = try SetRecording(csv: String(decoding: file, as: UTF8.self))
    #expect(read.info == changed.first)
    #expect(read.motion == second.motion)
    #expect([corrected].relabeled([first.info, read.info]).isEmpty, "nothing left to change")

    // The older one arrived first and was taken for the set; the newer one takes its place.
    let wrong = try #require([corrected].relabeled([first.info]).first)
    #expect([corrected].relabeled([wrong, second.info]).map(\.confirmed) == [nil, true])
}
