# Treino na Ilha Dinâmica e na tela bloqueada

Enquanto um treino está em andamento no iPhone, uma Atividade ao Vivo mostra o exercício, a série, o peso × reps (ou o descanso, ou as reps que o relógio está contando) e um traço por série do exercício.

- Botões: **Série feita** (o mesmo que marcar a série no app), e durante o descanso **+30 s** e **Pular**. Funcionam com o app fechado.
- Tocar nela abre o treino.
- Começa com o treino e some ao salvar ou descartar. Se você a dispensar, ela só volta quando o app for reaberto.
- O fim do descanso é mostrado sozinho, sem o app precisar acordar.

## Widget médio

O widget "Esta semana" tem um tamanho médio: próximo treino, sequência, a semana (um traço por dia de treino) e o último treino.

## A ilha e a tela bloqueada

Mascote à esquerda, um número à direita (o descanso, as reps contadas ou a série "2/4"), com uma cor por estado: azul no descanso, branco na série, dourado no recorde. O mínimo é o anel do descanso. Aberta, mostra o peso × reps ou o descanso grande, os traços das séries e os botões.

## "Cadê você?"

Em dia de treino ainda não cumprido, uma segunda Atividade ao Vivo aparece às 13:00 com o Kilo bravo, a rotina do dia e a contagem até a cobrança (15h). É agendada quando o app é aberto de manhã (`Activity.request(…, start:)`, iOS 26); aberto entre 13h e 15h, começa na hora. Some quando o dia é cumprido ou relatado. Às 15h o app pode estar fechado: aí ela perde a contagem e fica até o app acordar ou o iOS encerrá-la. Se você a dispensar, não volta no mesmo dia.
