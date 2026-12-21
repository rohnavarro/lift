import Foundation
import Testing
@testable import Core

private let home = Place(latitude: -23.55, longitude: -46.51)
private let gym = Place.redFitVilaMatilde
private let zone = TimeZone(identifier: "America/Sao_Paulo")!

private func crossing(_ identifier: String, inside: Bool, home place: Place? = home, readable: Bool = true) -> Circles.Crossing? {
    Circles.crossing(identifier, inside: inside, home: place, gym: gym, readable: readable)
}

@Test func circleIdentifiersCarryThePlace() {
    #expect(Circles.home(home) == "home -23.55,-46.51")
    #expect(Circles.gym(gym) == "gym -23.5458458,-46.5132166")
}

@Test func onlyTheCirclesInEffectCount() {
    #expect(crossing(Circles.home(home), inside: false) == .leftHome)
    #expect(crossing(Circles.home(home), inside: true) == nil)
    #expect(crossing(Circles.gym(gym), inside: true) == .enteredGym)
    #expect(crossing(Circles.gym(gym), inside: false) == .leftGym)
    #expect(crossing(Circles.home(gym), inside: false) == nil)
    #expect(crossing(Circles.gym(home), inside: true) == nil)
    #expect(crossing(Circles.home(home), inside: false, home: nil) == nil)
}

@Test func beforeTheFirstUnlockAnyHomeCircleCounts() {
    #expect(crossing("home 1.0,2.0", inside: false, home: nil, readable: false) == .leftHome)
    #expect(crossing("home 1.0,2.0", inside: true, home: nil, readable: false) == nil)
}

@Test func circlesOfOldPlacesAreStale() {
    let armed = [Circles.home(home), Circles.home(gym), Circles.gym(home), Circles.gym(gym)]
    #expect(Circles.stale(armed, home: home, gym: gym) == [Circles.home(gym), Circles.gym(home)])
    #expect(Circles.stale(armed, home: nil, gym: gym) == [Circles.home(home), Circles.home(gym), Circles.gym(home)])
    #expect(Circles.isGym(Circles.gym(gym)) && !Circles.isGym(Circles.home(home)))
}

@Test func aFixMustBeOutsideEvenWithItsError() {
    #expect(!Circles.hasLeftHome(distance: 250, accuracy: 50, radius: 200))
    #expect(Circles.hasLeftHome(distance: 251, accuracy: 50, radius: 200))
    #expect(Circles.isInGym(distance: 100))
    #expect(!Circles.isInGym(distance: 101))
}

@Test func aVisitGoesOnUntilAnotherDay() {
    let entered = Days.noon("2026-12-17", in: zone)
    #expect(GymVisit.seenInside(at: entered, since: nil, in: zone).enteredAt == entered)
    let early = GymVisit.seenInside(at: entered + 19 * 60, since: entered, in: zone)
    #expect(early.enteredAt == entered && early.countedDay(at: entered + 19 * 60, in: zone) == nil)
    #expect(GymVisit.seenInside(at: entered + 20 * 60, since: entered, in: zone).countedDay(at: entered + 20 * 60, in: zone) == "2026-12-17")
    // Past midnight the old entry is dropped and a new visit starts.
    let nextDay = entered + 12 * 3600
    #expect(GymVisit.seenInside(at: nextDay, since: entered, in: zone).enteredAt == nextDay)
}
