import XCTest

/// Not checks: each one walks through a part of the app with everything moving, while scripts/ui_test.sh films it.
/// Pauses instead of waits, so there is time to see it.
final class FilmTests: XCTestCase {
    @MainActor private func film() -> XCUIApplication {
        let app = launch("-moves", "-scaleSample", "-demoSleep")
        sleep(4)
        return app
    }

    @MainActor func testFilmHome() {
        let app = film()
        app.buttons["kilo-body"].firstMatch.tap()
        sleep(1)
        app.swipeDown(velocity: .slow)
        sleep(1)
        for tile in ["tile-meals", "tile-sleep"] {
            app.buttons[tile].firstMatch.tap()
            sleep(2)
            app.buttons["Início"].firstMatch.tap()
            sleep(2)
        }
        app.buttons["tile-body"].firstMatch.tap()
        sleep(2)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
    }

    @MainActor func testFilmTraining() {
        let app = film()
        app.buttons["Treino"].firstMatch.tap()
        sleep(3)
        app.swipeUp()
        sleep(2)
    }

    @MainActor func testFilmWorkout() {
        let app = film()
        app.buttons["Treino"].firstMatch.tap()
        tap(app.buttons["Iniciar Superiores A"].firstMatch)
        sleep(2)
        tap(app.buttons["Série 1 feita"].firstMatch)
        sleep(6)
    }

    @MainActor func testFilmMeals() {
        let app = film()
        app.buttons["Refeições"].firstMatch.tap()
        sleep(4)
    }

    @MainActor func testFilmSleepAndBody() {
        let app = film()
        app.buttons["Sono"].firstMatch.tap()
        sleep(4)
        app.swipeUp()
        sleep(2)
    }
}
