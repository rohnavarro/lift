# Ideia: Compromisso (consistência na academia)

> Rascunho de 2026-12-20. O plano que saiu daqui está em [compromisso.md](compromisso.md).

O Kilo começou só contando repetições. Mas o problema de verdade é **ir**: na hora de sair de casa a cabeça arranja desculpa. O app pode ser um coach que sabe onde você está, sabe se você treinou e não dá para burlar tão fácil quanto um script no PC.

Tudo aqui é um módulo opcional. Por enquanto fica **tudo ligado**, sem tela de configuração; no futuro, quem usar o app open source escolhe o que quer.

## Peças

1. **Prova de que foi**
   - Cerca virtual (geofence) em casa e na academia: o iOS avisa o app ao sair/chegar, mesmo fechado.
   - Níveis de prova, do mais fraco ao mais forte: saiu de casa → chegou na academia → ficou X min lá → **treino registrado no relógio** (séries contadas + batimento). O último é o difícil de fingir.
   - "Só saiu de casa" também pode contar como vitória parcial (ex.: caminhada).

2. **Coach**
   - Lembrete na hora combinada, com frases e um **juramento** escrito por você para ler antes de sair.
   - Escalada se você não sai: lembra de novo, mostra o juramento, mostra a sequência (streak) que vai quebrar.
   - IA que conhece seu histórico (treinos, faltas, desculpas que você já deu) e fala como um amigo, não como um robô.
   - Clima de onde você mora (WeatherKit): "não chove até as 20h, vai agora".

3. **Ponte com o PC**
   - O servidor do Kilo (`server/`) já recebe os treinos. Basta um endpoint tipo `GET /today` → "treinou hoje? qual nível de prova?".
   - Um agente no PC consulta isso e aplica a **consequência** (o PC vai "envelhecendo", trava até o dia seguinte) ou a **recompensa** (libera jogo, desbloqueia algo).
   - Nome: consequência / pacto, não punição.

## Pontos de atenção

- O agente do PC roda no kernel, então matar o processo não basta. O ponto fraco que sobra é a resposta "treinou hoje" ser falsificada na rede ou no disco. Solução: o servidor **assina** um comprovante do dia (`data + nível de prova`) com uma chave privada que fica só no servidor. O módulo do kernel guarda só a chave pública e aceita só comprovante assinado com a data de hoje. Sem treino, não há comprovante possível.
- PC é Arch Linux. Com root na própria máquina sempre sobra saída (pendrive live, `init=/bin/bash` no GRUB, `rmmod`). Para fechar de vez: o servidor guarda a senha de root e/ou a chave do disco (LUKS, desbloqueio pela rede tipo Clevis/Tang) e só entrega com o comprovante do dia. Proteger também o GRUB/BIOS com senha que fica no servidor.
- Sem internet ou com o servidor fora do ar: definir regra (ex.: tolerância de X horas) para não travar o PC por falha que não é sua.
- Localização em segundo plano exige permissão "Sempre" e precisa estar no [PRIVACY.md](../PRIVACY.md): hoje o app promete que nada sai do aparelho, salvo o servidor do próprio usuário.
- IA: a chamada à API da Claude sai do aparelho; o PRIVACY.md precisa dizer isso.

## Perguntas em aberto

Horário do alarme, apps bloqueados, saída de emergência, local da academia, comida no SparkyFitness, datas de férias, acesso do PC ao servidor.

## Decisões (2026-12-20)

- **Dia cumprido:** por enquanto basta sair de casa (passar de 200 m). Depois dá para exigir academia/treino.
- **Meta:** 5 dias por semana.
- **Enquadramento:** recompensa (o PC libera a sessão), não punição.
- **Coach:** tom livre, chat dentro do app com identidade visual própria (referência: Pumpy, do Fitfolio). Também ajuda na alimentação (foto do prato).
- **Juramento:** criado junto a partir de coisas que o Rodrigo já disse ao ChatGPT; muda com o tempo.
- **IA:** API da Claude direto do iPhone. A chave fica no Keychain/ajustes, nunca no repositório (o repo é público só para usar o build do GitHub).
- **Folgas:** modo férias para o fim de 2026 (viagem, academia fechada). No resto do ano a academia abre todo dia.
- **PC:** Arch Linux. Ele lê o estado pelo servidor; a parte do PC o Rodrigo faz depois. Também vale uma tela web simples.
- **Tudo ligado por padrão**, sem tela para escolher (por enquanto).

## O que o iOS permite (para não prometer o impossível)

- **Alarme que toma a tela e toca mesmo no silencioso:** AlarmKit (iOS 26), com som próprio.
- **"Não deixa mexer no celular":** app nenhum trava o iPhone, mas o Screen Time (FamilyControls/ManagedSettings) bloqueia os outros apps com um escudo até você sair de casa. Ligação e emergência sempre funcionam.
- **Câmera para garantir que você está vendo:** câmera frontal + Vision/ARKit (rosto e olhar) enquanto o juramento passa; sem rosto, pausa o vídeo/texto.
- **Saída de casa e academia:** monitoramento de região (CLMonitor), funciona com o app fechado. Raio de ~200 m.

## Frentes (uma thread cada)

1. **Despertar:** alarme AlarmKit + som bizarro, bloqueio de apps até sair de casa, juramento com câmera que não deixa pular.
2. **Localização e regras:** casa/academia, dia cumprido, meta semanal, modo férias, o que fazer quando algo falha (GPS, bateria, sem rede).
3. **Coach:** chat com Claude, identidade visual, juramento, alimentação por foto.
4. **Servidor e PC:** estado do dia/semana no servidor do Kilo, comprovante assinado, tela web, contrato documentado para o programa do Arch.
