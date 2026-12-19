import XCTest

extension XCTestCase {
    /// The tests run in Portuguese, so they also catch strings that were not translated.
    @MainActor func launch(_ arguments: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR"] + arguments
        app.launch()
        return app
    }

    @MainActor func tap(_ element: XCUIElement, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 20), "\(element) not found", line: line)
        element.tap()
    }

    /// Records the demo movement, from the recording screen until it can be saved.
    @MainActor func record(in app: XCUIApplication) {
        tap(app.buttons["Iniciar"])
        XCTAssertTrue(app.buttons["Parar"].waitForExistence(timeout: 20))
        let chart = NSPredicate(format: "label MATCHES %@", "Gráfico do movimento, ([4-9]|[1-9][0-9]) reps")
        XCTAssertTrue(app.descendants(matching: .any).matching(chart).firstMatch.waitForExistence(timeout: 60))
        capture("record-live")
        tap(app.buttons["Parar"])
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'O Lift contou'")).firstMatch
            .waitForExistence(timeout: 10))
        capture("record-done")
        XCTAssertTrue(app.buttons["Salvar"].isHittable)
    }

    @MainActor func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
