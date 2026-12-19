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
