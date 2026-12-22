# O PC e o comprovante do dia

Contrato para o programa do PC (Arch Linux), que libera a sessão quando o dia do [compromisso](compromisso.md) está cumprido. É **recompensa, não punição**: o dia cumprido libera o PC; nada aqui apaga, desliga ou estraga algo.

## De onde vem

O iPhone manda cada dia para o [servidor do Lift](../server/README.md). O servidor calcula o dia com as mesmas regras do app (`server/commitment.py` e `Core/Commitment.swift` passam pelos mesmos casos de teste), inclusive os dias de treino e as férias que o usuário mudou (`rules-<ms>.json`), cada dia com as regras que valiam para ele e assina o comprovante de hoje com Ed25519. A chave privada fica só no servidor (`/data/signing.key`, criada na primeira vez que ele sobe).

| Endereço | O que é |
|---|---|
| `GET https://SERVIDOR/key` | Chave pública, em PEM. Público. |
| `GET https://SERVIDOR/LEITURA/today` | Comprovante de hoje, assinado. |
| `GET https://SERVIDOR/SENHA/` | Tela web: hoje, a semana, a sequência e as emergências. Mostra o endereço `LEITURA`. |

`LEITURA` é um código só de leitura, derivado da senha (`SENHA`). O PC guarda só ele: com ele dá para ler o comprovante, mas não para mandar dias nem ver a tela web.

### Quem pode mandar um dia

A senha sozinha não basta: o iPhone assina cada dia e cada mudança de casa ou academia com uma chave P-256 que não sai do Secure Enclave, e o servidor só aceita dia assinado por ela ([formato](../server/README.md#signed-requests)). Trocar de iPhone é à mão no servidor (`python /lift_server.py forget-device`).

Limites: o servidor confia na **primeira** chave que receber, e o que foi gravado antes dela continua lá; quem tem root no servidor muda o que quiser; e um app modificado poderia assinar qualquer coisa (App Attest ficou de fora). O formato do comprovante não mudou.

## O comprovante

```json
{"receipt": "{\"day\":\"2026-12-21\",\"done\":true,\"emergency\":false,\"penalty\":[],\"mustGoToday\":false,\"proof\":\"leftHome\",\"rest\":false,\"reviewDue\":false,\"test\":false,\"unlock\":true,\"vacation\":false,\"validUntil\":\"2026-12-22T00:00:00-03:00\"}",
 "signature": "base64 de 64 bytes"}
```

A assinatura cobre exatamente os bytes UTF-8 da string `receipt`. Confira a assinatura **antes** de ler o JSON de dentro.

| Campo | Significado |
|---|---|
| `day` | O dia, `yyyy-MM-dd`, no fuso do servidor (`TZ`, `America/Sao_Paulo`). |
| `proof` | A prova que conta: `none`, `leftHome`, `atGym` ou `workout`. Vira `none` se houve emergência aprovada. |
| `done` | O dia está cumprido. |
| `mustGoToday` | Hoje não dá para faltar (faltou ontem, ou a semana precisa de todos os dias que sobram). |
| `vacation` | Dia de férias: não conta nem falha. |
| `emergency` | Houve saída de emergência aprovada hoje. O dia é falta. |
| `rest` | Dia de descanso: fora dos dias de treino (no início seg, ter, qua, sex e sáb; mudam em Ajustes) e fora das férias. |
| `reviewDue` | Ontem foi dia de treino perdido e o relatório da falta ainda não foi escrito no app. |
| `penalty` | Dia de punição e por quê: `twoInARow` (duas faltas seguidas) e/ou `weekLost` (a semana não fecha mais a meta). Lista vazia nos outros dias. |
| `test` | Período de teste (até 2027-01-10): `unlock` é sempre `true`. Com `penalty`, `reviewDue` ou `done: false`, o PC só avisa que estaria travado. |
| `unlock` | Em `test`, sempre. Fora dele: sem `reviewDue`, e: em dia de punição, só com `proof` `atGym` ou `workout`; nos outros dias, com `done`, `vacation` ou `rest` sem `mustGoToday`. **É o único campo que decide** se libera. |
| `validUntil` | Meia-noite seguinte, com fuso. Depois disso o comprovante não vale mais. |

O mesmo conteúdo sempre gera o mesmo comprovante, então pode buscar a cada minuto sem custo.

## Como conferir

Guarde a chave pública **uma vez**, à mão, no PC (por exemplo em `/etc/lift/key.pem`). Nunca busque a chave na hora de conferir: quem mexesse na resposta mexeria na chave também. A chave crua (32 bytes) são os últimos 32 bytes do DER dentro do PEM.

**Python, sem dependência:** copie [`server/ed25519.py`](../server/ed25519.py) para junto do programa.

```python
import base64, json, urllib.request
from datetime import datetime
from zoneinfo import ZoneInfo
from ed25519 import verify

PEM = open("/etc/lift/key.pem").read()
KEY = base64.b64decode("".join(l for l in PEM.splitlines() if "-----" not in l))[-32:]
URL = "https://SERVIDOR/LEITURA/today"

def today_unlocks():
    """True, False, or None when the server can't be reached."""
    try:
        answer = json.load(urllib.request.urlopen(URL, timeout=10))
    except OSError:
        return None
    text = answer["receipt"]
    if not verify(KEY, text.encode(), base64.b64decode(answer["signature"])):
        return False  # tampered: never unlock, never count as "no network"
    receipt = json.loads(text)
    now = datetime.now(ZoneInfo("America/Sao_Paulo"))
    fresh = receipt["day"] == now.date().isoformat() and now < datetime.fromisoformat(receipt["validUntil"])
    return fresh and receipt["unlock"]
```

**C, com libsodium:** `crypto_sign_verify_detached(signature, (const unsigned char *)receipt, strlen(receipt), key) == 0`, com `key` os 32 bytes crus.

**Shell, com OpenSSL 3:**

```sh
curl -s https://SERVIDOR/LEITURA/today > answer.json
jq -j .receipt answer.json > receipt.txt
jq -r .signature answer.json | base64 -d > signature.bin
openssl pkeyutl -verify -pubin -inkey /etc/lift/key.pem -rawin -in receipt.txt -sigfile signature.bin
```

## Regras do PC

- **Hoje** é o dia local em `America/Sao_Paulo`, o mesmo fuso do iPhone e do servidor, e vira à meia-noite. Mantenha o relógio do PC certo (NTP). Comprovante de outro dia não vale, nem guardado em disco.
- **Libera** quando um comprovante de hoje, com assinatura válida, tem `unlock: true`. A sessão aberta não cai à meia-noite: só a próxima abertura pede o comprovante do novo dia.
- **Relatório da falta:** com `reviewDue`, o PC continua travado, mesmo com o dia de hoje cumprido, até o relatório de ontem (gatilhos, o que aconteceu e o plano) ser escrito no app e chegar ao servidor. Mostre isso na tela.
- **Dia de punição** (`penalty` não vazio): o PC fica travado o dia inteiro e só libera com a prova `atGym` ou maior. Sair de casa não basta. Mostre o motivo na tela.
- **Descanso:** num dia de descanso que não é obrigatório, o PC libera sem prova. Se faltou ontem (ou a semana precisa do dia), o descanso vira obrigatório e só libera com o dia cumprido.
- **Ainda não cumprido:** mostre por quê (`mustGoToday`, `emergency`) e tente de novo a cada minuto. Sair de casa chega ao servidor alguns minutos depois, quando o iPhone manda o dia.
- **Assinatura errada ou dia errado:** não libera. Não é falha de rede, é resposta adulterada.
- **Sem rede ou servidor fora do ar** (a busca falha, `None` acima): o PC não deve travar por uma falha que não é sua. Depois de **2 horas seguidas** sem conseguir resposta nenhuma, libera em modo "sem rede", com aviso na tela e uma linha num log local. Uma resposta válida que chegue nesse meio-tempo decide de novo.
- O programa só lê. Ele nunca manda nada ao servidor.

## Ponte com o PC

O que encontrei (2026-12-20, só leitura):

- O servidor do Lift **não roda no nava-server**: roda no **cacatua**, no Coolify (projeto "Lift", app `lift-server`, branch `main`), com volume próprio em `/data`.
- O Traefik do Coolify já publica ele com HTTPS num domínio público, e o container também escuta em `127.0.0.1:8098` dentro do cacatua.
- O PC já chega ao cacatua (SSH), sem Tailscale.

**Proposta: o PC busca direto por HTTPS.** Como o servidor já está no cacatua e já tem HTTPS público, não precisa de relay nem de cópia: o programa do PC faz `GET https://SERVIDOR/LEITURA/today`. O endereço de leitura não escreve nada, e a assinatura protege contra quem mexer no caminho.

Alternativas descartadas:

- **`ssh cacatua curl http://127.0.0.1:8098/…`:** funciona sem expor nada, mas o programa precisaria de uma chave SSH no cacatua. Hoje a chave que entra lá é de root. Só vale com um usuário restrito e `command=` no `authorized_keys`, o que dá mais trabalho sem ganho, já que o HTTPS existe.
- **Relay ou o cacatua buscar e repassar:** fazia sentido se o servidor estivesse em casa; no cacatua não acrescenta nada.

**Próximos passos, que dependem do Rodrigo aprovar:**

1. Levar esta versão do servidor à `main` e dar deploy do app `lift-server` no Coolify do cacatua. Na primeira subida ele cria `/data/signing.key` no volume.
2. Conferir que a variável `TZ` ficou `America/Sao_Paulo` no Coolify (o compose já traz esse padrão).
3. Abrir `https://SERVIDOR/SENHA/`, copiar o endereço de leitura e baixar `https://SERVIDOR/key` para `/etc/lift/key.pem` no PC.
4. Incluir o volume do Lift (dias e chave de assinatura) num backup. Perder a chave só obriga a copiar a nova chave pública para o PC.
