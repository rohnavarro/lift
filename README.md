# Kilo

[English](README.en.md)

App gratuito e open source para Apple Watch e iPhone que vai detectar suas séries e contar repetições na musculação usando os sensores do relógio.

A maioria dos apps tenta adivinhar qual exercício você está fazendo. O Kilo não precisa: **ele segue o seu plano de treino**, então só tem que descobrir quando a série começa, quando termina e quantas repetições teve.

- Sem conta e sem rastreamento: [os dados ficam nos seus aparelhos](PRIVACY.md). Se quiser, mande uma cópia para [um servidor seu](server/README.md).
- Nos exercícios de perna, em que o pulso quase não se mexe, o iPhone vira o sensor: preso no aparelho ou no bolso.

## Situação atual

O app já registra um treino completo, mas a contagem foi ajustada com poucas gravações reais e com um conjunto de dados público, então **ainda não há precisão real para divulgar**. Por isso ele também grava séries rotuladas: são elas que vão permitir ajustar a contagem.

| Fase | O quê | Situação |
|---|---|---|
| 1 | Gravar séries no relógio e no iPhone; análise em Python | Pronto para testar em aparelhos |
| 2 | Contar repetições ao vivo no relógio | Pronto para testar em aparelhos |
| 3 | Plano de treino, Hevy e Apple Health | Pronto para testar em aparelhos |
| 4 | TestFlight público e App Store | Planejado |

## Treinos

Comece um treino vazio ou a partir de uma rotina. O iPhone mostra cada série com a carga da última vez, e o relógio conta as repetições e marca a série na tabela. Dá para corrigir tudo nos dois. Dá para concluir o treino em qualquer um dos dois. As séries de aquecimento têm um descanso próprio.

Crie rotinas no app, importe as suas do Hevy (exige Hevy Pro) ou use um arquivo JSON como [este exemplo](Packages/Core/Tests/CoreTests/plan-example.json). Elas também aparecem no relógio, para treinar sem o iPhone.

## Sono

A aba Sono lê suas noites do Apple Health: as fases (do próprio Apple Watch), a nota do sono, os batimentos, a variabilidade cardíaca, a respiração, a temperatura do pulso e o oxigênio, cada um comparado com o seu normal das últimas duas semanas. Ela também compara quanto você levanta depois de uma noite completa e de uma noite curta.

No relógio, o alarme inteligente vibra nos 30 minutos antes do alarme, quando sente sono leve. Depois, o relógio confere que você levantou (passos, coração acordado e relógio no pulso) antes de cancelar o alarme do iPhone, e vibra de novo se você voltar para a cama. Como funciona e o que ainda falta calibrar: [docs/sono.md](docs/sono.md).

## Como gravar uma boa série

1. No relógio, abra **Gravar uma série**, escolha o exercício e toque em **Iniciar**.
2. Fique parado por 3 segundos, faça a série e fique parado por mais 3 segundos.
3. Toque em **Parar** e informe as repetições que você realmente fez.
4. A gravação vai para o iPhone, onde você pode exportar o CSV.

Nos aparelhos de perna, use **Usar iPhone como sensor**. Prenda bem o iPhone, longe das partes móveis.

## Como compilar

São necessários iOS 26 e watchOS 26. O projeto do Xcode é gerado pelo [XcodeGen](https://github.com/yonaskolb/XcodeGen) a partir do `project.yml`:

```sh
brew install xcodegen
xcodegen generate
open Kilo.xcodeproj
```

Não tem Mac? O GitHub Actions compila os dois apps a cada push, inclusive no seu fork. No Linux, dá para testar a lógica e a análise:

```sh
# Lógica em Swift
docker run --rm -v "$PWD:/w" -w /w swift:6.2 swift test --package-path Packages/Core

# Análise em Python
cd analysis
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
.venv/bin/python -m unittest
.venv/bin/python report.py PASTA_COM_CSVS --plot out
```

| Pasta | Conteúdo |
|---|---|
| `Packages/Core` | Formato das gravações e lógica, sem frameworks da Apple |
| `Shared`, `iOS`, `Watch` | Apps em SwiftUI |
| `analysis` | Detecção de séries, contagem, gráficos e relatório de precisão |

## Como contribuir

Código, traduções e gravações são bem-vindos. Veja o [CONTRIBUTING.md](CONTRIBUTING.md).

## Apoie o projeto

O Kilo é e continuará gratuito. Não há links de doação dentro do app.

<!-- TODO: replace the placeholders below before announcing the project. -->
- GitHub Sponsors: `EM BREVE`
- Ko-fi: `EM BREVE`
- Pix: `CHAVE ALEATÓRIA EM BREVE` (com QR code)

## Licença

[GPL-3.0](LICENSE). A leitura da balança vem do [openScale](https://github.com/oliexdev/openScale), que também é GPL. Os exercícios em 3D vêm do [talktofit-3d-exercises](https://github.com/cihataykas/talktofit-3d-exercises) e as máquinas do [gym3d](https://github.com/devteamdrew/gym3d), os dois MIT.
