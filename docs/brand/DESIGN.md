# DESIGN do Kilo (v3, 2026-12-25)

> Leia antes de mexer em qualquer tela. Se este arquivo e o código discordarem, o código vale: corrija o arquivo no mesmo PR.

**A ideia: papel e seda.** O app é um papel morno com tinta preta. O que está vivo é seda: três tintas que se dobram devagar, na cor do humor do Kilo no topo do Início e na cor do assunto nos blocos. O que foi medido se escreve em pontos de luz. E existe **um Kilo só**, que mora no app e pula de uma tela para a outra.

O protótipo aprovado, para abrir no navegador: [`v3.html`](v3.html).

**Para quem é:** uma pessoa só, num iPhone 16, letra no tamanho normal. O iPhone é claro; relógio, widgets e tela de bloqueio continuam escuros.

Fontes: [`Shared/Palette.swift`](../../Shared/Palette.swift), [`iOS/Style.swift`](../../iOS/Style.swift), [`Shared/Mascot.swift`](../../Shared/Mascot.swift). O modelo de tela pronta é o [`iOS/HomeView.swift`](../../iOS/HomeView.swift).

## O que não se faz

- Cartão com borda fina ou sombra. Bloco é papel mais claro (`.surface`) ou seda (`.block`).
- Letra escura em cima de seda, ou branca em cima de papel. `.onSilk()` e `.onPaper()` trocam tudo de uma vez.
- Dois Kilos na mesma tela. Quem precisa dele guarda um lugar com `KiloSpot`. A foto dele na conversa não conta.
- O Kilo em cima de um número, ou uma festa que faz esperar.
- Balão no lado do usuário com frase que ele não escreveu.

## Cor diz o assunto

Cada assunto tem uma seda de três tintas (`Subject.silk`): treino violeta, comida verde, sono azul, corpo rosa. `color` é a cor chapada do assunto, para ícone e marca pequena, e muda sozinha entre papel e seda.

O humor (`Heat`, regra em `Core/DayFacts.swift`): `calm` `#2747F5`, `warm` `#E8730C`, `hot` `#E3202B`, `done` `#7A3FF2`. Descanso, férias e relatório enviado ficam em `calm`.

Cores com um sentido só: `.done` violeta = feito; `.record` dourado = recorde pessoal; `.partial` laranja = alerta; `.plate` = a ação principal, uma por tela (tinta no papel, giz na seda). Fundo de tudo: `.screen` `#EFEDE8`.

## Letra

- `.poster(n)`: SF Pro black comprimida. O número ou o nome que manda na tela ou no bloco. Um por bloco.
- `Dots`: o número medido que manda na tela (quilos, horas dormidas, calorias, descanso), em pontos de luz que trocam um a um. `TaggedSentence` põe os números de uma frase em etiquetas acesas.
- `.figure(estilo)`: os outros números, na mesma letra condensada.
- `.kilo(estilo)`: o que o Kilo diz fora da conversa.
- O resto é a fonte do sistema.

## O bloco é o gráfico

Refeições enche de verde conforme se come; o sono são as barras das noites encostadas na borda; o corpo é a linha do peso. Nada de miniatura de gráfico no canto de um cartão.

## A conversa

- Os avisos **são** mensagens do Kilo: de um a três balões curtos, com a cara do humor dele, e entram na conversa na hora em que dispararam (`iOS/KiloMessages.swift`). Dá para responder da tela bloqueada.
- Balões do mesmo lado ficam juntos (3 pt); a foto e o bico só no último. Hora só depois de uma hora de silêncio.
- Voz: minúscula, seca, com o número de verdade (a sequência que zera, a falta que entra). Caixa alta só na vitória. Nunca corpo, peso ou caráter. No período de teste, nenhuma frase diz que algo está travado.

## O Kilo (mascote)

Um halter de tinta, com olhos de papel. No relógio e nos widgets, ao contrário. **O humor muda só os olhos**, que também olham em volta e piscam. É decorativo para o VoiceOver: o que ele "sente" ou diz precisa estar no texto ao lado.

Ele interage (`iOS/KiloLife.swift`): troca de aba pulando, pisa no botão Iniciar quando ninguém aperta, anda na linha do gráfico aberto, mergulha na água, carimba a série feita e dá para pegar, arrastar e jogar. No treino ele é a barra, e ganha uma anilha por série. As frases dele são de duas a cinco palavras.

| Humor | Olhos | Quando |
|---|---|---|
| `normal` | pílulas | Dia comum. |
| `happy` | arcos | Saiu de casa, treinou. |
| `waiting` | traços | Esperando (15h e nada, férias, IA pensando). |
| `sleepy` | fechados | Na tela de Sono, noite ruim ou curta. |
| `angry` | inclinados | Hoje não pode faltar, falta a academia, punição. |
| `surprised`, `pushing`, `dizzy` | por um instante | Pousou, está levantando, levou um tombo. |

Não desenhe o Kilo de outro jeito (o ícone dele em Ajustes é o mesmo `Mascot` com `cutsEyes`).

Como escrever:

- **Cobrança** é do Kilo (imperativo curto, "você"). **Erro e ajuste** são do app: neutros, dizem o que houve e o que fazer ("Não deu para achar onde você está. Tente de novo ao ar livre.").
- Sem "parabéns!!!" fora da vitória.
- Quando não dá mais (relatório enviado), fala de amanhã: "Hoje ficou como falta. Bora pensar em amanhã."
- A chave em `Shared/Localizable.xcstrings` é o inglês; toda string nova entra com o pt-BR.
- Texto que a Claude escreve segue o mesmo tom (`Packages/Core/Sources/Core/Coach.swift`).

## Movimento

- Número troca com `.contentTransition(.numericText())`; preenchimento usa mola; toque que conta tem vibração.
- Nada se repete sozinho, fora a respiração do Kilo, a figura do exercício e a seda, e os três param fora da tela.
- Parado com Reduzir Movimento e em `-uiTest`. Festa grande só em marco.

O que dá vida está em [`iOS/Life.swift`](../../iOS/Life.swift):

- `.kiloMove(_:on:)`: o Kilo reage **uma vez** quando algo acontece. `lift` (série feita, comida anotada, toque nele), `flip` (só recorde e meta), `nag` (enrolou), `nod` (anotado). O corpo se mexe; a cara continua sendo o humor.
- `Liquid`: bloco que enche de líquido (comida, água) e balança quando muda.
- `.entering($isIn)`: o gráfico se desenha quando a tela aparece. `Counting` faz o número contar até o valor.
- `PosterShare`: o resumo do treino vira imagem para mandar.
- Nada disso faz esperar: o toque vale na hora e a animação corre por cima, em menos de 1 s.
- Para ver em movimento: a etiqueta `film` no PR grava um vídeo por teste de `UITests/Phone/FilmTests.swift`.

## Velocidade é parte do desenho

No `body` não entra leitura de arquivo, imagem, `DateFormatter` nem conta sobre o histórico inteiro. Lista comprida é preguiçosa.

## Componentes

| Componente | Para quê |
|---|---|
| `Silk`, `.silkTop(_:)`, `.block(_:)`, `.onSilk()`, `.onPaper()` | A seda: topo de tela, bloco de um assunto, e o que se escreve nela |
| `Backdrop`, `.screen(_:)` | Papel com um sopro da cor do assunto, nas telas de dentro |
| `Dots`, `TaggedSentence` | Número medido; frase com os números acesos |
| `KiloSpot`, `KiloActor`, `.kiloTarget(_:_:)` | O lugar dele numa tela; ele no ar; onde ele pode pular |
| `StoryBlock` | Bloco do Início que abre no lugar e mostra os últimos dias |
| `WorkoutStage` | O treino, um exercício por vez, com todas as séries |
| `.surface(_:cornerRadius:)`, `.card()` | Bloco chapado, canto 28 |
| `KiloAvatar` | A foto do Kilo, na cor do humor |
| `PillButtonStyle(isPrimary:fills:)` | Botão; `isPrimary` é `.plate` |
| `Stat`, `RepBars`, `RepQuality`, `Undo`, `SwipeToRemove`, `FigureView`, `ExerciseHero` | Como o nome diz |
| `ExerciseModelView` | O exercício em 3D, com os erros comuns; um por tela, porque cada um é uma cena do RealityKit |
