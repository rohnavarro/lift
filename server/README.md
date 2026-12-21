# Your own server

Optional. Keeps a copy of your workouts and of the movement of every set in SQLite, so you can query and analyse them.

1. Create a password with `openssl rand -hex 24`, and put it in `.env` as `LIFT_SECRET=...`.
2. Run `docker compose up -d --build`. It listens only on `127.0.0.1:8098`.
3. Put HTTPS in front of it, such as `tailscale serve`.
4. In Lift, open **Settings** and enter `https://YOUR-SERVER/PASSWORD` as the server address.

The whole address is a secret. Query the `workouts`, `sets` and `recordings` views; the original files are in `files`.

## Commitment

The app also sends each day of the commitment (see [docs/compromisso.md](../docs/compromisso.md)) as `commitment-YYYY-MM-DD.json`: the best proof of the day, when you left home, the emergency requests and the review written after a miss. Query the `commitment_days`, `emergencies` and `reviews` views. The server works out the week with the same rules as the app (`commitment.py`, tested against the same cases as `Core/Commitment.swift`).

With the bathroom scale on, the app sends `weighings.json`, every weighing so far. Query the `weighings` view: weight, body fat, muscle, water, visceral fat, bone, BMR, metabolic age and the raw impedances.

- `https://YOUR-SERVER/PASSWORD/` is a web page with today, the week, the streak of weeks that met the goal, this week's miss reviews, the triggers that repeat across reviews and the emergencies.
- `https://YOUR-SERVER/READ/today` is today's receipt, signed with Ed25519, for a program on a computer. `READ` is a read-only code made from the password; the web page shows it. See [docs/pc.md](../docs/pc.md).
- `https://YOUR-SERVER/key` is the public key. The private key is made on first start in `/data/signing.key` (`LIFT_KEY` to move it); keep it with your backups.
- Days follow the `TZ` time zone, `America/Sao_Paulo` in `docker-compose.yml`.

## Claude

With `ANTHROPIC_API_KEY` in the environment (see `docker-compose.yml`), `POST https://YOUR-SERVER/PASSWORD/claude` passes the body to Anthropic's Messages API with that key and returns the reply, so the key never goes to the iPhone. When Settings has no Claude key, the app's coach and judgments go through here. Without the variable it answers 503. Bodies over 1 MB are refused, and nothing is stored.
