# Compromisso e o coach Kilo

> Parte da [documentação do app](README.md). Estado do código: branch `next` (2026-12-21). O plano e o porquê de cada regra estão em [compromisso.md](../compromisso.md), [coach.md](../coach.md) e [pc.md](../pc.md); aqui está o que o código faz hoje.

O objetivo: fazer você **sair de casa e ir treinar**. O celular acorda você, bloqueia os apps até você sair, e o Kilo (o coach, um halter branco com olhos) acompanha o dia. O PC só libera com o comprovante do servidor.

> **Período de teste até 2027-01-10** (`CommitmentRules.testUntil`, `server/commitment.py` `TEST_UNTIL`): nada bloqueia, nem o celular nem o PC, e o relatório de ontem não toma a tela. Faltas e punições são calculadas do mesmo jeito, mas a faixa, o juramento, os widgets e o Kilo só avisam o que aconteceria. Tudo abaixo vale de verdade a partir de 2027-01-11, sem punição nem relatório por falta do teste.

## Um dia

```mermaid
flowchart TD
    N["21h: remarca o alarme<br/>pelo sono do Apple Saúde"] --> A["Alarme na janela (8h–8h30)<br/>só em dia de treino, obrigatório ou punição"]
    A --> L["Apps bloqueados<br/>menos os que você escolheu"]
    L --> RV{"Ontem foi falta<br/>sem relatório?"}
    RV -- sim --> MR["Relatório da falta<br/>(tela cheia, sem fechar)"] --> O
    RV -- não --> O["Juramento<br/>avança com você olhando<br/>(sem câmera: pelo tempo)"]
    O --> W{"Saiu de casa?"}
    W -- "sim (> 200 m)" --> U["Desbloqueia<br/>(punição: só a academia)"]
    W -- "não, 15h" --> C["Kilo puxa conversa<br/>atalho para o relatório"]
    C --> R2["Relatório aceito pela Claude<br/>dia é falta, apps liberam"]
    U --> S["Servidor assina o<br/>comprovante do dia"]
    R2 --> S
    S --> PC["PC libera a sessão<br/>se unlock = true"]
```

| Hora | O que acontece | Onde |
|---|---|---|
| 21h (e a cada mudança) | Remarca o alarme: ciclos de 90 min desde que dormiu (+15 min), o primeiro com 5 ciclos dentro da janela (8h–8h30 por padrão, em Ajustes → Despertar); sem fim de ciclo na janela, ou sem dado de sono nem mediana das noites, toca no fim dela. O relógio pode acordar antes, no sono leve, e só o que prova que você levantou cancela este alarme ([corpo-e-sono.md](corpo-e-sono.md)). | `iOS/WakeAlarm.swift`, `Core/Wake.swift` |
| Alarme | AlarmKit toca mesmo no silencioso. Ao parar, o bloqueio sobe. A extensão `WakeMonitor` também sobe o bloqueio na hora do alarme. | `WakeAlarm.swift`, `Extensions/WakeMonitor` |
| Relatório de ontem | Se ontem foi dia de treino sem prova e sem relatório, ele vem antes do juramento e não fecha. | `iOS/MissReviewView.swift`, `Wake/WakeShared.swift`, `Core/CommitmentStore.swift` (`reviewDue`), `Core/Wake.swift` |
| Juramento | 2,5 palavras/s, só enquanto a câmera frontal (ARKit) vê você olhando; sem acesso à câmera ou sem rastreio de rosto, passa pelo tempo, no mesmo ritmo, e a tela diz por quê (com botão para os Ajustes se o acesso estiver negado). Mostra o plano de ontem, o motivo da punição e o botão "Não vou hoje". Não desbloqueia nada. | `iOS/OathView.swift`, `Core/Oath.swift` |
| Bloqueio | Todos os apps menos os escolhidos. Faixa no app: "Bloqueado até você sair de casa / chegar na academia" e o botão "Não vou hoje". A tela de um app bloqueado pede para sair de casa; em dia de punição, para ir à academia. | `WakeShared.swift`, `Core/Wake.swift` (`shouldBlock`, `oathDue`), `PhoneApp.swift`, `Extensions/WakeShield` |
| Sair de casa | Cerca de 200 m em volta de casa (`CLMonitor`). Abrir o app também confere a distância. | `iOS/CommitmentLocation.swift`, `Core/Circles.swift` |
| Academia | 20 min dentro de um círculo de 100 m. | `CommitmentLocation.swift`, `Core/Circles.swift`, `Core/CommitmentStore.swift` (`GymVisit`) |
| Treino | Salvo no iPhone (também o finalizado pelo relógio) ou recebido do relógio, com pelo menos 3 séries contadas pelo sensor (3 reps ou mais), num dia em que você já saiu de casa (em dia de punição, já foi à academia). Vale para o dia em que começou; o Kilo comemora se for hoje. | `Core/Plan.swift` (`isProof`), `iOS/Library.swift` |
| Mudar casa ou academia | Em Ajustes → Casa e academia. Vale a partir do dia seguinte (dá para cancelar antes), fica no histórico e vai para o servidor. Só no dia em que a casa é marcada pela primeira vez, marcar um lugar ainda não definido vale na hora. | `SettingsView.swift`, `CommitmentStore.swift` |
| Mudar dias de treino | Em Ajustes → Dias de treino: sete chaves, pelo menos uma fica ligada. Vale a partir da **próxima segunda** (a meta é semanal) e a meta da semana passa a ser o número de dias. Dá para cancelar enquanto não vale. Entra no histórico (`RuleChange`) e vai para o servidor como `rules-<ms>.json`. | `iOS/RulesSettings.swift`, `Core/Commitment.swift`, `Core/CommitmentStore.swift` (`setTrainingDays`) |
| Mudar férias | Em Ajustes → Férias: intervalos de datas, as duas pontas incluídas. Uma nova começa amanhã, no mínimo; uma que ainda vai começar pode mudar ou sair; a que está rodando só muda o último dia, para hoje ou depois; as que passaram não se mexem. Vale a partir de amanhã, dá para cancelar. Nada mudado hoje altera hoje. | `iOS/RulesSettings.swift`, `CommitmentRules.allowsVacations`, `CommitmentStore.setVacations` |
| Desbloqueio | A prova muda o store, o app remarca e o bloqueio cai. Em dia de punição só a academia vale: sair de casa conta na semana, mas widget e Kilo mostram "Saiu de casa — hoje só a academia libera" e os avisos continuam puxando para a academia. Às 23h59 cai de qualquer jeito. | `PhoneApp.swift`, `Core/Wake.swift` |
| Avisos | 9h punição · 10h manhã · 11h e 14h só em dia obrigatório · 15h check-in · 21h30 véspera, quando amanhã é dia de treino, obrigatório (inclusive pela conta da semana) ou punição, contando o dia de hoje como está. Lembretes de dados: água às 13h e 18h ([Refeições](refeicoes.md#água)), almoço 15h, proteína 19h30, peso 9h30, sono 23h30. Um lembrete só sai se não houver outro aviso a menos de 2 h (compromisso > água e refeições > peso > sono) e se o dia tiver menos de 6 avisos, contando os já enviados; os do compromisso nunca caem. Com o relatório de hoje enviado, saem só a véspera e os lembretes de dados. "Saiu de casa" na hora. | `Core/Nudges.swift`, `iOS/CoachNotifications.swift` |
| 15h | Dia de treino ainda sem prova: o app abre o chat do Kilo, no Início, uma vez, ele começa a conversa e oferece o relatório. Sair depois ainda conta. Com o relatório de hoje já enviado, não há conversa nem aviso das 15h: o dia é falta, e o Kilo (chat e cartão) não chama para sair; fala de amanhã. O widget e o cartão da semana dizem "Hoje ficou como falta. Bora pensar em amanhã.". | `CoachSession.swift`, `CoachView.swift`, `Widgets/CommitmentView.swift` |
| Relatório | Três caixas (gatilhos, o que aconteceu, plano de amanhã), 10 palavras cada, julgadas pela Claude. Aceito: o dia segue falta e os apps liberam (em dia de punição, 60 min depois). Recusado: ela diz o que falta. Erro ou sem rede: o relatório vale sem julgamento depois de 3 h; em dia de punição o pedido de liberar não tem espera (o texto fica guardado: envie de novo com rede, ou vá à academia). O relatório de ontem pela manhã sempre tem a espera de 3 h, porque não libera o bloqueio de hoje. | `MissReviewView.swift`, `Core/Emergency.swift` |
| Sempre que muda | O dia vai para o servidor, assinado com uma chave do Secure Enclave; o PC lê o comprovante assinado. | `iOS/ServerSync.swift`, `Core/ServerUpload.swift`, `server/lift_server.py` |

## Regras

Ficam em `Packages/Core/Sources/Core/Commitment.swift`, copiadas em `server/commitment.py` (os dois passam pelos mesmos casos de teste, `commitment-cases.json`, que inclui regras com data).

**Dias de treino e férias dependem do dia.** Cada dia e cada semana é julgado com as regras que valiam *para ele*: `status`, sequência, consistência, calendário, faltas da rotina e o comprovante perguntam por dia (`trainingDays(on:)`, `weeklyGoal(on:)`, `isVacation(_:)`), nunca com as de hoje. Sem nenhuma mudança gravada, valem os valores iniciais (a tabela abaixo, com as férias de 2026-12-29 a 2027-01-09, que também se editam). As mudanças são um registro só de acréscimo (`CommitmentStore.ruleChanges`): cada uma tem o instante em que foi pedida e o dia a partir do qual vale, e o servidor recusa uma que não valha depois do dia local em que foi feita.

| Regra | Valor |
|---|---|
| Meta | Um dia por dia de treino (5 no início), de segunda a domingo, menos na proporção das férias |
| Dias de treino | No início: seg, ter, qua, sex, sáb (quinta e domingo descanso). Mudam em Ajustes, a partir da próxima segunda |
| Prova mínima | Sair de casa (> 200 m). Mais fortes: academia (20 min a 100 m), treino (3 séries contadas pelo sensor; marcada à mão não conta) |
| Obrigatório hoje | Faltou ontem, ou a semana precisa de todos os dias que sobram |
| Dia de punição | Duas faltas seguidas, ou a semana ficou perdida ontem. Só a academia libera; relatório aceito espera 60 min; sem a Claude, nada libera por tempo |
| Rotina para repensar | 4 faltas ou mais em 3 semanas: o Kilo pergunta o que mudar |
| Check-in | 15h (não é prazo) |
| Janela do alarme | 8h–8h30, escolhida em Ajustes |
| Férias | No início: 2026-12-29 a 2027-01-09. Mudam em Ajustes, a partir de amanhã |

```mermaid
stateDiagram-v2
    direction LR
    [*] --> Livre
    Livre --> Bloqueado: alarme tocou e o dia não está cumprido
    Bloqueado --> Bloqueado: juramento / relatório de ontem
    Bloqueado --> Livre: prova (saiu de casa ou academia)
    Bloqueado --> Livre: relatório aceito (+60 min se punição)
    Bloqueado --> Livre: 3 h sem rede / erro (nunca em punição)
    Bloqueado --> Livre: 23h59
```

**A prova do dia** só sobe: nenhuma < saiu de casa < academia < treino. Um relatório aceito faz o dia contar como nenhuma prova.

## O Kilo

Aba **Kilo** (`iOS/CoachView.swift`, `CoachSession.swift`, `Core/Coach.swift`).

- **Modelo:** `claude-opus-5-5`, esforço baixo, com cache do prompt (`Core/Claude.swift`).
- **Chave:** a de Ajustes → Kilo, se houver; senão passa pelo servidor (`POST /<senha>/claude`), que guarda a chave.
- **Quem ele é** (prompt em `Coach.swift`): um amigo que cobra a palavra dada. Conhece as regras, a rotina só de manhã, sua semana, sequência, últimos 28 dias, 8 relatórios, 10 treinos, o juramento e a memória da conversa. Responde em 1 a 4 frases. Não muda regras nem desbloqueia nada; aponta o formulário do relatório em vez de escrevê-lo no chat.
- **Ferramentas de leitura:** treinos, rotinas, refeições, corpo e compromisso (`Core/CoachTools.swift`).
- **Ferramentas que propõem:** juramento, rotina e refeição. Cada proposta vira um cartão com Confirmar / Agora não; só Confirmar aplica.
- **Memória:** a conversa é resumida a cada 40 linhas, mantendo 10.
- **Avisos do dia:** a Claude escreve os de hoje (até 160 caracteres, cache por dia); sem ela, frases prontas.
- **Melhor horário de amanhã** (`iOS/Tomorrow.swift`, `Core/BestTime.swift`): clima do WeatherKit em casa, dia da semana, sequência, se é obrigatório e a mediana do horário de dormir. Treino entre 9h e 11h, chuva pesa 3×, temperatura fora de 15–28 °C pesa. O clima move o treino, não o despertar: acordar é o início da janela, e dormir = acordar − 7h45.
- **Juramento:** em Kilo → menu Juramento: colar notas (por exemplo, o que você já disse ao ChatGPT; prompt em [juramento-prompt.md](../juramento-prompt.md)), renovar ou ver.

## Servidor e PC

| Método | Caminho | Para quê |
|---|---|---|
| GET | `/health` | Está no ar (204) |
| GET | `/key` | Chave pública Ed25519 (PEM) |
| GET | `/<leitura>/today` | Comprovante de hoje, assinado. `<leitura>` = HMAC(senha, "read"), só lê |
| GET | `/<senha>/` | Página web: hoje, semana, sequência, relatórios, mudanças de casa e academia, de dias de treino e de férias |
| PUT | `/<senha>/<nome>.json\|csv` | Guarda um arquivo (dias de compromisso, mudanças de lugar, `place-<ms>.json`, e de regras, `rules-<ms>.json`, são validados e, com um iPhone registrado, precisam da assinatura dele). `device-key.json` registra o iPhone: a primeira chave fica, outra leva 409 |
| POST | `/<senha>/claude` | Repassa para a Claude com a chave do servidor; só aceita o que o app manda (modelo `claude-opus-5-5`, `max_tokens` até 4000), senão 400 |
| POST | `/<senha>/food/estimate` | Estima uma refeição |

O comprovante tem `day`, `proof`, `done`, `mustGoToday`, `vacation`, `emergency`, `unlock` e `validUntil` (meia-noite seguinte), entre outros. O PC confere a assinatura e só olha `unlock`. Detalhes e código de exemplo: [pc.md](../pc.md).

**Dia assinado** (`iOS/ServerSync.swift`, `server/p256.py`): a senha sozinha não forja um dia. O formato está em [server/README.md](../../server/README.md#signed-requests). Se o servidor estiver ligado a outro iPhone, Ajustes avisa; a troca é à mão no servidor (`forget-device`). Limites: vale a primeira chave que chegar, root no servidor muda tudo e um app modificado assina o que quiser.

## Onde os dados ficam

| O quê | Onde |
|---|---|
| Dias (prova, hora que saiu, relatórios), casa, academia e o histórico das mudanças | `commitment.json` no App Group `group.dev.rodrigonava.lift` |
| Estado da manhã (alarme, juramento, liberação, rascunho do relatório, apps permitidos, janela do alarme, juramento) | UserDefaults do App Group, chaves `wake.*`, `oath` |
| Conversa com o Kilo | `Documents/coach.json`; memória em UserDefaults. Com servidor, vão cópias: a conversa (`coach.json`, view `coach_messages`; o iPhone guarda as 200 linhas mais recentes, o servidor mantém também as antigas) e, em `profile.json`, a memória, o juramento e os dados do corpo usados na meta e na balança |
| Chaves: Claude, servidor (com a senha), Hevy, assinatura dos dias (só a referência à chave do Secure Enclave) | Keychain, só neste aparelho, legíveis depois do primeiro desbloqueio |
| Cópia do que é seu (treinos, refeições, conversa, corpo, sono, compromisso; nunca fotos nem chaves; nada volta para o celular) | Servidor: SQLite em `/data`, chave de assinatura em `/data/signing.key` |

### Com o celular bloqueado

- Sair de casa com o celular no bolso acorda o app, que lê o endereço do servidor e manda o dia na hora. Chaves salvas por versões antigas passam para a nova proteção na primeira vez que o app as lê desbloqueado, então abra o app uma vez depois de atualizar.
- Entre reiniciar o celular e o primeiro desbloqueio o iOS não deixa abrir o `commitment.json`, e o app nunca o sobrescreve nesse estado. A prova do dia (hora e tipo, sem local) fica em `commitment.json.queue`, sem proteção de arquivo, e entra no arquivo na próxima leitura que der certo (ao desbloquear, se o app estiver vivo); aí vai para o servidor no envio seguinte.
- Nessa janela a visita à academia pode não contar, porque a hora de entrada fica em UserDefaults, também protegido.
