# Plano do Kilo

> Documento vivo. Atualizado a cada tarefa iniciada, mergeada ou repensada. Última atualização: 2026-12-25.
> Base: [melhorias.md](melhorias.md) e o estado em [README.md](README.md).

## Como o plano anda

- **Quem planeja e revisa:** Claude Opus (thread principal). Escreve o pedido de cada tarefa, revisa o diff, acompanha o CI e mergeia na `next` quando está verde.
- **Quem executa:** Claude Sonnet, uma tarefa por agente, cada um na própria worktree e no próprio PR para a `next`. Tarefas mecânicas (textos, renomear) podem ir para o Haiku.
- **Quantas ao mesmo tempo:** no máximo 3, porque o servidor tem pouca RAM e os testes do Swift rodam em Docker com 3 GB.
- **Pronto é:** testes do Core e do servidor passando, CI verde (ele compila o app no macOS), documentação em `docs/app/` atualizada no mesmo PR, e este plano atualizado.
- **Testes de interface:** rodam depois do merge na `next` (`.github/workflows/ui.yml`), para não segurar os PRs. PR que muda telas ou `UITests/` ganha a etiqueta `ui` e espera por eles. Se quebrarem na `next`, consertar vem antes da próxima tarefa e do TestFlight.
- **O que só o Rodrigo faz:** testar no iPhone e no relógio, deploy do servidor no Coolify do cacatua, merge `next` → `main`, TestFlight.
- **Decisões do Rodrigo (2026-12-21):**
  - O Opus mergeia na `next` sozinho depois de revisar e o CI passar.
  - Sem rede, o relatório libera em 3 h num dia normal; num dia de punição, sem rede não libera.
  - Mudar casa ou academia só vale a partir do dia seguinte, fica registrado e vai para o servidor.
  - Os 42 alimentos pessoais do MyFitnessPal saem do repositório público e passam a morar no servidor do Kilo.
  - O dia passa a ser assinado no iPhone (1.4), os Ajustes ficam mais simples (3.5), férias e dias de treino ficam configuráveis (4.5) e o painel de dados sai (5.2).
  - 2.7 fica como está: o Rodrigo quase nunca fica sem rede.

Legenda: ⬜ a fazer · 🔄 em andamento · 👀 em revisão · ✅ mergeado · 📱 precisa de teste no aparelho · ❓ precisa de decisão

## Onda 1: fechar os furos do compromisso

| # | Tarefa | Modelo | Estado | PR |
|---|---|---|---|---|
| 1.1 | Relatório sem rede: 3 h num dia normal, sem liberação num dia de punição; texto do relatório marcado como dado para a Claude julgar (sem injeção de instruções) | Sonnet | ✅ | [#17](https://github.com/rohnavarro/lift/pull/17) |
| 1.2 | Casa e academia: mudança vale a partir de amanhã, fica registrada e vai para o servidor | Sonnet | ✅ | [#18](https://github.com/rohnavarro/lift/pull/18) |
| 1.3 | Servidor: fuso padrão São Paulo; proxy da Claude só aceita os modelos do app | Sonnet | ✅ | [#16](https://github.com/rohnavarro/lift/pull/16) |
| 1.4 | Dia assinado no iPhone (chave no Secure Enclave); o servidor só aceita dia assinado | Opus planeja, Sonnet faz | ✅ 📱 | [#47](https://github.com/rohnavarro/lift/pull/47) |

## Onda 2: o que trava ou contradiz

| # | Tarefa | Modelo | Estado | PR |
|---|---|---|---|---|
| 2.1 | Câmera negada: o juramento passa por tempo; "Não vou hoje" sempre alcançável | Sonnet | ✅ 📱 | [#34](https://github.com/rohnavarro/lift/pull/34) |
| 2.2 | Dia de punição: widget, Kilo e avisos só dizem "cumprido" com a prova que libera | Sonnet | ✅ | [#19](https://github.com/rohnavarro/lift/pull/19) |
| 2.3 | Gravar a prova "treino" ao salvar um treino com séries contadas | Sonnet | ✅ | [#20](https://github.com/rohnavarro/lift/pull/20) |
| 2.4 | Relatório cedo × Kilo das 15h: um texto só, coerente | Sonnet | ✅ 📱 | [#32](https://github.com/rohnavarro/lift/pull/32) |
| 2.5 | Envio ao servidor com o celular bloqueado (Keychain depois do primeiro desbloqueio) e saída de casa logo após reiniciar | Sonnet | ✅ 📱 | [#36](https://github.com/rohnavarro/lift/pull/36) |
| 2.6 | Aviso das 21h30 enxerga amanhã obrigatório pela semana e pela punição | Sonnet | ✅ 📱 | [#32](https://github.com/rohnavarro/lift/pull/32) |
| 2.7 | Relatório de ontem sem rede: a tela cheia prende até 3 h, mesmo já na academia. Liberar ao sair de casa ou encurtar a espera? | Sonnet | ✅ fica como está | |
| 2.8 | Widget depois do relatório: ainda pode dizer "hoje é obrigatório" num dia que já virou falta | Sonnet | ✅ 📱 | [#35](https://github.com/rohnavarro/lift/pull/35) |

## Onda 3: experiência de uso

| # | Tarefa | Modelo | Estado | PR |
|---|---|---|---|---|
| 3.1 | Balança: sexo padrão igual na tela e na fórmula, aviso sem altura, peso no Apple Saúde, apagar pesagem | Sonnet | ✅ 📱 | [#38](https://github.com/rohnavarro/lift/pull/38) |
| 3.2 | Refeições: meta acompanha peso e objetivo; estimativa repetida vira "os de sempre"; erro legível | Sonnet | ✅ | [#21](https://github.com/rohnavarro/lift/pull/21) |
| 3.3 | Alimentos pessoais: tirar os 42 do `foods.json`, guardar no servidor, o app puxa como "seus alimentos" | Sonnet | ✅ | [#31](https://github.com/rohnavarro/lift/pull/31) |
| 3.4 | "Lift" → "Kilo" nos textos, `PRIVACY.md` em dia (refeições, Open Food Facts, balança, Saúde) | Haiku | ✅ | [#37](https://github.com/rohnavarro/lift/pull/37) |
| 3.5 | Ajustes mais simples e fácil de achar | Opus desenha | ✅ 📱 | [#46](https://github.com/rohnavarro/lift/pull/46) |
| 3.6 | Escudo do Screen Time diz "academia" num dia de punição | Sonnet | ✅ 📱 | [#35](https://github.com/rohnavarro/lift/pull/35) |

## Onda 4: código e testes

| # | Tarefa | Modelo | Estado | PR |
|---|---|---|---|---|
| 4.1 | Lógica da manhã (`WakeShared`, liberação do relatório, visita à academia, envio ao servidor) movida para o Core, com testes | Sonnet | ✅ | [#43](https://github.com/rohnavarro/lift/pull/43) |
| 4.2 | Um motor de treino só (relógio sozinho e com iPhone) | Opus planeja, Sonnet faz | ⬜ 📱 | |
| 4.3 | Correções de reps chegam às gravações, para a calibração aprender | Sonnet | ✅ | [#39](https://github.com/rohnavarro/lift/pull/39) |
| 4.4 | Treino só no iPhone também vai para o Apple Saúde | Sonnet | ✅ 📱 | [#44](https://github.com/rohnavarro/lift/pull/44) |
| 4.5 | Férias e dias de treino configuráveis, sem build novo | Sonnet | ✅ 📱 | [#50](https://github.com/rohnavarro/lift/pull/50) |
| 4.6 | Análise em Python alcança a versão Swift | Sonnet | ✅ | [#26](https://github.com/rohnavarro/lift/pull/26) |

## Onda 5: produto

| # | Tarefa | Quem | Estado | PR |
|---|---|---|---|---|
| 5.1 | Sono (PR #14): revisar, testar no aparelho, mergear | Opus revisa, Rodrigo testa | ✅ 📱 | [#14](https://github.com/rohnavarro/lift/pull/14) |
| 5.2 | Painel dos seus dados: página de gráficos no próprio servidor do Kilo (sem Datasette nem Metabase) | Sonnet + deploy do Rodrigo | ✅ | [#49](https://github.com/rohnavarro/lift/pull/49) |
| 5.3 | Programa do PC (Arch) que lê o comprovante | Rodrigo, ou Sonnet se pedir | ⬜ | |
| 5.4 | Medir o acerto da contagem com gravações reais | Rodrigo grava, Sonnet analisa | ⬜ 📱 | |
| 5.5 | TestFlight e App Store | Rodrigo | ⬜ | |

## Onda 6: repaginada (feedback do Rodrigo usando o app, 2026-12-21)

| # | Tarefa | Modelo | Estado | PR |
|---|---|---|---|---|
| 6.1 | Casca: abas só com ícone, Kilo como ícone da aba, sem aba Histórico, sem títulos grandes, Kilo animado, treino em andamento fixo embaixo, balão do "descartar treino" no lugar certo, balança dentro de Refeições | Sonnet | ✅ 📱 | [#22](https://github.com/rohnavarro/lift/pull/22) |
| 6.2 | Aba Treino: semana colorida (treinou, faltou, descanso, punição) com sequência, resumo do dia (calorias e passos do Saúde, volume, séries, recordes), histórico dentro do treino, prévia da rotina com músculos antes de começar, apagar com arrasto inteiro | Sonnet | ✅ 📱 | [#24](https://github.com/rohnavarro/lift/pull/24) |
| 6.3 | Treino ativo: um exercício por vez com "Próximo" embaixo; lista completa vira segundo modo | Sonnet | ✅ 📱 | [#23](https://github.com/rohnavarro/lift/pull/23) |
| 6.4 | Fim do treino como Hevy/Fitfolio (músculos, volume, duração, recordes); motor de recordes no Core; importar histórico do Hevy para os recordes; tela de consistência (frequência, duração média, séries, músculos mais treinados) | Sonnet, em cima do #24 | ✅ 📱 | [#27](https://github.com/rohnavarro/lift/pull/27) |
| 6.5 | Kilo coach que puxa a conversa: recado do dia no topo ("hoje é treino de X, faltou ontem"), notificações exigentes, olha sono e o app todo, fala pouco e cobra muito | Opus desenha, Sonnet faz | ✅ 📱 | [#25](https://github.com/rohnavarro/lift/pull/25) |
| 6.6 | Água por garrafa de 2 L (não ml): botão de +1 garrafa em Refeições, aviso às 13h se não tiver 2 garrafas e às 18h se faltar a meta; sem integração com o PC | Sonnet | ✅ 📱 | [#28](https://github.com/rohnavarro/lift/pull/28) |
| 6.7 | Rotina com dias fixos da semana (seg Upper 1, ter Lower 1, qui Upper 2, sex Lower 2): o Kilo cobra o treino certo e a aba Treino mostra o de hoje | Sonnet | ✅ 📱 | [#29](https://github.com/rohnavarro/lift/pull/29) |
| 6.8 | Treino do dia segue os dias do compromisso (seg, ter, qua, sex, sáb; rotina sem dia vai pelo rodízio); avisos só quando valem (acionáveis, ainda pendentes, sem repetir), sem limite fixo de 4; corrige o furo do limite | Sonnet | ✅ 📱 | [#33](https://github.com/rohnavarro/lift/pull/33) |

## Onda 7: acabamento por referência (2026-12-21)

Referências: [60fps.design](https://60fps.design/) (Duolingo, Opal, Gentler Streak, Strong, Bevel, Yazio, Run Receipt) e o processo do [impeccable.style](https://impeccable.style/) (regras de marca num arquivo só; auditoria P0–P3). Regra comum: festa grande só no marco; no dia a dia, reação pequena.

| # | Tarefa | Modelo | Estado | PR |
|---|---|---|---|---|
| 7.1 | Fim do treino em sequência (Duolingo): números, recordes e músculos entram um de cada vez, com uma vibração leve a cada card e mais forte num recorde; sem animação com Reduzir Movimento | Sonnet | ✅ 📱 | [#40](https://github.com/rohnavarro/lift/pull/40) |
| 7.2 | Marco da semana: quando a semana do compromisso fecha completa, o card da semana comemora uma vez (Kilo feliz + haptic); dias comuns ficam quietos | Sonnet | ✅ 📱 | [#41](https://github.com/rohnavarro/lift/pull/41) |
| 7.3 | `docs/brand/DESIGN.md`: cores, tipografia, componentes, movimento e voz num arquivo só, tirado da `Palette`, da `Style` e de `docs/brand`; auditoria P0–P3 de acessibilidade (texto grande, toque, VoiceOver) como lista no fim | Sonnet | ✅ | [#42](https://github.com/rohnavarro/lift/pull/42) |
| 7.4 | Tom do bloqueio e do dia de punição como Opal e Gentler Streak: cobrar sem humilhar | Opus desenha | ❓ Rodrigo olha os shots do Opal e do Gentler Streak no 60fps antes | |
| 7.5 | Corrigir o P0 e os P1 da auditoria: juramento, macros, tabela de séries, botão desativado apagado, "Descartar" do relógio pergunta antes | Sonnet, Opus fechou | ✅ 📱 | [#45](https://github.com/rohnavarro/lift/pull/45) |

## Onda 8: esforço da série e dados no banco (2026-12-21)

Plano completo em [esforco.md](esforco.md). Regra do Rodrigo: tudo que é pessoal dele vai para o banco do servidor do Kilo, nunca para o repositório, que é público.

| # | Tarefa | Modelo | Estado | PR |
|---|---|---|---|---|
| 8.1 | Medir a velocidade de cada rep e a queda na série (T1) | Opus planeja, Sonnet faz | ✅ | [#52](https://github.com/rohnavarro/lift/pull/52) |
| 8.2 | Script que lê as séries do banco e diz se dá para estimar o esforço (T2) | Sonnet | ✅ | [#53](https://github.com/rohnavarro/lift/pull/53) |
| 8.3 | Perguntar "Dava mais quantas?" no relógio e no iPhone (T3) | Sonnet | ✅ 📱 | [#54](https://github.com/rohnavarro/lift/pull/54) |
| 8.4 | Gravar 12 séries (3 exercícios, 3 até a falha e 1 folgada em cada) | Rodrigo | ⬜ 📱 | |
| 8.5 | Modelo por exercício, estimativa e sugestão de carga (T4 e T5) | Sonnet | ⬜ só se 8.4 passar | |
| 8.6 | Refeições, água, conversa com o Kilo e recordes do Hevy no banco | Sonnet | ✅ 📱 | [#55](https://github.com/rohnavarro/lift/pull/55) |

## Onda 9: telas mais limpas (2026-12-21)

Pedido do Rodrigo: as telas estão poluídas. A aba Início resume treino, refeições e sono, mostra a prontidão e é onde o Kilo fala (a conversa abre dali, sem aba própria). Cada outra aba mostra só o necessário; o que é configuração fica atrás de um ícone. Ordem do merge: 9.1, 9.2, 9.3.

| # | Tarefa | Modelo | Estado | PR |
|---|---|---|---|---|
| 9.1 | Aba Início, com o Kilo dentro | Sonnet 5.6 | ✅ | [#58](https://github.com/rohnavarro/lift/pull/58) |
| 9.2 | Treino e Sono só com o necessário | Sonnet 5.6 | ✅ | [#59](https://github.com/rohnavarro/lift/pull/59) |
| 9.3 | Refeições: um cartão de nutrição, água em litros, meta e balança num menu | Sonnet 5.6 | ✅ | [#60](https://github.com/rohnavarro/lift/pull/60) |
| 9.4 | Atividade ao Vivo e Dynamic Island do treino (série, descanso, botões), widget médio do próximo treino | Sonnet 5.6 | ✅; 📱 cartão da tela bloqueada, widget e botões "+30 s" e "Pular" da ilha ("Série feita" visto funcionando no simulador) | [#61](https://github.com/rohnavarro/lift/pull/61) |
| 9.5 | Visual premium no app todo (telas, treino em andamento, juramento, Ajustes, ilha e widgets): fundo preto com uma luz só, blocos escuros, números finos, uma cor por assunto. Início com arco de prontidão e quatro blocos (Treino, Refeições, Sono, Corpo), conversa com o Kilo no centro, grade de constância no Treino, treino de hoje como banner com as figuras dos exercícios em carrossel automático, sem nome nem miniaturas. Luz azul, violeta quando o dia está cumprido, laranja só em alerta (decidido pelo Rodrigo). Entra depois da 9.1 à 9.3 | Sonnet 5.6 | ✅; 📱 ritmo do carrossel | [#62](https://github.com/rohnavarro/lift/pull/62) |
| 9.6 | Falar com o Kilo por voz, com botão próprio e transcrição do iOS 26 (`SpeechAnalyzer`) | | ⬜ depois; por ora, o ditado do teclado do iPhone | |

## Onda 10: o próximo treino (madrugada de 2026-12-22)

O que se sente no treino e na manhã seguinte. O Rodrigo autorizou a noite inteira, até o TestFlight; nada aqui mexe nas regras do compromisso.

| # | Tarefa | Modelo | Estado | PR |
|---|---|---|---|---|
| 10.1 | Carga digitada uma vez vale para as séries seguintes, e dá para pôr a carga no relógio, durante o descanso | Opus 5.6 | ✅ 📱 | [#68](https://github.com/rohnavarro/lift/pull/68) |
| 10.2 | Barra de descanso com +30 s e Pular, e aviso do fim do descanso com o iPhone bloqueado | Opus 5.6 | ✅ 📱 | [#68](https://github.com/rohnavarro/lift/pull/68) |
| 10.3 | Recorde marcado na série, na hora | Opus 5.6 | ✅ | [#68](https://github.com/rohnavarro/lift/pull/68) |
| 10.4 | Treino esquecido aberto: lembrete em 30 min e duração até a última série | Opus 5.6 | ✅ 📱 | [#68](https://github.com/rohnavarro/lift/pull/68) |
| 10.5 | Treino concluído no relógio mostra o resumo no iPhone | Opus 5.6 | ✅ 📱 | [#68](https://github.com/rohnavarro/lift/pull/68) |
| 10.6 | O Kilo sabe as rotinas, os dias delas e o treino de hoje; o aviso da manhã diz qual é | Opus 5.6 | ✅ 📱 | [#68](https://github.com/rohnavarro/lift/pull/68) |

## Onda 11: evolução do exercício (manhã de 2026-12-22)

O que acontece depois do treino: ver se cada exercício está andando, em palavras, sem número técnico.

| # | Tarefa | Modelo | Estado | PR |
|---|---|---|---|---|
| 11.1 | Evolução de cada exercício (veredito, gráfico da melhor série, dia a dia), aberta pelo Histórico, pelo treino salvo, pela rotina e durante o treino | Opus 5.6 | ✅ 📱 | [#71](https://github.com/rohnavarro/lift/pull/71) |
| 11.2 | Pôr ou corrigir a carga de um treino já salvo | Opus 5.6 | ✅ 📱 | [#71](https://github.com/rohnavarro/lift/pull/71) |
| 11.3 | O descanso do relógio mostra a série contra a da última vez | Opus 5.6 | ✅ 📱 | [#71](https://github.com/rohnavarro/lift/pull/71) |

## Onda 12: Kilo v2 (2026-12-23)

O Rodrigo: o app funciona muito bem, mas é feio, lento em algumas telas, a conversa parece aleatória e os avisos não ameaçam. Pesquisa de campo em apps de treino, saúde, comida, sono e coach, sistema visual novo ([DESIGN.md](../brand/DESIGN.md)) e as telas refeitas em cima dele.

| # | Tarefa | Modelo | Estado | PR |
|---|---|---|---|---|
| 12.1 | Base visual (cor por assunto, céu com o humor do Kilo, letra condensada) e Início novo, sem cabeçalho | Opus 5.6 | ✅ 📱 | [#76](https://github.com/rohnavarro/lift/pull/76) |
| 12.2 | Conversa como app de mensagem; avisos viram mensagens do Kilo nela, com o rosto dele, em rajada e com resposta; textos mais duros | Opus 5.6 | ✅ 📱 | [#76](https://github.com/rohnavarro/lift/pull/76) |
| 12.3 | Treino, descanso, resumo, Dynamic Island e "Cadê você?" | Sonnet 5.6 | ✅ 📱 | [#79](https://github.com/rohnavarro/lift/pull/79) |
| 12.4 | Refeições sem cabeçalho e adicionar comida | Sonnet 5.6 | ✅ 📱 | [#77](https://github.com/rohnavarro/lift/pull/77) |
| 12.5 | Sono sem cabeçalho, Corpo, Ajustes e juramento | Sonnet 5.6 | ✅ 📱 | [#78](https://github.com/rohnavarro/lift/pull/78) |
| 12.6 | Velocidade: datas sem `DateFormatter`, arquivos lidos fora da tela, nada pesado no desenho | todos | ✅ 📱 | [#76](https://github.com/rohnavarro/lift/pull/76) |

## Onda 13: dar vida (2026-12-23)

O Rodrigo curtiu a cara nova e pediu o toque que falta: vida nas telas principais. Base em `iOS/Life.swift`.

| # | Tarefa | Modelo | Estado | PR |
|---|---|---|---|---|
| 13.1 | Base: movimentos do Kilo, líquido, entrada dos gráficos, vídeo das telas no GitHub | Opus 5.6 | ✅ 📱 | [#80](https://github.com/rohnavarro/lift/pull/80) |
| 13.2 | Treino em andamento: marcar a série, descanso, Kilo reagindo | Sonnet 5.6 | ✅ 📱 | [#81](https://github.com/rohnavarro/lift/pull/81) |
| 13.3 | Início: card que vira a tela, frase curta em letra grande, sem bloco vazio | Sonnet 5.6 | ✅ 📱 | [#82](https://github.com/rohnavarro/lift/pull/82) |
| 13.4 | Aba Treino viva e resumo do treino como pôster para mandar | Sonnet 5.6 | ✅ 📱 | [#83](https://github.com/rohnavarro/lift/pull/83) |
| 13.5 | Refeições vivas e telas vazias | Sonnet 5.6 | ✅ 📱 | [#85](https://github.com/rohnavarro/lift/pull/85) |
| 13.6 | Sono e Corpo vivos e telas vazias | Sonnet 5.6 | ✅ 📱 | [#84](https://github.com/rohnavarro/lift/pull/84) |

## Histórico

- 2026-12-23: onda 13 (dar vida) pronta no #80. Junto, dois consertos antigos: o teclado cobria a série em que se digita, e o bloco do sono dizia "Durma com o relógio" antes de a noite carregar.
- 2026-12-21: #45 (7.5) mergeado na `next`. Rodrigo decidiu: o app é só para o iPhone 16 dele, com letra normal; o que sobrou da auditoria sobre texto grande e VoiceOver não entra. Os testes de tela rodam num simulador de iPhone 16.
- 2026-12-21: #41 (7.2, semana feita) mergeado na `next`. 7.1–7.3 prontos; 7.4 espera o Rodrigo.
- 2026-12-21: #42 (7.3, `docs/brand/DESIGN.md` + auditoria) mergeado na `next`. Os itens da auditoria ficam como lista de tarefas no próprio DESIGN.md.
- 2026-12-21: #40 (7.1, fim do treino em sequência) mergeado na `next`. 7.2 abriu o #41 ("semana feita" = meta da semana batida, qualquer dia conta; espera a academia em dia de punição). 7.3 abriu o #42 (DESIGN.md + auditoria: 1 P0, 5 P1).
- 2026-12-21: onda 7 (acabamento por referência: 60fps.design e impeccable.style) criada; 7.1, 7.2 e 7.3 começaram com o Sonnet. 7.4 espera o Rodrigo olhar as referências.
- 2026-12-21: plano criado; documentação em `docs/app/` (PR #15).
- 2026-12-21: onda 1 começou: 1.1, 1.2 e 1.3 com o Sonnet.
- 2026-12-21: 1.3 (#16) e 1.1 (#17) revisados, esperando CI; 2.2 e 2.3 começaram.
- 2026-12-21: #18, #19 e #20 revisados. No #18 o Opus fechou o furo da RedFit padrão (só no dia em que a casa é marcada a primeira vez um lugar novo vale na hora). No #20, o treino só vira prova se o dia já tem saída de casa (academia em dia de punição).
- 2026-12-21: 3.2 (refeições) e 4.6 (análise em Python) começaram; o resto do compromisso espera os PRs da onda 1 entrarem, para não dar conflito.
- 2026-12-21: onda 6 (repaginada) criada a partir do feedback ao vivo; 6.1, 6.2 e 6.3 começaram em paralelo, cada um em arquivos diferentes para não dar conflito.
- 2026-12-21: #16 (1.3) e #17 (1.1) mergeados na `next`. O servidor precisa de deploy no Coolify para o #16 valer.
- 2026-12-21: 6.1 abriu o #22; 6.5 (Kilo que puxa a conversa) começou em cima do #22.
- 2026-12-21: 6.3 abriu o #23 (um exercício por vez; a última série leva ao próximo). Conferir no aparelho se arrastar numa série apaga em vez de trocar de exercício.
- 2026-12-21: 6.2 abriu o #24 (apagar com arrasto inteiro desfaz em 6 s em vez de perguntar). 6.4 começou em cima do #24. O #22 já compila no CI.
- 2026-12-21: #19 (2.2) mergeado na `next`.
- 2026-12-21: 6.5 abriu o #25 (em cima do #22). ❓ Rotina não tem dia da semana, então o "hoje é Push" é palpite: a rotina feita há mais tempo.
- 2026-12-21: 4.6 em revisão (#26): o Python conta igual ao Swift nos 29 fixtures; os números de acerto ainda são de dados sintéticos (falta 5.4).
- 2026-12-21: 6.4 abriu o #27 (o Hevy traz só os recordes, não os treinos). Os PRs da onda 6 conflitam entre si e com a `next`; um Sonnet está empilhando: #22 → #23 → #24 → #27 → #25.
- 2026-12-21: #21 (3.2, refeições) mergeado na `next`.
- 2026-12-21: Rodrigo decidiu a água: garrafa de 2 L, cobrar se até o meio do dia não registrou 2 garrafas; PC fica de fora. 6.6 começou em cima do #25.
- 2026-12-21: Rodrigo aprovou apagar com arrasto inteiro + Desfazer de 6 s. 6.7 (dias fixos da rotina) começou em cima do #25.
- 2026-12-21: 6.6 abriu o #28. Em dia de treino o aviso das 18h da água não cabe no limite de 4. Furo do #25: aviso que já tocou e sai do plano libera a vaga, então o dia pode passar de 4.
- 2026-12-21: 6.7 abriu o #29. ❓ Os dias do compromisso (seg, ter, qua, sex, sáb) não batem com os das rotinas (seg, ter, qui, sex).
- 2026-12-21: #26 (4.6, análise em Python) mergeado na `next`.
- 2026-12-21: #18 (1.2, casa e academia) mergeado na `next`. O servidor precisa de deploy para guardar as mudanças de lugar.
- 2026-12-21: #15 (documentação e plano) mergeado na `next`. Daqui para frente o plano é atualizado na branch `docs-app` e entra na `next` por um PR de atualização do plano.
- 2026-12-21: 2.4 e 2.6 (Kilo coerente e aviso das 21h30, um PR só) e 3.3 (alimentos pessoais no servidor) começaram; fora dos arquivos da onda 6.
- 2026-12-21: 3.3 em revisão (#31). Depois do merge: deploy do servidor e subir `my-foods.json` uma vez (comando no `server/README.md`).
- 2026-12-21: 2.4 e 2.6 em revisão (#32). Achado na revisão: 2.8 (widget depois do relatório).
- 2026-12-21: Rodrigo decidiu: dias de treino são os do compromisso (seg, ter, qua, sex, sáb) e as rotinas seguem; notificação vale pelo valor, não por um número. 6.8 começou; pilha #28 → #29 → 6.8.
- 2026-12-21: #20 (2.3, prova "treino") mergeado na `next`.
- 2026-12-21: 6.8 abriu o #33. Almoço passou para 15h e proteína para 19h30, para não caírem na janela de 2 h de outro aviso.
- 2026-12-21: #22 (casca) e #23 (um exercício por vez) mergeados na `next`. Um Sonnet está atualizando o resto da pilha (#24 → #27 → #25 → #28 → #29 → #33) com a `next`.
- 2026-12-21: #31 (3.3, alimentos pessoais) mergeado na `next`. Falta: deploy do servidor e subir `my-foods.json`.
- 2026-12-21: onda 6 inteira na `next` (#24, #27, #25, #28, #29, #33), CI verde com tudo junto. Falta o Rodrigo testar no iPhone. Pendências: diagramas do `docs/app/README.md` ainda mostram a aba Histórico; o treino terminado pelo relógio não mostra o resumo; o chat do Kilo não vê os dias das rotinas.
- 2026-12-21: #32 (2.4 e 2.6) refeito sobre os avisos novos da onda 6 e mergeado na `next`: depois do relatório nenhum aviso pede para sair de casa (os de água, comida, peso e sono continuam), e o aviso das 21h30 olha o status real de amanhã.
- 2026-12-21: Rodrigo pediu "faça todos": 2.1, 2.5, 2.8 (+3.6, escudo na punição) com Sonnet e 3.4 com Haiku, em paralelo. 3.1 (balança) entra quando um terminar.
- 2026-12-21: 3.4 abriu o #37 (o Opus trocou também o nome no prompt do Kilo). Peso da balança não ia ao Apple Saúde: entra no 3.1, que começou.
- 2026-12-21: #34 (2.1, câmera negada) mergeado na `next`. Testar no iPhone: negar a câmera uma vez e ver o juramento passar pelo tempo.
- 2026-12-21: 2.8 e 3.6 abriram o #35 (widget e cartão da semana dizem "hoje é falta" depois do relatório; escudo manda à academia na punição). 4.3 começou.
- 2026-12-21: 4.3 abriu o #39: séries confirmadas ou corrigidas no treino passam a calibrar a contagem. Precisa de deploy do servidor (contagem de gravações). Risco: a gravação do treino pode ter até ~20 s de movimento antes da série; conferir com o 5.4.
- 2026-12-21: #37 (3.4, Lift → Kilo e PRIVACY) mergeado na `next`. Ficaram com "Lift" só os READMEs.
- 2026-12-21: 2.5 abriu o #36: Keychain legível com o celular bloqueado (abrir o app uma vez depois de atualizar) e saída de casa antes do primeiro desbloqueio vai para uma fila. Não testado no aparelho.
- 2026-12-21: #35 (2.8 e 3.6) mergeado na `next`. Conferir no iPhone se a frase mais longa cabe no widget da tela bloqueada.
- 2026-12-21: #36 (2.5) e #39 (4.3) mergeados na `next`. Os dois pedem deploy do servidor (o #39) e abrir o app uma vez depois de atualizar (o #36). 4.1 começou.
- 2026-12-21: 4.1 abriu o #43 (regras da manhã no Core, 251 testes). O agente achou um bug: relatório aceito num dia de punição era datado 2 h antes do aceite (depois da meia-noite caía no dia anterior); o Opus corrigiu no mesmo PR guardando a hora do envio.
- 2026-12-21: #38 (3.1, balança) mergeado na `next`: pesagem vai ao Apple Saúde, apagar pesagem, aviso sem altura, sexo padrão único. Editar pesagem ficou de fora (apague e pese de novo). 4.4 começou.
- 2026-12-21: 4.4 abriu o #44: treino sem sessão no relógio vai ao Apple Saúde pelo iPhone (só início e fim). O relógio avisa quando ele mesmo grava, para não duplicar; relógio e iPhone precisam estar na mesma versão.
- 2026-12-21: #43 (4.1) mergeado na `next`, com a correção da hora do relatório aceito na punição.
- 2026-12-21: #44 (4.4) mergeado na `next`. Fechado o pedido "faça todos": 2.1, 2.5, 2.8, 3.1, 3.4, 3.6, 4.1, 4.3 e 4.4 na `next`. Sobram 4.2 e 5.1, e os que esperam decisão (1.4, 2.7, 3.5, 4.5, 5.2).
- 2026-12-21: Rodrigo decidiu 1.4, 2.7, 3.5, 4.5 e 5.2. Começaram 1.4, 3.5 e 5.2. O 4.5 espera os dois primeiros, porque mexe nos mesmos arquivos.
- 2026-12-21: corrigido: o #14 (5.1, sono) já estava mergeado na `main`. O servidor no ar roda essa `main`, então as mudanças de servidor da `next` só chegam depois do merge `next` → `main` e de um redeploy.
- 2026-12-21: a `main` tem o sono e a `next` não (11 arquivos em conflito). Um Sonnet está juntando a `main` na `next`; só depois disso dá para levar a `next` para a `main` e fazer o redeploy.
- 2026-12-21: 3.5 abriu o #46 (Ajustes em cinco linhas com o estado de cada uma, sem "Avançado", engrenagem também no Kilo). Falta o CI e olhar as telas.
- 2026-12-21: 5.2 abriu o #49: página `/data` no servidor, com calendário de 12 semanas, peso, gordura, volume, séries, 1RM por exercício e acerto da contagem.
- 2026-12-21: 1.4 abriu o #47: dias e mudanças de lugar assinados com uma chave do Secure Enclave; depois da primeira chave, o servidor recusa o que vier sem assinatura. Testar um dia de verdade no iPhone logo depois do deploy.
- 2026-12-21: #46 (3.5, Ajustes) mergeado na `next`, telas conferidas. 4.5 começou em cima do #47: dias de treino valem a partir da segunda seguinte, férias a partir de amanhã, a meta da semana passa a ser o número de dias de treino e o passado não muda.
- 2026-12-21: #49 (5.2, painel) mergeado na `next`. Aparece em `/data` depois do redeploy.
- 2026-12-21: #48 junta a `main` (sono) na `next`, já com os Ajustes e o painel novos; os rodapés de Ajustes voltaram a avisar que o sono vai ao servidor e à Claude. Falta o CI. A ordem é #48, depois #47, depois 4.5.
- 2026-12-21: #50 mergeado na `next`: junta o sono (#48), o dia assinado (#47) e as férias e dias de treino (4.5) num CI só; telas conferidas. Mudança só em documentação não roda mais o CI. A `main` está inteira dentro da `next`: falta o Rodrigo aprovar `next` → `main`, fazer o deploy do servidor e testar no aparelho.
- 2026-12-21: onda 8 criada. #52 (8.1, velocidade de cada rep) mergeado na `next`; 8.2, 8.3 e 8.6 em andamento. Na simulação a contagem perde reps quando as últimas saem 3× mais lentas; não se mexe nela antes das gravações reais (8.4).
- 2026-12-21: #53 (8.2, script do vai ou não vai) mergeado na `next`. 8.3 (#54) e 8.6 (#55) revisados, esperando o CI, nessa ordem. No #55 o servidor passa a manter as mensagens e noites que o iPhone já descartou. Os três pedem deploy do servidor.
- 2026-12-21: #54 (8.3, "Dava mais quantas?") e #55 (8.6, dados pessoais no banco) mergeados na `next`. Falta o Rodrigo: levar `next` → `main`, deploy do servidor, app novo no iPhone e no relógio, e as 12 séries (8.4), que decidem a 8.5.
- 2026-12-21: #57 levou a `next` inteira para a `main`; servidor no ar em `506ee29`, com backup antes, ensaio numa cópia do banco e contagens iguais depois. TestFlight disparado da `main`. Falta o Rodrigo: instalar e abrir o app, testar um dia de verdade (dias assinados), enviar `my-foods.json` e gravar as 12 séries (8.4).
- 2026-12-21: onda 9 criada a pedido do Rodrigo; 9.1, 9.2 e 9.3 começaram em paralelo.
- 2026-12-21: gráficos do sono e macros passam a responder ao dedo (9.2 e 9.3). O Rodrigo pediu cara mais premium e Dynamic Island: 9.4 começou, 9.5 espera as três telas.
- 2026-12-21: o Rodrigo mandou seis referências visuais; o protótipo `premium.html` (fora do repositório, em `~/media/kilo`) junta todas e é o desenho da 9.5.
- 2026-12-22: o Rodrigo aprovou o visual (luz azul, laranja só em alerta). O #62 junta #58, #59, #60 e #61 e recebe o visual novo em três partes (Início e conversa; Treino; Refeições e Sono). Os prints saem de uma rodada só, no #62.
- 2026-12-22: #66 levou a onda 9 para a `main` (`6fb13cb`), a pedido do Rodrigo, e o build 31 foi para o TestFlight. #67: o teste de tela mostra que "Série feita" na ilha marca a série e começa o descanso. Falta o Rodrigo conferir no iPhone os itens 📱 de 9.4 e 9.5.
- 2026-12-22: onda 10 criada na madrugada, com as duas pendências da onda 6 que sobravam (resumo do treino terminado pelo relógio e rotinas na conversa do Kilo). Ficam para o Rodrigo: 7.4 (tom do escudo), 8.4 (as 12 séries, que decidem a 8.5) e os itens 📱.
- 2026-12-22: #68 (onda 10) mergeado na `next` e levado para a `main` pelo #69 (`3a078a8`), com CI e testes de tela verdes; build 32 enviado ao TestFlight. O servidor não mudou. Falta conferir no aparelho: aviso do fim do descanso com o iPhone bloqueado, lembrete de treino aberto, carga pela coroa do relógio e o resumo no iPhone depois de concluir pelo relógio.
- 2026-12-22: onda 11 criada. O treino só no relógio ainda não mostra a comparação com a última vez: ele não recebe o histórico, e isso anda junto com o motor único (4.2).
- 2026-12-22: #71 (onda 11) mergeado na `next` e levado para a `main` pelo #72 (`0972872`), com CI e testes de tela verdes; build 33 enviado ao TestFlight. O servidor não mudou. Falta conferir no aparelho: a linha "desde a última vez" no descanso do relógio (iPhone e relógio na mesma versão) e pôr a carga nos treinos salvos sem ela.
- 2026-12-23: onda 12 criada. Também corrigido: rotina sem dia marcado não aparece mais como o treino de hoje quando as outras têm dia (era o "Hoje é Teste Lift"). O próximo TestFlight liga no App ID as duas permissões de aviso (mensagem e urgente), pela própria lane `beta`. Testar no iPhone se o aviso agendado mostra o rosto do Kilo: a Apple só documenta isso para mensagem recebida.
- 2026-12-23: #77, #78 e #79 juntados no #76. Na revisão: a lista de exercícios do Histórico abria vazia (corrigido); telas de treino na cor do treino, e os botões na cor de cada aba. Testes de tela verdes; #76 mergeado na `next`. Falta o Rodrigo testar no iPhone.
- 2026-12-24: #86 levou as ondas 12 e 13 para a `main`, a pedido do Rodrigo. O build 35 falhou antes de compilar: a API da Apple não aceita ligar as permissões de aviso (mensagem e urgente), que saíram do app por enquanto. Até voltarem, os avisos do Kilo chegam comuns, sem o rosto dele e sem furar o Foco. Falta o Rodrigo entrar em developer.apple.com e ligar as duas no App ID; depois é devolver as duas linhas ao `project.yml`. O servidor não mudou.
- 2026-12-25: #89 (exercícios em 3D) e #91 (visual novo no iPhone e no relógio, conversa do Kilo que lê refeições, água e o treino em andamento, e propõe água e começar treino) mergeados na `next`. TestFlight disparado da `next`. Falta o Rodrigo: conferir no iPhone e no relógio, e levar `next` → `main`. Ficou de fora: hora e bateria claras sobre a seda, foto na conversa e resposta aparecendo aos poucos.
