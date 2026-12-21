# Compromisso: o plano

> Plano de 2026-12-20. As ideias e a conversa que levaram a ele estão em [ideias-compromisso.md](ideias-compromisso.md).

O Lift deixa de só contar repetições e passa a fazer o Rodrigo **sair de casa e ir treinar**. Tudo fica ligado por padrão, sem tela para escolher. No futuro, quem usar o app open source escolhe o que quer.

## Regras (já em `Packages/Core/Sources/Core/Commitment.swift`)

- **Dia cumprido:** sair de casa, a mais de 200 m (`Proof.leftHome`). Provas mais fortes, já previstas: `atGym` (RedFit da Vila Matilde) e `workout` (treino registrado no relógio).
- **Meta:** 5 dias por semana, de segunda a domingo. É a regra principal: qualquer dia conta.
- **Rotina:** treino segunda, terça, quarta, sexta e sábado; quinta e domingo são descanso (`trainingDays`). O alarme só toca em dia de treino, ou num descanso que virou obrigatório.
- **Nunca 2 faltas seguidas:** falta é um dia de treino sem sair de casa. Depois de uma falta, o dia seguinte é obrigatório (`mustGoToday`), mesmo que seja descanso. Pular um descanso não é falta.
- **15h:** normalmente sai antes das 12h e nunca depois das 15h. Às 15h de um dia de treino ainda em casa, o Kilo sabe que você não saiu e começa a conversa (`checkInHour`, `checkInDue`). Sair depois ainda conta.
- **Dia de punição** (`WeekStatus.penalty`): no dia seguinte a (1) duas faltas seguidas (um dia de treino perdido e o dia seguinte, que tinha virado obrigatório, também), ou (2) a semana ficar perdida (não dá mais para chegar a 5). Nesse dia:
  - só a **academia** (`atGym`) libera os apps e o PC; sair de casa não basta;
  - o formulário de justificativa ainda existe, mas aceito só libera depois de **60 minutos**;
  - o PC fica travado o dia inteiro até a academia;
  - o Kilo avisa de manhã por que é dia de punição.
- **Semanas fora da rotina** (`routineMisses`): 4 ou mais dias de treino perdidos nas últimas 3 semanas fazem o Kilo perguntar o que está atrapalhando e se a rotina deve mudar.
- **Liberar os apps:** só de dois jeitos. (1) Sair de casa / ir à academia. (2) Justificar por que não foi num formulário com três caixas de texto (gatilhos, o que aconteceu, plano para amanhã) que a Claude precisa aceitar como completo e sincero; se recusar, diz o que falta e você corrige. Aceito, o dia continua sendo falta, mas os apps liberam. Isso substitui a saída de emergência.
- **Relatório da falta:** no dia em que você faltar, o Kilo puxa o relatório já nessa conversa das 15h: os gatilhos que te puxaram, o que aconteceu e o plano para amanhã não repetir. Se o dia acabar sem saída e sem relatório, ele vira obrigatório na manhã seguinte: nada desbloqueia (nem o celular, nem o PC) até ele existir. O plano aparece na manhã seguinte junto com o juramento (`MissReview`, `reviewDue`, `lastPlan`).
- **Mínimo do dia:** num dia ruim, o mínimo é sair de casa. O coach propõe esse mínimo em vez de zerar a semana.
- **Férias:** de 2026-12-29 a 2027-01-09. A meta da semana cai na proporção dos dias de férias, e um dia de férias nunca conta como falta.
- **Recompensa, não punição:** o PC libera a sessão quando o dia está cumprido.

## Contratos entre as frentes

Cada frente é dona de uma parte. As outras usam essa parte e não a reescrevem.

| Peça | Dona | O que é |
|---|---|---|
| `Core/Commitment.swift` | todas (já existe) | Regras, `Proof`, `WeekStatus`, `Days`. Mudar? Com teste e avisando as outras frentes. |
| `CommitmentStore` (`Shared/` ou `iOS/`) | A | Guarda a melhor prova de cada dia, as saídas de casa e os pedidos de emergência num JSON no App Group `group.dev.rodrigonava.lift`, para o app, as extensões e os widgets lerem. Avisa as mudanças. |
| Localização | A | Casa e academia com `CLMonitor`. Grava `leftHome`/`atGym` no store. |
| Widgets | A | Placar da semana (ex.: 3/5), "hoje é obrigatório", férias. |
| Alarme e bloqueio | B | AlarmKit, Screen Time (FamilyControls/ManagedSettings/DeviceActivity), juramento com câmera, saída de emergência. Lê o store para liberar ao sair de casa. |
| Coach | C | Chat com a Claude, identidade visual, mensagens ao longo do dia, melhor horário de amanhã (WeatherKit + sono + sequência), juramento. |
| Servidor, web e PC | D | Recebe o store do app, assina o comprovante do dia, tela web e o contrato para o programa do PC. |

**`project.yml`:** todas as frentes mexem nele (extensões, capabilities). Antes do merge, faça rebase na `next` e resolva o conflito mantendo o que as outras já colocaram.

## Localização e widgets (A)

- **Store:** `Packages/Core/Sources/Core/CommitmentStore.swift`. Um JSON (`commitment.json`) no App Group guarda, por dia, a melhor prova, a primeira saída de casa e as emergências, além da casa e da academia. Uma emergência aprovada deixa o dia como falta (`CommitmentDay.counted`). Avisa com `CommitmentStore.didChange`. Quem fica com o store aberto enquanto outro processo grava (extensões, widgets) chama `reload()` antes de ler.
- **Casa:** é o primeiro lugar onde o app te encontra com o GPS bom. Corrija em Ajustes → Compromisso → "Marcar casa aqui".
- **Academia:** a RedFit Vila Matilde (Av. Waldemar Carlos Pereira, 1435: -23.5458, -46.5132) vem marcada. Em Ajustes dá para marcar outra no lugar onde você está.
- **Como grava:** um `CLMonitor` com dois círculos. Sair do círculo de 200 m da casa grava `leftHome`, com o horário do evento. Ficar 20 minutos no de 100 m da academia grava `atGym`, com o horário de entrada (`GymVisit` no Core). O iOS acorda o app para isso mesmo com ele fechado, se a permissão for "Sempre".
- **Widgets:** placar da semana (3/5) com os sete dias (cheio = contou, anel = dia de treino, traço = descanso) e uma linha sobre hoje: "Hoje é obrigatório", "Hoje é dia de treino", "Hoje é descanso", "Feito hoje", "Dia de punição: só academia" ou "Férias". Depois de uma falta, enquanto o relatório não for escrito, aparece "Relatório pendente". Aparecem na tela inicial e na de bloqueio, e o mesmo placar fica no topo da tela Treino do app. O app recarrega os widgets a cada mudança no store, e eles se atualizam sozinhos à meia-noite.

**Quando algo falha:**

| Situação | O que acontece |
|---|---|
| GPS ruim | O iOS só avisa de uma saída depois de ter certeza (usa Wi-Fi e celular, e espera passar da borda). O aviso pode atrasar alguns minutos; o horário gravado é o do evento. Ao abrir o app, ele confere a posição e só conta a saída se a distância passar de 200 m mais a margem de erro do GPS. |
| App fechado ou morto | O `CLMonitor` acorda o app sozinho. Depois de reiniciar o iPhone, o app só lê o store depois do primeiro desbloqueio; um arquivo que não pode ser lido nunca é sobrescrito. |
| Permissão só "Durante o uso" ou negada | Não há aviso em segundo plano. O dia só conta quando você abre o app fora de casa. Sem permissão nenhuma, nada é gravado e o bloqueio (B) continua até a saída de emergência. |
| Sem rede | Nada muda: localização e store são locais. A sincronização (D) manda os dias quando a rede volta. |
| Casa errada | Se a casa foi marcada fora de casa, todo dia conta sozinho. Corrija em Ajustes. |
| Passar perto da academia | Não conta. `atGym` exige 20 minutos dentro dos 100 m: o app guarda a hora de entrada e grava quando o evento de saída mostra que você ficou o bastante, ou quando o app é aberto lá dentro depois disso. Abrir o app já fora da academia descarta a visita em aberto, porque sem o evento de saída não dá para saber quanto tempo você ficou. É o que importa num dia de punição, em que só a academia conta. |
| Saída em falso (GPS pulando em casa) | Conta como dia cumprido. Aceitamos o risco: o erro favorece você, nunca castiga. |

## Despertar (B)

- **Janela:** entre 8h e 12h (`rules.wakeWindow`). O horário sai do sono do Apple Saúde (`HKCategoryTypeIdentifier.sleepAnalysis`): conta ciclos de 90 minutos desde que ele pegou no sono (mais 15 minutos para adormecer) e toca no fim do primeiro ciclo da janela que completa pelo menos 5 ciclos. Se a janela acaba antes, toca no último fim de ciclo dentro dela. Se a noite ainda não tem dado, usa a mediana do horário em que ele dormiu nas últimas noites. Sem nenhum dado de sono, usa o horário que o coach sugeriu na véspera (`suggestedWakeTime` no App Group), preso à janela; sem isso, 8h. Só toca em dia de treino ou num descanso que virou obrigatório (`status(today:).mustGoToday`, com hoje contado como está: se ainda não saiu de casa, amanhã já é obrigatório). Em dia de férias ou já cumprido, não toca.
- **Alarme:** AlarmKit, que toma a tela e toca mesmo no silencioso. Som tranquilo, gerado por `scripts/wake_sound.py` (sinos suaves que crescem, domínio público). O app remarca o próximo alarme sempre que abre, a cada aviso do `CommitmentStore` (que chega também quando a localização acorda o app) e numa atualização em segundo plano.
- **Bloqueio:** desde o alarme até a primeira prova do dia (`leftHome`), todos os apps ficam bloqueados (`ManagedSettingsStore` com nome `wake`), **menos os que ele escolheu uma vez no `FamilyActivityPicker`** (Discord, WhatsApp, Spotify e o Lift). Ligação e emergência o iOS sempre deixa passar. Quem aplica: a extensão DeviceActivityMonitor no horário do alarme e o app ao parar o alarme. Quem libera: o app quando o store avisa `leftHome`, a extensão às 23h59 e a saída de emergência. A tela de bloqueio (extensão ShieldConfiguration) tem as cores do Lift.
- **Relatório antes do juramento:** se ontem foi falta e o relatório não foi escrito (`reviewDue`), o alarme abre nele primeiro, e o bloqueio fica até ele existir: nem sair de casa nem a saída de emergência pulam o relatório. Até o Kilo (frente C) conduzir a conversa, é um formulário com os gatilhos, o que aconteceu e o plano. O juramento mostra o último plano (`lastPlan`).
- **Juramento:** depois do alarme, o Lift abre no juramento, que ocupa a tela até acabar. O texto passa palavra por palavra (2,5 por segundo) só enquanto a câmera frontal (ARKit, rosto e olhar) vê você olhando para a tela; se você desvia, ele para. Não tem botão de pular. O texto vem da frente C (`oath` no App Group); até lá, um juramento provisório. O juramento não libera o bloqueio: só sair de casa libera.
- **Saída de emergência:** é o jeito mais fácil de se burlar, então as regras são estas:
  1. Só existe durante o bloqueio, e no máximo **uma por semana** (segunda a domingo) que tenha liberado.
  2. **Um pedido por dia.** Uma negativa vale até o dia seguinte.
  3. O motivo é escrito e tem **pelo menos 25 palavras**.
  4. A Claude (`ClaudeClient` da frente C, chave `claude-api-key` no Keychain) julga o motivo com a semana e os motivos das últimas 8 semanas, aprovados e negados. Desculpa repetida, vaga ou que só fala de preguiça é negada. Ela responde aprovado ou negado com uma frase.
  5. Aprovado: **10 minutos de espera**, contados no aparelho, e libera quando ele volta ao Lift depois disso.
  6. Sem rede, sem chave ou com erro da API, o pedido conta como negado pela Claude, mas abre a **espera longa de 60 minutos**; ao fim, libera.
  7. Ao liberar, o app chama `recordEmergency(reason:approved: true, at:)`: o dia vira falta e o pedido vai para o servidor com o store. Uma negativa é gravada com `approved: false` e só entra no histórico.

## Coach (C)

- Chat no app com uma identidade visual própria. A referência é o Pumpy, do Fitfolio: pesquisar a landing page e o jeito de falar, mas não copiar.
- Usa a API da Claude direto do iPhone. A chave é colada nos Ajustes e fica no Keychain, nunca no repositório.
- Manda mensagens ao longo do dia: depois do treino, cobrando quando é dia obrigatório e propondo o mínimo do dia.
- **Na véspera** diz o melhor horário para treinar, a partir do clima, do dia da semana e da sequência, e sugere dormir mais cedo ou mais tarde.
- **Juramento:** um texto para o Rodrigo colar no ChatGPT e extrair o que ele já disse lá. O app monta o juramento a partir disso, e ele muda com o tempo.
- **Comida:** só como ideia, ainda não é para fazer.

## Servidor, web e PC (D)

- O app manda cada dia (prova, horário em que saiu de casa, emergências) para o servidor do Lift que já existe (`server/`).
- O servidor assina com Ed25519 o comprovante de hoje: `data + prova + emergência`. A chave privada fica só no servidor.
- Tela web simples com o dia, a semana e as emergências.
- `docs/pc.md`: o contrato para o programa do Arch, que o Rodrigo escreve depois. Explica como buscar o comprovante, como conferir a assinatura e o que fazer quando estiver sem rede.
- **Ponte com o PC:** o programa do PC fala com o host `ssh cacatua` e não usa o Tailscale. Ver como o comprovante chega lá (relay ou o PC buscando). Pode ler o host, mas não faz deploy nem mexe nele sem perguntar.

## Fora do escopo agora

Comida por foto, a escolha de quais funções ligar, a exigência de academia/treino como prova mínima e o programa do PC.

## Para todas as frentes

- Seguem o [CONTRIBUTING.md](../CONTRIBUTING.md): código e commits em inglês, `project.yml` em vez de `.xcodeproj`, lógica em `Packages/Core` com teste e todo texto em `Localizable.xcstrings` (inglês e português).
- Este servidor é Linux e não tem Xcode. Os testes do Core rodam com `docker run --rm -m 3g -v "$PWD/Packages/Core":/src -w /src swift:6.2 swift test --scratch-path /tmp/b`. A compilação do app acontece no CI do GitHub (`.github/workflows/ci.yml`, `macos-26`).
- **Apple Developer:** a sessão da conta Apple está aberta no Chrome do Xvfb deste servidor. O Rodrigo autorizou ligar capabilities, App Groups, IDs de extensão e pedir entitlements (o Family Controls precisa de pedido à Apple para TestFlight) sem perguntar. Não feche esse Chrome: outros serviços usam ele.
  - **Sessão:** Chrome com o perfil `~/.local/share/apple-chrome`, no display Xvfb `:99`, com CDP em `127.0.0.1:9334` (`curl -s http://127.0.0.1:9334/json` lista as abas). Abra a sua própria aba (`PUT /json/new?<url>`), feche só ela no fim e não mexa nas abas dos outros.
  - **Login:** só a frente A entra na conta; as outras reaproveitam a sessão. O login está em `~/secrets/apple-developer.env` (modo 600): nunca imprima, copie ou commite a senha. Se a sessão cair, peça para a frente A entrar de novo. O código de dois fatores o Rodrigo digita.
  - **Time:** `MF7T97UYJ2`. Já registrados: o App Group `group.dev.rodrigonava.lift` e o `dev.rodrigonava.lift.widgets`, este com o grupo. O `dev.rodrigonava.lift` também está com o grupo.
- Atualize o [PRIVACY.md](../PRIVACY.md): localização em segundo plano, câmera (só no aparelho) e Claude.
