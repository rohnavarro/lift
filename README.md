# RepLivre (nome provisório)

App gratuito e open source para Apple Watch e iPhone que vai detectar séries e contar repetições de musculação, guiado pelo seu plano de treino. Hoje ele **grava** séries rotuladas, que servem para desenvolver o algoritmo.

Free, open source Apple Watch and iPhone app that will detect sets and count gym reps, guided by your workout plan. Today it **records** labeled sets, used to develop the algorithm.

| Pasta / Folder | |
|---|---|
| `project.yml` | XcodeGen. O nome do app fica em `APP_DISPLAY_NAME` e `APP_BUNDLE_ID`. |
| `Packages/Core` | Swift sem frameworks da Apple; testa no Linux. / Plain Swift, tested on Linux. |
| `Shared`, `iOS`, `Watch` | SwiftUI |
| `analysis` | Python |

```sh
# Core
docker run --rm -v "$PWD:/w" -w /w swift:6.2 swift test --package-path Packages/Core

# Analysis
cd analysis && python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
.venv/bin/python -m unittest
.venv/bin/python report.py ../recordings --plot out
```

Licença / License: MIT
