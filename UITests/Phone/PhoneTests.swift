import XCTest

final class PhoneTests: XCTestCase {
    @MainActor func testWholeWorkout() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Superiores A"].firstMatch.waitForExistence(timeout: 30))
        // Left over when a previous attempt failed halfway.
        let running = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Continuar treino'")).firstMatch
        if running.exists {
            running.tap()
            discard(in: app)
        }
        capture("1-training")
        tap(app.buttons["Iniciar Superiores A"])

        // Last time it was 10 reps of 60 kg, and the routine asks for the same.
        XCTAssertTrue(app.staticTexts["60 × 10"].waitForExistence(timeout: 10))
        let weight = app.textFields["Peso em kg, série 1"].firstMatch
        tap(weight)
        weight.typeText("62,5")
        capture("2-typing")
        tap(app.buttons["Série 1 feita"].firstMatch)
        XCTAssertTrue(app.staticTexts["625 kg"].waitForExistence(timeout: 10), "the new weight counts right away")
        XCTAssertTrue(app.staticTexts["1 de 2"].exists)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "checking a set closes the keyboard")
        capture("3-resting")

        tap(app.buttons["Adicionar série"].firstMatch)
        let added = app.textFields["Peso em kg, série 2"].firstMatch
        XCTAssertTrue(added.waitForExistence(timeout: 10))
        added.swipeLeft()
        capture("4-swiped")
        tap(app.buttons["Remover série 2"].firstMatch)
        XCTAssertTrue(added.waitForNonExistence(timeout: 10))
        tap(app.buttons["Adicionar exercício"])
        tap(app.buttons["Rosca direta"].firstMatch)
        XCTAssertTrue(app.staticTexts["1 de 3"].waitForExistence(timeout: 10))
        capture("4-added")

        tap(app.buttons["Concluir"])
        XCTAssertTrue(app.staticTexts["2 séries não feitas vão ficar de fora."].waitForExistence(timeout: 10))
        capture("5-finish")
        tap(app.buttons["Salvar treino"])
        tap(app.buttons["Histórico"].firstMatch)
        let saved = any("1 × Supino reto (barra)", in: app)
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        capture("6-history")
        saved.tap()
        XCTAssertTrue(app.buttons["Enviar ao Hevy"].waitForExistence(timeout: 10))
        capture("7-detail")

        // An earlier one, measured by the watch.
        app.navigationBars.buttons.firstMatch.tap()
        tap(any("2 × Supino reto (barra)", in: app))
        XCTAssertTrue(app.staticTexts["A rep 4 foi só 55%"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["A rep 7 voltou só 53%"].exists)
        XCTAssertTrue(app.buttons["Exportar gravações"].exists)
        capture("7-quality")
    }

    /// The set is drawn in the workout while it is counted, here by the iPhone itself.
    @MainActor func testShowsTheSetWhileItIsCounted() {
        let app = launch("-demoMotion")
        let running = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Continuar treino'")).firstMatch
        tap(app.staticTexts["Treino"].firstMatch)
        if running.exists {
            running.tap()
            discard(in: app)
        }
        tap(app.buttons["Iniciar Superiores A"])
        tap(app.buttons["Contar aqui"])
        let chart = NSPredicate(format: "label MATCHES %@", "Gráfico do movimento, ([4-9]|[1-9][0-9]) reps")
        XCTAssertTrue(app.descendants(matching: .any).matching(chart).firstMatch.waitForExistence(timeout: 60))
        capture("live")
        tap(app.buttons["Pronto"].firstMatch)
        XCTAssertTrue(app.staticTexts["1 de 2"].waitForExistence(timeout: 10))
        capture("live-done")
        discard(in: app)
    }

    @MainActor func testEditsRoutinesAndShowsSettings() {
        let app = launch()
        tap(app.buttons["Adicionar"].firstMatch)
        tap(app.buttons["Nova rotina"])
        let name = app.textFields["Nome da rotina"]
        tap(name)
        name.typeText("Braços")
        tap(app.buttons["Adicionar exercício"])
        tap(app.buttons["Rosca direta"].firstMatch)
        XCTAssertTrue(app.textFields["Reps, série 1"].waitForExistence(timeout: 10))
        tap(app.buttons["Opções da série 1"].firstMatch)
        tap(app.buttons["Aquecimento"].firstMatch)
        XCTAssertTrue(app.staticTexts["Descanso de 1:30, 1:00 no aquecimento"].waitForExistence(timeout: 10))
        capture("8-routine")
        tap(app.buttons["Salvar"])
        XCTAssertTrue(app.staticTexts["Braços"].waitForExistence(timeout: 10))

        tap(app.buttons["Ajustes"].firstMatch)
        XCTAssertTrue(app.secureTextFields["Chave de API"].waitForExistence(timeout: 10))
        let server = app.secureTextFields["Endereço do servidor"]
        // The list is lazy: rows below the fold don't exist until scrolled to.
        for _ in 0..<6 where !server.exists { app.swipeUp(velocity: .slow) }
        tap(server)
        server.typeText("http://example.com/x")
        tap(app.buttons["Conectar"])
        XCTAssertTrue(any("Este endereço não funciona", in: app).waitForExistence(timeout: 10))
        capture("9-settings")
        tap(app.buttons["Gravações"].firstMatch)
        XCTAssertTrue(any("8 reps", in: app).waitForExistence(timeout: 10))
    }

    /// Without a network: the chat comes from UITests/Seed/coach.json and nothing is sent to Claude.
    @MainActor func testCoachChatOathAndKey() {
        let app = launch()
        tap(app.buttons["Ajustes"].firstMatch)
        let key = app.secureTextFields["claude-key"]
        if key.waitForExistence(timeout: 10) {
            tap(key)
            key.typeText("sk-ant-sem-rede")
            capture("10-claude-key")
            tap(app.buttons["claude-key-save"])
        }
        XCTAssertTrue(app.buttons["Remover chave"].firstMatch.waitForExistence(timeout: 10))
        capture("11-claude-key-saved")
        tap(app.buttons["Pronto"])

        tap(app.buttons["Kilo"].firstMatch)
        XCTAssertTrue(any("Hoje eu vou.", in: app).waitForExistence(timeout: 10))
        capture("12-coach-chat")
        tap(app.buttons["Salvar como meu juramento"])
        XCTAssertTrue(any("Este é o seu juramento", in: app).waitForExistence(timeout: 10))
        capture("13-coach-oath-saved")

        tap(app.buttons["Juramento"].firstMatch)
        tap(app.buttons["Colar notas do ChatGPT"])
        let notes = app.textViews["oath-notes"]
        tap(notes)
        notes.typeText("1. Por que eu quero treinar: ter energia o dia todo.\n4. Desculpas que se repetem: cansaço, amanhã eu vou.")
        capture("14-coach-oath-notes")
        tap(app.buttons["Cancelar"])

        // At the top of the seeded chat: the 15h check-in and Kilo reading back a miss report.
        for _ in 0..<15 where !any("Escrevi o relatório da falta.", in: app).exists { app.swipeDown() }
        XCTAssertTrue(any("Escrevi o relatório da falta.", in: app).waitForExistence(timeout: 10))
        capture("15-coach-report-read-back")
    }

    /// The morning after a miss: the report Claude must accept (empty, refused, accepted), the oath, the lock,
    /// today's report that unlocks, and the settings. The demo's Claude refuses a plan with no time in it.
    @MainActor func testWakeReviewOathUnlockAndSettings() {
        let app = launch("-demoWake")
        XCTAssertTrue(app.staticTexts["A falta de ontem"].waitForExistence(timeout: 20))
        let send = app.buttons["Enviar"]
        XCTAssertFalse(send.isEnabled)
        XCTAssertTrue(app.staticTexts["Faltam 10 palavras"].firstMatch.exists)
        capture("justify-1-empty")
        fill(app, [
            ("review-triggers", "Fiquei no celular até tarde vendo vídeos e perdi a hora de dormir."),
            ("review-what", "Acordei cansado depois do alarme, adiei a saída várias vezes e o dia passou em casa."),
            ("review-plan", "Deixar o celular carregando fora do quarto e a mochila pronta na porta antes de dormir."),
        ])
        tap(send)
        XCTAssertTrue(app.staticTexts["Ainda não: falta um plano que dê para conferir."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Diga o horário e o que vai deixar pronto."].exists)
        capture("justify-2-refused")
        // The text stays: only the time is added.
        let plan = app.descendants(matching: .any)["review-plan"].firstMatch
        tap(plan)
        plan.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.9)).tap()
        app.typeText(" Deitar às 23h e sair às 9h.")
        app.swipeDown(velocity: .slow)
        tap(send)
        XCTAssertTrue(any("Aceito", in: app).waitForExistence(timeout: 10))
        capture("justify-3-accepted")
        tap(app.buttons["Continuar"])

        XCTAssertTrue(app.staticTexts["Juramento da manhã"].waitForExistence(timeout: 20))
        XCTAssertTrue(any("Seu plano: Deixar o celular", in: app).exists)
        XCTAssertTrue(any("A câmera vê você lendo", in: app).exists)
        sleep(8)
        capture("wake-1-oath")
        // The oath closes itself once read to the end, about 20 s.
        let notGoing = app.buttons["Não vou hoje"]
        XCTAssertTrue(notGoing.waitForExistence(timeout: 90))
        XCTAssertTrue(app.staticTexts["Bloqueado até você sair de casa"].exists)
        capture("wake-2-locked")

        tap(notGoing)
        XCTAssertTrue(app.staticTexts["Não vai hoje?"].waitForExistence(timeout: 10))
        fill(app, [
            ("review-triggers", "Febre de trinta e nove graus desde a madrugada e dor no corpo inteiro."),
            ("review-what", "Tomei remédio, liguei para o médico e ele mandou ficar de repouso hoje."),
            ("review-plan", "Consulta às 10h; amanhã às 9h saio para caminhar se a febre tiver passado."),
        ])
        tap(send)
        XCTAssertTrue(any("Aceito", in: app).waitForExistence(timeout: 10))
        capture("justify-4-unlocked")
        tap(app.buttons["Fechar"])
        XCTAssertTrue(notGoing.waitForNonExistence(timeout: 40))

        tap(app.buttons["Ajustes"].firstMatch)
        let next = any("Próximo alarme", in: app)
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        capture("wake-5-settings")
        XCTAssertTrue(app.buttons["Apps abertos de manhã"].exists)
    }

    /// A penalty day after two misses in a row: the oath says why, only the gym unlocks,
    /// and an accepted report waits 60 minutes.
    @MainActor func testPenaltyDay() {
        let app = launch("-demoWake", "-demoPenalty")
        XCTAssertTrue(app.staticTexts["A falta de ontem"].waitForExistence(timeout: 20))
        fill(app, [
            ("review-triggers", "Fiquei no celular até tarde vendo vídeos e perdi a hora de dormir."),
            ("review-what", "Acordei cansado depois do alarme, adiei a saída várias vezes e o dia passou em casa."),
            ("review-plan", "Celular fora do quarto às 23h e mochila pronta na porta para sair às 9h amanhã."),
        ])
        tap(app.buttons["Enviar"])
        tap(app.buttons["Continuar"])

        XCTAssertTrue(any("Dia de punição", in: app).waitForExistence(timeout: 20))
        XCTAssertTrue(any("Duas faltas seguidas.", in: app).exists)
        sleep(8)
        capture("penalty-1-oath")
        let notGoing = app.buttons["Não vou hoje"]
        XCTAssertTrue(notGoing.waitForExistence(timeout: 90))
        XCTAssertTrue(app.staticTexts["Bloqueado até você chegar na academia"].exists)
        capture("penalty-2-locked")

        tap(notGoing)
        fill(app, [
            ("review-triggers", "Febre de trinta e nove graus desde a madrugada e dor no corpo inteiro."),
            ("review-what", "Tomei remédio, liguei para o médico e ele mandou ficar de repouso hoje."),
            ("review-plan", "Consulta às 10h; amanhã às 9h saio para caminhar se a febre tiver passado."),
        ])
        tap(app.buttons["Enviar"])
        XCTAssertTrue(any("os apps liberam 60 minutos depois", in: app).waitForExistence(timeout: 10))
        capture("penalty-3-wait")
    }

    @MainActor private func fill(_ app: XCUIApplication, _ answers: [(String, String)]) {
        for (field, text) in answers {
            tap(app.descendants(matching: .any)[field].firstMatch)
            app.typeText(text)
        }
        app.swipeDown(velocity: .slow)
    }

    /// A row that opens something is one button, labelled with all of its texts.
    @MainActor private func any(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor private func discard(in app: XCUIApplication) {
        let button = app.buttons["Descartar treino"]
        for _ in 0..<5 where !button.isHittable { app.swipeUp() }
        tap(button)
        tap(app.buttons.matching(identifier: "Descartar treino").element(boundBy: app.buttons.matching(identifier: "Descartar treino").count - 1))
    }

    @MainActor func testRecordingShowsTheMovement() {
        let app = launch("-demoMotion")
        tap(app.buttons["Ajustes"].firstMatch)
        // Rows below the fold of a Form don't exist until they are scrolled to.
        XCTAssertTrue(app.buttons["Pronto"].waitForExistence(timeout: 10))
        for _ in 0..<5 where !app.buttons["Gravações"].exists { app.swipeUp() }
        tap(app.buttons["Gravações"].firstMatch)
        tap(app.buttons["Usar iPhone como sensor"].firstMatch)
        tap(app.buttons["Continuar"].firstMatch)
        tap(app.buttons["Iniciar"])
        record(in: app)
    }

    @MainActor func testShowsTheCommitment() {
        let app = launch("-commitmentSample")
        // What today is depends on the day the test runs.
        let line = NSPredicate(format: "label IN %@", ["Hoje é obrigatório", "Hoje é descanso", "Hoje é dia de treino", "Feito hoje", "Férias"])
        XCTAssertTrue(app.staticTexts.matching(line).firstMatch.waitForExistence(timeout: 20))
        capture("commitment-training")
        tap(app.buttons["Ajustes"].firstMatch)
        let home = app.buttons["Marcar casa aqui"]
        for _ in 0..<6 where !home.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(home.isHittable)
        // Up to the widget preview, below the buttons.
        let footer = app.staticTexts["Sair de casa já conta o dia. A localização fica só neste iPhone."]
        for _ in 0..<4 where !footer.isHittable { app.swipeUp(velocity: .slow) }
        capture("commitment-settings")
    }

    @MainActor func testShowsTheSleep() {
        let app = launch("-demoSleep")
        tap(app.buttons["Sono"].firstMatch)
        XCTAssertTrue(app.staticTexts["Fases"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Seu corpo à noite"].exists)
        XCTAssertTrue(app.staticTexts["Prontidão do dia"].exists)
        capture("sleep-1")
        for _ in 0..<3 { app.swipeUp(velocity: .slow) }
        capture("sleep-2")
        for _ in 0..<3 { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(app.staticTexts["Sono e treino"].waitForExistence(timeout: 5))
        capture("sleep-3")
    }

    @MainActor func testSleepWithoutNightsInvitesToSleepWithTheWatch() {
        let app = launch()
        tap(app.buttons["Sono"].firstMatch)
        XCTAssertTrue(app.staticTexts["Durma com o Apple Watch"].waitForExistence(timeout: 20))
        capture("sleep-empty")
    }
}
