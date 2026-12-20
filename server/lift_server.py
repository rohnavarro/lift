"""Keeps what the Lift app sends in SQLite. Only the standard library.

The app does PUT /<secret>/<file name> with a finished workout (json), the movement of a set (csv) or its settings
(payload.json). Every file is kept whole; `workouts`, `sets` and `recordings` are views of them for queries.
"""

import csv
import hmac
import json
import os
import re
import sqlite3
import sys
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MAX_BYTES = 20_000_000  # ten minutes of movement is about 8 MB
NAME = re.compile(r"[A-Za-z0-9_.-]{1,200}\.(json|csv)")

# Views are made again on every start, so a new column reaches databases made before it.
# Swift encodes the dates of a workout as seconds since 2001, 978307200 in Unix time.
SCHEMA = """
PRAGMA journal_mode = WAL;
CREATE TABLE IF NOT EXISTS files (
    name TEXT PRIMARY KEY, received_at TEXT NOT NULL, app TEXT, info TEXT NOT NULL, body BLOB NOT NULL);
DROP VIEW IF EXISTS workouts;
CREATE VIEW workouts AS
SELECT name AS file, info ->> 'title' AS title,
       datetime((info ->> 'startedAt') + 978307200, 'unixepoch') AS started_at,
       datetime((info ->> 'endedAt') + 978307200, 'unixepoch') AS ended_at
FROM files WHERE info ->> 'exercises' IS NOT NULL;
DROP VIEW IF EXISTS sets;
CREATE VIEW sets AS
SELECT w.file AS workout, w.started_at AS workout_started_at, e.value ->> 'name' AS exercise, s.key + 1 AS number,
       coalesce(s.value ->> 'type', 'normal') AS type, s.value ->> 'weightKg' AS weight_kg, s.value ->> 'reps' AS reps,
       s.value ->> 'counted' AS counted, coalesce(s.value ->> 'confirmed', 0) AS confirmed, s.value -> 'ranges' AS ranges
FROM workouts w JOIN files f ON f.name = w.file, json_each(f.info, '$.exercises') e, json_each(e.value, '$.sets') s;
DROP VIEW IF EXISTS recordings;
CREATE VIEW recordings AS
SELECT name AS file, coalesce(info ->> 'name', info ->> 'exercise') AS exercise, info ->> 'reps' AS reps,
       info ->> 'exercise' IS NOT NULL AS reps_confirmed, info ->> 'placement' AS placement,
       datetime(info ->> 'startedAt') AS started_at, info ->> 'seconds' AS seconds, app
FROM files WHERE info ->> 'schema' IS NOT NULL;
"""


def describe(name, body):
    """What can be queried about a file, as JSON. Raises ValueError when it isn't from Lift."""
    text = body.decode()
    if name.endswith(".json"):
        info = json.loads(text)
        if not isinstance(info, dict):
            raise ValueError("not an object")
        return json.dumps(info)
    first, _, rest = text.partition("\n")
    if not first.startswith("# "):
        raise ValueError("no header")
    info = json.loads(first[2:])
    rows = list(csv.reader(rest.splitlines()))
    if not rows or rows[0][:1] != ["t"]:
        raise ValueError("no columns")
    info["seconds"] = round(float(rows[-1][0]), 1) if len(rows) > 1 else 0
    return json.dumps(info)


def connect(path):
    db = sqlite3.connect(path, timeout=30)
    db.executescript(SCHEMA)
    return db


def make_handler(path, secret):
    class Handler(BaseHTTPRequestHandler):
        timeout = 60

        def reply(self, status):
            self.send_response(status)
            self.send_header("Content-Length", "0")
            self.send_header("Connection", "close")
            self.end_headers()
            self.close_connection = True

        def do_GET(self):
            self.reply(204 if self.path == "/health" else 404)

        def do_PUT(self):
            given, _, name = self.path.removeprefix("/").partition("/")
            if not hmac.compare_digest(given.encode(), secret.encode()):
                return self.reply(404)
            length = self.headers.get("Content-Length", "")
            if not NAME.fullmatch(name) or not length.isdecimal():
                return self.reply(400)
            if int(length) > MAX_BYTES:
                return self.reply(413)
            body = self.rfile.read(int(length))
            if len(body) < int(length):
                return self.reply(400)
            try:
                info = describe(name, body)
            except (ValueError, IndexError):
                return self.reply(422)
            now = datetime.now(timezone.utc).isoformat(timespec="seconds")
            db = connect(path)
            try:
                with db:
                    db.execute("INSERT OR REPLACE INTO files VALUES (?, ?, ?, ?, ?)",
                               (name, now, self.headers.get("User-Agent"), info, body))
            finally:
                db.close()
            print("stored", name, len(body), flush=True)
            self.reply(204)

        def log_message(self, *_):
            pass  # the address has the secret

    return Handler


if __name__ == "__main__":
    key = os.environ.get("LIFT_SECRET", "")
    if len(key) < 24:
        sys.exit("LIFT_SECRET must have at least 24 characters")
    database = os.environ.get("LIFT_DB", "/data/lift.db")
    connect(database).close()
    ThreadingHTTPServer(("0.0.0.0", 8080), make_handler(database, key)).serve_forever()
