# DESIGN do Kilo (v2, 2026-12-23)

> Leia antes de mexer em qualquer tela. Se este arquivo e o código discordarem, o código vale: corrija o arquivo no mesmo PR.

**A ideia: o app tem o humor do Kilo.** O céu do Início e a cara dele mudam com o dia: azul de manhã, âmbar às 11h, vermelho às 14h em casa, violeta depois de treinar. O resto é direto: blocos chapados na cor do assunto e um número enorme por tela.

**Para quem é:** uma pessoa só, num iPhone 16, tema escuro, letra no tamanho normal.

Fontes: [`Shared/Palette.swift`](../../Shared/Palette.swift), [`iOS/Style.swift`](../../iOS/Style.swift), [`Shared/Mascot.swift`](../../Shared/Mascot.swift). O modelo de tela pronta é o [`iOS/HomeView.swift`](../../iOS/HomeView.swift).

## O que não se faz

- Cartão com gradiente de preto para cinza, borda fina ou sombra. Era o visual antigo.
- Pilha de cartões iguais. O conteúdo fica na própria tela; bloco é só o que é gráfico ou o que se aperta.
- Título no topo das abas (Início, Treino, Refeições, Sono).
- O Kilo solto na tela. Ele está em pé em cima de alguma coisa, ou é a foto de quem fala.
- Balão no lado do usuário com frase que ele não escreveu.

## Cor diz o assunto

| Assunto | `deep` (o bloco) | `fill` (o desenho) | `color` (hoje, o último) |
|---|---|---|---|
| `Subject.training` | `#1F1147` | `#5B34C9` | `#8B5CF6` |
| `Subject.food` | `#0A3A20` | `#1F9A50` | `#4ADE80` |
| `Subject.sleep` | `#0C2A66` | `#2C5BAE` | `#6FB0FF` |
| `Subject.body` | `#4A1033` | `#93386B` | `#FF7AB0` |

O humor (`Heat`, regra em `Core/DayFacts.swift`): `calm` `#2747F5`, `warm` `#E8730C`, `hot` `#E3202B`, `done` `#7A3FF2`. Descanso, férias e relatório enviado ficam em `calm`.

Cores com um sentido só: `.done` violeta = feito; `.record` dourado = recorde pessoal; `.partial` laranja = alerta; `.plate` giz = a ação principal, uma por tela. Fundo de tudo: `.screen` `#07050A`, com `.screen(.food)` para acender o topo na cor do assunto.

## Letra

- `.poster(n)`: SF Pro black comprimida. O número ou o nome que manda na tela ou no bloco. Um por bloco.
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

Um halter de uma cor só (giz). **O humor muda só os olhos**, nunca o corpo. Sempre de frente. É decorativo para o VoiceOver: o que ele "sente" precisa estar no texto ao lado.

| Humor | Olhos | Quando |
|---|---|---|
| `normal` | pílulas | Dia comum. |
| `happy` | arcos | Saiu de casa, treinou. |
| `waiting` | traços | Esperando (15h e nada, férias, IA pensando). |
| `sleepy` | fechados | Na tela de Sono, noite ruim ou curta. |
| `angry` | inclinados | Hoje não pode faltar, falta a academia, punição. |

Não desenhe o Kilo de outro jeito (o ícone dele em Ajustes é o mesmo `Mascot` com `cutsEyes`).

Como escrever:

- **Cobrança** é do Kilo (imperativo curto, "você"). **Erro e ajuste** são do app: neutros, dizem o que houve e o que fazer ("Não deu para achar onde você está. Tente de novo ao ar livre.").
- Sem "parabéns!!!" fora da vitória.
- Quando não dá mais (relatório enviado), fala de amanhã: "Hoje ficou como falta. Bora pensar em amanhã."
- A chave em `Shared/Localizable.xcstrings` é o inglês; toda string nova entra com o pt-BR.
- Texto que a Claude escreve segue o mesmo tom (`Packages/Core/Sources/Core/Coach.swift`).

## Movimento

- Número troca com `.contentTransition(.numericText())`; preenchimento usa mola; toque que conta tem vibração.
- Nada se repete sozinho, fora a respiração do Kilo, a figura do exercício e o céu, e os três param fora da tela.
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
| `Sky`, `Backdrop`, `.screen(_:)` | Céu do Início; fundo das outras telas |
| `.surface(_:cornerRadius:)`, `.card()` | Bloco chapado, canto 28 |
| `KiloAvatar` | A foto do Kilo, na cor do humor |
| `WeekDots` | A semana em sete pontos |
| `PillButtonStyle(isPrimary:fills:)` | Botão; `isPrimary` é giz |
| `Stat`, `RepBars`, `RepQuality`, `Undo`, `SwipeToRemove`, `FigureView`, `ExerciseHero` | Como o nome diz |
| `ExerciseModelView` | O exercício em 3D, com os erros comuns; um por tela, porque cada um é uma cena do RealityKit |
