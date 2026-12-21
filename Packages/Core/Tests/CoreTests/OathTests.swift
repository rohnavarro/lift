import Testing
@testable import Core

@Test func oathPausesWhenNotLooking() {
    var reader = OathReader(text: "one two three four")
    reader.advance(by: 2, looking: true)
    #expect(reader.visibleWords == 4)
    #expect(reader.visible == "one two three four")
    reader = OathReader(text: "one two three four")
    reader.advance(by: 10, looking: false)
    #expect(reader.shown == 0)
    #expect(reader.visible == "")
    reader.advance(by: 0.8, looking: true)
    #expect(reader.visible == "one two")
    #expect(reader.progress == 0.5)
    #expect(!reader.isDone)
}

@Test func oathFinishesAndCaps() {
    var reader = OathReader(text: "a b")
    reader.advance(by: 100, looking: true)
    #expect(reader.isDone)
    #expect(reader.visibleWords == 2)
    #expect(reader.progress == 1)
}

@Test func visibleKeepsLineBreaks() {
    var reader = OathReader(text: "I will\n\ngo train.\n")
    reader.advance(by: 1.2, looking: true)
    #expect(reader.visible == "I will\n\ngo")
    reader.advance(by: 10, looking: true)
    #expect(reader.visible == "I will\n\ngo train.")
}

@Test func emptyOathIsDoneAtOnce() {
    let reader = OathReader(text: "  \n")
    #expect(reader.isDone)
    #expect(reader.progress == 1)
    #expect(reader.visible == "")
}

@Test func gazeNeedsAFaceFacingTheScreen() {
    #expect(Gaze.isLooking(faceFound: true, headYaw: 0.1, headPitch: -0.1, eyeYaw: 0.1, eyePitch: 0))
    #expect(!Gaze.isLooking(faceFound: false, headYaw: 0, headPitch: 0, eyeYaw: 0, eyePitch: 0))
    #expect(!Gaze.isLooking(faceFound: true, headYaw: 0.5, headPitch: 0, eyeYaw: 0, eyePitch: 0))
    #expect(!Gaze.isLooking(faceFound: true, headYaw: 0, headPitch: 0, eyeYaw: 0, eyePitch: -0.4))
}

@Test func oathPassesByTimeWithoutGaze() {
    #expect(OathMode(faceTracking: true, cameraDenied: false) == .gaze)
    #expect(OathMode(faceTracking: true, cameraDenied: true) == .cameraOff)
    #expect(OathMode(faceTracking: false, cameraDenied: false) == .noFaceTracking)
    #expect(OathMode(faceTracking: false, cameraDenied: true) == .noFaceTracking)
}
