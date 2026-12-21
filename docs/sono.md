# Sono e despertar

> Plano e pesquisa de 2026-12-21. Nada disso foi testado em aparelho ainda: os limiares são estimativas até gravar algumas manhãs reais.

O Kilo tem quatro abas, só com ícone: Treino, Refeições, Sono e o próprio Kilo. A de Sono analisa a noite, e o relógio cuida do despertar.

## Análise da noite (`Core/Sleep.swift`, `iOS/SleepData.swift`, `iOS/SleepView.swift`)

- **As fases vêm do Apple Watch, pelo Apple Health** (`sleepAnalysis`: acordado, REM, leve, profundo). O Kilo não recalcula as fases. A Apple valida as dela contra polissonografia ([estudo da Apple, out/2025](https://www.apple.com/kr/health/pdf/Estimating_Sleep_Stages_from_Apple_Watch_Oct_2025.pdf)), e estudos independentes mostram que ela acerta bem a diferença entre dormindo e acordado e o tempo total, mas é menos precisa nas fases ([2024](https://pubmed.ncbi.nlm.nih.gov/39460013/), [2025](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC12038347/)).
- **Uma noite** é o sono principal que termina numa manhã. Trechos separados por mais de 2 h são sonos diferentes, e um cochilo nunca substitui a noite. Quando o iPhone e o relógio gravam a mesma noite, vale a fonte com fases, depois a mais longa, para não somar duas vezes.
- **Despertar** é um intervalo acordado de 3 minutos ou mais entre dormir e acordar.
- **Nota do sono (0 a 100)**, no espírito da nota do watchOS 26, que não é liberada para outros apps:
  - duração: 50 pontos, cheios a partir de 7 h 30 (5 ciclos), zero com 3 h;
  - regularidade: 30 pontos, cheios até 30 min da mediana das últimas 14 noites, zero a 2 h dela (só a partir de 3 noites; antes disso a nota é escalada das outras duas partes);
  - interrupções: 20 pontos, menos 1 a cada 3 min acordado e menos 2 por despertar a partir do segundo.
- **O corpo à noite:** batimentos (média e mínimo), variabilidade cardíaca (SDNN), respiração, temperatura do pulso e oxigênio. Cada um é comparado com a mediana das últimas 14 noites (precisa de 5). Batimento +5 bpm, variabilidade 20% abaixo, respiração +1,5/min, pulso +0,5 °C ou oxigênio abaixo de 93% viram um aviso. Um aviso pede atenção; dois, ou o pulso quente, sugerem treino leve. Nunca deixam de pedir para sair de casa.
- **Sono e treino:** o volume de cada treino (carga × reps) é comparado com a média da mesma rotina, para não comparar perna com braço. Depois de 2 treinos após noites de 7 h ou mais e 2 após noites com menos de 6 h, a aba mostra a diferença.
- O resumo de cada noite vai para `sleep.json` → servidor (view `nights`), e as últimas 7 noites vão para o Kilo.

## Alarme inteligente (`Core/WakeUp.swift`, `Watch/SmartAlarm.swift`)

A janela é a mesma todo dia: **8:00 a 8:30** por padrão, e muda em Ajustes → Despertar (início e largura: exata, 15, 30, 45 ou 60 min). Acordar no mesmo horário pesa mais que acertar o ciclo, então o clima não move mais o despertar: ele move o treino, e o horário de dormir sugerido é o início da janela menos 5 ciclos e 15 minutos. O alarme do iPhone (AlarmKit, `iOS/WakeAlarm.swift`) toca no fim de um ciclo se algum cai dentro da janela; senão, no fim dela. O relógio recebe esse horário e a distância até o início da janela (no máximo 30 min) (`WakePlan`, no contexto do WatchConnectivity) e se arma:

1. **Sessão smart alarm.** O watchOS deixa um app rodar até **30 minutos** antes de um alarme, mesmo fechado, lendo movimento e batimentos, e vibrar com `notifyUser` ([Apple](https://developer.apple.com/documentation/watchkit/using-extended-runtime-sessions.md)). Ela só pode ser marcada com o app aberto. Por isso o relógio se arma sempre que o Kilo abre nele, e a aba Sono avisa quando ele ainda não se armou para o próximo alarme.
2. **Sono leve.** A cada segundo, o desvio da aceleração (`Motion.variation`) acima de 0,01 g conta como pulso em movimento. A cada minuto, `SmartWake.decide` toca se: houve 6 s ou mais de movimento e o batimento subiu 3 bpm sobre a mediana da janela; ou houve movimento dois minutos seguidos; ou 20 s ou mais num minuto. Sem nada disso, toca no fim da janela. As fases do Apple Watch não servem aqui: só chegam ao Saúde depois da noite ([fórum da Apple](https://developer.apple.com/forums/thread/772957)). A ideia vem da actigrafia (Cole-Kripke, Sadeh) e de [Walch et al. 2019](https://github.com/ojwalch/sleep_classifiers), que usou acelerômetro e batimentos do Apple Watch contra polissonografia ([dados](https://physionet.org/content/sleep-accel/1.0.0/)).
3. **Vibração crescente:** toque subindo a cada 3 s, depois o alerta a cada 2 s, depois a vibração forte a cada segundo.

A ciência de acordar no sono leve é fraca ([revisão de 2024](https://pmc.ncbi.nlm.nih.gov/articles/PMC10969141)). O ganho certo aqui é a análise e a verificação, não o horário mágico.

## Prontidão do dia (`Core/Readiness.swift`)

De manhã, um veredito em cima das abas Treino e Sono, e no contexto do Kilo: **pode puxar**, **treino normal** ou **pega leve**. O treino nunca some; muda a carga.

| Sinal | Normal | Leve |
|---|---|---|
| Sono da noite | < 6,5 h | < 5 h |
| Nota do sono | < 75 | < 50 |
| Dívida em 7 noites | > 2 h | > 4 h |
| Corpo à noite (`VitalNote.advice`) | um sinal fora | dois ou mais, ou pulso quente |
| Dias seguidos treinando antes de hoje | 3 | 4 ou mais |

Qualquer sinal "leve" decide; senão, qualquer sinal "normal"; sem nenhum, pode puxar. Sem a noite de hoje, não há veredito. Os limites são estimativas a ajustar com o uso, como os do alarme.

## Provar que levantou (`WakeCheck`)

Ao tocar em **Acordei**, o relógio abre uma sessão de caminhada (descartada, sem ir para o Saúde) e espera, juntos:

- **30 passos** (`CMPedometer`);
- **coração acordado:** o maior batimento dos últimos 3 min pelo menos 8 bpm acima do batimento dormindo (a mediana da janela, ou o normal das últimas noites). Ficar de pé sozinho soma uns 10;
- **relógio no pulso.** Não existe API pública de detecção de pulso ([fórum da Apple](https://developer.apple.com/forums/thread/811405)), e o batimento às vezes continua chegando com o relógio solto. O relógio parado numa mesa tem aceleração quase constante; no pulso sempre há um tremor do pulso e da respiração. Dois minutos com todos os segundos abaixo de 0,0015 g contam como fora do pulso.

Sacudir o relógio na cama dá passos, mas não sobe o batimento. Sem nenhum batimento medido, valem o dobro de passos depois de 5 minutos.

Provado, o relógio avisa o iPhone (`WakeNews`). Se o alarme do iPhone ainda não tocou, ele é cancelado e a manhã começa ali: juramento e bloqueio, como se o alarme tivesse tocado. Sem prova até o horário do alarme, o alarme do iPhone toca normalmente.

Por 15 minutos depois de levantar, o relógio vigia a volta para a cama: 4 minutos sem passos, quase sem movimento e com o batimento de volta ao de dormir. Nesse caso ele vibra até você andar de novo, e precisa de passos novos.

## Calibrar

Cada manhã vira `wake-AAAA-MM-DD.json` → servidor (view `wakeups`), com o minuto a minuto da janela, a hora em que tocou e por quê, quando você parou, quando levantou, as voltas para a cama e se o relógio saiu do pulso. Comparando com as fases da mesma noite (view `nights`, que chegam pela manhã), dá para ajustar os limiares de `WakeTuning` e de `SmartWake` para o seu corpo. Falta também medir o limiar de fora do pulso: algumas manhãs com o relógio no pulso e outras na mesa.
