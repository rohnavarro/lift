import XCTest

final class PhoneTests: XCTestCase {
    @MainActor func testWholeWorkout() {
        let app = launch("-scaleSample", "-workoutShowsList", "YES")
        XCTAssertTrue(any("Superiores A", in: app).waitForExistence(timeout: 30))
        // Left over when a previous attempt failed halfway.
        let running = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Continuar treino'")).firstMatch
        if running.exists {
            running.tap()
            discard(in: app)
        }
        capture("1-training")
        tap(app.descendants(matching: .any)["consistency"].firstMatch)
        XCTAssertTrue(any("Músculos, últimas 4 semanas", in: app).waitForExistence(timeout: 10))
        capture("1-consistency")
        app.navigationBars.buttons.firstMatch.tap()
        openRoutine(in: app)
        capture("1-routine")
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
        // 62.5 kg was done 8 times before, never 10.
        XCTAssertTrue(app.buttons["Pronto"].waitForExistence(timeout: 10))
        XCTAssertTrue(any("1RM estimado", in: app).exists)
        capture("5-summary")
        tap(app.buttons["Pronto"])

        // History is a row at the bottom of Training.
        let history = app.buttons["Histórico"].firstMatch
        XCTAssertTrue(app.buttons["Ajustes"].firstMatch.waitForExistence(timeout: 10))
        for _ in 0..<3 where !history.isHittable { app.swipeUp(velocity: .slow) }
        tap(history)
        let saved = any("1 × Supino reto (barra)", in: app)
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        capture("6-history")
        tap(saved)
        XCTAssertTrue(app.buttons["Enviar ao Hevy"].waitForExistence(timeout: 10))
        capture("7-detail")

        // An earlier one, measured by the watch.
        app.navigationBars.buttons.firstMatch.tap()
        tap(any("2 × Supino reto (barra)", in: app))
        XCTAssertTrue(app.staticTexts["A rep 4 foi só 55%"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["A rep 7 voltou só 53%"].exists)
        XCTAssertTrue(app.buttons["Exportar gravações"].exists)
        capture("7-quality")

        // The body: weight, its trend and the scale, from the top of Meals. A swipe from the edge goes back.
        tap(app.buttons["Refeições"].firstMatch)
        tap(any("Corpo", in: app))
        let findScale = app.buttons["Procurar outra balança"]
        XCTAssertTrue(findScale.waitForExistence(timeout: 10))
        XCTAssertTrue(any("Últimos 30 dias", in: app).exists)
        capture("7-body")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(findScale.waitForNonExistence(timeout: 10), "a swipe from the edge goes back")
    }

    /// The set is drawn in the workout while it is counted, here by the iPhone itself.
    @MainActor func testShowsTheSetWhileItIsCounted() {
        let app = launch("-demoMotion", "-workoutShowsList", "YES")
        let running = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Continuar treino'")).firstMatch
        tap(app.buttons["Treino"].firstMatch)
        if running.exists {
            running.tap()
            discard(in: app)
        }
        openRoutine(in: app)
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

    /// The workout as it opens: one exercise, and the last set of it moves on to the next.
    @MainActor func testOneExerciseAtATime() {
        let app = launch()
        let running = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Continuar treino'")).firstMatch
        tap(app.buttons["Treino"].firstMatch)
        if running.exists {
            running.tap()
        } else {
            openRoutine(in: app)
            tap(app.buttons["Iniciar Superiores A"])
        }
        // Left in the list when a previous attempt failed halfway.
        let single = app.buttons["Um exercício por vez"]
        if single.waitForExistence(timeout: 5) { single.tap() }
        XCTAssertTrue(app.staticTexts["Supino reto (barra)"].waitForExistence(timeout: 10))
        capture("focus-1")
        tap(app.buttons["Série 1 feita"].firstMatch)
        XCTAssertTrue(app.buttons["Contar aqui"].waitForExistence(timeout: 10), "the next exercise comes by itself")
        capture("focus-2")
        tap(app.buttons["Exercício anterior"])
        XCTAssertTrue(app.staticTexts["Supino reto (barra)"].waitForExistence(timeout: 10))
        capture("focus-3-back")
        tap(app.buttons["Todos os exercícios"])
        capture("focus-4-list")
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
        XCTAssertTrue(any("Braços", in: app).waitForExistence(timeout: 10))

        tap(app.buttons["Ajustes"].firstMatch)
        XCTAssertTrue(app.buttons["settings-places"].waitForExistence(timeout: 10))
        capture("9-settings")
        openSettings("hevy", in: app)
        XCTAssertTrue(app.secureTextFields["Chave de API"].waitForExistence(timeout: 10))
        capture("9-settings-hevy")
        tap(app.navigationBars.buttons["BackButton"])
        openSettings("kilo", in: app)
        let server = app.secureTextFields["Endereço do servidor"]
        // The list is lazy: rows below the fold don't exist until scrolled to.
        for _ in 0..<6 where !server.exists { app.swipeUp(velocity: .slow) }
        tap(server)
        server.typeText("http://example.com/x")
        tap(app.buttons["Conectar"])
        XCTAssertTrue(any("Este endereço não funciona", in: app).waitForExistence(timeout: 10))
        capture("9-settings-kilo")
        tap(app.navigationBars.buttons["BackButton"])
        openSettings("counting", in: app)
        capture("9-settings-counting")
        tap(app.buttons["Gravações"].firstMatch)
        XCTAssertTrue(any("8 reps", in: app).waitForExistence(timeout: 10))
    }

    /// Without a network: the chat comes from UITests/Seed/coach.json and nothing is sent to Claude.
    @MainActor func testCoachChatOathAndKey() {
        let app = launch()
        tap(app.buttons["Kilo"].firstMatch)
        XCTAssertTrue(app.buttons["Ajustes"].firstMatch.waitForExistence(timeout: 10), "the gear is on Kilo's tab too")
        // Without a key or a server, Kilo's own button opens its settings; a key can be left over from a failed attempt.
        let open = app.buttons["Abrir Ajustes"]
        if open.waitForExistence(timeout: 5) {
            capture("10-coach-not-connected")
            open.tap()
        } else {
            tap(app.buttons["Ajustes"].firstMatch)
            openSettings("kilo", in: app)
        }
        saveClaudeKey(in: app)
        capture("11-claude-key-saved")
        // The row says how things stand on the way back.
        tap(app.buttons["Remover chave"].firstMatch)
        tap(app.navigationBars.buttons["BackButton"])
        XCTAssertTrue(app.buttons["settings-kilo"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["settings-kilo"].label.contains("Não conectado"))
        openSettings("kilo", in: app)
        saveClaudeKey(in: app)
        tap(app.navigationBars.buttons["BackButton"])
        XCTAssertTrue(app.buttons["settings-kilo"].label.contains("Conectado"))
        capture("11-settings-connected")
        tap(app.buttons["Pronto"].firstMatch)

        // The seeded chat ends with Kilo proposing a plan: a card that changes nothing until Confirm.
        XCTAssertTrue(any("Nova rotina de treino", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Confirmar"].exists)
        XCTAssertTrue(app.buttons["Agora não"].exists)
        capture("12-coach-proposal")
        let saveOath = app.buttons["Salvar como meu juramento"]
        for _ in 0..<5 where !saveOath.isHittable { app.swipeDown(velocity: .slow) }
        XCTAssertTrue(any("Hoje eu vou.", in: app).waitForExistence(timeout: 10))
        capture("12-coach-chat")
        tap(saveOath)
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
        // The way out of the lock is on the oath itself.
        XCTAssertTrue(app.buttons["Não vou hoje"].exists)
        sleep(8)
        capture("wake-1-oath")
        // The oath closes itself once read to the end, about 20 s; the lock strip is under it.
        XCTAssertTrue(app.staticTexts["Bloqueado até você sair de casa"].waitForExistence(timeout: 90))
        let notGoing = app.buttons["Não vou hoje"]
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
        openSettings("wake", in: app)
        XCTAssertTrue(app.buttons["Apps abertos de manhã"].waitForExistence(timeout: 10))
        XCTAssertTrue(any("Próximo alarme", in: app).exists)
        capture("wake-5-settings")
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
        XCTAssertTrue(app.staticTexts["Bloqueado até você chegar na academia"].waitForExistence(timeout: 90))
        let notGoing = app.buttons["Não vou hoje"]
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

    /// The largest text size: the way out of the oath stays on screen, and the dense screens are captured.
    /// Named to run last, since it leaves a food goal behind.
    @MainActor func testZLargestText() {
        let app = launch("-demoWake", "-demoPenalty", "-workoutShowsList", "YES",
                         "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL")
        XCTAssertTrue(app.staticTexts["A falta de ontem"].waitForExistence(timeout: 20))
        capture("large-1-report")
        fill(app, [
            ("review-triggers", "Fiquei no celular até tarde vendo vídeos e perdi a hora de dormir."),
            ("review-what", "Acordei cansado depois do alarme, adiei a saída várias vezes e o dia passou em casa."),
            ("review-plan", "Celular fora do quarto às 23h e mochila pronta na porta para sair às 9h amanhã."),
        ])
        tap(app.buttons["Enviar"])
        tap(app.buttons["Continuar"])

        XCTAssertTrue(any("Dia de punição", in: app).waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Não vou hoje"].isHittable)
        capture("large-2-oath")
        sleep(10)
        capture("large-3-oath-following")
        XCTAssertTrue(app.progressIndicators["Progresso do juramento"].isHittable, "the words run below the screen")
        XCTAssertTrue(app.buttons["Não vou hoje"].isHittable)
        XCTAssertTrue(app.staticTexts["Bloqueado até você chegar na academia"].waitForExistence(timeout: 90))

        tap(app.buttons["Refeições"].firstMatch)
        tap(any("Defina uma meta diária", in: app))
        tap(app.buttons["Salvar"])
        XCTAssertTrue(app.buttons["Salvar"].waitForNonExistence(timeout: 10))
        capture("large-4-rings")

        tap(app.buttons["Treino"].firstMatch)
        let row = app.descendants(matching: .any)["routine-Superiores A"].firstMatch
        for _ in 0..<8 where !row.isHittable { app.swipeUp(velocity: .slow) }
        tap(row)
        capture("large-5-routine")
        tap(app.buttons["Iniciar Superiores A"])
        XCTAssertTrue(app.textFields["Peso em kg, série 1"].firstMatch.waitForExistence(timeout: 10))
        capture("large-6-workout")
        app.swipeUp(velocity: .slow)
        capture("large-7-sets")
        discard(in: app)

        let history = app.buttons["Histórico"].firstMatch
        for _ in 0..<8 where !history.isHittable { app.swipeUp(velocity: .slow) }
        tap(history)
        capture("large-8-history")
    }

    /// The preview of the seeded routine, which starts it.
    @MainActor private func openRoutine(in app: XCUIApplication) {
        let row = app.descendants(matching: .any)["routine-Superiores A"].firstMatch
        for _ in 0..<3 where !row.isHittable { app.swipeUp(velocity: .slow) }
        tap(row)
    }

    /// One of the rows of Settings.
    @MainActor private func openSettings(_ page: String, in app: XCUIApplication) {
        tap(app.buttons["settings-\(page)"])
    }

    @MainActor private func saveClaudeKey(in app: XCUIApplication) {
        let key = app.secureTextFields["claude-key"]
        if key.waitForExistence(timeout: 10) {
            tap(key)
            key.typeText("sk-ant-sem-rede")
            capture("10-claude-key")
            tap(app.buttons["claude-key-save"])
        }
        XCTAssertTrue(app.buttons["Remover chave"].firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor private func fill(_ app: XCUIApplication, _ answers: [(String, String)]) {
        for (field, text) in answers {
            tap(app.descendants(matching: .any)[field].firstMatch)
            app.typeText(text)
        }
        app.swipeDown(velocity: .slow)
        // With large text that swipe stays inside the focused field: drag from above it, down over the keyboard.
        if app.keyboards.firstMatch.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        }
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "the keyboard covers what comes next")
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
        openSettings("counting", in: app)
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
        XCTAssertTrue(app.buttons["settings-places"].waitForExistence(timeout: 10))
        capture("commitment-settings-list")
        openSettings("places", in: app)
        XCTAssertTrue(app.buttons["Marcar casa aqui"].waitForExistence(timeout: 10))
        capture("commitment-settings")
        tap(app.navigationBars.buttons["BackButton"])
        openSettings("trainingDays", in: app)
        XCTAssertTrue(app.navigationBars["Dias de treino"].waitForExistence(timeout: 10))
        capture("commitment-settings-training-days")
        tap(app.navigationBars.buttons["BackButton"])
        openSettings("vacations", in: app)
        XCTAssertTrue(app.buttons["Adicionar férias"].waitForExistence(timeout: 10))
        capture("commitment-settings-vacations")
        tap(app.buttons["Adicionar férias"])
        XCTAssertTrue(app.buttons["Cancelar"].waitForExistence(timeout: 10))
        capture("commitment-settings-vacation-editor")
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
