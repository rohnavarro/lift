# Kilo (antigo Lift): como o app funciona

> Retrato da branch `next` em 2026-12-21, lido direto do código, com o sono (PR #14) já mesclado. O que ainda está só em PR aberto aparece marcado. **Versão visual:** [mapa.html](mapa.html) (abra no navegador).

O Kilo começou contando repetições no Apple Watch e virou um coach que faz você sair de casa para treinar: acorda (dentro de uma janela fixa, no sono leve), bloqueia os apps, conversa, registra refeições, peso e sono, e libera o PC só com um comprovante assinado.

## Mapa das funcionalidades

```mermaid
mindmap
  root((Kilo))
    Treino
      Rotinas: app, Hevy, JSON
      Treino no iPhone
      Relógio conta as reps
      Treino só no relógio
      iPhone como sensor
      Gravar e calibrar
      Histórico
    Compromisso
      Alarme pelo sono
      Bloqueio de apps
      Juramento com o olhar
      Saiu de casa / academia
      Relatório da falta
      Dia de punição
      Widget da semana
    Kilo, o coach
      Chat com a Claude
      Lê seus dados
      Propõe juramento, rotina, refeição
      Avisos do dia
      Melhor horário de amanhã
    Refeições
      Busca TACO
      Código de barras
      Foto ou texto com IA
      Meta do dia
    Corpo
      Balança Bluetooth
      Composição corporal
    Sono
      Aba Sono: nota, fases, corpo à noite
      Prontidão do dia
      Janela do alarme
      Alarme inteligente no relógio
      Prova de que levantou
    Servidor e PC
      Cópia de tudo
      Comprovante assinado
      Proxy da Claude
```

## Como as peças se falam

```mermaid
flowchart LR
    subgraph Pulso
      W[Apple Watch<br/>conta reps, batimentos]
    end
    subgraph iPhone
      APP[App Kilo<br/>Início · Treino · Refeições · Sono]
      EXT[Extensões<br/>WakeMonitor · WakeShield · Widget]
      AG[(App Group<br/>commitment.json · food-log.json)]
    end
    subgraph Nuvem
      SRV[Servidor do Kilo<br/>Coolify, SQLite]
      CL[API da Claude]
      OFF[Open Food Facts]
      HV[Hevy]
    end
    SC[Balança Relaxmedic] -- Bluetooth --> APP
    W <-- WatchConnectivity --> APP
    APP <--> AG
    EXT <--> AG
    APP -- Apple Saúde --> HK[(HealthKit)]
    APP -- PUT arquivos --> SRV
    APP -- chat, relatório<br/>direto ou via servidor --> CL
    SRV -- /claude, /food/estimate --> CL
    APP -- sono, despertares<br/>(só com servidor) --> SRV
    APP -- código de barras --> OFF
    APP -- rotinas, treinos --> HV
    PC[PC Arch] -- GET /leitura/today<br/>comprovante assinado --> SRV
```

## Telas

```
iPhone: 4 abas, só ícones (o nome é para o VoiceOver)
├─ Início: recado do Kilo (abre o chat: cartões de proposta, menu Juramento), prontidão do dia, resumos de treino, refeições e sono (levam à aba), engrenagem → Ajustes
├─ Treino: semana e sequência, dia tocado, treino de hoje com Iniciar, outras rotinas; ícone de histórico; "+" → treino vazio, iPhone como sensor, nova rotina, importar
├─ Refeições: dia, calorias e macros, água, 4 refeições; ícone de ajustes → meta diária, corpo e balança
└─ Sono: noite escolhida, nota, fases; corpo à noite, duas semanas e esta noite abrem ao tocar; ícone do alarme → Despertar
Por cima de tudo: relatório de ontem ou juramento (manhã), faixa "Bloqueado" + "Não vou hoje"
Ajustes (uma linha cada, com o estado): Casa e academia · Despertar (janela do alarme, apps abertos) · Kilo (servidor, chave da Claude) · Hevy · Contagem de reps (gravações, calibrar, rotina de conferência)

Relógio: o alarme (à noite vem primeiro; some durante um treino) · treino do iPhone (abre sozinho) · gravar · treino interrompido · rotinas · gravar uma série
Widget "Esta semana": tela inicial e tela de bloqueio
```

## Documentos

| Documento | Conteúdo |
|---|---|
| [treino.md](treino.md) | Rotinas, treino, relógio, contagem de reps passo a passo, dados |
| [esforco.md](esforco.md) | Plano: medir o esforço da série, perguntar quantas sobravam e sugerir a carga |
| [compromisso-e-kilo.md](compromisso-e-kilo.md) | O dia do alarme ao PC, regras, bloqueio, Kilo, servidor |
| [refeicoes.md](refeicoes.md) | Refeições, estimativa por foto, meta, lista de alimentos |
| [corpo-e-sono.md](corpo-e-sono.md) | Balança Bluetooth, sono, janela do alarme e prontidão |
| [atividade-ao-vivo.md](atividade-ao-vivo.md) | Treino na Dynamic Island e na tela bloqueada, widget médio |
| [melhorias.md](melhorias.md) | O que melhorar, em ordem de prioridade |
| [plano.md](plano.md) | O plano vivo: ondas, tarefas, quem faz, estado |
| [mapa.html](mapa.html) | Tudo isso em uma página visual |

Antes de mexer em tela: [DESIGN.md](../brand/DESIGN.md) (cores, tipografia, componentes, movimento, voz e auditoria).

Planos e decisões (o porquê): [compromisso.md](../compromisso.md), [coach.md](../coach.md), [pc.md](../pc.md), [RELEASE.md](../RELEASE.md).

## Estado

| Parte | Estado |
|---|---|
| Treino, contagem, Hevy | Na `next`; contagem ainda sem acerto medido |
| Compromisso, Kilo, servidor, PC | Na `next` (PRs #1–#9); programa do PC ainda não existe |
| Refeições, marca Kilo, balança, Ajustes curto | Na `next` (PRs #10–#13) |
| Sono, janela do alarme, despertador no relógio, prontidão | Na `next` (PR #14 mesclado em 2026-12-21); nunca testado em aparelho |
| TestFlight / App Store | Planejado |

## Como manter isto visual

Pesquisa de 2026-12-21. Cinco formas, da mais barata para a mais cara:

1. **Diagramas Mermaid no Markdown** (já usados aqui). O GitHub desenha sozinho e o diagrama vive no mesmo PR que o código, então dá para atualizar junto.
2. **Página-mapa** ([mapa.html](mapa.html)): o dia, as peças, o estado e as melhorias numa tela só, para enxergar o todo.
3. **Mapa de telas com prints reais.** O CI já tira prints nos testes de interface (`scripts/ui_test.sh`); juntar esses prints num quadro (FigJam, Excalidraw ou um quadro do Claude) mostra o fluxo de verdade, e não o que a gente acha que ele é.
4. **Modelo C4** (Contexto → Contêineres → Componentes) com Structurizr ou IcePanel, se o projeto crescer e outras pessoas contribuírem. Para um app de uma pessoa, o diagrama de peças acima já cobre os dois primeiros níveis.
5. **Painel dos seus próprios dados.** O servidor já guarda tudo em SQLite com views (`workouts`, `sets`, `weighings`, dias de compromisso, e `nights`/`wakeups`, do sono). Em vez de Datasette, Metabase ou Grafana (outro serviço, mais RAM, outra senha), o próprio servidor desenha a página `/<segredo>/data` (`server/dashboard.py`, HTML com SVG, sem JavaScript e sem pedir nada de fora; link na página do compromisso). Ela mostra: calendário das últimas 12 semanas, peso e gordura, volume e séries por semana (sem aquecimento), 1RM estimado por exercício e quanto a contagem de reps acertou. **Refeições (`meals`, `water`) e sono (`nights`, `wakeups`) já chegam, mas ainda não têm gráfico.** Um painel mostra o que *está acontecendo* de fato: sequência, faltas por dia da semana, horário em que sai de casa, sono contra treino. É o que mais ajuda a decidir o que melhorar, sem mandar nada a terceiros.
