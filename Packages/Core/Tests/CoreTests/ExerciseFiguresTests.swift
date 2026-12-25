import Foundation
import Testing
@testable import Core

private let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../Figures").standardized

@Test func exercisesFindTheirPictures() throws {
    let figures = try ExerciseFigures(json: Data(contentsOf: folder.appending(path: "figures.json")))
    for name in ["Bench Press (Barbell)", "Supino reto (barra)", "bench press barbell"] {
        #expect(figures.images(for: name) == ["bench-press-start", "bench-press-end"], "\(name)")
    }
    #expect(figures.images(for: "Elevação lateral") == ["lateral-raises-start", "lateral-raises-end"])
    #expect(figures.images(for: "Leg press 45°") == ["leg-press-start", "leg-press-end"])
    #expect(figures.images(for: "Lat Pulldown - Close Grip (Cable)").first == "close-grip-lat-pulldown-start")
    #expect(figures.images(for: "Plank") == ["plank-hold"])
    #expect(figures.images(for: "Bench Press with my own twist").isEmpty)
}

@Test func exercisesFindTheir3DModel() throws {
    let figures = try ExerciseFigures(json: Data(contentsOf: folder.appending(path: "figures.json")))
    for name in ["Bench Press (Barbell)", "Supino reto (barra)"] {
        #expect(figures.model(for: name) == "barbell-bench-press", "\(name)")
    }
    // The key has no order, so it can't tell these two apart.
    #expect(figures.model(for: "Cable Fly High to Low") == nil)
    #expect(figures.model(for: "Bench Press with my own twist") == nil)
    for name in figures.models.keys {
        #expect(ExerciseFigures.key(name) == name, "this name can never be found")
    }
}

@Test func everyPictureExistsInBothSizes() throws {
    let figures = try ExerciseFigures(json: Data(contentsOf: folder.appending(path: "figures.json")))
    for name in figures.names.keys {
        #expect(ExerciseFigures.key(name) == name, "this name can never be found")
        for image in figures.images(for: name) {
            for size in ["large", "small"] {
                #expect(FileManager.default.fileExists(atPath: folder.appending(path: "\(size)/\(image).webp").path), "\(size) \(image)")
            }
        }
    }
}
