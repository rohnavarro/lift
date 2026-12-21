# Your own server

Optional. Keeps a copy of your workouts and of the movement of every set in SQLite, so you can query and analyse them.

1. Create a password with `openssl rand -hex 24`, and put it in `.env` as `LIFT_SECRET=...`.
2. Run `docker compose up -d --build`. It listens only on `127.0.0.1:8098`.
3. Put HTTPS in front of it, such as `tailscale serve`.
4. In Lift, open **Settings → Kilo** and enter `https://YOUR-SERVER/PASSWORD` as the server address.

The whole address is a secret. Query the `workouts`, `sets` and `recordings` views; the original files are in `files`.

## Your data as charts

`https://YOUR-SERVER/PASSWORD/data` (a link on the page at `https://YOUR-SERVER/PASSWORD/`) draws your own data, made for a phone: the last 12 weeks of the commitment as a calendar (done, missed, rest, vacation, penalty day; the same rules as `commitment.py`), weight and body fat over the last 12 months, volume and sets per week (warm-ups left out), the estimated 1RM per exercise (Epley, as in `Core/Records.swift`: warm-ups, bodyweight and assisted exercises left out) and how often the sensor's rep count was right. It is a page of this same server, `dashboard.py`: plain HTML and inline SVG, no JavaScript, no external request, no second service and no second password. Dark and light follow the phone, and the language follows `Accept-Language` (pt or en).

- It reads only the views (`sets`, `weighings`, `commitment_days`), never the `body` of a file, and only the last 12 months. Days turn in the server's zone (`TZ`, `America/Sao_Paulo` by default), not in UTC.
- A chart with no point or with one says so instead of drawing a line, and a line breaks over a silence of more than 14 days (weight) or 28 days (exercises).
- Meals and sleep arrive (see below), but have no charts yet.

## Commitment

The app also sends each day of the commitment (see [docs/compromisso.md](../docs/compromisso.md)) as `commitment-YYYY-MM-DD.json` (signed, see below): the best proof of the day, when you left home, the emergency requests and the review written after a miss. Each change of home or gym is sent as `place-<milliseconds>.json` (the place, when it was asked, the day it counts from and whether it cancels a pending change). Each change of the training days or of the vacations is sent as `rules-<milliseconds>.json`: `{"kind": "trainingDays" | "vacations", "at", "day", "cancel", "trainingDays": [1, 3, 5] | "vacations": [["2026-12-29", "2027-01-09"]]}`. The list is the whole one from `day` on (Monday is 1, vacations include both ends). The server refuses (422) one whose `day` is not later than the local day of `at`, so a change never reaches today or a day gone by, and one whose `day` for the training days is not a Monday. An older app sends none and the starting rules (5 days, the vacation of 2026-12-29 to 2027-01-09) rule, as before; an older server stores the file without reading it. Query the `commitment_days`, `emergencies`, `reviews`, `place_changes` and `rule_changes` views. The server works out the week with the same rules as the app, each day judged with the rules in force for it (`commitment.py`, tested against the same cases as `Core/Commitment.swift`).

With the bathroom scale on, the app sends `weighings.json`, every weighing so far. Query the `weighings` view: weight, body fat, muscle, water, visceral fat, bone, BMR, metabolic age and the raw impedances.

With sleep on, the app sends `sleep.json` (the last 30 nights with their stages, score and the body at night) and, from the watch, one `wake-YYYY-MM-DD.json` per morning (when the alarm and the watch rang, when you stopped it and got up, and the minute-by-minute movement and heart rate of the window). Query the `nights` and `wakeups` views. Sleep also reaches the server inside the coach's messages when it passes them to Claude (`/claude`), which it does not keep.

- `https://YOUR-SERVER/PASSWORD/` is a web page with today, the week, the streak of weeks that met the goal, this week's miss reviews, the triggers that repeat across reviews, the emergencies and the changes of home, gym, training days and vacations.
- `https://YOUR-SERVER/READ/today` is today's receipt, signed with Ed25519, for a program on a computer. `READ` is a read-only code made from the password; the web page shows it. See [docs/pc.md](../docs/pc.md).
- `https://YOUR-SERVER/key` is the public key. The private key is made on first start in `/data/signing.key` (`LIFT_KEY` to move it); keep it with your backups.
- Days follow the `TZ` time zone, `America/Sao_Paulo` when unset.

## Meals, chat and the rest

The app also sends `food-log.json` (meals, water, the goal and your foods; query the `meals` and `water` views), `coach.json` (the conversation with Kilo; the `coach_messages` view), `profile.json` (your oath, Kilo's summary of older talk, and the body numbers behind the goal and the scale) and `records.json` (records imported from Hevy). No photos or keys. Like every file, each replaces its earlier copy and nothing comes back to the phone. The app keeps only the latest 200 lines of the chat and the last 30 nights, so for `coach.json` and `sleep.json` the server also keeps the older ones it already had. `food-log.json` only grows, a few MB a year, under the 20 MB limit for years.

A server from before these answers 422 to `coach.json`; the app keeps it for later without a warning, and sends it once the server is redeployed.

## Signed requests

The password is enough to PUT a file, so on its own it could forge a day and unlock the PC. The iPhone therefore signs its days, place changes and rule changes with a P-256 key that never leaves its Secure Enclave.

**Enrolment.** Before each sync the app sends `device-key.json`, `{"publicKey": "<base64 of the x9.63 key, 65 bytes>"}`. The server trusts the first valid key it sees: the same one again answers 204, a different one 409, and nothing sent with the password replaces or deletes it (422 when it isn't a P-256 key). Until a key is enrolled, unsigned days are accepted, so an older app keeps working.

**The request.** Once a key is enrolled, `commitment-YYYY-MM-DD.json`, `place-<milliseconds>.json` and `rules-<milliseconds>.json` need two headers:

| Header | Value |
|---|---|
| `X-Lift-Signed-At` | When it was signed, in Unix milliseconds, in decimal digits |
| `X-Lift-Signature` | Base64 of the ECDSA P-256 SHA-256 signature, `r ‖ s` (64 bytes), of the bytes below |

The signed bytes are these four parts, with `\n` a single newline byte:

```
lift-signed-v1\n<file name>\n<X-Lift-Signed-At>\n<body, byte for byte>
```

The file name has no newline and the time is digits only, so each part ends where it says. `ServerUpload.signedBytes` in `Packages/Core` and `signed_bytes` in `lift_server.py` build them, tested with the same vector.

The server answers 403 when the signature is missing or wrong, when the time isn't later than the last one accepted for that file (a replay, such as an old copy of a day that would erase an approved emergency), or when it is more than 5 minutes ahead of the server's clock. The app signs again at each try, so a resend after a lost answer passes. An iPhone whose clock was set back is refused until it passes the last accepted time.

**A new iPhone.** The key can't be moved. Forget the old one on the server, then open Kilo on the new phone right away, since the next key sent is the one trusted:

```sh
docker compose exec lift-server python /lift_server.py forget-device
```

On Coolify, run `python /lift_server.py forget-device` in the container's terminal.

If the same iPhone was erased and restored, its old key no longer opens and its days are refused: remove the server address in the app, run `forget-device`, and connect again. The app makes a new key.

**What this doesn't stop.** The first key is trusted: whoever has the password before your iPhone enrols can enrol their own, and days stored before that stay as they are. Root on the server can change the database or the code. A modified app, built with your own certificate, could sign anything (App Attest is out of scope). `signing.key` and the database are still the server's secrets.

## Claude

With `ANTHROPIC_API_KEY` in the environment (see `docker-compose.yml`), `POST https://YOUR-SERVER/PASSWORD/claude` passes the body to Anthropic's Messages API with that key and returns the reply, so the key never goes to the iPhone. When Settings has no Claude key, the app's coach and judgments go through here. Without the variable it answers 503. It takes only what the app sends: the model `claude-opus-5-5`, `max_tokens` up to 4000, the app's own fields and tools, and `fallbacks` as `"default"`; anything else answers 400 with `{"error": "..."}`. Bodies over 1 MB are refused, and nothing is stored.

## Food estimates

`POST https://YOUR-SERVER/PASSWORD/food/estimate` with JSON `{"text": "...", "image": "<base64 JPEG>", "meal": "lunch"}` (text or image, or both; `meal` is `breakfast`, `lunch`, `snack` or `dinner`) asks Claude what is on the plate and how much. It answers a `FoodEstimate` (`Packages/Core/Sources/Core/Food.swift`):

```json
{"items": [{"name": "Feijão preto com caldo", "grams": 140, "portion": "1 concha", "match": "taco:feijao-preto-caseiro",
            "per100g": {"kcal": 90, "protein": 4.5, "carbs": 12, "fat": 2.5}, "confidence": 0.85}],
 "note": "Não deu para ver se tem óleo"}
```

- Claude gets the bundled food list (`Shared/Foods/foods.json`), plus your own foods (below), as a catalog; when it names a catalog id in `match`, the server puts in that food's numbers. Grams are kept between 1 and 3000, confidence between 0 and 1.
- `ANTHROPIC_API_KEY` goes in `.env`; without it the endpoint answers 503. `FOOD_MODEL` changes the model (default `claude-opus-5-5`). `FOODS_PATH` moves the food list; the image bakes in `Shared/Foods/foods.json`, so rebuild after changing it.
- The image is at most 5,000,000 base64 characters (about 3.7 MB of JPEG); a bad request answers 400, and a failed or slow (30 s) call to Claude answers 502.

## Your own foods

Branded foods from your MyFitnessPal export are personal, so they are not in the repository. Keep them on your server: the app adds them to your foods at most once a day, and food estimates can match them. With the export and the list of picks in `~/personal/lift` (see `scripts/foods.py`), this builds the file there and uploads it:

```sh
python3 scripts/foods.py --personal ~/personal/lift/my-foods.json && curl -fsS -T ~/personal/lift/my-foods.json https://YOUR-SERVER/PASSWORD/my-foods.json
```

The server takes a JSON list of foods in the app's `Food` shape (`Packages/Core/Sources/Core/Food.swift`; 422 otherwise) and gives it back on `GET https://YOUR-SERVER/PASSWORD/my-foods.json`. The app only adds ids it doesn't have yet, so a changed food needs a new id.
