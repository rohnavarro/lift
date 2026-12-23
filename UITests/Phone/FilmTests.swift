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
        sleep(2)
        tap(app.buttons["Definir meta"])
        tap(app.buttons["Salvar"])
        tap(app.buttons["Adicionar alimento em Almoço"])
        let search = app.textFields["Buscar alimentos"]
        tap(search)
        search.typeText("Arroz")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Adicionar Arroz'")).firstMatch)
        tap(app.buttons["Pronto"].firstMatch)
        sleep(2)
        tap(app.buttons["Somar uma garrafa"].firstMatch)
        sleep(2)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Almoço'")).firstMatch)
        sleep(1)
        tap(app.buttons["Dia anterior"])
        sleep(1)
        tap(app.buttons["Próximo dia"])
        sleep(1)
        // Opening with food logged: the arc draws itself and the bars fill in.
        app.buttons["Início"].firstMatch.tap()
        sleep(1)
        app.buttons["Refeições"].firstMatch.tap()
        sleep(2)
    }

    @MainActor func testFilmSleepAndBody() {
        let app = film()
        app.buttons["Sono"].firstMatch.tap()
        sleep(4)
        app.swipeUp()
        sleep(2)
    }
}
