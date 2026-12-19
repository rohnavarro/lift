import XCTest

final class PhoneTests: XCTestCase {
    @MainActor func testEveryScreen() {
        let app = launch()
        let plan = app.buttons["Superiores A"].firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 30))
        capture("1-workouts")
        plan.tap()
        XCTAssertTrue(app.staticTexts["Esteira"].waitForExistence(timeout: 10))
        capture("2-plan")
        tap(app.navigationBars.buttons.firstMatch)

        tap(app.buttons["Contar exercícios de perna com este iPhone"].firstMatch)
        XCTAssertTrue(app.buttons["Iniciar"].waitForExistence(timeout: 10))
        capture("3-live-sensor")
        tap(app.navigationBars.buttons.firstMatch)

        tap(app.buttons["Gravações"].firstMatch)
        XCTAssertTrue(app.staticTexts["8 reps"].firstMatch.waitForExistence(timeout: 10))
        capture("4-recordings")

        tap(app.buttons["Ajustes"].firstMatch)
        XCTAssertTrue(app.secureTextFields["Chave de API"].waitForExistence(timeout: 10))
        capture("5-settings")
    }

    @MainActor func testRecordingShowsTheMovement() {
        let app = launch("-demoMotion")
        tap(app.buttons["Gravações"].firstMatch)
        tap(app.buttons["Usar iPhone como sensor"].firstMatch)
        tap(app.buttons["Continuar"].firstMatch)
        tap(app.buttons["Iniciar"])
        record(in: app)
    }
}
