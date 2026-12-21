# Corpo (balança) e sono

> Parte da [documentação do app](README.md). Corpo está na branch `next` (2026-12-21). Sono está só no PR #14 (branch `sono`, rascunho, ainda não testado em aparelho).

## Corpo e a balança Relaxmedic

**Onde:** aba Refeições → cartão Corpo (`iOS/BodyView.swift`). Antes da primeira pesagem, tocar no cartão com "Conectar balança" liga a balança e abre a tela; o mesmo botão existe dentro dela.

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

## Sono (PR #14, ainda fora da `next`)

Plano completo em `docs/sono.md` da branch `sono`.

- **Aba Sono:** estágios do Apple Saúde; uma "noite" é o sono principal que termina de manhã. Cartões: nota, estágios, corpo à noite (batimentos, HRV, respiração, temperatura do pulso, oxigênio comparados com a mediana de 14 noites), despertar, tendência de duas semanas e sono contra volume de treino.
- **Nota do sono (0 a 100):** duração 50 pontos (cheia com 7,5 h, zero com 3 h), regularidade 30 pontos (contra a mediana de 14 noites, precisa de 3 noites), interrupções 20 pontos.
- **Despertador inteligente no relógio:** o iPhone manda o plano; o relógio acorda até 30 min antes quando vê movimento e batimento subindo; senão toca no fim da janela. Só fica armado se você abriu o Kilo no relógio naquela noite.
- **Prova de que levantou:** depois de "Levantei", 30 passos, batimento 8 bpm acima do sono e o relógio no pulso. A prova cancela o alarme do iPhone e começa o juramento e o bloqueio mais cedo. Fica de olho 15 min para ver se você voltou para a cama.
- **Dados:** `sleep.json` e `wake-AAAA-MM-DD.json`, views `nights` e `wakeups` no servidor; as últimas 7 noites vão para o Kilo.
