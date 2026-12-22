# Treino e contagem de repetições

> Parte da [documentação do app](README.md). Estado do código: branch `next` (2026-12-21). Os números de linha mudam com o tempo; procure pelo nome da função.

O Kilo não tenta adivinhar o exercício. Ele **segue a rotina**: só precisa descobrir quando a série começa, quando termina e quantas repetições teve.

```mermaid
flowchart LR
    R[Rotina<br/>criada no app, Hevy ou JSON] --> I[iPhone: treino ativo<br/>tabela de séries]
    I -- "plano + séries restantes" --> W[Relógio: conta as reps<br/>sensores a 100 Hz]
    W -- "SetResult (reps, curva)" --> I
    P[iPhone como sensor<br/>pernas / máquina] -- reps --> I
    I --> F[Finalizar]
    F --> H[(Histórico<br/>JSON no iPhone)]
    F -. opcional .-> HV[Hevy]
    W --> AH[Apple Saúde<br/>treino + batimentos]
    F -. sem sessão no relógio .-> AH
    H -. cópia .-> S[(Servidor próprio)]
```

## Funcionalidades

### Rotinas
- **Aba Treino:** a rotina de hoje é um cartão com **Iniciar**, que começa o treino direto; as outras aparecem embaixo, só pelo nome. Com um treino aberto, o cartão dele toma o lugar.
- **Aba Treino → +:** treino vazio, contar exercícios de perna com o iPhone, nova rotina, importar do Hevy (precisa do Hevy Pro) ou importar um arquivo JSON (exemplo em `Packages/Core/Tests/CoreTests/plan-example.json`).
- Tocar numa rotina abre a prévia (`iOS/RoutineDetail.swift`): músculos, duração estimada, exercícios com as cargas da última vez, Iniciar, Editar e Apagar. Arrastar a linha até o fim apaga, com Desfazer. O editor (`iOS/RoutineEditor.swift`) também pode criar a rotina no Hevy.
- **Músculos** (`Core/Muscle.swift`): os do Hevy, quando o catálogo tem o exercício; senão, deduzidos das palavras do nome.
- **Importar do Hevy** (`Core/HevyClient.swift`): baixa rotinas e modelos de exercício página por página. Exercícios de tempo ou cardio vão para `Plan.unsupported`. O tipo de movimento é deduzido do músculo principal e do equipamento. Reimportar mantém as rotinas que você editou depois no app (`iOS/Library.swift`).
- As rotinas ficam em `payload.json`, que também vai para o relógio.

### Topo da aba Treino
- Semana de segunda a domingo (`iOS/WeekSection.swift`, `Core/Consistency.swift`): treinou, faltou, punição ou descanso em cada dia, sequência e placar. Treinou = o compromisso conta o dia, ou há um treino salvo nele. Dia de punição só fecha com a academia ou um treino.
- **Semana feita:** quando o placar chega à meta (qualquer dia conta, meta menor em semana com férias; `WeekStatus.isWeekComplete`), o Kilo aparece no cartão com "Semana feita." Na primeira vez da semana ele pula e o iPhone vibra; depois fica parado. Sem pulo com Reduzir Movimento. Não aparece numa semana toda de férias, nem enquanto um dia de punição ainda pede a academia.
- Tocar num dia mostra a linha dele, calorias ativas e passos do Apple Saúde, volume, séries, recordes e os treinos; tocar de novo fecha. Sem dia tocado, só aparece o que não pode esperar: relatório pendente, "Hoje é obrigatório", dia de punição ou falta de hoje.

### Treino pelo iPhone
- **Iniciar** abre o treino em tela cheia (`iOS/ActiveWorkoutView.swift`): um cartão por exercício, linhas com Série, Anterior, kg, Reps e o check. Tipos de série: aquecimento (W), até a falha (F) e drop (D).
- Dá para adicionar e apagar séries, mudar o descanso, reordenar, trocar ou tirar exercícios.
- A barra de cima mostra duração, volume, séries e batimentos.
- **Descanso:** uma barra embaixo com o tempo grande, **+30 s** e **Pular**; some enquanto você digita. Com o iPhone bloqueado ou em outro app, o fim do descanso chega como notificação com a próxima série (exercício, número e carga). Com o relógio na sessão de treino, quem avisa é ele, no pulso, e o iPhone fica quieto. Usa a permissão de notificação que a conversa com o Kilo pede.
- **Carga sugerida:** a da última vez em que você fez o exercício, a menos que a rotina tenha mudado depois disso (`Core/WorkoutLog.swift`).
- **Carga digitada uma vez:** mudar a carga de uma série muda também as seguintes do mesmo tipo que ainda não foram feitas e tinham a mesma carga, até a primeira com carga diferente (uma pirâmide fica como está). Vale no treino, na rotina e no relógio.
- **Recorde na hora:** a série que bate o que veio antes ganha um troféu na linha, pelas mesmas regras do resumo.
- **Treino esquecido aberto:** 30 min depois da última série o iPhone lembra de concluir. Se você só concluir depois disso, a duração vai até a última série.
- Marcar uma série inicia o descanso. Aquecimento descansa no máximo 60 s (`Core/Plan.swift`).
- O treino é salvo a cada mudança em `active-log.json`, então sobrevive ao app fechar.
- **Prova do compromisso:** um treino salvo (no iPhone ou só no relógio) com pelo menos 3 séries contadas pelo sensor, de 3 reps ou mais, grava a prova `treino` no dia em que começou, se nesse dia você já saiu de casa (em dia de punição, já foi à academia): o treino reforça o dia, não substitui sair. Série marcada à mão, ou fechada no relógio sem nada detectado, não conta ([compromisso](compromisso-e-kilo.md)).
- **Apple Saúde:** se o relógio abriu a sessão de treino, é ele que grava (com batimentos) e avisa o iPhone (`records`). Sem isso (sem relógio, ou todas as séries contadas pelo iPhone), o iPhone grava ao salvar um treino de musculação só com início e fim, sem calorias (`iOS/HealthFood.swift`; a decisão é `WorkoutLog.finished`, campo `writesHealth`). Apagar o treino apaga essa cópia; a do relógio fica. Se o aviso chegar depois de salvar, o iPhone apaga a cópia dele.
- **Finalizar** mostra o resumo e salva; opcional: "Também salvar no Hevy". Depois de salvar aparece o fechamento: duração, volume, séries, recordes batidos (com o anterior), músculos treinados e o Kilo comemorando. Os cartões entram um depois do outro, com um toque leve em cada e um mais forte no de recordes (com Reduzir Movimento, aparece tudo de uma vez, sem toques).

### Recordes pessoais
- Por exercício (`Core/Records.swift`): maior carga, 1RM estimado (Epley), mais reps com aquela carga ou mais pesada, e maior volume numa série. Aquecimento não conta, exercício assistido não tem recorde e a primeira vez de um exercício não é recorde.
- O histórico do Hevy entra por **Ajustes → Hevy → Importar recordes do Hevy** (e sozinho uma vez, se já houver chave). Só as melhores séries ficam guardadas, em `records.json`; os treinos do Hevy não vão para o histórico.
- Os recordes do dia aparecem ao tocar no dia, na aba Treino.

### Consistência
- Tocar na sequência, na aba Treino, abre (`iOS/ConsistencyView.swift`, `Core/TrainingStats.swift`): treinos e séries por semana nas últimas 12 semanas, duração média e séries por músculo nas últimas 4 semanas, com aviso abaixo de 10 por semana. Conta só os treinos salvos no Kilo.

### O relógio conta durante o treino do iPhone
- O iPhone abre o app do relógio sozinho (`HKHealthStore.startWatchApp`).
- No relógio (`Watch/FollowView.swift`): cabeçalho da série → "Vai!" → contagem ao vivo com a curva do movimento → fim automático → anel de descanso.
- No descanso dá para corrigir com ±, pôr a carga da série girando a coroa, tocar "Está certo" ou "Não foi uma série".
- Treino concluído pelo relógio mostra o resumo no iPhone quando você abre o app.
- O relógio recebe todas as séries que faltam, então continua funcionando longe do iPhone. Cada série volta como `SetResult` e marca a linha na tabela.

### Treino só no relógio
- Escolha a rotina no relógio → faça a série → confirme reps e carga com ± (passos de 2,5 kg) → OK → descanso → próxima (`Watch/WorkoutModel.swift`, `WorkoutView.swift`).
- Opções: pular exercício, finalizar. Treino interrompido pode ser retomado ou descartado.
- Ao salvar, o treino vai para o iPhone como arquivo.

### iPhone como sensor
- Para exercícios de perna, em que o pulso quase não mexe: "Contar aqui" no cartão do exercício. Prenda o iPhone na máquina, longe das partes móveis, ou ponha no bolso (`iOS/LiveSensorView.swift`).

### Gravar e rotular séries (para calibrar)
- **Relógio → Gravar uma série** (ou Ajustes → Contagem de reps → Gravações no iPhone): contagem de 3 s, fique parado, faça a série, fique parado mais 3 s, Parar, informe as reps reais.
- Cada série vira um CSV (`Core/SetRecording.swift`).
- **Séries de treino** também são gravadas (quando o relógio ou o iPhone conta), com a contagem do app. Quando você corrige o número ou toca "Está certo", no relógio ou no iPhone, o `reps` do arquivo passa a ser o seu, com `confirmed`, assim que o treino é salvo — ou quando o arquivo chega do relógio, se for depois (`Library.label`). O nome do arquivo não muda: o que vale é o cabeçalho. No treino só no relógio, o OK já confirma.
- **Calibrar com minhas gravações** (`iOS/Library.swift`): usa só gravações rotuladas (as feitas à parte e as séries de treino confirmadas) e testa combinações de `maxSetup`, `peakHeight`, `peakDistance` e `cutoffHz` até errar menos (`Core/DetectorParameters.swift`).

### Qualidade da repetição
- Barras "Ida" e "Volta" por repetição, comparadas com a sua amplitude completa: o percentil 80 das últimas 10 sessões, com pelo menos 5 reps. Rep abaixo de 75% dessa amplitude é marcada (`Core/RepRange.swift`).
- Cada rep guarda também o pico de velocidade da ida e da volta. `RepRange.slowdown` compara as 2 últimas com a mediana das 3 primeiras (a partir de 5 reps). Nada disso aparece na tela ainda ([plano](esforco.md)). `analysis/effort.py` lê uma cópia do banco do servidor e diz se essa queda prevê quantas reps sobraram.
- **"Dava mais quantas?"** (`0` a `4+`): aparece no descanso do relógio e na linha da série no iPhone, só em série normal contada pelo sensor, não corrigida e com a queda medida. Um toque responde e confirma a contagem; ignorar não muda nada. Enquanto há menos de 20 respostas úteis do exercício, pergunta na primeira e na última série normal; depois, só na última e só se as 3 últimas vezes não tiveram resposta. Série F confirmada vale 0 sem perguntar. A resposta (`reserve`) vai no treino salvo e na view `sets` do servidor; nada a mostra ou usa ainda.

### Histórico
- Aba Treino → ícone de calendário (Histórico): cartões dos treinos → detalhe com Enviar ao Hevy, Exportar gravações e Apagar (`iOS/HistoryView.swift`). Arrastar até o fim apaga, com Desfazer.
- No detalhe, cada exercício mostra a diferença da melhor série em relação à vez anterior, e tocar na carga de uma série corrige (ou põe) o número; as próximas do mesmo tipo com a mesma carga mudam junto. Só o arquivo do treino muda: Apple Saúde, comprovante do dia e Hevy ficam como estavam.

### Evolução de um exercício
- Abre pelo Histórico → **Exercícios**, pelo detalhe de um treino, pela prévia da rotina e pelo menu do exercício durante o treino (`iOS/ExerciseProgressView.swift`, regras em `Core/ExerciseProgress.swift`).
- A melhor série de cada dia é a de maior 1RM estimado (que não aparece na tela); se o exercício nunca teve carga, a de mais reps. Aquecimento fica de fora. Os recordes importados do Hevy entram como dias anteriores.
- **Subindo**: um dos 3 últimos treinos bateu todos os anteriores; a comparação é com o primeiro dia dos 90 anteriores. **Sem avanço há N treinos**: 3 ou mais desde a melhor série. **Ainda é cedo**: nada bateu a primeira vez e ainda não há 3 treinos depois dela.
- Dia sem carga num exercício que tem carga aparece na lista e fica fora do gráfico, com "Pôr a carga". Carga 0 quer dizer peso do corpo, e aí o app para de pedir. Exercício assistido (com "assist" no nome) não tem veredito: nele, mais carga é mais fácil.
- **No relógio**, seguindo o iPhone, o descanso mostra a série que acabou contra a mesma série da última vez ("+2 reps", "+2,5 kg"), e acompanha a correção das reps e da carga. O treino só no relógio ainda não mostra.

## Como a contagem funciona

Arquivo principal: `Packages/Core/Sources/Core/SetDetector.swift`. Parâmetros: `DetectorParameters.swift`.

```mermaid
stateDiagram-v2
    [*] --> Parado
    Parado --> Ativo: energia > 0,045
    Ativo --> Parado: menos de 3 s ativo
    Ativo --> Série: 3 s ativo (.started)
    Série --> Série: a cada 0,5 s recalcula as reps
    Série --> Fim: quieto por maxPause s,<br/>padrão quebrou ou braço saiu da postura
    Fim --> [*]: recontagem final (.ended)
```

1. **Entrada:** movimento do aparelho a 100 Hz, reamostrado para no máximo 25 Hz. Amostras ruins são descartadas; um buraco de mais de 10 s encerra a série.
2. **Atividade:** RMS de 1 s de aceleração² + 0,01 × rotação². Acima de 0,045 está ativo; abaixo de 0,03 está quieto. A série começa depois de 3 s ativa e termina depois de `maxPause` segundos quieta (ou 300 s no total). Em treino, `maxPause` = 6 s.
3. **Período da repetição:** cada grupo de sensores (aceleração, rotação, gravidade) passa por um passa-baixa de 1,2 Hz. As autocorrelações dos grupos são somadas; o primeiro pico com pelo menos 70% do maior é o período, entre 1 e 8 s.
4. **Sinal:** tira a deriva, projeta cada grupo no eixo principal e fica com o grupo mais regular.
5. **Picos:** acima de 0,35 × o percentil 98 e a pelo menos 0,7 período do próximo.
6. **Limpeza:** descarta picos nas pontas com postura diferente (pegar e largar o peso), um pico de "soltar" com forma estranha, um primeiro pico seguido de um buraco longo e a meia repetição de ajuste no começo ou no fim.
7. **Ao vivo:** um pico só conta depois que o sinal caiu por um quarto de período. A contagem só diminui se um pico for rejeitado.
8. **Final:** ao terminar, recontagem da série inteira. Menos de 3 reps = mexida, não série; termina à mão.

A pasta `analysis/` tem a versão em Python (gráficos e relatório de acerto). Ela dá a mesma contagem final de cada série que o app (limpeza das pontas, `maxBreak` e `forgetSetup` incluídos), mas não a contagem ao vivo nem a calibração. Quem mudar a contagem no Swift precisa mudar `analysis/reps.py` junto.

## iPhone ⇄ relógio

| Direção | Mensagem | Para quê |
|---|---|---|
| iPhone → relógio | `payload.json` (arquivo) | Rotinas e parâmetros calibrados |
| iPhone → relógio | `RemoteWorkout` (contexto + mensagem) | Treino ativo, salvo ou descartado |
| iPhone → relógio | `reps`, `done` | Contagem do iPhone-sensor num treino do relógio |
| relógio → iPhone | `result` (`SetResult`) | Série terminada; vai por fila se o iPhone estiver longe |
| relógio → iPhone | `finish` | Finalizou pelo relógio |
| relógio → iPhone | `records` | A sessão do relógio vai gravar o treino no Apple Saúde; vai por fila se o iPhone estiver longe |
| relógio → iPhone | `reps`, `movement`, `bpm` | Ao vivo, só com o iPhone por perto |
| relógio → iPhone | arquivos CSV e JSON | Gravações e treinos feitos só no relógio |

## Onde os dados ficam

| O quê | Onde |
|---|---|
| Rotinas (`Plan`) | `Documents/payload.json`, nos dois aparelhos |
| Treino em andamento | iPhone `active-log.json`; relógio `active-workout.json` |
| Treinos finalizados | `Documents/recordings/<uuid>.json` |
| Gravações de séries | `Documents/recordings/*.csv` (as de treinos, confirmadas ou não: só as 100 mais novas) |
| Chave do Hevy, endereço do servidor | Keychain |
| Apple Saúde | Um treino por treino, sem as séries: o relógio grava com duração e batimentos; sem sessão no relógio, o iPhone grava só início e fim |
| Hevy | `POST /routines`, `POST /workouts`; sem nova tentativa, para não duplicar |
| Servidor | `PUT /<senha>/<arquivo>` para cada JSON/CSV; SQLite com views `workouts`, `sets`, `recordings` |
