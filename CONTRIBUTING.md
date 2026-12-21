# Como contribuir

[English](#contributing)

Para bugs e ideias, abra uma [issue](https://github.com/rohnavarro/lift/issues). Para mudanças grandes, converse numa issue antes de escrever o código.

## Código

- Edite o `project.yml`, nunca o `.xcodeproj`: ele é gerado e não vai para o repositório.
- Código, comentários e commits em inglês. Commits pequenos e descritivos.
- A detecção de séries e repetições não usa bibliotecas de terceiros. No resto, evite dependências novas; a licença precisa ser compatível com GPL-3.0.
- Lógica sem interface fica em `Packages/Core`, com teste, para rodar também no Linux.
- Todo texto do app entra em `Shared/Localizable.xcstrings`, em inglês e português.
- Antes do pull request, rode os testes do [README](README.md#como-compilar). O CI roda os mesmos testes e compila os apps. Os testes de interface rodam depois do merge na `next`; para rodar antes, no pull request, coloque a etiqueta `ui`.
- O CI dos pull requests não tem acesso a nenhum segredo. O envio ao TestFlight é manual e só o mantenedor roda.

## Gravações

Séries reais são a ajuda mais valiosa agora, principalmente com exercícios e ritmos variados. **As gravações ficam públicas.** Antes de enviar uma:

- confira se o número de repetições está certo;
- apague os valores da coluna `hr` (frequência cardíaca), mantendo a coluna vazia;
- troque `startedAt`, na primeira linha, por `2000-01-01T00:00:00Z`.

---

# Contributing

For bugs and ideas, open an [issue](https://github.com/rohnavarro/lift/issues). For large changes, discuss them in an issue before writing code.

## Code

- Edit `project.yml`, never the `.xcodeproj`: it is generated and not committed.
- Code, comments and commits in English. Small, descriptive commits.
- Set and rep detection uses no third-party libraries. Elsewhere, avoid new dependencies; licenses must be compatible with GPL-3.0.
- Logic without UI goes in `Packages/Core`, with a test, so it also runs on Linux.
- Every string in the app goes in `Shared/Localizable.xcstrings`, in English and Portuguese.
- Before a pull request, run the tests in the [README](README.en.md#building). CI runs the same tests and builds the apps. The UI tests run after the merge into `next`; to run them earlier, on the pull request, add the `ui` label.
- CI for pull requests has no access to any secret. The TestFlight upload is manual and only the maintainer runs it.

## Recordings

Real sets are the most valuable help right now, especially with varied exercises and tempos. **Recordings become public.** Before sending one:

- check that the number of reps is right;
- clear the values in the `hr` (heart rate) column, keeping the column empty;
- replace `startedAt`, on the first line, with `2000-01-01T00:00:00Z`.
