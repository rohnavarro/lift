# Compromisso: o plano

> Plano de 2026-12-20. As ideias e a conversa que levaram a ele estão em [ideias-compromisso.md](ideias-compromisso.md).

O Lift deixa de só contar repetições e passa a fazer o Rodrigo **sair de casa e ir treinar**. Tudo fica ligado por padrão, sem tela para escolher. No futuro, quem usar o app open source escolhe o que quer.

## Regras (já em `Packages/Core/Sources/Core/Commitment.swift`)

- **Dia cumprido:** sair de casa, a mais de 200 m (`Proof.leftHome`). Provas mais fortes, já previstas: `atGym` (RedFit da Vila Matilde) e `workout` (treino registrado no relógio).
- **Meta:** 5 dias por semana, de segunda a domingo.
- **Nunca 2 faltas seguidas:** depois de uma falta, o dia seguinte é obrigatório (`mustGoToday`).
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

## Despertar (B)

- **Janela:** entre 8h e 12h. O horário sai do sono do Apple Saúde (`HKCategoryTypeIdentifier.sleepAnalysis`): ele acorda no fim de um ciclo dentro da janela. Sem dado de sono, usa o horário que o coach sugeriu na véspera.
- **Alarme:** AlarmKit, que toca mesmo no silencioso. O som é tranquilo, nada de bizarro.
- **Bloqueio:** desde o alarme até sair de casa, todos os apps ficam bloqueados, **menos Discord, WhatsApp, Spotify e o Lift**. Ligação e emergência o iOS sempre deixa passar.
- **Juramento:** passa na tela enquanto a câmera frontal confere rosto e olhar. Se você desviar, ele para. Não tem botão de pular.
- **Saída de emergência:** precisa convencer, porque é o jeito mais fácil de se burlar. Proposta:
  1. O motivo é escrito e tem um mínimo de palavras.
  2. A Claude julga o motivo pelo histórico. Desculpa repetida é negada.
  3. Mesmo aprovada, ela só libera depois de 10 minutos de espera.
  4. O dia vira falta e o pedido vai para o servidor, então o PC também fica sabendo.
  5. No máximo uma por semana.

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
- Atualize o [PRIVACY.md](../PRIVACY.md): localização em segundo plano, câmera (só no aparelho) e Claude.
