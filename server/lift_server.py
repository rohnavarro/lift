"""Keeps what the Lift app sends in SQLite. Only the standard library.

The app does PUT /<secret>/<file name> with a finished workout (json), the movement of a set (csv) or its settings
(payload.json). Every file is kept whole; `workouts`, `sets` and `recordings` are views of them for queries.
The iPhone signs its commitment days, place changes and rule changes (README.md, "Signed requests"), so the password alone can't forge one.
The owner PUTs their own foods (my-foods.json) the same way, and the app gets them back with a GET.
"""

import base64
import csv
import hmac
import html
import json
import math
import os
import re
import sqlite3
import sys
import urllib.error
import urllib.request
from collections import Counter
from datetime import date, datetime, time, timedelta, timezone
from functools import lru_cache
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from zoneinfo import ZoneInfo

import commitment
import dashboard
import food_estimate
import p256
from ed25519 import public_key, sign

MAX_BYTES = 20_000_000  # ten minutes of movement is about 8 MB
MAX_CLAUDE_BYTES = 1_000_000  # the coach sends its brief and the last 30 lines of chat, far less
CLAUDE_URL = "https://api.anthropic.com/v1/messages"
# The proxy spends the server's key, so it takes only what the app sends (Core/Claude.swift). Change them together.
CLAUDE_MODELS = {"claude-opus-5-5"}
MAX_CLAUDE_TOKENS = 4000  # the coach's tool loop, the app's largest
CLAUDE_FIELDS = {"model", "max_tokens", "system", "messages", "tools", "tool_choice", "output_config", "fallbacks",
                 "cache_control"}
DAY_NAME = re.compile(r"commitment-\d{4}-\d\d-\d\d\.json")
PLACE_NAME = re.compile(r"place-\d+\.json")
RULES_NAME = re.compile(r"rules-\d+\.json")  # a change of training days or vacations
LISTS = {"weighings.json", "my-foods.json", "sleep.json", "coach.json", "effort-notes.json"}
NAME = re.compile(r"[A-Za-z0-9_.-]{1,200}\.(json|csv)")
DEVICE_KEY = "device-key.json"  # the iPhone's public key; the first one stays
SWIFT_EPOCH = 978307200  # seconds from 1970 to 2001, where the dates the app encodes begin
MAX_AHEAD_MS = 300_000  # a signing time further ahead than this would lock the file until then

TEXT = {
    "en": dict(lang="en", title="Commitment", today="Today", done="Done", pending="Not done yet", must="You must go today",
               vacation="Vacation", week="This week", data="Charts of your data", streak="Streak (weeks)", emergencies="Emergencies, last 30 days",
               none="None", approved="approved", refused="not approved", pc="For the PC", ok="done", missed="missed", rest="rest day", due="Write yesterday's review first", test="Only a test, nothing really locks, through", penalty="penalty day: only the gym unlocks",
               reviews="Reviews this week", repeated="Triggers that repeat",
               later="later", now="today",
               places="Home and gym changes, last 30 days", home="home", gym="gym", counts="counts from", cancelled="change cancelled",
               rules="Training days and vacations changes, last 30 days", trainingDays="training days", vacations="vacations",
               weekdays=["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], nothing="none"),
    "pt": dict(lang="pt", title="Compromisso", today="Hoje", done="Feito", pending="Ainda não", must="Você precisa ir hoje",
               vacation="Férias", week="Esta semana", data="Gráficos dos seus dados", streak="Sequência (semanas)", emergencies="Emergências, últimos 30 dias",
               none="Nenhuma", approved="aprovada", refused="não aprovada", pc="Para o PC", ok="feito", missed="faltou", rest="descanso", due="Escreva antes o relatório de ontem", test="Só teste, nada bloqueia de verdade, até", penalty="dia de punição: só a academia libera",
               reviews="Relatórios da semana", repeated="Gatilhos que se repetem",
               later="depois", now="hoje",
               places="Mudanças de casa e academia, últimos 30 dias", home="casa", gym="academia", counts="vale a partir de",
               cancelled="mudança cancelada",
               rules="Mudanças de dias de treino e férias, últimos 30 dias", trainingDays="dias de treino", vacations="férias",
               weekdays=["seg", "ter", "qua", "qui", "sex", "sáb", "dom"], nothing="nenhuma"),
}
PROOFS = ["none", "leftHome", "atGym", "workout"]
DER_PREFIX = bytes.fromhex("302a300506032b6570032100")  # SubjectPublicKeyInfo of an Ed25519 key

# Views are made again on every start, so a new column reaches databases made before it.
# Swift encodes the dates of a workout as seconds since 2001, 978307200 in Unix time.
SCHEMA = """
PRAGMA journal_mode = WAL;
-- Every request makes the views again: in one transaction, so another thread never finds one missing.
BEGIN IMMEDIATE;
-- The last signing time (milliseconds) accepted for each file, so an old request can't be sent again.
CREATE TABLE IF NOT EXISTS signed (name TEXT PRIMARY KEY, at INTEGER NOT NULL);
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
       s.value ->> 'counted' AS counted, coalesce(s.value ->> 'confirmed', 0) AS confirmed, s.value -> 'ranges' AS ranges,
       s.value ->> 'reserve' AS reserve
FROM workouts w JOIN files f ON f.name = w.file, json_each(f.info, '$.exercises') e, json_each(e.value, '$.sets') s;
DROP VIEW IF EXISTS recordings;
CREATE VIEW recordings AS
SELECT name AS file, coalesce(info ->> 'name', info ->> 'exercise') AS exercise, info ->> 'reps' AS reps,
       info ->> 'exercise' IS NOT NULL OR coalesce(info ->> 'confirmed', 0) AS reps_confirmed, info ->> 'placement' AS placement,
       datetime(info ->> 'startedAt') AS started_at, info ->> 'seconds' AS seconds, app
FROM files WHERE info ->> 'schema' IS NOT NULL;
DROP VIEW IF EXISTS commitment_days;
CREATE VIEW commitment_days AS
SELECT substr(name, 12, 10) AS day, info ->> 'proof' AS proof,
       datetime((info ->> 'leftHomeAt') + 978307200, 'unixepoch') AS left_home_at,
       coalesce(json_array_length(info, '$.emergencies'), 0) AS emergencies,
       EXISTS (SELECT 1 FROM json_each(info, '$.emergencies') e WHERE e.value ->> 'approved') AS approved_emergency
FROM files WHERE name GLOB 'commitment-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].json';
DROP VIEW IF EXISTS weighings;
CREATE VIEW weighings AS
SELECT datetime((w.value ->> 'date') + 978307200, 'unixepoch') AS at, w.value ->> 'weightKg' AS weight_kg,
       w.value ->> '$.composition.fatPercent' AS fat_percent, w.value ->> '$.composition.musclePercent' AS muscle_percent,
       w.value ->> '$.composition.waterPercent' AS water_percent, w.value ->> '$.composition.visceralFat' AS visceral_fat,
       w.value ->> '$.composition.boneKg' AS bone_kg, w.value ->> '$.composition.bmrKcal' AS bmr_kcal,
       w.value ->> '$.composition.metabolicAge' AS metabolic_age, w.value -> 'impedances' AS impedances
FROM files f, json_each(f.info) w WHERE f.name = 'weighings.json';
DROP VIEW IF EXISTS nights;
CREATE VIEW nights AS
SELECT n.value ->> '$.night.day' AS day,
       datetime((n.value ->> '$.night.bedtime') + 978307200, 'unixepoch') AS bedtime,
       datetime((n.value ->> '$.night.wake') + 978307200, 'unixepoch') AS wake,
       round((n.value ->> '$.night.asleep') / 3600.0, 2) AS asleep_h, n.value ->> 'score' AS score,
       round((n.value ->> '$.night.deep') / 60.0) AS deep_min, round((n.value ->> '$.night.rem') / 60.0) AS rem_min,
       round((n.value ->> '$.night.core') / 60.0) AS core_min, round((n.value ->> '$.night.awake') / 60.0) AS awake_min,
       n.value ->> '$.night.awakenings' AS awakenings, n.value ->> '$.night.vitals.heartRate' AS heart_rate,
       n.value ->> '$.night.vitals.lowestHeartRate' AS lowest_heart_rate, n.value ->> '$.night.vitals.hrv' AS hrv,
       n.value ->> '$.night.vitals.respiratoryRate' AS respiratory_rate,
       n.value ->> '$.night.vitals.wristTemperature' AS wrist_temperature, n.value ->> '$.night.vitals.oxygen' AS oxygen
FROM files f, json_each(f.info) n WHERE f.name = 'sleep.json';
DROP VIEW IF EXISTS wakeups;
CREATE VIEW wakeups AS
SELECT info ->> 'day' AS day, datetime((info ->> 'alarm') + 978307200, 'unixepoch') AS alarm,
       datetime((info ->> 'windowStart') + 978307200, 'unixepoch') AS window_start,
       datetime((info ->> 'rangAt') + 978307200, 'unixepoch') AS rang_at, info ->> 'reason' AS reason,
       datetime((info ->> 'stoppedAt') + 978307200, 'unixepoch') AS stopped_at,
       datetime((info ->> 'upAt') + 978307200, 'unixepoch') AS up_at,
       coalesce(json_array_length(info, '$.dozed'), 0) AS dozed, coalesce(info ->> 'offWrist', 0) AS off_wrist,
       info ->> 'sleepingHeartRate' AS sleeping_heart_rate, coalesce(json_array_length(info, '$.epochs'), 0) AS minutes
FROM files WHERE name GLOB 'wake-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].json';
DROP VIEW IF EXISTS emergencies;
CREATE VIEW emergencies AS
SELECT substr(f.name, 12, 10) AS day, datetime((e.value ->> 'at') + 978307200, 'unixepoch') AS at,
       e.value ->> 'reason' AS reason, e.value ->> 'approved' AS approved
FROM files f, json_each(f.info, '$.emergencies') e WHERE f.name GLOB 'commitment-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].json';
DROP VIEW IF EXISTS reviews;
CREATE VIEW reviews AS
SELECT substr(name, 12, 10) AS day, datetime((info ->> '$.review.at') + 978307200, 'unixepoch') AS at,
       info ->> '$.review.triggers' AS triggers, info ->> '$.review.whatHappened' AS what_happened,
       info ->> '$.review.plan' AS plan
FROM files WHERE name GLOB 'commitment-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].json' AND info -> 'review' IS NOT NULL;
DROP VIEW IF EXISTS place_changes;
CREATE VIEW place_changes AS
SELECT datetime((info ->> 'at') + 978307200, 'unixepoch') AS at, info ->> 'kind' AS kind, info ->> 'day' AS day,
       info ->> '$.place.latitude' AS latitude, info ->> '$.place.longitude' AS longitude, info ->> '$.place.name' AS name,
       info ->> 'cancel' AS cancel
FROM files WHERE name GLOB 'place-[0-9]*.json' AND substr(name, 7, length(name) - 11) NOT GLOB '*[^0-9]*';  -- as PLACE_NAME
DROP VIEW IF EXISTS rule_changes;
CREATE VIEW rule_changes AS
SELECT datetime((info ->> 'at') + 978307200, 'unixepoch') AS at, info ->> 'kind' AS kind, info ->> 'day' AS day,
       info ->> 'cancel' AS cancel, info -> 'trainingDays' AS training_days, info -> 'vacations' AS vacations
FROM files WHERE name GLOB 'rules-[0-9]*.json' AND substr(name, 7, length(name) - 11) NOT GLOB '*[^0-9]*';  -- as RULES_NAME
DROP VIEW IF EXISTS meals;
CREATE VIEW meals AS
SELECT datetime((e.value ->> 'at') + 978307200, 'unixepoch') AS at, e.value ->> 'meal' AS meal,
       e.value ->> '$.food.name' AS food, e.value ->> '$.food.brand' AS brand, e.value ->> 'grams' AS grams,
       round((e.value ->> '$.food.per100g.kcal') * (e.value ->> 'grams') / 100.0, 1) AS kcal,
       round((e.value ->> '$.food.per100g.protein') * (e.value ->> 'grams') / 100.0, 1) AS protein,
       round((e.value ->> '$.food.per100g.carbs') * (e.value ->> 'grams') / 100.0, 1) AS carbs,
       round((e.value ->> '$.food.per100g.fat') * (e.value ->> 'grams') / 100.0, 1) AS fat,
       e.value ->> '$.food.source' AS source
FROM files f, json_each(f.info, '$.entries') e WHERE f.name = 'food-log.json';
DROP VIEW IF EXISTS water;
CREATE VIEW water AS
SELECT datetime((w.value ->> 'at') + 978307200, 'unixepoch') AS at
FROM files f, json_each(f.info, '$.water') w WHERE f.name = 'food-log.json';
-- The chat as the app shows it: `shown` stands for a long request the app wrote, empty when it shows nothing.
DROP VIEW IF EXISTS coach_messages;
CREATE VIEW coach_messages AS
SELECT datetime((l.value ->> 'at') + 978307200, 'unixepoch') AS at, l.value ->> 'role' AS role,
       coalesce(l.value ->> 'shown', l.value ->> 'text') AS text
FROM files f, json_each(f.info) l WHERE f.name = 'coach.json' AND coalesce(l.value ->> 'shown', l.value ->> 'text') <> '';
COMMIT;
"""


def is_number(x):
    return isinstance(x, (int, float)) and not isinstance(x, bool)


def check_day(name, info):
    """Raises ValueError when a commitment day file isn't what the app sends."""
    date.fromisoformat(name[11:21])
    proof, left, emergencies = info.get("proof"), info.get("leftHomeAt"), info.get("emergencies", [])
    if not isinstance(proof, int) or isinstance(proof, bool) or not 0 <= proof <= 3:
        raise ValueError("bad proof")
    if left is not None and not is_number(left):
        raise ValueError("bad leftHomeAt")
    if not isinstance(emergencies, list) or not all(
            isinstance(e, dict) and isinstance(e.get("reason"), str) and isinstance(e.get("approved"), bool)
            and is_number(e.get("at")) for e in emergencies):
        raise ValueError("bad emergencies")
    review = info.get("review")
    if review is not None and not (isinstance(review, dict) and is_number(review.get("at")) and all(
            isinstance(review.get(k), str) for k in ("triggers", "whatHappened", "plan"))):
        raise ValueError("bad review")


def check_place(info):
    """Raises ValueError when a change of home or gym isn't what the app sends."""
    place, day = info.get("place"), info.get("day")
    if not (info.get("kind") in ("home", "gym") and is_number(info.get("at")) and isinstance(info.get("cancel"), bool)
            and isinstance(day, str) and isinstance(place, dict)
            and is_number(place.get("latitude")) and is_number(place.get("longitude"))
            and isinstance(place.get("name", ""), str)):
        raise ValueError("bad place change")
    date.fromisoformat(day)


def is_day(x):
    """A local day written yyyy-MM-dd, the form days are compared in."""
    if not (isinstance(x, str) and re.fullmatch(r"\d{4}-\d\d-\d\d", x)):
        return False
    try:
        date.fromisoformat(x)
    except ValueError:
        return False
    return True


def rules_shape(info):
    """Whether a rule change has the form commitment.Rules reads (Core/Commitment.swift's RuleChange)."""
    if not (isinstance(info, dict) and is_day(info.get("day"))):
        return False
    if info.get("kind") == "trainingDays":
        days = info.get("trainingDays")
        # A week's goal is its number, so the day must be a Monday: a week never has two goals.
        return (isinstance(days, list) and 1 <= len(days) <= 7 and len(set(days)) == len(days)
                and all(type(d) is int and 1 <= d <= 7 for d in days) and date.fromisoformat(info["day"]).isoweekday() == 1)
    if info.get("kind") == "vacations":
        ranges = info.get("vacations")
        return isinstance(ranges, list) and all(
            isinstance(r, list) and len(r) == 2 and is_day(r[0]) and is_day(r[1]) and r[0] <= r[1] for r in ranges)
    return False


def check_rules(info, zone):
    """Raises ValueError when a change of training days or vacations isn't what the app sends, or doesn't count from
    a later day than the local day it was made: a change never reaches today or a day gone by."""
    at = info.get("at") if isinstance(info, dict) else None
    if not (rules_shape(info) and is_number(at) and math.isfinite(at) and isinstance(info.get("cancel"), bool)):
        raise ValueError("bad rule change")
    try:
        made = datetime.fromtimestamp(at + SWIFT_EPOCH, zone).date().isoformat()
    except (OverflowError, OSError, ValueError):
        raise ValueError("bad rule change")
    if info["day"] <= made:
        raise ValueError("rule change counts from today or before")


def check_foods(foods):
    """Raises ValueError unless every item decodes as the app's Food (Core/Food.swift)."""
    def amount(x):
        return is_number(x) and 0 <= x and math.isfinite(x)

    for food in foods:
        if not (isinstance(food, dict) and all(isinstance(food.get(k), str) and food[k] for k in ("id", "name"))
                and all(food.get(k) is None or isinstance(food[k], str) for k in ("brand", "barcode"))
                and food.get("source") in ("table", "label", "estimate", "user")
                and isinstance(food.get("per100g"), dict)
                and all(amount(food["per100g"].get(k)) for k in food_estimate.NUTRIENTS)
                and isinstance(food.get("portions"), list)
                and all(isinstance(p, dict) and isinstance(p.get("label"), str) and amount(p.get("grams"))
                        for p in food["portions"])):
            raise ValueError("bad food")


def check_food_log(log):
    """Raises ValueError unless what the `meals` and `water` views read has the shape Core/FoodLog.swift writes."""
    def timed(items):
        return isinstance(items, list) and all(isinstance(x, dict) and is_number(x.get("at")) for x in items)

    entries = log.get("entries")
    if not (timed(entries) and timed(log.get("water", [])) and all(
            isinstance(e.get("meal"), str) and is_number(e.get("grams")) and isinstance(e.get("food"), dict)
            and isinstance(e["food"].get("name"), str) and isinstance(e["food"].get("per100g"), dict)
            and all(is_number(e["food"]["per100g"].get(k)) for k in food_estimate.NUTRIENTS) for e in entries)):
        raise ValueError("bad food log")


def check_chat(lines):
    """Raises ValueError unless every line of the coach's chat has the shape the app writes (iOS/CoachSession.swift)."""
    if not all(isinstance(x, dict) and x.get("role") in ("user", "assistant") and isinstance(x.get("text"), str)
               and isinstance(x.get("shown", ""), str) and is_number(x.get("at")) for x in lines):
        raise ValueError("bad chat")


def device_key(info):
    """The 65-byte public key in a device-key.json, or None."""
    try:
        key = base64.b64decode(info["publicKey"], validate=True)
    except (KeyError, TypeError, ValueError):
        return None
    return key if p256.is_public_key(key) else None


def signed_bytes(name, at, body):
    """What the iPhone signs (README.md, "Signed requests"), as ServerUpload.signedBytes in Core."""
    return f"lift-signed-v1\n{name}\n{at}\n".encode() + body


def unique_keys(pairs):
    if len(dict(pairs)) != len(pairs):
        raise ValueError("duplicate key")
    return dict(pairs)


def claude_refusal(body):
    """Why this Messages API call isn't one the app makes, or None when it is."""
    try:
        # A repeated key could be read one way here and another by the API.
        call = json.loads(body, object_pairs_hook=unique_keys)
    except (ValueError, RecursionError):
        return "bad JSON"
    if not isinstance(call, dict) or not call.keys() <= CLAUDE_FIELDS:
        return "field not allowed"
    model, tokens, tools = call.get("model"), call.get("max_tokens"), call.get("tools", [])
    if not isinstance(model, str) or model not in CLAUDE_MODELS:
        return "model not allowed"
    if type(tokens) is not int or not 1 <= tokens <= MAX_CLAUDE_TOKENS:
        return "max_tokens not allowed"
    # Fallbacks can name other models, and Anthropic's own tools (they have a "type") are billed apart.
    if call.get("fallbacks", "default") != "default":
        return "fallbacks not allowed"
    if not isinstance(tools, list) or not all(isinstance(t, dict) and "type" not in t for t in tools):
        return "tools not allowed"
    return None


def server_zone(environ):
    """The zone days turn in; the iPhone's unless TZ says otherwise."""
    return ZoneInfo(environ.get("TZ") or "America/Sao_Paulo")


def describe(name, body, zone=timezone.utc):
    """What can be queried about a file, as JSON. Raises ValueError when it isn't from Lift. `zone` is where days turn."""
    text = body.decode()
    if name.endswith(".json"):
        info = json.loads(text)
        # The scale's weighings, the nights, the owner's foods, the coach's chat and the effort notes are the lists;
        # the rest are objects.
        if not isinstance(info, list if name in LISTS else dict):
            raise ValueError("not an object")
        if name == "my-foods.json":
            check_foods(info)
        elif name == "food-log.json":
            check_food_log(info)
        elif name == "coach.json":
            check_chat(info)
        elif DAY_NAME.fullmatch(name):
            check_day(name, info)
        elif PLACE_NAME.fullmatch(name):
            check_place(info)
        elif RULES_NAME.fullmatch(name):
            check_rules(info, zone)
        elif name == DEVICE_KEY and not device_key(info):
            raise ValueError("bad public key")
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


def enrolled(db):
    """The key days must be signed with, or None. An older server may have stored any device-key.json, hence the check."""
    row = db.execute("SELECT info FROM files WHERE name = ?", (DEVICE_KEY,)).fetchone()
    return device_key(json.loads(row[0])) if row else None


def with_older(name, new, old):
    """`new` after the items of `old` from before its first one. The app keeps only the latest lines of the chat and the
    last nights, and here none is lost. What it changed or removed within its own reach is as it says.
    """
    def when(item):
        return item["at"] if name == "coach.json" else item["night"]["day"]

    if not new:
        return old
    first = min(map(when, new))
    return [item for item in old if when(item) < first] + new


def store(db, name, body, info, app, at, signature, now):
    """Keeps a file and returns the HTTP status. `at` and `signature` are the request's headers, `now` the time."""
    # The write lock comes before the checks, so two requests can't both pass them.
    db.execute("BEGIN IMMEDIATE")
    with db:
        key = enrolled(db)
        if key and name == DEVICE_KEY:
            return 204 if device_key(json.loads(info)) == key else 409
        if key and (DAY_NAME.fullmatch(name) or PLACE_NAME.fullmatch(name) or RULES_NAME.fullmatch(name)):
            if not re.fullmatch(r"[0-9]{1,15}", at) or int(at) > now.timestamp() * 1000 + MAX_AHEAD_MS:
                return 403
            try:
                signature = base64.b64decode(signature, validate=True)
            except ValueError:
                return 403
            if not p256.verify(key, signed_bytes(name, at, body), signature):
                return 403
            last = db.execute("SELECT at FROM signed WHERE name = ?", (name,)).fetchone()
            if last and int(at) <= last[0]:
                return 403
            db.execute("INSERT OR REPLACE INTO signed VALUES (?, ?)", (name, int(at)))
        if name in ("coach.json", "sleep.json"):
            row = db.execute("SELECT info FROM files WHERE name = ?", (name,)).fetchone()
            if row:
                try:
                    info = json.dumps(with_older(name, json.loads(info), json.loads(row[0])), ensure_ascii=False)
                except (KeyError, TypeError):
                    return 422  # not as the app writes it: what is here stays
                body = info.encode()
        db.execute("INSERT OR REPLACE INTO files VALUES (?, ?, ?, ?, ?)",
                   (name, now.isoformat(timespec="seconds"), app, info, body))
    return 204


def forget_device(path):
    """Forgets the iPhone's key, so the next one to send its key is trusted. False when there was none."""
    db = connect(path)
    try:
        with db:
            return db.execute("DELETE FROM files WHERE name = ?", (DEVICE_KEY,)).rowcount > 0
    finally:
        db.close()


def proofs(db):
    """{day: counted proof}; an approved emergency makes the day a miss."""
    return {day: 0 if approved else proof for day, proof, approved in
            db.execute("SELECT day, proof, approved_emergency FROM commitment_days")}


def rules(db):
    """The training days and vacations in force on each day: the changes the app sent, oldest first."""
    rows = db.execute("SELECT info FROM files WHERE name GLOB 'rules-[0-9]*.json' AND substr(name, 7, length(name) - 11) NOT GLOB '*[^0-9]*' "
                      "ORDER BY CAST(substr(name, 7, length(name) - 11) AS INTEGER), name")
    # One an older server stored unchecked doesn't stop the week from being worked out.
    return commitment.Rules(info for info in (json.loads(row[0]) for row in rows) if rules_shape(info))


def load_key(path):
    """The 32-byte signing seed; made on first use."""
    if not os.path.exists(path):
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "wb") as f:
            f.write(os.urandom(32))
    with open(path, "rb") as f:
        seed = f.read()
    if len(seed) != 32:
        sys.exit(f"{path} must have exactly 32 bytes")
    return seed


def read_token(secret):
    """Read-only token for the PC, so it never holds the write secret."""
    return hmac.new(secret.encode(), b"read", "sha256").hexdigest()[:32]


def streak(today, counted, rules):
    """Consecutive weeks meeting the goal; all-vacation weeks are skipped."""
    monday = commitment.week(today)[0]
    if not counted:
        return 0
    first = min(counted)
    now = commitment.status(today, counted, rules)
    if now["done"] < now["goal"]:
        monday = commitment.add_days(-7, monday)
    total = 0
    while (sunday := commitment.add_days(6, monday)) >= first:
        week = commitment.status(sunday, counted, rules)
        if week["goal"]:
            if week["done"] < week["goal"]:
                break
            total += 1
        monday = commitment.add_days(-7, monday)
    return total


def repeated(triggers):
    """Triggers named in more than one review, most frequent first; each review lists them split by , ; or lines."""
    counts = Counter(word for text in triggers for word in {w.strip().lower() for w in re.split(r"[,;\n]", text)} if word)
    return [(word, n) for word, n in counts.most_common() if n > 1]


def page(t, today, counted, rows, state, token, reviews, due, places, rules, rule_rows):
    """The web page, as HTML. `rows` are the emergencies and `places` the changes of home and gym and `rule_rows` those of training days and vacations, their times already local;
    `rules` are what is in force for each day;
    `reviews` are (day, triggers, what happened, plan)."""
    marks = []
    for d in commitment.week(today):
        if counted.get(d, 0) >= commitment.MINIMUM_PROOF:
            mark = t["ok"]
        elif commitment.is_vacation(d, rules):
            mark = t["vacation"]
        elif not commitment.is_training_day(d, rules):
            mark = t["rest"]
        else:
            mark = t["now"] if d == today else t["missed"] if d < today else t["later"]
        if d <= today and commitment.status(d, counted, rules)["penalty"]:
            mark += f" · {t['penalty']}"
        marks.append(f"<li>{d[5:]} · {mark}</li>")
    lines = [f"<p>{t['done'] if state['doneToday'] else t['pending']}</p>"]
    if today <= commitment.TEST_UNTIL:
        lines.append(f"<p>{t['test']} {commitment.TEST_UNTIL}</p>")
    if due:
        lines.append(f"<p><b>{t['due']}</b></p>")
    if state["mustGoToday"]:
        lines.append(f"<p><b>{t['must']}</b></p>")
    if state["penalty"]:
        lines.append(f"<p><b>{t['penalty'].capitalize()}</b></p>")
    if state["isVacation"]:
        lines.append(f"<p>{t['vacation']}</p>")
    elif not state["plannedToday"]:
        lines.append(f"<p>{t['rest'].capitalize()}</p>")
    emergencies = "".join(f"<li>{when} · {t['approved'] if ok else t['refused']} · {html.escape(why)}</li>"
                          for when, ok, why in rows) or f"<li>{t['none']}</li>"
    changes = "".join(
        f"<li>{when} · {t[kind]} · {html.escape(name or f'{lat:.4f}, {lon:.4f}')} · "
        f"{t['cancelled'] if cancel else t['counts'] + ' ' + day}</li>"
        for when, kind, day, lat, lon, name, cancel in places) or f"<li>{t['none']}</li>"
    def rule_text(kind, days, vacations):
        if kind == "trainingDays":
            return f"{t['trainingDays']}: {', '.join(t['weekdays'][d - 1] for d in sorted(json.loads(days)))}"
        return f"{t['vacations']}: " + (", ".join(f"{a} → {b}" for a, b in json.loads(vacations)) or t["nothing"])

    rule_changes = "".join(
        f"<li>{when} · {rule_text(kind, days, vacations)} · {t['cancelled'] if cancel else t['counts'] + ' ' + day}</li>"
        for when, kind, day, cancel, days, vacations in rule_rows) or f"<li>{t['none']}</li>"
    monday = commitment.week(today)[0]
    week_reviews = "".join(f"<li>{d[5:]} · {' · '.join(html.escape(x) for x in texts)}</li>"
                           for d, *texts in reviews if d >= monday) or f"<li>{t['none']}</li>"
    triggers = "".join(f"<li>{html.escape(word)} ×{n}</li>" for word, n in repeated(r[1] for r in reviews)) or f"<li>{t['none']}</li>"
    return f"""<!doctype html>
<html lang="{t['lang']}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>{t['title']}</title>
<style>body{{font:18px system-ui;max-width:30em;margin:1em auto;padding:0 1em}}li{{margin:.2em 0}}code{{word-break:break-all}}</style>
</head><body>
<h1>{t['title']}</h1>
<p><a href="data">{t['data']}</a></p>
<h2>{t['today']} · {today}</h2>
{''.join(lines)}
<h2>{t['week']} · {state['done']}/{state['goal']}</h2>
<ul>{''.join(marks)}</ul>
<h2>{t['streak']}: {streak(today, counted, rules)}</h2>
<h2>{t['reviews']}</h2>
<ul>{week_reviews}</ul>
<h2>{t['repeated']}</h2>
<ul>{triggers}</ul>
<h2>{t['emergencies']}</h2>
<ul>{emergencies}</ul>
<h2>{t['places']}</h2>
<ul>{changes}</ul>
<h2>{t['rules']}</h2>
<ul>{rule_changes}</ul>
<h2>{t['pc']}</h2>
<p><code>/{token}/today</code><br><code>/key</code></p>
</body></html>
"""


def make_handler(path, secret, seed, zone, clock=lambda: datetime.now(timezone.utc), claude_key=None, claude_url=CLAUDE_URL,
                 food=food_estimate.make_estimator({}, "")):
    public = public_key(seed)
    token = read_token(secret)

    @lru_cache(maxsize=64)
    def signature(receipt):
        return base64.b64encode(sign(seed, receipt.encode())).decode()

    class Handler(BaseHTTPRequestHandler):
        timeout = 60

        def reply(self, status):
            self.send_response(status)
            self.send_header("Content-Length", "0")
            self.send_header("Connection", "close")
            self.end_headers()
            self.close_connection = True

        def send(self, kind, text, *headers, status=200):
            body = text if isinstance(text, bytes) else text.encode()
            self.send_response(status)
            self.send_header("Content-Type", kind)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("Connection", "close")
            for name, value in headers:
                self.send_header(name, value)
            self.end_headers()
            self.wfile.write(body)
            self.close_connection = True

        def read(self, sql, *args):
            db = connect(path)
            try:
                return db.execute(sql, args).fetchall(), proofs(db), rules(db)
            finally:
                db.close()

        def my_foods(self):
            """The owner's foods file as sent, or None."""
            rows = self.read("SELECT body FROM files WHERE name = 'my-foods.json'")[0]
            return rows[0][0] if rows else None

        def receipt(self):
            now = clock().astimezone(zone)
            today = now.date().isoformat()
            rows, counted, rule = self.read("SELECT (SELECT approved_emergency FROM commitment_days WHERE day = ?), "
                                      "EXISTS (SELECT 1 FROM reviews WHERE day = ?)", today, commitment.add_days(-1, today))
            (emergency, reviewed), = rows
            state = commitment.status(today, counted, rule)
            rest = not state["plannedToday"] and not state["isVacation"]
            # Same as CommitmentStore.reviewDue: nothing unlocks until the miss is reviewed.
            # A miss on the test's last day is not collected once it is over.
            due = state["missedYesterday"] and not reviewed and commitment.add_days(-1, today) != commitment.TEST_UNTIL
            test = today <= commitment.TEST_UNTIL
            until = datetime.combine(now.date() + timedelta(days=1), time(), zone).isoformat()
            return json.dumps({
                "day": today, "proof": PROOFS[counted.get(today, 0)], "done": state["doneToday"],
                "mustGoToday": state["mustGoToday"], "vacation": state["isVacation"],
                "emergency": bool(emergency), "rest": rest, "reviewDue": due, "penalty": state["penalty"],
                # A rest day that isn't a must is free: reward, not punishment.
                # On a penalty day only reaching the gym unlocks; leaving home is not enough.
                "test": test, "unlock": test or not due and (counted.get(today, 0) >= 2 if state["penalty"] else
                                       state["doneToday"] or state["isVacation"] or (rest and not state["mustGoToday"])),
                "validUntil": until}, sort_keys=True, separators=(",", ":"))

        def language(self):
            return "pt" if self.headers.get("Accept-Language", "").lower().startswith("pt") else "en"

        def data(self):
            today = clock().astimezone(zone).date().isoformat()
            since = commitment.add_days(-dashboard.DAYS, today)
            sets, counted, rule = self.read("SELECT workout, workout_started_at, exercise, type, weight_kg, reps, counted, confirmed "
                                      "FROM sets WHERE workout_started_at >= ?", since)
            weighings = self.read("SELECT at, weight_kg, fat_percent FROM weighings WHERE at >= ? ORDER BY at", since)[0]
            self.send("text/html; charset=utf-8", dashboard.page(self.language(), today, zone, counted, rule, sets, weighings),
                      ("Referrer-Policy", "no-referrer"))

        def web(self):
            now = clock().astimezone(zone)
            today = now.date().isoformat()
            since = commitment.add_days(-30, today)
            rows, counted, rule = self.read("SELECT day, at, reason, approved FROM emergencies WHERE day >= ? ORDER BY at DESC", since)
            reviews = self.read("SELECT day, triggers, what_happened, plan FROM reviews ORDER BY day")[0]
            state = commitment.status(today, counted, rule)
            reviewed = any(d == commitment.add_days(-1, today) for d, *_ in reviews)
            def when(at):
                return datetime.fromisoformat(at).replace(tzinfo=timezone.utc).astimezone(zone).strftime("%Y-%m-%d %H:%M")

            local = [(when(at), bool(ok), why) for _, at, why, ok in rows]
            places = self.read("SELECT at, kind, day, latitude, longitude, name, cancel FROM place_changes "
                               "WHERE at >= ? ORDER BY at DESC", since)[0]
            places = [(when(at), *rest) for at, *rest in places]
            rule_rows = [(when(at), *rest) for at, *rest in self.read(
                "SELECT at, kind, day, cancel, training_days, vacations FROM rule_changes WHERE at >= ? ORDER BY at DESC", since)[0]]
            t = TEXT[self.language()]
            self.send("text/html; charset=utf-8", page(t, today, counted, local, state, token, reviews, state["missedYesterday"] and not reviewed and commitment.add_days(-1, today) != commitment.TEST_UNTIL, places, rule, rule_rows),
                      ("Referrer-Policy", "no-referrer"))

        def do_GET(self):
            given, _, rest = self.path.removeprefix("/").partition("/")
            if self.path == "/health":
                self.reply(204)
            elif self.path == "/key":
                der = base64.encodebytes(DER_PREFIX + public).decode()
                self.send("text/plain", f"-----BEGIN PUBLIC KEY-----\n{der}-----END PUBLIC KEY-----\n")
            elif hmac.compare_digest(given.encode(), token.encode()) and rest == "today":
                text = self.receipt()
                self.send("application/json", json.dumps({"receipt": text, "signature": signature(text)}))
            elif hmac.compare_digest(given.encode(), secret.encode()) and rest == "":
                if self.path.endswith("/"):
                    self.web()
                else:  # Without the slash the page's relative links would drop the secret.
                    self.send("text/plain", "", ("Location", f"{given}/"), ("Referrer-Policy", "no-referrer"), status=308)
            elif hmac.compare_digest(given.encode(), secret.encode()) and rest == "data":
                self.data()
            elif hmac.compare_digest(given.encode(), secret.encode()) and rest == "my-foods.json":
                if (body := self.my_foods()) is None:
                    self.reply(404)
                else:
                    self.send("application/json", body)
            else:
                self.reply(404)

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
                info = describe(name, body, zone)
            except (ValueError, IndexError):
                return self.reply(422)
            db = connect(path)
            try:
                status = store(db, name, body, info, self.headers.get("User-Agent"),
                               self.headers.get("X-Lift-Signed-At", ""), self.headers.get("X-Lift-Signature", ""), clock())
            finally:
                db.close()
            print("stored" if status == 204 else f"refused {status}", name, len(body), flush=True)
            self.reply(status)

        def do_POST(self):
            """POST /<secret>/claude passes a Messages API call through with the server's key; /<secret>/food/estimate reads a meal."""
            given, _, name = self.path.removeprefix("/").partition("/")
            if not hmac.compare_digest(given.encode(), secret.encode()) or name not in ("claude", "food/estimate"):
                return self.reply(404)
            if name == "food/estimate":
                length = self.headers.get("Content-Length", "")
                if not length.isdecimal():
                    return self.reply(400)
                if int(length) > food_estimate.MAX_REQUEST:
                    return self.reply(413)
                mine = {f["id"]: f for f in json.loads(self.my_foods() or "[]")}
                status, answer = food(self.rfile.read(int(length)), mine)
                self.send("application/json", json.dumps(answer, ensure_ascii=False), status=status)
                return
            if not claude_key:
                return self.reply(503)
            length = self.headers.get("Content-Length", "")
            if not length.isdecimal():
                return self.reply(400)
            if int(length) > MAX_CLAUDE_BYTES:
                return self.reply(413)
            body = self.rfile.read(int(length))
            if len(body) < int(length):
                return self.reply(400)
            if refusal := claude_refusal(body):
                return self.send("application/json", json.dumps({"error": refusal}), status=400)
            headers = {"x-api-key": claude_key, "content-type": "application/json"}
            for header in ("anthropic-version", "anthropic-beta"):
                if self.headers.get(header):
                    headers[header] = self.headers[header]
            request = urllib.request.Request(claude_url, data=body, headers=headers, method="POST")
            try:
                with urllib.request.urlopen(request, timeout=90) as response:
                    status, reply = response.status, response.read()
            except urllib.error.HTTPError as error:
                status, reply = error.code, error.read()
            except OSError:
                return self.reply(502)
            self.send("application/json", reply, status=status)

        def log_message(self, *_):
            pass  # the address has the secret

    return Handler


if __name__ == "__main__":
    database = os.environ.get("LIFT_DB", "/data/lift.db")
    if sys.argv[1:] == ["forget-device"]:
        print("forgotten: open Kilo to enrol its key" if forget_device(database) else "no device key was stored")
        sys.exit()
    if sys.argv[1:]:
        sys.exit("the only command is forget-device")
    key = os.environ.get("LIFT_SECRET", "")
    if len(key) < 24:
        sys.exit("LIFT_SECRET must have at least 24 characters")
    seed = load_key(os.environ.get("LIFT_KEY", "/data/signing.key"))
    print("public key", base64.b64encode(public_key(seed)).decode(), flush=True)  # public
    connect(database).close()
    zone = server_zone(os.environ)
    foods = food_estimate.load_foods(os.environ.get("FOODS_PATH", food_estimate.DEFAULT_FOODS))
    food = food_estimate.make_estimator(foods, os.environ.get("ANTHROPIC_API_KEY", ""),
                                        os.environ.get("FOOD_MODEL") or food_estimate.DEFAULT_MODEL)
    ThreadingHTTPServer(("0.0.0.0", 8080), make_handler(database, key, seed, zone, claude_key=os.environ.get("ANTHROPIC_API_KEY"), food=food)).serve_forever()
