# Lift

[English](README.en.md)

App gratuito e open source para Apple Watch e iPhone que vai detectar suas séries e contar repetições na musculação usando os sensores do relógio.

A maioria dos apps tenta adivinhar qual exercício você está fazendo. O Lift não precisa: **ele segue o seu plano de treino**, então só tem que descobrir quando a série começa, quando termina e quantas repetições teve.

- Sem conta, sem servidor e sem rastreamento: [os dados ficam nos seus aparelhos](PRIVACY.md).
- Nos exercícios de perna, em que o pulso quase não se mexe, o iPhone vira o sensor: preso no aparelho ou no bolso.

## Situação atual

O app ainda está na fase de **coleta de dados**. Ele grava séries e você informa quantas repetições fez. O algoritmo de contagem existe só na análise em Python e foi testado apenas com dados simulados, então **ainda não há precisão real para divulgar**.

| Fase | O quê | Situação |
|---|---|---|
| 1 | Gravar séries no relógio e no iPhone; análise em Python | Pronto para testar em aparelhos |
| 2 | Contar repetições ao vivo no relógio | Em desenvolvimento |
| 3 | Plano de treino, Hevy e Apple Health | Em desenvolvimento |
| 4 | TestFlight público e App Store | Planejado |

## Como gravar uma boa série

1. No relógio, escolha o exercício e toque em **Iniciar**.
2. Fique parado por 3 segundos, faça a série e fique parado por mais 3 segundos.
3. Toque em **Parar** e informe as repetições que você realmente fez.
4. A gravação vai para o iPhone, onde você pode exportar o CSV.

Nos aparelhos de perna, use **Usar iPhone como sensor**. Prenda bem o iPhone, longe das partes móveis.

## Como compilar

São necessários iOS 26 e watchOS 26. O projeto do Xcode é gerado pelo [XcodeGen](https://github.com/yonaskolb/XcodeGen) a partir do `project.yml`:

```sh
brew install xcodegen
xcodegen generate
open Lift.xcodeproj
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

O Lift é e continuará gratuito. Não há links de doação dentro do app.

<!-- TODO: replace the placeholders below before announcing the project. -->
- GitHub Sponsors: `EM BREVE`
- Ko-fi: `EM BREVE`
- Pix: `CHAVE ALEATÓRIA EM BREVE` (com QR code)

## Licença

[MIT](LICENSE)
