# Política de privacidade

[English](#privacy-policy)

O Lift não tem conta, anúncios, análise de uso nem rastreamento. O desenvolvedor não tem servidor e não recebe nenhum dado seu.

**O que o app grava:** movimento (aceleração, rotação, gravidade e orientação), frequência cardíaca, exercício, repetições, carga, data e hora, e o pulso em que você usa o relógio.

**Onde fica:** no seu Apple Watch e no seu iPhone. Gravações e treinos são apagados do relógio depois que chegam ao iPhone. O movimento de cada série contada num treino também é guardado, e só as 100 mais recentes ficam no iPhone. A chave de API do Hevy, se você usar, fica nas chaves do iPhone. Se você usa o backup do iPhone, ela pode fazer parte dele.

**Quando sai dos aparelhos:** só quando você exporta um arquivo, usa a integração opcional com o Hevy ou conecta um servidor seu. Com o Hevy, o app busca a lista de exercícios do Hevy quando você vai escolher um e suas rotinas quando você toca em importar. Ele envia um treino (nome, exercícios, séries, repetições, carga e horários) quando você toca em enviar ou salva com **Salvar também no Hevy** ligado, e uma rotina nova quando você salva com **Criar também no Hevy** ligado. As duas opções vêm ligadas se você colocou a chave. Um treino concluído pelo relógio também vai para o Hevy se houver chave.

**Seu servidor:** se você colocar o endereço de um servidor seu em Ajustes, o app manda para lá, sozinho, uma cópia de cada treino, do movimento de cada série, da frequência cardíaca gravada junto, das rotinas e dos ajustes da contagem. Também manda cada dia do compromisso: a prova do dia (saiu de casa, chegou à academia ou treinou), o horário em que saiu de casa os pedidos de saída de emergência, com o motivo, e o relatório escrito depois de uma falta. E manda o resumo das últimas noites de sono e o registro de cada manhã do relógio. O servidor mostra um resumo de hoje, assinado, a quem tiver o endereço de leitura que ele gera, como um programa no seu computador. Sem endereço, nada é enviado. O endereço fica nas chaves do iPhone. Apagar algo no app não apaga a cópia no servidor.

**Localização:** o iPhone avisa o app, mesmo fechado, quando você sai de um círculo de 200 m em volta da sua casa ou entra num de 100 m em volta da academia. Ao abrir, o app também confere onde você está. Ele guarda só a casa e a academia (latitude e longitude) e, de cada dia, se você saiu, o horário da primeira saída e se chegou à academia. O caminho que você faz não é gravado. Tudo fica no iPhone, numa pasta que o app divide com os widgets dele.

**Balança:** se você ligar **Ler minha balança** em Ajustes, o app conversa pelo Bluetooth com a balança Relaxmedic quando você sobe nela, mesmo fechado. Ele manda à balança a sua altura, idade, sexo e último peso, porque ela só mede com isso, e guarda no iPhone cada pesagem: peso, impedâncias e a composição corporal calculada a partir delas. Com um servidor seu, as pesagens vão para lá junto com o resto.

**Apple Health:** o app lê a frequência cardíaca durante o treino e usa uma sessão de treino para manter os sensores ligados. Ao salvar um treino, ele grava no Apple Health uma sessão de musculação com os dados coletados durante ela, como a frequência cardíaca.

**Sono:** a aba Sono lê do Apple Health, nas últimas 30 noites, as fases do sono, a frequência cardíaca, a variabilidade cardíaca, a respiração, a temperatura do pulso e o oxigênio no sangue, e guarda no iPhone um resumo de cada noite. Nada disso é gravado no Apple Health.

**Alarme no relógio:** nos 30 minutos antes do alarme, o relógio sente o movimento do pulso e a frequência cardíaca para vibrar no sono leve. Depois, para conferir que você levantou, conta seus passos e lê a frequência cardíaca numa sessão de caminhada que é descartada, sem ir para o Apple Health. Fica guardado, por manhã, um minuto a minuto da janela (quanto o pulso se mexeu e a frequência cardíaca média) e os horários em que o relógio vibrou, em que você parou o alarme e em que levantou. Esse registro vai do relógio para o iPhone.

**Despertar e bloqueio:** o app lê o seu sono no Apple Health para marcar o alarme da manhã no fim de um ciclo. Com o Tempo de Uso, ele bloqueia os apps que você não escolheu, desde o alarme até você sair de casa. O iOS não mostra ao Lift quais apps você tem nem quais escolheu: o app só guarda códigos opacos, no iPhone.

**Câmera:** durante o juramento da manhã, a câmera frontal confere se você está olhando para a tela. A imagem é analisada no iPhone, na hora, e nunca é gravada nem enviada.

**Saída de emergência:** para julgar um pedido, o app manda à API da Claude (Anthropic), com a chave que você colocou, o motivo que você escreveu, a sua semana de treinos e os motivos das últimas 8 semanas. Sem chave nem servidor com chave, nada é enviado.

**Coach:** se você colocar uma chave da Claude em Ajustes, o Kilo, o coach do app, conversa pela API da Claude (Anthropic) com essa chave. Cada mensagem do chat vai para lá junto com as mensagens recentes, a sua semana, os dias dos últimos 28 dias (se você saiu de casa, chegou à academia ou treinou), os motivos das emergências, os seus últimos treinos (nome, séries, carga e duração), os relatórios das faltas (gatilhos, o que aconteceu e o plano), as suas últimas 7 noites de sono (duração, nota, despertares e o que no corpo ficou fora do normal) e o seu juramento. As notas que você cola para montar o juramento também vão. O mesmo contexto vai quando o app escreve as notificações do dia. Sem chave nem servidor com chave, nada é enviado e as notificações usam frases prontas. A conversa fica no iPhone.

**Claude pelo seu servidor:** sem chave no iPhone, se o seu servidor tiver uma chave da Claude, o app manda o mesmo conteúdo (do coach, das notificações e dos julgamentos) ao seu servidor, que repassa à API da Claude com a chave dele e devolve a resposta. O servidor não guarda essas mensagens.

**Clima e sono:** para sugerir o horário de treinar amanhã, o app pede a previsão do tempo da sua casa ao Apple Weather (WeatherKit) e lê o seu sono no Apple Health.

**Como apagar:** apague gravações e treinos no iPhone, ou apague o app. O que já foi para o Hevy ou para o Apple Health deve ser apagado lá. Remova as chaves do Hevy e da Claude e o endereço do servidor em Ajustes antes de apagar o app, porque o iPhone pode mantê-los.

Dúvidas: [abra uma issue](https://github.com/rohnavarro/lift/issues). Issues são públicas; não inclua dados de saúde.

---

# Privacy policy

Lift has no account, ads, analytics or tracking. The developer has no server and receives none of your data.

**What the app records:** motion (acceleration, rotation, gravity and orientation), heart rate, exercise, reps, load, date and time, and which wrist you wear the watch on.

**Where it stays:** on your Apple Watch and iPhone. Recordings and workouts are deleted from the watch after they reach the iPhone. The movement of every set counted during a workout is kept too, and only the newest 100 stay on the iPhone. Your Hevy API key, if you use one, stays in the iPhone's keychain. If you back up your iPhone, it may be part of the backup.

**When it leaves your devices:** only when you export a file, use the optional Hevy integration or connect a server of your own. With Hevy, the app fetches Hevy's list of exercises when you go to choose one, and your routines when you tap import. It sends a workout (name, exercises, sets, reps, load and times) when you tap send or save with **Also save to Hevy** on, and a new routine when you save with **Also create in Hevy** on. Both start on if you added the key. A workout finished on the watch also goes to Hevy if there is a key.

**Your server:** if you enter the address of a server of your own in Settings, the app sends it, without asking each time, a copy of each workout, the movement of each set, the heart rate recorded with it, your routines and the counting adjustments. It also sends each day of the commitment: the day's proof (left home, reached the gym or worked out), when you left home the emergency exit requests, with their reasons, and the review written after a miss. And it sends the summary of your last nights of sleep and the watch's log of each morning. The server shows a signed summary of today to anyone with the read address it makes, such as a program on your computer. Without an address, nothing is sent. The address stays in the iPhone's keychain. Deleting something in the app does not delete the copy on the server.

**Location:** the iPhone tells the app, even when it is closed, when you leave a 200 m circle around your home or enter a 100 m one around the gym. When you open it, the app also checks where you are. It keeps only your home and gym (latitude and longitude) and, for each day, whether you left, the time you first left and whether you reached the gym. The route you take is not recorded. Everything stays on the iPhone, in a folder the app shares with its widgets.

**Scale:** if you turn on **Read my scale** in Settings, the app talks over Bluetooth to the Relaxmedic scale when you step on it, even when closed. It sends the scale your height, age, sex and last weight, because it only measures with them, and keeps each weighing on the iPhone: weight, impedances and the body composition computed from them. With a server of yours, weighings go there with the rest.

**Apple Health:** the app reads heart rate during the workout and uses a workout session to keep the sensors running. When you save a workout, it writes a strength training session to Apple Health with the data collected during it, such as heart rate.

**Sleep:** the Sleep tab reads from Apple Health, for the last 30 nights, your sleep stages, heart rate, heart rate variability, breathing, wrist temperature and blood oxygen, and keeps a summary of each night on the iPhone. None of it is written to Apple Health.

**Alarm on the watch:** in the 30 minutes before the alarm, the watch feels your wrist's movement and your heart rate to vibrate in light sleep. Then, to check that you got up, it counts your steps and reads your heart rate in a walking session that is discarded, never reaching Apple Health. For each morning it keeps a minute-by-minute log of the window (how much the wrist moved and the average heart rate) and when the watch vibrated, when you stopped the alarm and when you got up. That log goes from the watch to the iPhone.

**Wake-up and lock:** the app reads your sleep from Apple Health to set the morning alarm at the end of a cycle. With Screen Time, it locks the apps you didn't choose, from the alarm until you leave home. iOS doesn't tell Lift which apps you have or which you chose: the app only keeps opaque codes, on the iPhone.

**Camera:** during the morning oath, the front camera checks that you are looking at the screen. The image is analyzed on the iPhone, as it comes, and is never saved or sent.

**Emergency exit:** to judge a request, the app sends Claude's API (Anthropic), with the key you entered, the reason you wrote, your training week and the reasons from the last 8 weeks. Without a key or a server with one, nothing is sent.

**Coach:** if you enter a Claude key in Settings, Kilo, the app's coach, talks through Claude's API (Anthropic) with that key. Each chat message is sent there with the recent messages, your week, the last 28 days (whether you left home, reached the gym or trained), the reasons of your emergencies, your latest workouts (name, sets, load and duration), your miss reviews (triggers, what happened and the plan), your last 7 nights of sleep (duration, score, awakenings and what in your body was off its usual) and your oath. The notes you paste to build the oath are sent too. The same context is sent when the app writes the day's notifications. Without a key or a server with one, nothing is sent and the notifications use ready-made lines. The conversation stays on the iPhone.

**Claude through your server:** with no key on the iPhone, if your server has a Claude key, the app sends the same content (the coach's, the notifications' and the judgments') to your server, which passes it to Claude's API with its key and returns the reply. The server does not keep these messages.

**Weather and sleep:** to suggest tomorrow's time to train, the app asks Apple Weather (WeatherKit) for the forecast at your home and reads your sleep from Apple Health.

**How to delete it:** delete recordings and workouts on the iPhone, or delete the app. Anything already in Hevy or Apple Health must be deleted there. Remove the Hevy and Claude keys and the server address in Settings before deleting the app, because the iPhone may keep them.

Questions: [open an issue](https://github.com/rohnavarro/lift/issues). Issues are public; do not include health data.
