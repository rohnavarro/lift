# Coach

> Frente C do [Compromisso](compromisso.md). Pesquisa e decisões de 2026-12-20.

## Referência: Pumpy

O Pumpy não é um personagem do FitFolio: é um app à parte ([pumpyapp.si](https://pumpyapp.si/), em beta fechado), que se conecta ao FitFolio, ao Apple Saúde, ao Strava, à Claude e ao ChatGPT. O FitFolio ([fitfolio.com.br](https://fitfolio.com.br)) é o app brasileiro de treino, dieta e comunidade.

**O que o Pumpy mostra na landing page:**

- **Lema:** "Sua rotina. Uma conversa." e "Seu parceiro de treino e alimentação. No seu iPhone. Em uma conversa."
- **Tudo acontece no chat.** Você pede ("Monte um treino de musculação para mim", "Pumpy, registra meu almoço?") e a resposta vem como um cartão pronto: o treino com séries e pausas, ou a refeição com calorias e macros e o botão "Registrar no diário".
- **Notificações curtas, com título e uma linha:** "Seu treino está pronto. Um próximo passo para o seu dia." e "Uma pausa para beber água? Seu cuidado também está nos detalhes."
- **Tom:** gentil e cuidadoso, sem cobrança.
- **Painéis:** dias ativos no mês, peso e treinos por semana.
- **Comida por foto:** "Uma foto. Tudo anotado." O app estima calorias e macros, e você confere antes de salvar. O FitFolio faz o mesmo.

**O que vale pegar:**

- O chat é a tela principal do coach, e não um extra escondido.
- Respostas que viram ação: o juramento sai no chat e se salva com um toque.
- Notificação com título curto e uma frase.
- Comida por foto com confirmação antes de salvar.

**O que não vale pegar:** o tom só gentil. O Kilo precisa de um amigo que cobra.

## Identidade: Kilo

- **Nome:** Kilo. É curto, funciona em inglês e em português ("quilo") e vem da academia.
- **Personagem:** uma anilha amarela de 20 kg com dois olhos no furo do meio. É desenhada em SwiftUI, sem imagem. Os olhos mudam com o dia:
  - abertos quando hoje está em aberto;
  - felizes (arcos) quando o dia está cumprido;
  - sérios (traços retos) quando hoje é obrigatório;
  - fechados nas férias.
- **Cores:** as de `iOS/Style.swift`. A anilha usa `Color.plate`, o furo e os olhos usam `Color.onPlate`, e as falas do coach ficam em `Color.raised` sobre o fundo preto. Um balão com a borda em `plate` marca o juramento.
- **Tom:** de amigo que cobra. É caloroso e direto, provoca um pouco, mas nunca dá sermão nem humilha. Fala como mensagem de texto, em 1 a 4 frases e com no máximo um emoji. Num dia ruim, propõe o mínimo do dia (sair de casa, nem que seja para dez minutos de caminhada) em vez de deixar o dia zerar. Quando uma desculpa já apareceu antes, ele diz isso.

## Como funciona

| Peça | Onde | O que faz |
|---|---|---|
| Cliente da API | `Core/Claude.swift` | `POST /v1/messages` com a chave do Keychain (`claudeAPIKey`). Usa o modelo `claude-opus-5-5`, com `effort: low` e fallback de recusa. A frente B usa o mesmo cliente para a emergência. |
| Contexto | `Core/Coach.swift` | O prompt de sistema com a persona e os dados: semana, a meta e as férias em vigor hoje e qualquer mudança de dias de treino ou de férias que ainda não vale (ele só informa; mudar é em Ajustes), últimos 28 dias, faltas, emergências e motivos, sequência, dia de punição e o motivo, dias de treino perdidos nas últimas 3 semanas (a partir de 4 ele pergunta se a rotina deve mudar), relatórios das faltas, últimos treinos e juramento. |
| O que muda durante o dia | `CoachBrief.now` em `Core/Coach.swift` | Vai depois do prompt em cache, junto com a hora: o que você comeu e bebeu hoje, a última pesagem e o treino em andamento (séries feitas e a próxima). |
| O que ele faz no app | `Core/CoachTools.swift` + os cartões de `iOS/CoachView.swift` | Ele lê treinos, planos, refeições, água, peso e compromisso, e propõe em cartão: juramento, plano de treino, refeição, garrafas de água e começar um treino agora (um dos planos ou um feito na hora, que não vira plano). Nada muda sem o seu toque. Quando uma refeição vem em vários cartões, um botão confirma todos. |
| Mensagens do dia | `Core/Nudges.swift` + `iOS/CoachNotifications.swift` + `iOS/KiloMessages.swift` | Notificações locais com cara de mensagem do Kilo (rosto e nome dele), de um a três balões em sequência, com "Responder" e "Tô indo". O que disparou vira linha da conversa, na hora em que disparou. Horários: 10:00 em dia de treino, 11:00 quando hoje é obrigatório, 14:00 em todo dia de treino ainda em casa, 15:00 (`checkInHour`) o "e aí, o que houve?" (sair depois ainda conta) e a véspera às 21:30. Com o relatório de hoje enviado, nada mais pede para sair. Num descanso que não é obrigatório, o Kilo não cobra. Ao sair de casa ou treinar, a mensagem sai na hora e o que faltava da sequência some. Com rede, a Claude escreve; sem rede, o app usa frases prontas. |
| Melhor horário de amanhã | `Core/BestTime.swift` + `iOS/Tomorrow.swift` | Sempre de manhã, antes das 12h. Junta o WeatherKit (na casa da frente A), o dia da semana, a sequência e o sono do Apple Saúde. O despertar não muda com o clima: é o início da janela de Ajustes, e dele sai o horário de dormir. |
| Juramento | chat + `Core/Coach.swift` | Você cola a resposta do ChatGPT ([prompt](juramento-prompt.md)) e o coach propõe o juramento entre `<oath>` e `</oath>`. Um toque salva o texto em `oath` (String) no App Group, onde a frente B lê. O botão "Renovar" pede uma versão nova a partir das últimas semanas. |
| Relatório da falta | formulário da frente B; `Core/Coach.swift` + `iOS/CoachSession.swift` | O relatório (gatilhos, o que aconteceu, plano) é um formulário da frente B que a Claude julga, e é o único jeito de liberar os apps sem sair de casa. O Kilo não monta o relatório no chat. Num dia de treino ainda em casa às 15:00 (`checkInDue`), a aba do Kilo abre e ele puxa papo ("não saiu ainda, o que tá rolando?"). As 15h não são prazo: se você sair agora, ele comemora. Isso só vale antes do relatório: enviado o relatório de hoje, o dia é falta de vez, o check-in não acontece e o Kilo fala de amanhã. Embaixo do chat aparece o atalho "Escrever o relatório da falta", que abre o formulário. Quando um relatório é gravado, o Kilo comenta: reconhece os gatilhos, aponta os que se repetem nos relatórios anteriores (que estão no contexto) e reforça o plano. |
| Dia de punição | `Core/Nudges.swift` + `iOS/CoachSession.swift` | Num dia com `WeekStatus.penalty`, às 9:00 sai uma notificação e, ao abrir o app, o Kilo diz por que é dia de punição (duas faltas seguidas ou semana perdida), sem humilhar e sem amaciar, e mostra o caminho: só a academia libera os apps e o PC. |
| Rotina em questão | `Core/Coach.swift` + `iOS/CoachSession.swift` | Com `routineMisses()` em `routineMissLimit` (4) ou mais, o Kilo abre uma conversa, no máximo uma vez por semana: pergunta o que está atrapalhando, com base nos gatilhos dos relatórios, e se a rotina (seg/ter/qua/sex/sáb) deve mudar. Ele pode escrever uma proposta de rotina nova, mas não muda nada: o Rodrigo decide. |

## Ideia para depois: comida por foto

Tirar a foto do prato no chat. A Claude (visão) estima os alimentos, as calorias e os macros, você confere e salva, e o registro vai para o SparkyFitness, que roda no servidor. O coach então passa a cobrar a proteína do dia junto com o treino. Ainda não é para fazer.
