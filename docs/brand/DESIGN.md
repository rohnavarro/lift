# DESIGN do Kilo

> Leia antes de mexer em qualquer tela. Retrato da branch `next` em 2026-12-21, lido do código. Se este arquivo e o código discordarem, o código vale: corrija o arquivo no mesmo PR.

O Kilo é um coach que **fala pouco e cobra muito**. O app é escuro, os números são grandes, o violeta aparece pouco e quem dá personalidade é o mascote.

**Para quem é:** uma pessoa só, o Rodrigo, num iPhone 16 com letra no tamanho normal. Desenhe e confira nesse aparelho. Os itens da auditoria sobre texto grande e VoiceOver não são prioridade.

Fontes: [`Shared/Palette.swift`](../../Shared/Palette.swift), [`iOS/Style.swift`](../../iOS/Style.swift), [`Shared/Mascot.swift`](../../Shared/Mascot.swift). O estudo de marca (`docs/brand/index.html`, `paletas.html`, `animacoes.html`) ainda não está no git; onde ele diverge do código (cartão de 24 pt lá, 20 pt aqui; animações que não foram feitas), vale o código.

## Cores

Só tema escuro (`preferredColorScheme(.dark)`). Toda cor sai da `Palette`; não escreva hex em tela.

| Token | Hex | Use | Não use |
|---|---|---|---|
| `Color.screen` | `#0F0C16` | Fundo de toda tela (`.screen()`). | Não troque por `Color.black` (preto puro só em câmera e figuras). |
| `Color.card` | `#1B1726` | Cartões, linhas de lista, faixas fixas. | Fundo de campo de texto dentro de cartão. |
| `Color.raised` | `#2A2439` | O que está um nível acima: botão secundário, campo, chip, bolha do Kilo, trilho de anel. | Fundo de tela. |
| `Color.plate` (giz) | `#F6F4F0` | **Botão principal**, bolha do usuário, destaque ("treino em andamento", descanso, hoje), o mascote. | Texto corrido (use `.primary`). |
| `Color.onPlate` | `#0F0C16` | Texto e ícone sobre giz. | |
| `Color.done` (violeta) | `#8B5CF6` | **Só o que foi feito**: série marcada, rep completa, dia treinado, meta, barra de volume. | Botão principal, aviso, enfeite. Como cor de texto pequeno sobre `card`/`raised` (ver auditoria). |
| `Color.onDone` | `#FFFFFF` | Texto e ícone sobre violeta. | |
| `Color.doneRow` | `#221A3D` | Fundo da linha de série feita. | Cartão genérico. |
| `Color.partial` (laranja) | `#FF9F43` | **Parcial, recorde e aviso**: rep curta, falta, músculo abaixo de 10 séries, meta estourada, descanso no relógio, troféu, chama da sequência. | Sucesso, ação. |

Regras:

- Botão principal é giz, nunca violeta. Um só por tela.
- Cor nunca é o único sinal: junte ícone, texto ou forma (a seta em "Consistência", o "a mais" em Refeições).
- `.secondary` passa em contraste sobre os três fundos (5,5:1 ou mais). `.tertiary` não (2,4:1): só em enfeite.
- O `TabView` aplica `.tint(.done)`, então botão sem estilo, menu e aba selecionada saem violeta. Isso é a tinta de interação do sistema; não é licença para pintar coisa nova de violeta à mão.

Hoje há desvios que **não** são para copiar: `.orange`, `.red` e `.green` do sistema em avisos e no relatório; widget e relógio sem a tinta do Kilo.

## Tipografia

Só a fonte do sistema.

- **Números:** `Font.number(estilo)` = rounded, heavy, algarismos de largura fixa. "Lidos de longe, no meio da série." Use para peso, reps, tempo, contagem, calorias.
- **Texto:** estilos do sistema (`.headline`, `.subheadline`, `.body`, `.footnote`, `.caption`), para o Dynamic Type funcionar.
- **Hierarquia:** título de cartão `.headline`; apoio `.subheadline` ou `.footnote` com `.secondary`.
- **Tamanho fixo** (`.system(size:)`) só em contador gigante que já é maior que qualquer ajuste (contagem ao vivo, cronômetro, sensor). Nunca em texto.

Ao criar tela nova:

- Prefira `minHeight` a `height`; se a largura precisa ser fixa, use `@ScaledMetric`.
- `lineLimit(1)` + `minimumScaleFactor` **anula** o texto grande: o número encolhe de volta. Só use quando a linha pode também virar coluna (`ViewThatFits`, ou `dynamicTypeSize.isAccessibilitySize`).
- Tela cheia precisa rolar.
- Teste no preview em `.accessibility3`.

## Componentes

Antes de criar um, procure aqui.

| Componente | Onde | Para quê |
|---|---|---|
| `.card()` | `iOS/Style.swift` | Cartão padrão: 16 pt de respiro, largura cheia, canto 20, fundo `card`. |
| `.screen()` | idem | Fundo da tela. Em `List`, junto de `.scrollContentBackground(.hidden)`. |
| `PillButtonStyle(isPrimary:fills:)` | idem | Todo botão em pílula. `isPrimary` = giz; `fills` = largura cheia e 52 pt (senão 44). Não muda sozinho quando desabilitado. |
| `Stat` | idem | Rótulo pequeno em cima de um número. Para duas ou três colunas. |
| `RepBars`, `RepQuality` | idem | Qualidade de cada rep (violeta completa, laranja curta). |
| `Undo` + `.undoBar()` | idem | Apagar sem perguntar, com "Desfazer" por 6 s. |
| `SwipeToRemove` | idem | Arrastar para apagar fora de `List`. |
| `FigureThumbnail`, `FigureView` | idem, `Shared/` | Figura do exercício. |
| `clock()`, `.hoursAndMinutes` | idem | "24:10", "1 h 5 min". |
| `.messageAlert()` | `iOS/Hevy.swift` | Alerta simples de erro ou aviso. |
| `WorkoutNumbers`, `RecordRow` | `iOS/FinishView.swift` | Resumo de treino e linha de recorde. |
| `EntryRow`, `NutrientSummary`, `AmountEditor` | `iOS/MealsView.swift`, `AddFoodView.swift` | Refeições. |
| `MovementChart` | `Shared/` | Curva do movimento (iPhone e relógio). |
| `Mascot` | `Shared/Mascot.swift` | O Kilo. |
| `Adjuster` | `Watch/` | Menos/mais no relógio. |

Padrões: canto 20 em cartão, pílula em botão e barra de busca, 12 a 16 pt entre cartões. Ação destrutiva tem confirmação ou Desfazer. Botão só de ícone usa `Label` ou `accessibilityLabel`. Alvo de toque de pelo menos 44×44 pt.

Aba Treino:

- **Treino de hoje** é um cartão preto com as figuras da rotina em rodízio (uma rep cada, ~3 s, deslize troca à mão; parado com Reduzir Movimento e `-uiTest`). Sem figura nenhuma, o cartão de texto.
- **Semana:** "x de y nesta semana" e a sequência abrem no próprio cartão a grade de 13 semanas (violeta treinou, laranja fraco faltou) com o link para Consistência.
- Recorde e chama da sequência são violeta (foi feito); descanso na Live Activity é azul. Laranja só em alerta.

Fora do app: o widget (`Widgets/CommitmentView.swift`) usa só estilos do sistema; o escudo do Screen Time (`Extensions/WakeShield`) usa `screen`, `done` no ícone e botão giz.

## Início, chat e telas de fundo

- **Início** cabe num iPhone 16 sem rolar: arco da prontidão em três trechos (leve, normal, puxar; marcador no de hoje, laranja só no leve), a fala do Kilo numa cápsula e uma grade 2×2 (Treino, Refeições, Sono, Corpo) com sparkline na cor do assunto (some com menos de 2 valores). Sem dado de prontidão, sem arco.
- **Chat:** se a última fala é do Kilo e é curta (até 90 caracteres, sem juramento nem proposta), ele aparece grande no meio com a fala em título e a luz subindo de baixo. Quando o usuário escreve, o Kilo encolhe para o topo. Sem barra de abas; a entrada é uma cápsula de vidro com botão redondo branco.
- **Juramento, relatório e Ajustes** usam `.screen()`; linhas de Ajustes em `card`, com `.settingsSurface()`.
- **Faixa de bloqueio** fica empilhada acima das abas, sem cobrir a barra de navegação.

## O Kilo (mascote)

Um halter de uma cor só (giz). **O humor muda só os olhos**, nunca o corpo. Sempre de frente. É decorativo para o VoiceOver: o que ele "sente" precisa estar no texto ao lado.

| Humor | Olhos | Quando |
|---|---|---|
| `normal` | pílulas | Dia comum. |
| `happy` | arcos | Saiu de casa, treinou. |
| `waiting` | traços | Esperando (15h e nada, férias, IA pensando). |
| `angry` | inclinados | Hoje não pode faltar, falta a academia, punição. |

Não desenhe o Kilo de outro jeito (o ícone dele em Ajustes é o mesmo `Mascot` com `cutsEyes`).

## Movimento

- **Parado:** respira (ciclo de 3,2 s, ancorado nos pés, +2,5% de largura, −3,5% de altura) e pisca perto do fim do ciclo. 30 fps.
- **Fim do treino:** dois pulinhos (18 pt e 8 pt, spring), uma vez.
- **Contagem:** `contentTransition(.numericText())` no número.
- **Toque e conclusão:** háptico `.success` ao marcar série, adicionar comida e acabar o descanso.

**Regra: festa grande só em marco** (recorde, semana fechada, sequência redonda). No dia a dia, reação pequena: um pulo, um háptico, os olhos. Nada de confete por marcar série.

Sempre:

- Respeite **Reduzir Movimento** (`@Environment(\.accessibilityReduceMotion)`): animação em laço ou decorativa para de vez.
- Animação em laço também para com o argumento `-uiTest`, senão o XCTest nunca vê o app ocioso (veja `Mascot.swift`).

As animações de rep, espera e raiva do estudo de marca ainda não existem no app.

## Voz

O Kilo é o amigo que cobra: **caloroso e direto, provoca um pouco, nunca dá sermão nem humilha**. Escreve como mensagem de celular: 1 a 4 frases, no máximo um emoji. Fala o fato e a ação, de preferência a menor que ainda conta.

| Situação | pt-BR (das strings) |
|---|---|
| Faltou ontem | "Você faltou ontem. Hoje não tem desculpa." |
| Meta batida | "Treinos na semana: 4. Meta batida, não relaxa." |
| Último chamado | "Ainda dá tempo. Sai de casa por dez minutos e hoje conta." |
| Água | "São 18h e a água não fechou. Bebe agora." |
| Recorde | "Recorde novo. É assim que se faz." |
| Treino salvo | "Feito. O que conta é aparecer." |
| Punição | "Hoje só a academia libera. Mochila nas costas e vá." |

Como escrever:

- **Cobrança** é do Kilo (imperativo curto, "você"). **Erro e ajuste** são do app: neutros, dizem o que houve e o que fazer ("Não deu para achar onde você está. Tente de novo ao ar livre.").
- Sem "parabéns!!!", sem culpa, sem ponto de exclamação em série.
- Quando não dá mais (relatório enviado), fala de amanhã: "Hoje ficou como falta. Bora pensar em amanhã."
- A chave em `Shared/Localizable.xcstrings` é o inglês; toda string nova entra com o pt-BR.
- Texto que a Claude escreve segue o mesmo tom (`Packages/Core/Sources/Core/Coach.swift`).

## Referências

Apps para estudar no [60fps.design](https://60fps.design) antes de desenhar movimento ou tela nova:

- **Duolingo:** mascote que reage e cobra sequência sem virar ruído.
- **Opal:** bloquear apps como compromisso, com tela de bloqueio que não parece castigo de sistema.
- **Gentler Streak:** o dia de descanso como parte do plano (o contraponto gentil ao nosso tom).
- **Strong:** registrar série com o mínimo de toques.
- **Bevel:** muitos números de saúde em poucos cartões escuros legíveis.
- **Yazio:** adicionar comida rápido e mostrar quanto falta.
- **Run Receipt:** resumo de treino que dá vontade de compartilhar.

## Auditoria (2026-12-21)

Lida no código, **não testada em aparelho**; os efeitos de texto grande vêm das medidas do layout. P0 trava uma tarefa, P3 é polimento. Contrastes calculados pela fórmula da WCAG.

### P0

- [x] **Juramento não rola** · `iOS/OathView.swift:65` (a pilha) e `:126`. Com texto em tamanho de acessibilidade, ainda mais em dia de punição, o cabeçalho e os cartões tomam a tela: o texto do juramento (único `ScrollView`, `:116`) é esmagado e "Não vou hoje" pode sair da tela, sem como rolar até ele nem arrastar para fechar. **Correção:** rolar a tela inteira (cabeçalho e cartões junto com o texto) e prender "Não vou hoje" com `safeAreaInset(edge: .bottom)`.

### P1

- [x] **Anéis de macros estouram** · `iOS/MealsView.swift:179`, `:198`. Quatro anéis lado a lado com 62 pt que escalam com o texto: cabem no padrão, mas a partir de `.accessibility1` somam mais que a largura do cartão e são cortados. **Correção:** grade 2×2 quando `isAccessibilitySize`.
- [x] **Tabela de séries corta número** · `iOS/ExerciseCards.swift:149`, `:234`, `:289`. Colunas de largura fixa e campo de `height: 40` com `.title3`: com texto grande, peso e reps ficam cortados justo na hora de registrar. **Correção:** `minHeight`, larguras com `@ScaledMetric` e linha em duas alturas nos tamanhos de acessibilidade.
- [x] **`Stat` encolhe o que o usuário aumentou** · `iOS/Style.swift:75`, usado com 4 colunas em `ActiveWorkoutView.swift:241`, `WeekSection.swift:168` e `AddFoodView.swift:389`. `lineLimit(1)` + `minimumScaleFactor(0.6)` devolvem o número quase ao tamanho normal e depois põem "…". **Correção:** 2 colunas (ou empilhado) nos tamanhos de acessibilidade, sem o fator de escala.
- [x] **Botão desabilitado parece ligado** · `iOS/Style.swift:17`. `PillButtonStyle` não lê `isEnabled`; "Enviar" no relatório (`MissReviewView.swift:117`) parece pronto e não responde. `RoutineDetail.swift:73` já contorna na mão. **Correção:** `@Environment(\.isEnabled)` no estilo, opacidade 0,4, e apagar o remendo.
- [x] **Relógio apaga treino num toque** · `Watch/WatchApp.swift:68`. "Descartar" no treino não terminado apaga as séries sem perguntar (no iPhone pergunta). **Correção:** `confirmationDialog`.

### P2

- [ ] **VoiceOver perde o tipo da série** · `iOS/ExerciseCards.swift:237`. O rótulo "Opções da série N" cobre o W/F/D: não dá para saber se é aquecimento ou falha. **Correção:** `accessibilityValue` com o tipo.
- [ ] **Alvos pequenos** · enviar mensagem, ~36 pt (`CoachView.swift:172`); esconder teclado, 36×44 (`:162`); setas de semana, 28×44 (`MealsView.swift:94`, `:99`); "⋯" do exercício, 32 de altura (`ExerciseCards.swift:132`); limpar busca, só o ícone (`AddFoodView.swift:116`). **Correção:** `.frame(minWidth: 44, minHeight: 44)` + `contentShape`.
- [ ] **Violeta como texto pequeno não passa** · 4,1:1 sobre `card`, 3,5:1 sobre `raised` (mínimo 4,5). Ex.: "No Hevy" (`HistoryView.swift:53`), "Hoje: rotina" (`TrainingView.swift:102`) e botões de texto em cartões. **Correção:** um `doneText` mais claro na `Palette` (`#A78BFA` dá 6,4:1 no cartão) para texto; o `done` atual fica nos preenchimentos.
- [ ] **Dias do calendário não crescem** · círculos fixos de 34 e 36 pt (`WeekSection.swift:98`, `MealsView.swift:116`): com texto grande o número passa do círculo. **Correção:** `.dynamicTypeSize(...DynamicTypeSize.xxxLarge)` nas duas faixas.
- [x] **Widget em cor errada** · `Widgets/CommitmentView.swift:66`. `.fill(.tint)` sem tinta definida (não há `AccentColor` no `project.yml`): o dia feito sai na cor do sistema, não em violeta. **Correção:** dar `Palette.swift` ao alvo e usar `.tint(.done)`.
- [ ] **"Desfazer" some em 3 s** · `iOS/AddFoodView.swift:198`. Pouco para quem usa VoiceOver (o `undoBar` dá 6 s). **Correção:** 6 s e anunciar o aviso.
- [x] **O Kilo acha que é uma anilha amarela** · `Packages/Core/Sources/Core/Coach.swift:166`. O prompt diz "yellow 20 kg weight plate"; o app mostra um halter branco. Ele pode se descrever errado no chat. **Correção:** trocar a frase.

### P3

- [x] Preto puro na barra do chat e no relatório (`CoachView.swift:178`, `:186`; `MissReviewView.swift:85`) faz emenda com o `screen`. Usar `Color.screen`.
- [ ] Contorno de dia planejado em `.tertiary`, 2,5:1 (`WeekSection.swift:104`). Usar `.secondary`.
- [ ] O ponto de "tem comida registrada" não é falado (`MealsView.swift:126`). Pôr em `accessibilityValue`.
- [ ] `.orange`, `.red` e `.green` do sistema no lugar dos tokens (ex.: `WeekSection.swift:137`, `MissReviewView.swift:149`).
- [ ] Check de série 44×40 e chips de porção 40 pt (`ExerciseCards.swift:177`, `AddFoodView.swift:379`). Subir para 44.
