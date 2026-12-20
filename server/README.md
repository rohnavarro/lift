# Your own server

Optional. Keeps a copy of your workouts and of the movement of every set in SQLite, so you can query and analyse them.

1. Create a password with `openssl rand -hex 24`, and put it in `.env` as `LIFT_SECRET=...`.
2. Run `docker compose up -d --build`. It listens only on `127.0.0.1:8098`.
3. Put HTTPS in front of it, such as `tailscale serve`.
4. In Lift, open **Settings** and enter `https://YOUR-SERVER/PASSWORD` as the server address.

The whole address is a secret. Query the `workouts`, `sets` and `recordings` views; the original files are in `files`.
