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
        for tab in ["Refeições", "Início", "Sono", "Início"] {
            app.buttons[tab].firstMatch.tap()
            sleep(2)
        }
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
        sleep(2)
        tap(app.buttons["Noite anterior"].firstMatch)
        sleep(1)
        tap(app.buttons["Próxima noite"].firstMatch)
        sleep(1)
        tap(app.buttons["sleep-kilo"].firstMatch)
        sleep(1)
        app.swipeUp()
        sleep(1)
        app.buttons["Início"].firstMatch.tap()
        sleep(1)
        tap(app.buttons.containing(NSPredicate(format: "label CONTAINS ' kg'")).firstMatch)
        sleep(3)
    }
}
