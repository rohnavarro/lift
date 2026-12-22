# Corpo (balança) e sono

> Parte da [documentação do app](README.md). Corpo e sono estão na branch `next` (2026-12-21; o sono veio do PR #14 e foi mesclado na `next`). O sono nunca foi testado em aparelho: os limiares são estimativas.

## Corpo e a balança Relaxmedic

**Onde:** aba Refeições → ícone de ajustes → **Corpo e balança** (`iOS/BodyView.swift`); a linha mostra o último peso ou "Conectar balança". Antes da primeira pesagem, tocar nela liga a balança e abre a tela; o mesmo botão existe dentro dela.

```mermaid
sequenceDiagram
    participant B as Balança (Bluetooth)
    participant K as Kilo (iPhone, mesmo em segundo plano)
    participant F as weighings.json
    participant S as Servidor
    K->>B: perfil (hora, altura, último peso, sexo, idade)
    B-->>K: peso ao vivo (0xA2)
    B-->>K: resultado: peso + 10 impedâncias (0xA3, repete até o ack)
    K->>B: ack
    K->>F: salva a pesagem (sem duplicar)
    K->>S: envia a cópia
    K->>K: grava no Apple Saúde
    K-->>K: aviso "Peso salvo"
```

- **O que mede:** peso e dez impedâncias. Com a fórmula `WLA25` da Fitdays (portada do openScale), calcula IMC, gordura, água, músculo, osso, gordura subcutânea, gordura visceral (1 a 20), proteína, músculo esquelético, metabolismo basal, massa magra e idade metabólica (`Core/Scale.swift`). Sem altura, ou com impedância inválida (de tênis, por exemplo), sai só o peso; sem altura, a tela pede que você a informe (vale a partir da próxima pesagem). O sexo é "masculino" até você escolher outro, na tela e na fórmula.
- **A tela mostra:** peso, variação de 30 dias, gordura, músculo, água, gordura visceral, os seus dados (altura, ano de nascimento, sexo) e as últimas 60 pesagens. Deslizar uma pesagem apaga (e apaga a cópia no Apple Saúde). Não há edição: apague e suba de novo na balança.
- **Variação de 30 dias:** último peso menos a pesagem mais antiga dos 30 dias antes da última pesagem. Some quando não há pesagem antiga nessa janela.
- **Em segundo plano:** a primeira vez o app procura o serviço `FFB0` com nome `relaxmedic*` e guarda o aparelho. Depois deixa um pedido de conexão sem prazo: o iOS acorda o app quando você sobe na balança. Não funciona se você fechou o app arrastando para cima.
- **Para onde vai:** `Documents/weighings.json`, o servidor (view `weighings`) e as ferramentas do Kilo. Cada pesagem também vai para o Apple Saúde (peso e, quando há composição, gordura corporal), e é de lá que a meta de calorias lê o peso. O app pede a permissão na tela Corpo; pesagens anteriores à permissão não são enviadas depois.

## Sono

Plano, pesquisa e limiares em [docs/sono.md](../sono.md).

- **Onde:** aba Sono (ícone de cama; `iOS/SleepView.swift`, dados em `iOS/SleepData.swift`, contas em `Core/Sleep.swift`). Estágios do Apple Saúde; uma "noite" é o sono principal que termina de manhã. Na tela: a noite, a nota e os estágios. Uma linha cada abre: corpo à noite (batimentos, HRV, respiração, temperatura do pulso e oxigênio, comparados com a mediana de 14 noites); as duas semanas, com o sono contra volume de treino; e a noite (pontos da nota, despertares, tempo para dormir e a manhã do relógio). Arrastar o dedo num gráfico (estágios ou duas semanas) mostra no topo do cartão o estágio e o trecho, ou a noite e quanto ficou da meta. Embaixo, o próximo alarme e a hora de deitar. O ícone de despertador abre Ajustes → Despertar, onde ficam o despertador inteligente e a prova de que levantou.
- **Nota do sono (0 a 100):** duração 50 pontos (cheia com 7,5 h, zero com 3 h), regularidade 30 pontos (contra a mediana de 14 noites, precisa de 3 noites), interrupções 20 pontos.
- **Janela do alarme:** a mesma todo dia, 8:00 a 8:30 por padrão, ajustável em Ajustes → Despertar. O alarme do iPhone toca no fim de um ciclo de 90 min que caia na janela (de preferência o quinto), senão no fim dela. O clima move o treino, não o despertar. A sugestão de hora de dormir (a da noite anterior e a da aba Sono) vem do início da janela.
- **Despertador inteligente no relógio:** o iPhone manda o plano (`WakePlan`); o relógio acorda a partir do início da janela (no máximo 30 min antes do alarme) quando vê movimento e batimento subindo; senão toca no fim da janela. Só fica armado se você abriu o Kilo no relógio naquela noite; a aba Sono avisa quando ainda não. À noite o alarme é o primeiro item da tela do relógio, e some durante um treino.
- **Prova de que levantou:** depois de "Acordei", 30 passos, batimento 8 bpm acima do sono e o relógio no pulso. A prova cancela o alarme do iPhone (se ele ainda não tocou) e começa o juramento e o bloqueio mais cedo, pelas mesmas regras da manhã (`Wake.oathDue`, `Wake.shouldBlock`). Fica de olho 15 min para ver se você voltou para a cama.
- **Prontidão do dia** (`Core/Readiness.swift`): pode puxar, treino normal ou pega leve, a partir da noite, da nota, da dívida de sono e dos dias seguidos treinando. Aparece no Início e vai para o Kilo. O treino nunca some; muda a carga.
- **Uma só noite passada:** o recado do Kilo (aviso de pouco sono) e o lembrete das 23:30 leem a mesma noite da aba Sono (`LastNight` sai de `Sleep.nights`). Os limites diferem de propósito: o recado fala em menos de 6 h, a prontidão pede leve abaixo de 5 h e normal abaixo de 6,5 h.
- **Dados e privacidade:** `sleep.json` (últimas 30 noites) e `wake-AAAA-MM-DD.json` ficam no iPhone. Com servidor, vão para ele (views `nights` e `wakeups`). As últimas 7 noites, a dívida e a prontidão vão à Claude no contexto do Kilo, das notificações e do recado do dia, direto ou pelo servidor. Detalhes e o texto da política em [PRIVACY.md](../../PRIVACY.md).
