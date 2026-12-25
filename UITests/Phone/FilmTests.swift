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
            tap(app.buttons[tile].firstMatch)
            sleep(3)
            if app.buttons["Fechar"].firstMatch.exists { app.buttons["Fechar"].firstMatch.tap() } else { app.buttons["Início"].firstMatch.tap() }
            sleep(2)
        }
        tap(app.buttons["tile-water"].firstMatch)
        sleep(3)
    }

    /// The tab opening, a day, a routine there and back, then a workout to its end with a record.
    @MainActor func testFilmTraining() {
        let app = film()
        app.buttons["Treino"].firstMatch.tap()
        sleep(3)
        tap(app.buttons["today"])
        sleep(1)
        tap(app.buttons["today"])
        tap(app.buttons["routine-Superiores A"].firstMatch)
        sleep(1)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        tap(app.buttons["Iniciar Superiores A"].firstMatch)
        let weight = app.textFields["Peso em kg, série 1"].firstMatch
        tap(weight)
        weight.typeText("65")
        tap(app.buttons["Série 1 feita"].firstMatch)
        sleep(3)
        tap(app.buttons["Todos os exercícios"])
        tap(app.buttons["Concluir"])
        tap(app.buttons["Salvar treino"])
        sleep(4)
        app.swipeUp()
        sleep(2)
    }

    @MainActor func testFilmWorkout() {
        let app = film()
        app.buttons["Treino"].firstMatch.tap()
        tap(app.buttons["Iniciar Superiores A"].firstMatch)
        sleep(2)
        tap(app.buttons["Adicionar série"].firstMatch)
        tap(app.buttons["Adicionar série"].firstMatch)
        tap(app.buttons["Série 1 feita"].firstMatch)
        sleep(3)
        tap(app.buttons["Pular descanso"])
        // The shortest rest, to see its end.
        tap(app.buttons["Opções"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Descanso'")).firstMatch)
        tap(app.buttons["0:15"].firstMatch)
        // More than ever: a record.
        let weight = app.textFields["Peso em kg, série 2"].firstMatch
        tap(weight)
        weight.typeText("62,5")
        tap(app.buttons["Série 2 feita"].firstMatch)
        sleep(17)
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
        tap(app.buttons["tile-body"].firstMatch)
        sleep(3)
    }
}
