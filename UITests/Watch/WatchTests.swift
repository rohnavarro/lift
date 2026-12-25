import XCTest

final class WatchTests: XCTestCase {
    /// The simulator has no motion sensors, so this also covers finishing sets by hand.
    @MainActor func testWholeWorkout() {
        let app = launch()
        let plan = app.buttons["Superiores A"].firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 30))
        capture("1-home")
        plan.tap()

        XCTAssertTrue(app.buttons["finish-set"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.buttons["finish-set"].label, "Marcar como feita")
        capture("2-set")
        scrollAndTap(app.buttons["finish-set"], in: app)
        XCTAssertTrue(app.buttons["OK"].waitForExistence(timeout: 10))
        capture("3-confirm")
        XCTAssertTrue(app.buttons["OK"].isHittable, "confirming must take one tap, without scrolling")
        app.buttons["OK"].tap()
        XCTAssertTrue(app.staticTexts["Descanso"].waitForExistence(timeout: 10))
        capture("4-rest")
        scrollAndTap(app.buttons["Começar agora"], in: app)

        XCTAssertTrue(app.staticTexts["Leg press 45°"].waitForExistence(timeout: 10))
        capture("5-phone-set")
        scrollAndTap(app.buttons["finish-set"], in: app)
        scrollAndTap(app.buttons["OK"], in: app)
        XCTAssertTrue(app.staticTexts["Treino finalizado"].waitForExistence(timeout: 10))
        capture("6-finished")
        scrollAndTap(app.buttons["Salvar"], in: app)
        XCTAssertTrue(plan.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Treino não finalizado"].exists)
    }

    @MainActor func testRecordingShowsTheMovement() {
        let app = launch("-demoMotion")
        XCTAssertTrue(app.buttons["Iniciar gravação"].waitForExistence(timeout: 30))
        capture("record-home")
        scrollAndTap(app.buttons["Iniciar gravação"], in: app)
        record(in: app)
        app.buttons["Salvar"].tap()
        tap(app.buttons["Supino"])
        XCTAssertTrue(app.buttons["Iniciar gravação"].waitForExistence(timeout: 10))
    }

    /// A workout led by the iPhone. The demo movement never stops, so the set is finished by hand.
    @MainActor func testFollowsTheIPhone() {
        let app = launch("-demoMotion", "-demoFollow")
        XCTAssertTrue(app.staticTexts["Supino reto (barra)"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Pode ir!"].waitForExistence(timeout: 10))
        capture("follow-0-go")
        let count = app.staticTexts.matching(NSPredicate(format: "identifier == 'live-reps' AND label MATCHES %@", "([4-9]|[1-9][0-9]) reps")).firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: 60))
        capture("follow-1-counting")
        scrollAndTap(app.buttons["finish-set"], in: app)
        XCTAssertTrue(app.buttons["Não foi uma série"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'última vez'")).firstMatch
            .waitForExistence(timeout: 10))
        capture("follow-2-rest")
        scrollAndTap(app.buttons["load"], in: app)
        XCTAssertTrue(app.buttons["Pronto"].waitForExistence(timeout: 10))
        capture("follow-2-load")
        app.buttons["Pronto"].tap()
        scrollAndTap(app.buttons["Começar agora"], in: app)
        XCTAssertTrue(app.staticTexts["Série 2 de 2"].waitForExistence(timeout: 10))
        scrollAndTap(app.buttons["finish-set"], in: app)
        XCTAssertTrue(app.staticTexts["Todas as séries feitas"].waitForExistence(timeout: 10))
        capture("follow-3-done")
        scrollAndTap(app.buttons["Finalizar treino"], in: app)
        XCTAssertTrue(app.buttons["Iniciar gravação"].waitForExistence(timeout: 10))
    }

    @MainActor private func scrollAndTap(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(element.waitForExistence(timeout: 10))
        for _ in 0..<5 where !element.isHittable { app.swipeUp(velocity: .slow) }
        element.tap()
    }
}
