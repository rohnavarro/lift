import XCTest

final class PhoneTests: XCTestCase {
    @MainActor func testWholeWorkout() {
        let app = launch("-scaleSample", "-workoutShowsList", "YES")
        XCTAssertTrue(any("Superiores A", in: app).waitForExistence(timeout: 30))
        tap(app.buttons["Treino"].firstMatch)
        // Left over when a previous attempt failed halfway.
        let running = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Continuar treino'")).firstMatch
        if running.exists {
            running.tap()
            discard(in: app)
        }
        capture("1-training")
        tap(app.buttons["today"])
        XCTAssertTrue(any("Passos", in: app).waitForExistence(timeout: 10))
        capture("1-training-day")
        tap(app.buttons["today"])
        XCTAssertTrue(any("Passos", in: app).waitForNonExistence(timeout: 10), "the same day again closes it")
        tap(app.buttons["week-grid"])
        XCTAssertTrue(app.descendants(matching: .any)["consistency"].firstMatch.waitForExistence(timeout: 10))
        capture("1-training-grid")
        tap(app.descendants(matching: .any)["consistency"].firstMatch)
        XCTAssertTrue(any("Músculos, últimas 4 semanas", in: app).waitForExistence(timeout: 10))
        capture("1-consistency")
        app.navigationBars.buttons.firstMatch.tap()
        tap(app.buttons["week-grid"])
        openRoutine(in: app)
        capture("1-routine")
        tap(app.buttons["Iniciar Superiores A"])
        XCTAssertTrue(app.staticTexts["60 × 10"].waitForExistence(timeout: 10))
        capture("2-active")

        // Last time it was 10 reps of 60 kg, and the routine asks for the same.
        XCTAssertTrue(app.staticTexts["60 × 10"].waitForExistence(timeout: 10))
        let weight = app.textFields["Peso em kg, série 1"].firstMatch
        tap(weight)
        weight.typeText("62,5")
        XCTAssertLessThanOrEqual(weight.frame.maxY, app.keyboards.firstMatch.frame.minY, "the keyboard does not cover the set")
        capture("2-typing")
        tap(app.buttons["Série 1 feita"].firstMatch)
        XCTAssertTrue(app.staticTexts["625 kg"].waitForExistence(timeout: 10), "the new weight counts right away")
        XCTAssertTrue(app.staticTexts["1 de 2"].exists)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "checking a set closes the keyboard")
        // 62.5 kg was done 8 times before, never 10.
        XCTAssertTrue(any("Recorde", in: app).waitForExistence(timeout: 10), "the record shows on its set")
        XCTAssertTrue(app.buttons["Mais 30 segundos"].waitForExistence(timeout: 10))
        capture("3-resting")
        app.buttons["Pular descanso"].tap()
        XCTAssertTrue(app.buttons["Pular descanso"].waitForNonExistence(timeout: 10))

        tap(app.buttons["Adicionar série"].firstMatch)
        let added = app.textFields["Peso em kg, série 2"].firstMatch
        XCTAssertTrue(added.waitForExistence(timeout: 10))
        // A load typed once reaches the next set.
        tap(weight)
        weight.typeText("65")
        XCTAssertEqual(added.value as? String, "65")
        app.staticTexts["Supino reto (barra)"].firstMatch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10))
        added.swipeLeft()
        capture("4-swiped")
        tap(app.buttons["Remover série 2"].firstMatch)
        XCTAssertTrue(added.waitForNonExistence(timeout: 10))
        tap(app.buttons["Adicionar exercício"])
        pick("Rosca direta", in: app)
        XCTAssertTrue(app.staticTexts["1 de 3"].waitForExistence(timeout: 10))
        capture("4-added")

        tap(app.buttons["Concluir"])
        XCTAssertTrue(app.staticTexts["2 séries não feitas vão ficar de fora."].waitForExistence(timeout: 10))
        capture("5-finish")
        tap(app.buttons["Salvar treino"])
        XCTAssertTrue(app.buttons["Pronto"].waitForExistence(timeout: 10))
        XCTAssertTrue(any("1RM estimado", in: app).exists)
        capture("5-summary")
        // The poster is drawn after the summary; the whole of it, then the picture alone.
        let share = app.buttons["Mandar pros amigos"]
        XCTAssertTrue(share.waitForExistence(timeout: 20))
        for _ in 0..<3 where !share.isHittable { app.swipeUp(velocity: .slow) }
        capture("poster")
        let poster = XCTAttachment(screenshot: app.images["poster"].screenshot())
        poster.name = "poster-picture"
        poster.lifetime = .keepAlways
        add(poster)
        tap(app.buttons["Pronto"])

        // Waits for Training to be back.
        XCTAssertTrue(app.buttons["Adicionar"].firstMatch.waitForExistence(timeout: 10))
        tap(app.buttons["Histórico"].firstMatch)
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

        // Meals: the goal from its settings, some food and water, then the body. A swipe from the edge goes back.
        tap(app.buttons["Refeições"].firstMatch)
        tap(app.buttons["Ajustes das refeições"])
        tap(any("Meta diária", in: app))
        XCTAssertTrue(app.buttons["Salvar"].waitForExistence(timeout: 10))
        capture("meals-goal")
        tap(app.buttons["Salvar"])
        XCTAssertTrue(app.buttons["Salvar"].waitForNonExistence(timeout: 10))
        capture("meals-settings")
        tap(app.buttons["Pronto"].firstMatch)
        tap(app.buttons["Adicionar alimento em Almoço"])
        let search = app.textFields["Buscar alimentos"]
        tap(search)
        search.typeText("Arroz")
        let rice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Arroz'")).firstMatch
        XCTAssertTrue(rice.waitForExistence(timeout: 10))
        capture("meals-search")
        tap(rice)
        XCTAssertTrue(app.buttons["Cancelar"].waitForExistence(timeout: 10))
        capture("meals-amount")
        tap(app.buttons["Cancelar"])
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Adicionar Arroz'")).firstMatch)
        tap(app.buttons["Pronto"].firstMatch)
        // Both drops are already full when a previous attempt got this far.
        let drop = app.buttons["Somar uma garrafa"].firstMatch
        if drop.waitForExistence(timeout: 5) { drop.tap() }
        XCTAssertTrue(app.buttons["Tirar uma garrafa"].firstMatch.waitForExistence(timeout: 10))
        capture("meals")
        tap(app.buttons["macro-protein"])
        XCTAssertTrue(app.staticTexts["De onde veio"].waitForExistence(timeout: 10))
        capture("meals-protein")
        tap(app.buttons["macro-protein"])
        XCTAssertTrue(app.staticTexts["De onde veio"].waitForNonExistence(timeout: 10))
        tap(app.buttons["meals-day"])
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 10))
        capture("meals-day")
        tap(app.buttons["Pronto"].firstMatch)
        tap(app.buttons["Ajustes das refeições"])
        tap(any("Corpo e balança", in: app))
        let findScale = app.buttons["Procurar outra balança"]
        XCTAssertTrue(any("Últimos 30 dias", in: app).waitForExistence(timeout: 10))
        capture("7-body")
        // The scale is at the bottom of a lazy list.
        for _ in 0..<4 where !findScale.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(findScale.waitForExistence(timeout: 10))
        capture("7-body-scale")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(findScale.waitForNonExistence(timeout: 10), "a swipe from the edge goes back")
    }

    /// The workout in the Dynamic Island, from the Home Screen.
    @MainActor func testLiveActivity() {
        let app = launch()
        let running = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Continuar treino'")).firstMatch
        tap(app.buttons["Treino"].firstMatch)
        if running.exists {
            running.tap()
            discard(in: app)
        }
        openRoutine(in: app)
        tap(app.buttons["Iniciar Superiores A"])
        XCTAssertTrue(app.staticTexts["Supino reto (barra)"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        _ = springboard.wait(for: .runningForeground, timeout: 10)
        // The simulator takes about 10 seconds to draw the first activity.
        sleep(15)
        capture("island-compact")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.5)
        sleep(1)
        capture("island-expanded")
        // Not asserted: whether springboard shows the island's buttons to a test depends on the simulator.
        // In the simulator's language, not the app's.
        let done = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Série feita", "Set done"])).firstMatch
        if done.waitForExistence(timeout: 3) {
            done.tap()
            // As slow to redraw as to draw.
            sleep(12)
            capture("island-resting")
        }
        app.activate()
        sleep(2)
        capture("island-app")
        discard(in: app)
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
    /// The workouts come from UITests/Seed/recordings.
    @MainActor func testShowsHowAnExerciseIsGoing() {
        let app = launch()
        tap(app.buttons["Treino"].firstMatch)
        tap(app.buttons["Histórico"].firstMatch)
        tap(app.buttons["Exercícios"].firstMatch)
        XCTAssertTrue(any("Sem avanço há 3 treinos", in: app).waitForExistence(timeout: 10))
        capture("progress-1-list")
        tap(any("Supino reto (barra)", in: app))
        XCTAssertTrue(any("Sua melhor série foi de", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(any("Subindo", in: app).exists)
        capture("progress-2-up")
        // The same exercise in 3D: what goes wrong, and the right way from the same place.
        let mistake = app.buttons["Cotovelos abrem"].firstMatch
        XCTAssertTrue(mistake.waitForExistence(timeout: 10))
        mistake.tap()
        XCTAssertTrue(app.buttons["Ver o jeito certo"].firstMatch.waitForExistence(timeout: 5))
        capture("progress-2b-mistake")
        app.buttons["Ver o jeito certo"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Ver o erro"].firstMatch.waitForExistence(timeout: 5))
        app.swipeUp()
        capture("progress-3-days")
        app.navigationBars.buttons.firstMatch.tap()

        // Saved without a load: it can still be put in.
        tap(any("Remada baixa", in: app))
        let load = app.buttons["Pôr a carga"].firstMatch
        XCTAssertTrue(load.waitForExistence(timeout: 10))
        for _ in 0..<4 where !load.isHittable { app.swipeUp(velocity: .slow) }
        load.tap()
        let field = app.alerts.textFields.firstMatch
        tap(field)
        field.typeText("40")
        capture("progress-4-load")
        tap(app.alerts.buttons["Salvar"])
        XCTAssertTrue(any("40 × 12  ·  40 × 11  ·  40 × 10", in: app).waitForExistence(timeout: 10), "the next sets take it too")
        capture("progress-5-loaded")
    }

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
        tap(app.buttons["Supino reto (barra)"].firstMatch)
        XCTAssertTrue(app.staticTexts["Supino reto (barra)"].waitForExistence(timeout: 10))
        capture("focus-3-back")
        tap(app.buttons["Todos os exercícios"])
        capture("focus-4-list")
        discard(in: app)
    }

    @MainActor func testEditsRoutinesAndShowsSettings() {
        let app = launch()
        tap(app.buttons["Treino"].firstMatch)
        tap(app.buttons["Adicionar"].firstMatch)
        tap(app.buttons["Nova rotina"])
        let name = app.textFields["Nome da rotina"]
        tap(name)
        name.typeText("Braços")
        tap(app.buttons["Adicionar exercício"])
        pick("Rosca direta", in: app)
        XCTAssertTrue(app.textFields["Reps, série 1"].waitForExistence(timeout: 10))
        tap(app.buttons["Opções da série 1"].firstMatch)
        tap(app.buttons["Aquecimento"].firstMatch)
        XCTAssertTrue(app.staticTexts["Descanso de 1:30, 1:00 no aquecimento"].waitForExistence(timeout: 10))
        capture("8-routine")
        tap(app.buttons["Salvar"])
        XCTAssertTrue(any("Braços", in: app).waitForExistence(timeout: 10))

        openSettingsSheet(in: app)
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
        let app = launch("-scaleSample")
        XCTAssertTrue(app.buttons["kilo-word"].waitForExistence(timeout: 30))
        capture("home")
        tap(app.buttons["kilo-word"])
        // Without a key or a server, Kilo's own button opens its settings; a key can be left over from a failed attempt.
        let open = app.buttons["Abrir Ajustes"]
        if open.waitForExistence(timeout: 5) {
            capture("10-coach-not-connected")
            open.tap()
        } else {
            back(in: app)
            tap(app.buttons["Ajustes"].firstMatch)
            openSettings("kilo", in: app)
        }
        saveClaudeKey(in: app)
        capture("11-claude-key-saved")
        // The row says how things stand on the way back.
        tap(app.buttons["Remover chave"].firstMatch)
        back(in: app)
        XCTAssertTrue(app.buttons["settings-kilo"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["settings-kilo"].label.contains("Não conectado"))
        openSettings("kilo", in: app)
        saveClaudeKey(in: app)
        back(in: app)
        XCTAssertTrue(app.buttons["settings-kilo"].label.contains("Conectado"))
        capture("11-settings-connected")
        tap(app.buttons["Pronto"].firstMatch)
        // Back on Home when the settings were opened from there.
        if app.buttons["kilo-word"].waitForExistence(timeout: 3), app.buttons["kilo-word"].isHittable { app.buttons["kilo-word"].tap() }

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
        for _ in 0..<15 where !any("Reunião que atrasa de novo", in: app).exists { app.swipeDown() }
        XCTAssertTrue(any("Reunião que atrasa de novo", in: app).waitForExistence(timeout: 10))
        capture("15-coach-report-read-back")

        // The first time, on an afternoon still at home.
        app.terminate()
        let fresh = launch("-emptyChat", "-heat", "hot")
        XCTAssertTrue(fresh.buttons["kilo-word"].waitForExistence(timeout: 30))
        capture("home-hot")
        tap(fresh.buttons["kilo-word"])
        XCTAssertTrue(any("Oi! Eu sou o Kilo", in: fresh).waitForExistence(timeout: 10))
        capture("chat-empty")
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
        // The strip takes its own space: the gear on Home stays in reach while locked.
        tap(app.buttons["Início"].firstMatch)
        XCTAssertTrue(app.buttons["Ajustes"].firstMatch.isHittable)
        capture("home-locked")
        openSettingsSheet(in: app)
        XCTAssertTrue(app.buttons["settings-places"].waitForExistence(timeout: 10))
        tap(app.buttons["Pronto"].firstMatch)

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

        openSettingsSheet(in: app)
        openSettings("wake", in: app)
        XCTAssertTrue(app.buttons["Apps abertos de manhã"].waitForExistence(timeout: 10))
        XCTAssertTrue(any("Próximo alarme", in: app).exists)
        capture("wake-5-settings")
        let proof = app.switches["Provar que levantei"]
        for _ in 0..<3 where !proof.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(proof.waitForExistence(timeout: 10))
        capture("wake-6-toggles")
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

    /// The test period on a penalty day: no report takes the screen, the oath and the strip only say what would lock,
    /// and yesterday's report opens from the strip and can be closed.
    @MainActor func testTestPeriodOnlyWarns() {
        let app = launch("-demoWake", "-demoPenalty", "-demoTest")
        XCTAssertTrue(app.staticTexts["Juramento da manhã"].waitForExistence(timeout: 20))
        XCTAssertTrue(any("nada bloqueia de verdade", in: app).exists)
        capture("test-1-oath")
        XCTAssertTrue(app.staticTexts["Teste: estaria bloqueado até o relatório de ontem"].waitForExistence(timeout: 90))
        capture("test-2-strip")
        tap(app.buttons["Escrever relatório"])
        XCTAssertTrue(app.staticTexts["A falta de ontem"].waitForExistence(timeout: 10))
        fill(app, [
            ("review-triggers", "Fiquei no celular até tarde vendo vídeos e perdi a hora de dormir."),
            ("review-what", "Acordei cansado depois do alarme, adiei a saída várias vezes e o dia passou em casa."),
            ("review-plan", "Celular fora do quarto às 23h e mochila pronta na porta para sair às 9h amanhã."),
        ])
        tap(app.buttons["Enviar"])
        tap(app.buttons["Continuar"])
        XCTAssertTrue(app.staticTexts["Teste: dia de punição, estaria bloqueado até a academia"].waitForExistence(timeout: 40))
        capture("test-3-penalty")
    }

    /// The preview of the seeded routine, which starts it.
    @MainActor private func openRoutine(in app: XCUIApplication) {
        let row = app.descendants(matching: .any)["routine-Superiores A"].firstMatch
        for _ in 0..<3 where !row.isHittable { app.swipeUp(velocity: .slow) }
        tap(row)
    }

    /// The back button on top: a sheet over the chat leaves the chat's own one behind it.
    @MainActor private func back(in app: XCUIApplication) {
        let buttons = app.navigationBars.buttons.matching(identifier: "BackButton")
        XCTAssertTrue(buttons.firstMatch.waitForExistence(timeout: 20))
        tap(buttons.element(boundBy: buttons.count - 1))
    }

    /// The gear is on Home.
    @MainActor private func openSettingsSheet(in app: XCUIApplication) {
        tap(app.buttons["Início"].firstMatch)
        tap(app.buttons["Ajustes"].firstMatch)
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
    }

    /// A row that opens something is one button, labelled with all of its texts.
    @MainActor private func any(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// The list of exercises is lazy: rows below the fold don't exist until scrolled to.
    @MainActor private func pick(_ exercise: String, in app: XCUIApplication) {
        XCTAssertTrue(app.navigationBars["Exercícios"].waitForExistence(timeout: 10))
        let row = app.buttons[exercise].firstMatch
        for _ in 0..<5 where !row.exists || !row.isHittable { app.swipeUp(velocity: .slow) }
        tap(row)
    }

    @MainActor private func discard(in app: XCUIApplication) {
        // One exercise at a time has no room for it: it is at the end of the list.
        let list = app.buttons["Todos os exercícios"]
        if list.waitForExistence(timeout: 3) { list.tap() }
        // The pages of the exercises beside this one have theirs, off to the sides.
        let width = app.frame.width
        let all = app.buttons.matching(identifier: "Descartar treino").allElementsBoundByIndex
        let button = all.first { (0..<width).contains($0.frame.midX) } ?? app.buttons["Descartar treino"].firstMatch
        // XCTest calls a button behind the rest bar hittable, and its tap lands on the bar.
        let bar = app.buttons["Pular descanso"]
        for _ in 0..<5 where !button.isHittable || (bar.exists && button.frame.maxY > bar.frame.minY) { app.swipeUp() }
        tap(button)
        // The confirmation's button has the same name, and covers or disables the first one.
        XCTAssertTrue(app.staticTexts["Descartar este treino?"].waitForExistence(timeout: 10))
        let confirm = app.buttons.matching(identifier: "Descartar treino").allElementsBoundByIndex.last(where: \.isHittable)
        XCTAssertNotNil(confirm)
        confirm?.tap()
    }

    @MainActor func testRecordingShowsTheMovement() {
        let app = launch("-demoMotion")
        openSettingsSheet(in: app)
        openSettings("counting", in: app)
        tap(app.buttons["Gravações"].firstMatch)
        tap(app.buttons["Usar iPhone como sensor"].firstMatch)
        tap(app.buttons["Continuar"].firstMatch)
        tap(app.buttons["Iniciar"])
        record(in: app)
    }

    @MainActor func testShowsTheCommitment() {
        let app = launch("-commitmentSample")
        tap(app.buttons["Treino"].firstMatch)
        // What today is depends on the day the test runs.
        let line = NSPredicate(format: "label IN %@", ["Hoje é obrigatório", "Hoje é descanso", "Hoje é dia de treino", "Feito hoje", "Férias"])
        tap(app.buttons["today"])
        XCTAssertTrue(app.staticTexts.matching(line).firstMatch.waitForExistence(timeout: 20))
        capture("commitment-training")
        openSettingsSheet(in: app)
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
        let app = launch("-demoSleep", "-scaleSample")
        XCTAssertTrue(app.descendants(matching: .any)["kilo-word"].firstMatch.waitForExistence(timeout: 30))
        capture("home-sleep")
        tap(app.buttons["Sono"].firstMatch)
        let stages = app.descendants(matching: .any)["stages"].firstMatch
        XCTAssertTrue(stages.waitForExistence(timeout: 20))
        capture("sleep-1")
        // The finger held on the stages chart. The test blocks while it is down, so the picture is taken from a task meanwhile.
        let chart = stages.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            self.capture("sleep-scrub")
        }
        chart.press(forDuration: 0.3, thenDragTo: chart.withOffset(CGVector(dx: 130, dy: 0)), withVelocity: .slow, thenHoldForDuration: 5)
        app.swipeUp()
        capture("sleep-2")
        for (row, content, name) in [
            ("Seu corpo à noite", "Batimentos", "sleep-body"),
            ("Últimas duas semanas", "Sono e treino", "sleep-weeks"),
            ("Esta noite", "Despertares", "sleep-night"),
        ] {
            tap(any(row, in: app))
            XCTAssertTrue(any(content, in: app).waitForExistence(timeout: 10))
            capture(name)
            app.navigationBars.buttons.firstMatch.tap()
        }
        tap(app.buttons["Despertar"].firstMatch)
        XCTAssertTrue(app.navigationBars["Despertar"].waitForExistence(timeout: 10))
        capture("sleep-wake")
    }

    @MainActor func testSleepWithoutNightsInvitesToSleepWithTheWatch() {
        let app = launch()
        tap(app.buttons["Sono"].firstMatch)
        XCTAssertTrue(app.staticTexts["Durma com o Apple Watch"].waitForExistence(timeout: 20))
        capture("sleep-empty")
    }
}
