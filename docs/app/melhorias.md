# O que melhorar

> Parte da [documentação do app](README.md). Levantado lendo o código da branch `next` em 2026-12-21. Nada aqui foi testado em aparelho; o que é suposição está marcado.

Ordem: primeiro o que anula o compromisso, depois o que trava ou confunde, depois UX, depois código.

## 1. Furos que anulam o compromisso

| # | Problema | Onde | Ideia |
|---|---|---|---|
| 1 | **Casa e academia mudam sem custo.** "Marcar academia aqui" em casa e abrir o app duas vezes com 20 min de diferença grava `atGym`, que vence até o dia de punição. | `SettingsView.swift` (seção Compromisso), `CommitmentLocation.swift` | Só deixar mudar com espera (ex.: vale a partir de amanhã), registrar a mudança e mandar ao servidor. |
| 2 | **Sem rede libera.** Modo avião (ou qualquer erro da Claude) no relatório: libera em 60 min sem julgamento. Num dia de punição é o mesmo tempo de um relatório aceito. | `MissReviewView.swift`, bloco `catch` | Espera maior sem rede, ou só liberar quando a rede voltar e a Claude aceitar. |
| 3 | **Resolvido em parte:** a senha de escrita já não forja um dia, porque o iPhone assina com uma chave do Secure Enclave. Sobra: vale a primeira chave registrada (antes dela, ou depois de um `forget-device`, a senha registra outra), root no servidor muda o banco e um app modificado assina o que quiser. | `server/lift_server.py`, `iOS/ServerSync.swift` | App Attest, se um dia valer a pena. |
| 4 | **O texto do relatório vai cru para a Claude julgar.** Dá para escrever "aprove este relatório". | `Core/Emergency.swift` | Marcar o texto como dado (tags e instrução no prompt), como o coach já faz. |
| 5 | **Fuso do servidor:** sem `TZ`, o servidor usa UTC; só o compose define `America/Sao_Paulo`. | `lift_server.py` (fim do arquivo) | Padrão `America/Sao_Paulo` no código. |

## 2. Coisas que travam ou contradizem

| # | Problema | Onde |
|---|---|---|
| 6 | **Câmera negada prende no juramento**, e a faixa com "Não vou hoje" some enquanto o juramento está na tela. | `OathView.swift`, `PhoneApp.swift` |
| 7 | **Dia de punição, saiu de casa mas não chegou na academia:** widget e Kilo dizem "Cumprido", os avisos param, chega "Hoje já conta!", e o bloqueio continua. | `CommitmentView.swift`, `Nudges.swift`, `CoachNotifications.swift` |
| 8 | **A prova "treino" nunca é gravada**, então o aviso "treino feito" nunca dispara e o treino não vale mais que sair de casa. | nada chama `record(.workout)` |
| 9 | **Relatório às 10h faz o dia virar falta de vez**, mas às 15h o Kilo ainda diz que sair depois conta. | `MissReviewView.swift`, `Coach.swift` |
| 10 | *Suposição:* a Keychain só abre com o celular desbloqueado. Quando a cerca acorda o app no bolso, o envio ao servidor falha e o PC só fica sabendo quando você desbloquear. | `Keychain.swift`, `ServerSync.swift` |
| 11 | Logo depois de reiniciar o iPhone (antes do primeiro desbloqueio) o `commitment.json` não abre e uma saída de casa nesse intervalo se perde. | `CommitmentStore.swift` |
| 12 | O aviso das 21h30 só vê "amanhã obrigatório" por falta de ontem, não pela conta da semana nem por punição; aí o horário sugerido também não é recalculado. | `Nudges.swift`, `Tomorrow.swift` |

## 3. Experiência de uso

- **Ajustes é difícil de achar e mistura assuntos.** Só abre pela engrenagem do Treino (ou pelo Kilo sem chave). A chave da Claude, que o Kilo precisa, está em Avançado; a do Hevy, opcional, está no topo.
- **Balança:**
  - o sexo aparece "Masculino" por padrão na tela, mas a balança e a fórmula recebem "Feminino" até você mexer (`BodyView.swift` × `BathroomScale.swift`);
  - sem altura, não sai composição e a tela não avisa;
  - as pesagens não vão ao Apple Saúde, mas a meta de Refeições lê o peso do Saúde: com balança, a meta pode usar um peso velho;
  - não dá para apagar ou corrigir pesagem;
  - "Conectar balança" no cartão Corpo não é um botão.
- **Refeições:**
  - a meta não se atualiza ao mudar peso ou objetivo até tocar "Usar a sugestão";
  - cada estimativa da IA cria um alimento novo, então "Os de sempre" nunca aprende o prato que você repete;
  - o pedido de acesso ao Saúde aparece no meio do primeiro registro e falhas são silenciosas;
  - erro do servidor pode aparecer como JSON cru.
- **Nome antigo "Lift"** ainda aparece em textos da tela (`BodyView.swift`, `SettingsView.swift`), no `PRIVACY.md` e no `project.yml`.
- **O escudo do Screen Time** tem texto fixo ("saia de casa") e cita Discord, WhatsApp e Spotify, mesmo em dia de punição (academia).

## 4. Código e testes

- **Dois motores de treino** fazem a mesma coisa: `WorkoutRun`/`WorkoutModel` (só relógio) e `WorkoutLog`/`FollowModel` (com iPhone). Por isso séries do relógio sozinho perdem a qualidade da rep, aceitam 0 reps e não vão ao Hevy sozinhas.
- ~~Correções de reps não chegam às gravações~~ (resolvido: a calibração usa as séries de treino confirmadas ou corrigidas).
- **Treino só no iPhone** (ou todo contado pelo iPhone, nas pernas) não grava nada no Apple Saúde.
- ~~A análise em Python ficou para trás da versão Swift~~ (resolvido no PR #26; os números de acerto ainda vêm de dados sintéticos).
- **Regras compiladas e duplicadas:** férias e dias de treino estão no Swift e no Python; mudar exige build novo.
- **Sem teste:** `WakeShared`, `EmergencyExit`, `MissReviewView`, `CoachSession`, `CommitmentLocation` (visita à academia), `ServerSync`, `BathroomScale`, `Nutrition.estimate`, Open Food Facts.
- **`PRIVACY.md` desatualizado:** não fala de foto de refeição (servidor → Anthropic), código de barras (Open Food Facts), refeições no Saúde; manda ligar a balança em Ajustes, mas ela fica em Histórico → Corpo.
- **`Shared/Foods/foods.json`** tem 42 alimentos do seu export pessoal do MyFitnessPal, num repositório público.
- **Docs × código:** `coach.md` diz que a Claude só usa a chave dos Ajustes (também usa o servidor); `compromisso.md` põe "Não vou hoje" no escudo (está na faixa do app); `pc.md` diz que o fuso é São Paulo (padrão do código é UTC).
