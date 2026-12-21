import XCTest

extension XCTestCase {
    /// The tests run in Portuguese, so they also catch strings that were not translated.
    @MainActor func launch(_ arguments: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        // -uiTest: the app asks for no permissions and sends nothing to Claude on its own.
        app.launchArguments = ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR", "-uiTest"] + arguments
        app.launch()
        return app
    }

    @MainActor func tap(_ element: XCUIElement, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 20), "\(element) not found", line: line)
        element.tap()
    }

    /// Records the demo movement, from the moment it starts until it can be saved.
    @MainActor func record(in app: XCUIApplication) {
        let started = app.buttons["Parar"].waitForExistence(timeout: 20)
        if !started { capture("record-not-started") }
        XCTAssertTrue(started, "the recording did not start")
        let chart = NSPredicate(format: "label MATCHES %@", "Gráfico do movimento, ([4-9]|[1-9][0-9]) reps")
        XCTAssertTrue(app.descendants(matching: .any).matching(chart).firstMatch.waitForExistence(timeout: 60))
        capture("record-live")
        tap(app.buttons["Parar"])
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'O Kilo contou'")).firstMatch
            .waitForExistence(timeout: 10))
        capture("record-done")
        for _ in 0..<3 where !app.buttons["Salvar"].isHittable { app.swipeUp(velocity: .slow) }
        capture("record-save")
        XCTAssertTrue(app.buttons["Salvar"].isHittable)
    }

    @MainActor func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
