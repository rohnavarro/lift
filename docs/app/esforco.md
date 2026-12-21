# Esforço da série: plano

> Plano, ainda sem código. Base: `origin/next` em `025c262` (2026-12-21). O código citado foi lido nessa versão; procure pelo nome da função. O que não foi provado está marcado como **suposição**.

Perto da falha a repetição sai mais devagar. O Kilo mede essa queda, pergunta às vezes "dava mais quantas?" e, só depois de acertar as respostas do próprio usuário, passa a dizer quanto sobrou e o que fazer na próxima.

| Já pode entrar | Só depois do teste de Rodrigo |
|---|---|
| Medir a velocidade de cada rep (T1) | Modelo por exercício (T4) |
| Script do teste (T2) | Mostrar a estimativa e sugerir carga (T5) |
| Perguntar e guardar a resposta (T3) | |

Não há botão de liga e desliga: T4 e T5 não são escritas antes do **vai**. Depois disso, cada exercício tem a própria trava, em código (`EffortModel.isProven`).

## O que o usuário vê

Chave em inglês no `Shared/Localizable.xcstrings`; abaixo, o pt-BR.

### A pergunta (T3)

Não é uma segunda pergunta: ela traz a resposta da primeira junto. Hoje cada série contada pede "Está certo". Nas séries escolhidas aparecem também cinco botões, e tocar num deles **confirma a contagem e responde**. É um toque, como hoje.

- **Relógio**, no descanso (`FollowView.correction`), nesta ordem: "O Kilo contou 10. Quantas foram?" (o texto atual) · − 10 reps + · **"Dava mais quantas?"** · `0` `1` `2` `3` `4+` · "Está certo".
- **iPhone**, na linha da série (`ExerciseCards.row`): a linha atual, "O Kilo contou 10 · Está certo", e embaixo **"Dava mais quantas?"** com os mesmos botões.
- "Está certo" sozinho pula a pergunta. Corrigir o número também: os botões somem, porque aquela série não serve de exemplo.
- O botão escolhido fica marcado, e tocar em outro corrige. Sem som, vibração, aviso ou tela nova.

**Quando pergunta** (`asksReserve`, uma regra só):

- só em série normal, contada pelo sensor, com a queda medida. Nunca em aquecimento, drop ou falha;
- enquanto aprende (menos de 20 respostas úteis e modelo não provado): na primeira e na última série normal do exercício. A primeira costuma sobrar mais e a última menos, e o modelo precisa dos dois casos;
- depois: só na última, e só se as 3 últimas vezes do exercício não tiveram resposta. Assim ele continua sendo conferido.

Tipo **F** (até a falha), confirmada, vale como resposta 0 sem perguntar.

### A estimativa (T5)

Só na **última série normal**, com o exercício completo e a contagem confirmada sem correção. No relógio, fica no lugar de "Salvo"; no iPhone, embaixo da série.

| Sobra | Texto |
|---|---|
| 0 | "Você parou em 10, no limite." |
| 1 | "Você parou em 10, mas dava mais 1." |
| 2 ou 3 | "Você parou em 10, mas dava mais umas 3." |
| 4 | "Você parou em 10, mas dava mais 4 ou mais." |

Depois, se couber: "Sobe pra 22 kg e faz 8 na próxima." ou "Faz 12 na próxima."

- Quando a série é das que perguntam, a estimativa **não** aparece, para não influenciar a resposta.
- No treino seguinte, o cartão do exercício mostra "Da última vez sobrou. Hoje: 22 kg × 8" e o botão **Usar**, que preenche as séries normais ainda não feitas. Nada muda sem o toque.
- Sem certeza, não aparece nada. Nenhum texto fala em porcentagem ou precisão.

## Método

### 1. Velocidade de cada rep

`RepRange` (`Core/RepRange.swift`) guarda só `out` e `back`, em cm: **não há tempo nem velocidade guardados hoje**. Mas `repRanges` já calcula, por linha da grade de 25 Hz, a `speed`, e acha o começo, a virada e o fim de cada rep. Basta guardar o pico:

- `outSpeed` = maior `|speed|` do começo até a virada, em cm/s;
- `backSpeed` = maior `|speed|` da virada até o fim.

**Não use a duração entre os pontos de virada.** Parado em cima ou embaixo, o ponto escorrega, e a pausa entra na conta (ver a tabela abaixo). O pico ignora pausas.

### 2. Queda na série

Com as reps de `RepRange.fitted(ranges, to: reps)`, para cada sentido:

```
começo = mediana das 3 primeiras velocidades
fim    = média das 2 últimas velocidades que existem
queda  = 1 − fim / começo
```

Precisa de pelo menos 5 velocidades em cada sentido; senão, `nil`. A comparação é sempre dentro da mesma série, então mudar a carga entre séries não a quebra.

### 3. Modelo por exercício

Regressão linear de uma variável: `sobra = a + b × queda`, com `b ≤ 0` e resultado preso entre 0 e 4 (`4+` vale 4). Usa as 20 respostas mais recentes do exercício, só de séries com `confirmed == true`, `counted == reps` e queda medida.

O sentido que levanta o peso é a ida em uns exercícios e a volta em outros (`repRanges` chama de ida o lado alcançado primeiro). O modelo testa os dois e fica com o de menor erro.

Core ML não ajuda: são 10 a 20 exemplos e uma variável. A reta cabe em poucas linhas, roda no Linux e é recalculada do histórico, sem guardar modelo.

### 4. A trava (`isProven`)

Cada resposta é prevista por um modelo que não a viu (deixa uma de fora). O exercício só abre com **tudo** isto:

1. 10 respostas úteis ou mais;
2. pelo menos 2 respostas `0` ou `1` e 2 respostas `3` ou `4+`;
3. erro médio de até **0,9 rep**;
4. erro de até **70%** do erro de quem chuta sempre a mediana das outras respostas. Sem isso, quem responde sempre "2" passaria sem que o movimento dissesse nada.

É recalculada a cada uso: se as respostas novas desmentirem, fecha sozinha. A 2 respostas por treino, são **no mínimo 5 treinos** daquele exercício.

### 5. Sugestão

Só com a trava aberta e sobra arredondada `r` de 3 ou 4. Na dúvida, fica só a estimativa.

- **Fora:** exercício com "assist" no nome (mais peso facilita, como em `Records.swift`) e dia em que a carga foi menor que a maior carga normal da vez anterior.
- **Próxima carga `p`:** a menor já usada no exercício acima da atual `w`; se não houver, `w` mais a menor diferença entre duas cargas já usadas (10 últimas vezes, com aquecimentos). **Os dados não têm o incremento do aparelho**: o Hevy manda `equipment`, mas `HevyClient` só o usa para o tipo de movimento, e o 2,5 kg do relógio é fixo na tela. Com uma única carga no histórico, não sugere carga.
- **Reps com `p`:** com o Epley que já existe, `m = estimatedOneRepMax(w, reps + r)` e `cabem = 30 × (m / p − 1)`. `próximas = min(reps, piso(cabem) − 1)`, o que deixa 1 de sobra.
- **Aceita a carga** se `p ≤ 1,10 × w` e `próximas ≥ max(5, reps − 2)`. Senão, ou sem carga: `reps + 2`, até 20 reps.

Exemplos: 20 kg × 10 com 3 de sobra, tendo 22 no histórico → 22 kg × **8** (22 × 10 já passaria do limite). 60 kg × 10 com 3 → 62,5 kg × 10.

### Casos difíceis

| Caso | O que acontece |
|---|---|
| Cada um tem seu ritmo | A queda é relativa à própria série; o modelo é da pessoa e do exercício. |
| Desce devagar de propósito | O modelo pode usar o outro sentido. Se freia tudo sem padrão, a trava não abre. |
| Pausa no meio | O pico ignora a pausa. Pausa longa encerra a série, como hoje. |
| Mudou a carga | A queda não compara séries. O efeito que sobrar aparece no erro da trava. |
| Contagem errada | Silêncio e fora do aprendizado; a resposta fica guardada. |
| Série com menos de 5 reps, ou movimento de menos de 15 cm | Queda `nil`: não pergunta nem mostra. |
| Treino só no relógio (`WorkoutRun`) | Fora: não guarda `ranges`. Entra quando houver um motor de treino só. |
| iPhone longe do relógio | A pergunta funciona (vai junto com a série). A estimativa não aparece no relógio. |

## Dados e compatibilidade

Todos os campos são opcionais. O `Codable` gerado pelo Swift lê a falta como `nil` e ignora chave desconhecida.

| Tipo | Campo novo | Tarefa |
|---|---|---|
| `RepRange` | `outSpeed`, `backSpeed: Double?` | T1 |
| `LoggedSet`, `CompletedSet`, `SetResult` | `reserve: Int?` (0 a 4; 4 é "4 ou mais") | T3 |
| `RemoteWorkout.NextSet` | `asksReserve: Bool?` | T3 |
| `RemoteWorkout` | `effort: SetEffort?` | T5 |

- **Treino antigo:** sem velocidade, queda `nil`, silêncio. Não refazemos os antigos: a gravação permite medir (o iPhone guarda só as 100 mais novas, `Library.reload`; as enviadas continuam no servidor), mas falta a resposta.
- **iPhone velho, relógio novo:** `asksReserve` não vem; nada muda.
- **iPhone novo, relógio velho:** o relógio ignora os campos; dá para responder no iPhone.
- **Servidor:** guarda o JSON inteiro. T3 acrescenta a coluna `reserve` à view `sets`; linhas antigas dão `NULL`.

O cálculo todo é no aparelho. A resposta segue com o treino para o servidor do próprio usuário, se ele tiver um, e T3 atualiza o `PRIVACY.md`. Ela não vai para a Claude: `CoachTools.set` não muda.

## O que foi medido agora (sintético)

Experimento descartável em Python, com `analysis/reps.py`. **Prova a conta, não o corpo:** se o pulso mostra a queda real, só as gravações dizem.

- **Fixtures:** em 10 séries `press` e `sled`, o pico medido ficou entre 0,96 e 1,06 do verdadeiro. Nas de `curl` não dá para conferir: giram a gravidade com orientação fixa.
- **120 séries simuladas** (8 a 12 reps, 45 cm, pausas de 0,1 a 0,5 s). Erro da razão entre a última rep e o começo, média ± desvio, nos casos sem lentidão e com 2× de lentidão:

| Medida | Erro |
|---|---|
| Pico de velocidade | até 0,07 ± 0,04 |
| Duração entre as viradas | de −0,69 a +0,49, ± 0,09 a 0,32 |

- **480 séries paradas com 0 a 4 de sobra** (com pausa de 3 s, movimento de 22 cm e descida freada): escolhendo o sentido certo, erro de 0,27 a 0,45 rep, contra 1,1 a 1,3 de quem chuta a mediana.
- **Trava**, com até 24 respostas por exercício: com sinal inútil abriu alguma vez em 6% a 8% dos casos. Com queda de 0,55 e ruído de 0,05, abriu em 65% a 96%, em geral com 10 a 12 respostas; com ruído de 0,10, em 42% a 81%.

> **Risco achado: a contagem perde reps justo na falha.** Com as últimas reps 3× mais lentas, a contagem acertou só **16 de 48** séries levadas à falha (240 de 240 com lentidão de 2×). A causa principal é `peakHeight = 0.35`: num teste com 10 dessas séries, 6 perderam reps, e com 0,15 nenhuma. O valor 0,15 já está na busca de `DetectorParameters.calibrated`, então **Calibrar com minhas gravações** pode resolver sem mudar a contagem. Por isso o plano não mexe nela antes de ver séries reais.

Um estudo com 46 pessoas no agachamento livre ([Jukic, 2024](https://pmc.ncbi.nlm.nih.gov/articles/PMC10901726), lido só pelo resumo da busca) achou que o modelo individual previu a sobra com erro médio abaixo de 2 reps, e o geral não. Isso apoia um modelo por pessoa. Não achei estudo com relógio no pulso nem com máquina de perna: **suposição** até o teste.

## O teste do Rodrigo

Pode ser feito já, com o app de hoje.

**Por que até a falha:** se a série acaba na rep 11, a rep 8 tinha exatamente 3 de sobra. Cada série vira vários exemplos certos, sem depender de palpite.

### O que gravar: 12 séries, em 2 dias

Três exercícios da lista do gravador:

1. **Desenvolvimento** (halteres ou máquina), relógio no pulso;
2. **Puxada alta**, relógio no pulso;
3. **Leg press** com as travas de segurança, iPhone preso firme no carrinho.

Em cada um, nesta ordem, com 3 minutos ou mais de descanso:

| Série | Carga | Onde parar |
|---|---|---|
| A, folgada | leve, uns 20 seguidos caberiam | em 11, sobrando 8 ou mais |
| B, falha | para umas 8 reps | na falha |
| C, falha | para umas 11 | na falha |
| D, falha | para umas 14 | na falha |

**Falha** é a rep que você tenta e não completa, ou só completaria roubando. Ela **não** entra na conta. Se doer, pare e anote "parei antes".

### Como

1. Relógio: **Gravar uma série** → exercício → **Iniciar**. Leg press, no iPhone: Ajustes → Contagem de reps → **Gravações** → **Usar iPhone como sensor** → Leg press, "No aparelho".
2. Espere a vibração, faça a série no seu ritmo de sempre, fique 3 s parado e toque em **Parar**.
3. Coloque o número **real** de reps completas, mesmo que o Kilo tenha contado outro, e salve.
4. Se a gravação parar sozinha antes do fim, salve com as reps reais, anote "cortou" e repita depois de descansar.
5. Anote: exercício, letra (A a D), carga, reps reais, sobra (0 na falha; "8+" na A), pausas ou roubos.
6. No fim, mande só as notas. Com o endereço do servidor configurado, as gravações já estão lá; sem ele, **Gravações** → **Exportar tudo** e mande os arquivos também.

Os dados do Rodrigo (gravações e notas) ficam no SQLite do servidor dele, nunca no repositório, que é público.

### Vai ou não vai

`analysis/effort.py` (T2) calcula. Um exercício **passa** com os três:

1. **Mede:** pelo menos 3 das 4 séries, sendo 2 ou mais de falha, têm uma velocidade por rep real;
2. **Prevê:** treinando nas outras séries de falha e testando na que ficou de fora, em cada ponto da rep 5 até o fim, erro médio de até **1,0 rep** e de até **70%** do erro de quem chuta a mediana;
3. **Não inventa:** na série A, a previsão no fim é de **3 ou mais** de sobra.

| Resultado | O que fazer |
|---|---|
| 2 ou 3 passam | **Vai:** começa a T4. |
| 1 passa | Mais 4 séries em cada um que falhou. Se continuar 1, é não. |
| 0 passa | **Não vai:** T4 e T5 canceladas; a pergunta sai do app e o campo fica. |

- Se só o iPhone na perna falhar, `asksReserve` passa a exigir `placement == .wrist`, para não perguntar à toa.
- Se só falhar o item 1 com `peakHeight` 0,35 e passar com 0,15, o exercício passa **se** o Rodrigo calibrar com essas gravações. Se nem assim, abra antes uma tarefa de contagem (Swift e Python juntos).

Na simulação deste critério, sinal inútil passou em 0%; uma queda de 0,6 com ruído de 0,05 passou em 92% dos testes, e com ruído de 0,10 em 59%. Ou seja, um "não" com 12 séries pode ser azar; um "vai" dificilmente é.

## Tarefas

```
T1 ─┬─ T2 + gravações do Rodrigo ─→ VAI ─┐
    └─ T3 ───────────────────────────────┴─→ T4 ─→ T5
```

**T2 e T3 rodam em paralelo** depois da T1. O resto é em sequência. Rodrigo pode gravar a qualquer momento. Um PR por tarefa para a `next`. Em todas: testes do Core em Docker, `python -m unittest` em `analysis/` e `server/`, `python scripts/check_strings.py`, CI verde e `docs/app/treino.md` atualizado. O app só compila no CI. Os testes de UI só rodam no PR com o rótulo `ui`: ponha na T3 e na T5.

### T1 · Core: velocidade de cada rep

- **Objetivo:** guardar os picos e calcular a queda. Nada muda na tela nem na contagem.
- **Arquivos:** `Core/RepRange.swift`, `Tests/CoreTests/RepRangeTests.swift`, `analysis/reps.py` (`rep_ranges`), `analysis/test_analysis.py`, `analysis/replay/Sources/Replay/main.swift` (imprimir as velocidades).
- **Interfaces:**

```swift
// RepRange
public var outSpeed: Double?   // cm/s
public var backSpeed: Double?
public init(out: Double, back: Double?, outSpeed: Double? = nil, backSpeed: Double? = nil)

public struct Slowdown: Equatable, Sendable { public var out: Double; public var back: Double }
extension RepRange {
    public static func slowdown(_ ranges: [RepRange]?, reps: Int) -> Slowdown?
}
```

- `fitted` põe `backSpeed = nil` onde já põe `back = nil`. As velocidades saem de `speed` (já filtrada), entre `quietest(near: start)`, `turn` e `quietest(near: end)`. `LiveCounter` já repassa `ranges`; não mexa nele.
- Em Python, acrescente as velocidades ao fim de cada linha de `rep_ranges` e ajuste quem a desempacota (`whole_reps`, `clean_ends`, a mediana dentro da própria função).
- **Testes:** `press` com a duração de cada rep variável, no Swift e no Python com os mesmos números. Ritmo igual → queda abaixo de 0,1; as 2 últimas subidas com 2× a duração → queda da subida entre 0,4 e 0,6; pausa de 2 s embaixo antes da última rep → muda menos de 0,1; menos de 5 reps → `nil`; `reps` maior que `ranges.count` → `nil`; `RepRange` de JSON antigo decodifica. Os dois lados concordam em até 0,02.
- **Pronto quando:** isso passa e todas as contagens dos testes atuais seguem iguais.
- **Depende de:** nada.

### T2 · Análise: o vai ou não vai

- **Objetivo:** um comando que lê as gravações e diz se cada exercício passa.
- **Arquivos:** `analysis/effort.py`, `analysis/test_effort.py` (novos).
- **Uso:** `python effort.py lift.db`, uma cópia do banco do servidor, aberta só para leitura. Para copiar com o servidor no ar: `docker compose exec lift-server python -c "import sqlite3; sqlite3.connect('/data/lift.db').backup(sqlite3.connect('/tmp/lift.db'))"` e `docker compose cp lift-server:/tmp/lift.db .`, na pasta `server/`.
- **Notas:** o arquivo `effort-notes.json`, na mesma tabela `files`: uma lista de `{"file", "reserve", "note"}`, com `file` o nome da gravação (`SELECT * FROM recordings`), `reserve` 0 na falha e 8 na folgada, `note` opcional. Só as gravações citadas entram; com `cortou` em `note`, a série é ignorada e listada. As reps reais vêm do `info` do CSV. Quem recebe as notas do Rodrigo monta a lista.
- **Enviar as notas:** `curl -T effort-notes.json https://SEU-SERVIDOR/SENHA/effort-notes.json`. Responde 422 se não for uma lista, e num servidor anterior a esta tarefa.
- **Como:** para cada gravação, o maior set do `Detector` com `BY_PATTERN`; as faixas que o app guardaria dele (`rep_ranges`); a regra de `RepRange.fitted` portada (sobrando até 2, tira a menor ponta). Exemplos por prefixo `k` de 5 até o fim: queda até `k`, sobra `min(N − k, 4)`. Regressão com inclinação ≤ 0, resultado entre 0 e 4, nos dois sentidos; em cada rodada fica o de menor erro nas séries de treino, sem olhar a que ficou de fora. Roda com `PEAK_HEIGHT` 0,35 e 0,15 e mostra os dois.
- **Critérios no código:** série "medida" é a que `fitted` casa com as reps reais (a volta da última pode faltar); o item 1 pede 3 séries e 3/4 das anotadas; o erro do item 2 é a média de todos os pontos de todas as rodadas; a folgada é a de `reserve` 8 ou mais e não treina nada. Com menos de 3 exercícios, só há decisão se 2 passarem.
- **Saída:** por série, reps reais, contadas, medidas e queda por sentido; por exercício, os 3 critérios com número e `passa`/`não passa`; no fim, a linha da tabela de decisão.
- **Testes:** velocidades sintéticas com queda perto da falha passam; planas com ruído não; folgada que também cai não passa no item 3; gravação sem medida conta contra o item 1.
- **Pronto quando:** roda nos fixtures sem quebrar e os testes passam.
- **Depende de:** T1.

### T3 · Perguntar "dava mais quantas?"

- **Objetivo:** guardar a resposta com um toque só.
- **Arquivos:** `Core/WorkoutLog.swift`, `Core/Plan.swift` (`CompletedSet`), `Tests/CoreTests/WorkoutLogTests.swift`, `Watch/FollowModel.swift`, `Watch/FollowView.swift`, `Watch/WatchLink.swift` (só o `demo`), `iOS/ExerciseCards.swift`, `iOS/ActiveWorkout.swift`, `Shared/Localizable.xcstrings`, `UITests/Watch/WatchTests.swift`, `server/lift_server.py`, `server/test_lift_server.py`, `PRIVACY.md` (pt e en).
- **Interfaces:**

```swift
// LoggedSet, CompletedSet, SetResult
public var reserve: Int?                       // copiado em finished()

extension WorkoutLog {
    public mutating func answer(_ id: UUID, reserve: Int)      // confirma e guarda
    public func remote(history: [CompletedWorkout] = []) -> RemoteWorkout   // substitui a propriedade `remote`
}
extension [CompletedWorkout] {
    /// As regras de "Quando pergunta".
    public func asksReserve(_ index: Int, of exercise: LoggedExercise) -> Bool
}
```

- `apply` copia `reserve` só na série já feita e só quando ele vem; `setDone(false)` o limpa. Mesmo exercício = `isSame` (`Records.swift`). Troque os três usos de `remote` em `ActiveWorkout` por `remote(history: library.workouts)`.
- **Quando os botões aparecem:** `asksReserve`, `reps` igual ao contado, `RepRange.slowdown(...) != nil`, e série ainda não confirmada ou já respondida. No relógio, `FollowModel.counted` passa a levar `slowdown` e `reserve`; tocar manda `SetResult(setID:reps:sizes: [], confirmed: true, reserve: n)`.
- **Tela:** relógio, 5 botões de largura igual e 36 pt de altura, como o `Adjuster`; iPhone, pelo menos 44 × 44 pt, em `raised`, com o escolhido em `done`. VoiceOver: "Dava mais 2", "Dava mais 4 ou mais".
- **Testes:** responder confirma e chega ao `finished()`; correção depois mantém `reserve`; `SetResult`, `NextSet`, `LoggedSet` e `CompletedSet` sem os campos decodificam; primeira e última perguntam e as do meio, aquecimento, drop e falha não; com 20 respostas, só a última e só depois de 3 vezes sem resposta; exercício com uma série pergunta uma vez. Servidor: a view `sets` dá `reserve`, e `NULL` em treino antigo. UI: um treino pelo relógio ainda termina só com os toques de hoje.
- **Pronto quando:** responder leva um toque, ignorar custa zero, e o iPhone passa ao próximo exercício como hoje (`isSettled` não muda).
- **Depende de:** T1.

### T4 · Core: modelo, trava e sugestão (só depois do VAI)

- **Objetivo:** as seções 3, 4 e 5 em código puro, sem tela.
- **Arquivos:** `Core/Effort.swift`, `Tests/CoreTests/EffortTests.swift` (novos); `Core/WorkoutLog.swift` (só `asksReserve`).
- **Interfaces:**

```swift
public struct EffortModel: Sendable {
    /// nil sem dados para uma reta. As respostas vêm da mais nova para a mais antiga; usa 20.
    public init?(_ answers: [(slowdown: Slowdown, reserve: Int)])
    public var isProven: Bool
    public func reserve(after slowdown: Slowdown) -> Double   // 0...4
}
public struct NextStep: Codable, Equatable, Sendable { public var weightKg: Double?; public var reps: Int }
public struct SetEffort: Codable, Equatable, Sendable {
    public var setID: UUID
    public var reserve: Int
    public var next: NextStep?
}
extension [CompletedWorkout] {
    /// Da última série normal de um exercício completo. nil se não provado, corrigido, já respondido ou se vai perguntar.
    public func effort(of exercise: LoggedExercise) -> SetEffort?
    /// Para começar o treino: da última vez, usando a resposta do usuário quando houver, senão a estimativa.
    /// nil se não provado, se a carga planejada não é mais a da última vez ou se as séries já têm esses números.
    public func nextStep(for exercise: LoggedExercise) -> NextStep?
}
```

- Reaproveite `estimatedOneRepMax`, `isSame`, `lastTime` e `percentile`. As constantes (10, 20, 0,9, 0,7, 1,10) ficam juntas, com um comentário que aponta para este arquivo. `asksReserve` passa a tratar modelo provado como fim do aprendizado.
- **Testes:** sinal bom abre com 10 e não com 9; respostas todas iguais nunca abrem; quedas embaralhadas não abrem; respostas novas ruins fecham; o sentido certo é escolhido quando o outro só tem ruído; série F confirmada vale 0; série corrigida não ensina. Sugestão: os dois exemplos da seção 5; aquecimento, "assist", carga menor que a da vez anterior e sobra 2 não sugerem; salto de mais de 10% e carga única viram reps; mais de 20 reps, nada.
- **Pronto quando:** os testes passam e nenhuma tela mudou.
- **Depende de:** VAI, T3.

### T5 · Mostrar e sugerir

- **Objetivo:** os textos de "A estimativa".
- **Arquivos:** `Core/WorkoutLog.swift` (`RemoteWorkout.effort`), `Tests/CoreTests/WorkoutLogTests.swift`, `Watch/FollowView.swift`, `Watch/WatchLink.swift` (só o `demo`), `iOS/ExerciseCards.swift`, `iOS/ActiveWorkoutView.swift`, `Shared/EffortText.swift` (novo, usado nos dois aparelhos), `Shared/Localizable.xcstrings`, `UITests/`.
- **Interfaces:** `remote(history:)` preenche `effort` com o do exercício em `focus`. O relógio só mostra se `effort.setID` é o da série que ele acabou de contar.
- No iPhone, o avanço automático (`onChange` de `isSettled` em `pages`) não acontece quando há estimativa a mostrar, senão ninguém a lê; o botão "Próximo" já fica em destaque. O botão **Usar** preenche carga e reps das séries normais não feitas.
- **Testes:** `effort` vai e volta no JSON e a falta dele decodifica; só a última série normal o gera; depois de **Usar**, `nextStep` é `nil`. UI: captura dos textos nos dois aparelhos com dados de demonstração, um deles com sobra 0.
- **Pronto quando:** sem modelo provado, as telas são idênticas às da T3; com ele, o texto aparece uma vez e nunca junto da pergunta.
- **Depende de:** T4.

## Fica de fora

Pergunta e estimativa no treino só no relógio, sugerir baixar carga, sugestão no meio do exercício, contar o esforço ao Kilo (chat), RPE no Hevy, tela de gráficos, ajuste para desligar a pergunta (ignorar não custa nada).
