import base64
import hashlib
import http.client
import json
import os
import sqlite3
import tempfile
import threading
import unittest
import unittest.mock
import urllib.request
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from zoneinfo import ZoneInfo

import commitment
import p256
from ed25519 import public_key, verify
from food_estimate import DEFAULT_MODEL, make_estimator
from lift_server import connect, forget_device, load_key, make_handler, read_token, server_zone, signed_bytes

SEED = bytes(range(32))

PHONE, OTHER_PHONE = 0x1234567, 0x7654321  # P-256 private keys, only for these tests


def phone_key(d):
    x, y = p256._affine(p256._sum(d, p256.G, 0, p256.G))
    return json.dumps({"publicKey": base64.b64encode(b"\4" + x.to_bytes(32, "big") + y.to_bytes(32, "big")).decode()})


def phone_signature(d, message):
    """As CryptoKit's rawRepresentation. The nonce only has to differ between messages here."""
    e = int.from_bytes(hashlib.sha256(message).digest(), "big")
    k = int.from_bytes(hashlib.sha256(d.to_bytes(32, "big") + message).digest(), "big") % p256.N
    r = p256._affine(p256._sum(k, p256.G, 0, p256.G))[0] % p256.N
    s = pow(k, -1, p256.N) * (e + r * d) % p256.N
    return base64.b64encode(r.to_bytes(32, "big") + s.to_bytes(32, "big")).decode()

SECRET = "s" * 32
WORKOUT = {
    "id": "A", "title": "Upper", "startedAt": 787917600, "endedAt": 787921200,
    "exercises": [{"name": "Press", "sets": [{"reps": 7, "weightKg": 20, "counted": 8, "confirmed": True, "reserve": 2, "ranges": [{"out": 50, "back": 51}]},
                                             {"reps": 8, "type": "warmup"}]}]}
FOODS = {
    "taco:feijao-preto-caseiro": {"id": "taco:feijao-preto-caseiro", "name": "Feijão preto caseiro", "source": "table",
                                  "per100g": {"kcal": 90, "protein": 4.5, "carbs": 12, "fat": 2.5},
                                  "portions": [{"label": "1 concha", "grams": 140}]},
    "mfp:farofa": {"id": "mfp:farofa", "name": "Farofa pronta", "brand": "Yoki", "source": "label",
                   "per100g": {"kcal": 406, "protein": 1.5, "carbs": 80, "fat": 9}, "portions": []},
}
JPEG = base64.b64encode(b"\xff\xd8\xff\xe0 not really a photo").decode()
RECORDING = '# {"schema":1,"id":"B","name":"Press","reps":8,"placement":"wrist","startedAt":"2026-12-20T18:05:01Z"}\n' \
            "t,ax\n0.0,0.1\n35.16,0.2\n"


def set_test_until(case, day):
    patch = unittest.mock.patch.object(commitment, "TEST_UNTIL", day)
    patch.start()
    case.addCleanup(patch.stop)


class ServerTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = str(Path(folder.name) / "lift.db")
        connect(self.path).close()  # As the server does before it listens: requests racing to create it find it locked.
        self.now = datetime(2026, 12, 17, 15, 0, tzinfo=timezone.utc)
        set_test_until(self, "2026-01-01")  # these days test the real rules
        self.sent, self.answer = [], {"items": []}
        self.food = make_estimator(FOODS, "key", call=self.call)
        handler = make_handler(self.path, SECRET, SEED, ZoneInfo("America/Sao_Paulo"), lambda: self.now,
                               food=lambda raw, mine: self.food(raw, mine))
        server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
        self.port = server.server_port
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)

    def signed(self, name, body, d=PHONE, at=None):
        """PUTs as the app does, signed now unless told otherwise."""
        at = str(int(self.now.timestamp() * 1000) if at is None else at)
        return self.put(name, body, headers={"X-Lift-Signed-At": at,
                                             "X-Lift-Signature": phone_signature(d, signed_bytes(name, at, body.encode()))})

    def put(self, name, body, secret=SECRET, headers=None):
        connection = http.client.HTTPConnection("127.0.0.1", self.port)
        connection.request("PUT", f"/{secret}/{name}", body.encode(), headers or {})
        status = connection.getresponse().status
        connection.close()
        return status

    def get(self, path, language=None):
        connection = http.client.HTTPConnection("127.0.0.1", self.port)
        connection.request("GET", path, headers={"Accept-Language": language} if language else {})
        response = connection.getresponse()
        result = response.status, response.getheader, response.read().decode()
        connection.close()
        return result

    def call(self, body, key):
        """Stands in for the Anthropic API."""
        self.sent.append((body, key))
        if isinstance(self.answer, Exception):
            raise self.answer
        return {"stop_reason": "end_turn", "content": [{"type": "thinking", "thinking": ""},
                                                       {"type": "text", "text": json.dumps(self.answer)}]}

    def estimate(self, body, secret=SECRET):
        connection = http.client.HTTPConnection("127.0.0.1", self.port)
        connection.request("POST", f"/{secret}/food/estimate", body if isinstance(body, bytes) else json.dumps(body).encode())
        response = connection.getresponse()
        text = response.read().decode()
        connection.close()
        return response.status, json.loads(text) if text else None

    def receipt(self, secret=None):
        status, _, body = self.get(f"/{secret or read_token(SECRET)}/today")
        self.assertEqual(status, 200)
        data = json.loads(body)
        self.assertTrue(verify(public_key(SEED), data["receipt"].encode(), base64.b64decode(data["signature"])))
        return body, json.loads(data["receipt"])

    def put_day(self, day, proof, emergencies=None, triggers=None):
        body = {"proof": proof, "leftHomeAt": 788000000.5}
        if emergencies is not None:
            body["emergencies"] = emergencies
        if triggers is not None:
            body["review"] = {"triggers": triggers, "whatHappened": "slept late", "plan": "phone away", "at": 788000000}
        return self.put(f"commitment-{day}.json", json.dumps(body))

    def week_of_proofs(self):
        for day, proof in [("2026-12-14", 1), ("2026-12-15", 3), ("2026-12-16", 0), ("2026-12-17", 1)]:
            self.put_day(day, proof)

    def query(self, sql):
        db = connect(self.path)
        try:
            return db.execute(sql).fetchall()
        finally:
            db.close()

    def test_keeps_workouts_and_recordings(self):
        self.assertEqual(self.put("A.json", json.dumps(WORKOUT)), 204)
        self.assertEqual(self.put("press_8reps.csv", RECORDING), 204)
        self.assertEqual(self.put("payload.json", '{"plans": [], "parameters": []}'), 204)
        self.assertEqual(self.query("SELECT title, started_at FROM workouts"), [("Upper", "2025-12-20 10:00:00")])
        self.assertEqual(self.query("SELECT exercise, number, type, weight_kg, reps, counted, confirmed, reserve FROM sets ORDER BY number"),
                         [("Press", 1, "normal", 20, 7, 8, 1, 2), ("Press", 2, "warmup", None, 8, None, 0, None)])
        self.assertEqual(self.query("SELECT exercise, reps, reps_confirmed, started_at, seconds FROM recordings"),
                         [("Press", 8, 0, "2026-12-20 18:05:01", 35.2)])
        self.assertEqual(self.query("SELECT body FROM files WHERE name = 'press_8reps.csv'"), [(RECORDING.encode(),)])
        # A set of a workout once the user has confirmed or corrected it: sent again, with its label.
        self.assertEqual(self.put("press_8reps.csv", RECORDING.replace("{", '{"confirmed":true,', 1)), 204)
        self.assertEqual(self.query("SELECT reps_confirmed FROM recordings"), [(1,)])

    def test_weighings(self):
        composition = {"fatPercent": 18.5, "musclePercent": 76.2, "waterPercent": 59.8, "visceralFat": 7, "boneKg": 3.4,
                       "bmrKcal": 1790, "metabolicAge": 29, "bmi": 25.1, "muscleKg": 61.2, "subcutaneousFatPercent": 13.2,
                       "proteinPercent": 16.4, "skeletalMusclePercent": 48.1, "leanMassKg": 65.4}
        body = [{"date": 788000000, "weightKg": 80.3, "impedances": [20, 300], "composition": composition},
                {"date": 788086400, "weightKg": 80.1, "impedances": [0]}]
        self.assertEqual(self.put("weighings.json", json.dumps(body)), 204)
        self.assertEqual(self.query("SELECT at, weight_kg, fat_percent, visceral_fat, metabolic_age, impedances FROM weighings"),
                         [("2025-12-21 08:53:20", 80.3, 18.5, 7, 29, "[20,300]"), ("2025-12-22 08:53:20", 80.1, None, None, None, "[0]")])
        self.assertEqual(self.put("other.json", json.dumps(body)), 422)

    def test_nights(self):
        night = {"day": "2026-12-22", "bedtime": 788047200, "wake": 788074800, "asleep": 26100, "core": 14400, "deep": 4500,
                 "rem": 7200, "awake": 1500, "awakenings": 2, "hasStages": True, "segments": [],
                 "vitals": {"heartRate": 52.4, "hrv": 61, "wristTemperature": 34.6}}
        body = [{"night": night, "score": 84}, {"night": night | {"day": "2026-12-23", "vitals": None}, "score": 60}]
        self.assertEqual(self.put("sleep.json", json.dumps(body)), 204)
        self.assertEqual(self.query("SELECT day, bedtime, wake, asleep_h, score, deep_min, awake_min, awakenings, heart_rate, hrv,"
                                    " oxygen FROM nights"),
                         [("2026-12-22", "2025-12-21 22:00:00", "2025-12-22 05:40:00", 7.25, 84, 75.0, 25.0, 2, 52.4, 61, None),
                          ("2026-12-23", "2025-12-21 22:00:00", "2025-12-22 05:40:00", 7.25, 60, 75.0, 25.0, 2, None, None, None)])
        self.assertEqual(self.put("sleep.json", json.dumps({"night": night})), 422)

    def test_effort_notes(self):
        self.assertEqual(self.put("effort-notes.json", json.dumps([{"file": "row_8reps.csv", "reserve": 0}])), 204)
        self.assertEqual(self.put("effort-notes.json", "{}"), 422)

    def test_wakeups(self):
        record = {"day": "2026-12-22", "alarm": 788074800, "windowStart": 788073000, "rangAt": 788073600, "reason": "movement",
                  "stoppedAt": 788073660, "upAt": 788073900, "dozed": [788074500], "offWrist": False, "sleepingHeartRate": 51,
                  "epochs": [{"start": 788073000, "movingSeconds": 0, "heartRate": 50}, {"start": 788073060, "movingSeconds": 9}]}
        self.assertEqual(self.put("wake-2026-12-22.json", json.dumps(record)), 204)
        self.assertEqual(self.put("wake-2026-12-23.json", json.dumps({"day": "2026-12-23", "alarm": 788161200})), 204)
        self.assertEqual(self.query("SELECT day, alarm, rang_at, reason, up_at, dozed, off_wrist, sleeping_heart_rate, minutes FROM wakeups"),
                         [("2026-12-22", "2025-12-22 05:40:00", "2025-12-22 05:20:00", "movement", "2025-12-22 05:25:00", 1, 0, 51, 2),
                          ("2026-12-23", "2025-12-23 05:40:00", None, None, None, 0, 0, None, 0)])

    def test_sending_again_replaces(self):
        self.put("A.json", json.dumps(WORKOUT))
        self.put("A.json", json.dumps(WORKOUT | {"title": "Changed"}))
        self.assertEqual(self.query("SELECT title FROM workouts"), [("Changed",)])

    def test_refuses_what_is_not_from_the_app(self):
        self.assertEqual(self.put("A.json", "{}", secret="wrong"), 404)
        self.assertEqual(self.put("A.json", "not json"), 422)
        self.assertEqual(self.put("A.json", "[]"), 422)
        self.assertEqual(self.put("a.csv", "t,ax\n0,1\n"), 422)
        self.assertEqual(self.put("../A.json", "{}"), 400)
        self.assertEqual(self.put("A.exe", "{}"), 400)
        self.assertEqual(self.query("SELECT count(*) FROM sqlite_master WHERE name = 'files'")[0][0], 1)
        self.assertEqual(self.query("SELECT count(*) FROM files"), [(0,)])

    def test_my_foods(self):
        path = f"/{SECRET}/my-foods.json"
        self.assertEqual(self.get(path)[0], 404)
        mine = [{"id": "mfp:1", "name": "Pão de forma", "brand": "Marca", "source": "label",
                 "per100g": {"kcal": 250, "protein": 9, "carbs": 45, "fat": 3}, "portions": [{"label": "1 fatia", "grams": 25}]}]
        self.assertEqual(self.put("my-foods.json", json.dumps(mine)), 204)
        status, header, body = self.get(path)
        self.assertEqual((status, header("Content-Type"), json.loads(body)), (200, "application/json", mine))
        self.assertEqual(self.get(f"/{read_token(SECRET)}/my-foods.json")[0], 404)
        self.assertEqual(self.get(f"/{SECRET}/payload.json")[0], 404)
        food = mine[0]
        for bad in ({"a": 1}, ["x"], [{**food, "id": ""}], [{**food, "source": "mfp"}],
                    [{**food, "per100g": {**food["per100g"], "kcal": -1}}],
                    [{**food, "per100g": {**food["per100g"], "fat": float("nan")}}],
                    [{k: v for k, v in food.items() if k != "portions"}], [{**food, "portions": [{"label": "1"}]}]):
            self.assertEqual(self.put("my-foods.json", json.dumps(bad)), 422, bad)
        self.assertEqual(json.loads(self.get(path)[2]), mine)

        # Estimates see them in the catalog and may match them.
        self.answer = {"items": [{"name": "Pão", "grams": 50, "match": "mfp:1", "confidence": 1,
                                  "per100g": {"kcal": 1, "protein": 1, "carbs": 1, "fat": 1}}]}
        status, result = self.estimate({"text": "2 fatias de pão"})
        self.assertEqual((status, result["items"][0]["match"], result["items"][0]["per100g"]), (200, "mfp:1", food["per100g"]))
        self.assertIn("mfp:1 | Pão de forma | Marca | 250/9/45/3 | 1 fatia=25g", self.sent[-1][0]["system"][1]["text"])

    def test_commitment_days(self):
        self.assertEqual(self.put_day("2026-12-20", 2), 204)
        self.assertEqual(self.put("commitment-2026-12-20.json", json.dumps({"proof": 1})), 204)
        self.assertEqual(self.query("SELECT day, proof, left_home_at, emergencies, approved_emergency FROM commitment_days"),
                         [("2026-12-20", 1, None, 0, 0)])
        emergency = {"reason": "sick", "approved": True, "at": 788000000}
        self.put_day("2026-12-20", 2, [emergency, emergency | {"approved": False, "reason": "tired"}])
        self.assertEqual(self.query("SELECT day, proof, left_home_at, emergencies, approved_emergency FROM commitment_days"),
                         [("2026-12-20", 2, "2025-12-21 08:53:20", 2, 1)])
        self.assertEqual(self.query("SELECT day, at, reason, approved FROM emergencies"),
                         [("2026-12-20", "2025-12-21 08:53:20", "sick", 1), ("2026-12-20", "2025-12-21 08:53:20", "tired", 0)])

    def test_commitment_day_review(self):
        review = {"triggers": "phone in bed", "whatHappened": "slept at 4", "plan": "phone in the kitchen", "at": 788000000}
        self.assertEqual(self.put("commitment-2026-12-15.json", json.dumps({"proof": 0, "review": review})), 204)
        self.assertEqual(self.query("SELECT day, at, triggers, what_happened, plan FROM reviews"),
                         [("2026-12-15", "2025-12-21 08:53:20", "phone in bed", "slept at 4", "phone in the kitchen")])
        self.assertNotEqual(self.put("commitment-2026-12-16.json", json.dumps({"proof": 0, "review": {"plan": 1}})), 204)

    def test_takes_the_day_as_swift_encodes_it(self):
        # Core's CommitmentCasesTests checks that the app encodes a day exactly like this file.
        body = (Path(__file__).resolve().parent.parent / "Packages/Core/Tests/CoreTests/fixtures/commitment-day.json").read_text()
        self.assertEqual(self.put("commitment-2026-12-15.json", body), 204)
        self.assertEqual(self.query("SELECT day, proof, left_home_at, emergencies, approved_emergency FROM commitment_days"),
                         [("2026-12-15", 2, "2026-12-15 04:00:00", 1, 1)])

    def test_refuses_bad_days(self):
        bad = [("commitment-2026-12-20.json", {"proof": 7}), ("commitment-2026-12-20.json", {"proof": "1"}),
               ("commitment-2026-12-20.json", {"proof": True}), ("commitment-2026-13-40.json", {"proof": 1}),
               ("commitment-2026-12-20.json", {"proof": 1, "leftHomeAt": "x"}),
               ("commitment-2026-12-20.json", {"proof": 1, "emergencies": {}}),
               ("commitment-2026-12-20.json", {"proof": 1, "emergencies": [{"approved": True, "at": 1}]})]
        for name, body in bad:
            self.assertEqual(self.put(name, json.dumps(body)), 422, body)
        self.assertEqual(self.query("SELECT count(*) FROM files"), [(0,)])

    def test_place_changes(self):
        change = {"at": 819_500_000.5, "cancel": False, "day": "2026-12-18", "kind": "gym",
                  "place": {"latitude": -23.6, "longitude": -46.6, "name": "<Gym>"}}
        self.assertEqual(self.put("place-1797807200500.json", json.dumps(change)), 204)
        self.assertEqual(self.query("SELECT kind, day, latitude, name, cancel FROM place_changes"),
                         [("gym", "2026-12-18", -23.6, "<Gym>", 0)])
        for bad in ({"kind": "work"}, {"day": "tomorrow"}, {"place": {"latitude": "1", "longitude": 2}}, {"cancel": None}):
            self.assertEqual(self.put("place-1.json", json.dumps(change | bad)), 422, bad)
        status, _, page = self.get(f"/{SECRET}/", "pt-BR")
        self.assertEqual(status, 200)
        self.assertIn("academia · &lt;Gym&gt; · vale a partir de 2026-12-18", page)

    def rule(self, kind, day, **extra):
        """A change of training days or vacations made now, as the app sends it."""
        return {"kind": kind, "day": day, "at": self.now.timestamp() - 978307200, "cancel": False} | extra

    def test_rule_changes(self):
        training = self.rule("trainingDays", "2026-12-21", trainingDays=[1, 3, 5])
        vacations = self.rule("vacations", "2026-12-18", vacations=[["2026-12-29", "2027-01-09"], ["2026-12-24", "2026-12-26"]])
        self.assertEqual(self.put("rules-1797807200500.json", json.dumps(training)), 204)
        self.assertEqual(self.put("rules-1797807200600.json", json.dumps(vacations)), 204)
        self.assertEqual(self.put("rules-1797807200700.json", json.dumps(self.rule("vacations", "2026-12-18", vacations=[], cancel=True))), 204)
        self.assertEqual(self.query("SELECT kind, day, cancel, training_days, vacations FROM rule_changes ORDER BY day, at"),
                         [("vacations", "2026-12-18", 0, None, '[["2026-12-29","2027-01-09"],["2026-12-24","2026-12-26"]]'),
                          ("vacations", "2026-12-18", 1, None, "[]"), ("trainingDays", "2026-12-21", 0, "[1,3,5]", None)])
        # Counting from the local day it was made, or before, would excuse today or rewrite the past; a week has one goal.
        bad = [{"day": "2026-12-17"}, {"day": "2026-12-10"}, {"day": "2026-12-1"}, {"day": "tomorrow"},
               {"day": "2026-12-22", "trainingDays": [1]}, {"trainingDays": []}, {"trainingDays": [1, 1]}, {"trainingDays": [0]},
               {"trainingDays": [8]}, {"trainingDays": [True]}, {"trainingDays": "1"}, {"cancel": None}, {"at": "now"},
               {"at": float("inf")}, {"kind": "goal"}]
        for change in bad:
            self.assertEqual(self.put("rules-1.json", json.dumps(training | change)), 422, change)
        for change in ({"vacations": [["2026-12-30", "2026-12-29"]]}, {"vacations": [["2026-12-30"]]}, {"vacations": "none"},
                       {"vacations": [["2026-12-30", "2026-13-01"]]}, {"day": "2026-12-17"}):
            self.assertEqual(self.put("rules-1.json", json.dumps(vacations | change)), 422, change)
        # The day it was made is the local one: 22:30 in São Paulo is already the 18th in UTC.
        late = self.rule("trainingDays", "2026-12-21", trainingDays=[1]) | {"at": datetime(2026, 12, 18, 1, 30, tzinfo=timezone.utc).timestamp() - 978307200}
        self.assertEqual(self.put("rules-2.json", json.dumps(late | {"day": "2026-12-18"})), 422)
        self.assertEqual(self.put("rules-2.json", json.dumps(late)), 204)
        self.assertEqual(self.query("SELECT count(*) FROM rule_changes"), [(4,)])

    def test_rule_changes_judge_each_day_by_its_own_rules(self):
        self.put("rules-1.json", json.dumps(self.rule("vacations", "2026-12-18", vacations=[["2026-12-24", "2026-12-26"]])))
        self.put("rules-2.json", json.dumps(self.rule("trainingDays", "2026-12-21", trainingDays=[2])))
        self.week_of_proofs()
        for now, vacation, rest in ((datetime(2026, 12, 17, 15, tzinfo=timezone.utc), False, True),  # Thursday, no change counts yet
                                    (datetime(2026, 12, 25, 15, tzinfo=timezone.utc), True, False),
                                    (datetime(2026, 12, 29, 15, tzinfo=timezone.utc), False, False),  # the built-in vacation was replaced
                                    (datetime(2026, 12, 23, 15, tzinfo=timezone.utc), False, True)):  # only Tuesday trains now
            self.now = now
            receipt = self.receipt()[1]
            self.assertEqual((receipt["vacation"], receipt["rest"]), (vacation, rest), now)
        status, _, page = self.get(f"/{SECRET}/", "pt-BR")
        self.assertIn("dias de treino: ter · vale a partir de 2026-12-21", page)
        self.assertIn("férias: 2026-12-24 → 2026-12-26 · vale a partir de 2026-12-18", page)
        self.assertIn("training days: Tue", self.get(f"/{SECRET}/")[2])

    def test_receipt(self):
        self.week_of_proofs()
        # Wednesday was missed: even with today done, nothing unlocks until its review is written.
        self.assertEqual((self.receipt()[1]["reviewDue"], self.receipt()[1]["unlock"]), (True, False))
        self.put_day("2026-12-16", 0, triggers="phone")
        body, receipt = self.receipt()
        self.assertEqual(receipt, {"day": "2026-12-17", "proof": "leftHome", "done": True, "mustGoToday": False, "vacation": False,
                                   "emergency": False, "rest": True, "reviewDue": False, "penalty": [], "test": False, "unlock": True,
                                   "validUntil": "2026-12-18T00:00:00-03:00"})
        self.assertEqual(self.receipt()[0], body)
        self.put_day("2026-12-17", 1, [{"reason": "x", "approved": True, "at": 788000000}])
        receipt = self.receipt()[1]
        self.assertEqual((receipt["proof"], receipt["done"], receipt["emergency"], receipt["unlock"]), ("none", False, True, False))

    def test_penalty_day_needs_the_gym(self):
        for day, proof in [("2026-12-14", 1), ("2026-12-15", 0), ("2026-12-17", 1)]:
            self.put_day(day, proof)
        self.put_day("2026-12-16", 0, triggers="phone")  # reviewed, so only the penalty is left
        receipt = self.receipt()[1]
        self.assertEqual((receipt["penalty"], receipt["done"], receipt["reviewDue"], receipt["unlock"]),
                         (["twoInARow"], True, False, False))
        self.put_day("2026-12-17", 2)
        self.assertTrue(self.receipt()[1]["unlock"])
        self.assertIn("penalty day: only the gym unlocks", self.get(f"/{SECRET}/")[2])

    def test_the_test_period_only_warns(self):
        set_test_until(self, "2026-12-17")
        for day, proof in [("2026-12-14", 1), ("2026-12-15", 0), ("2026-12-16", 0)]:
            self.put_day(day, proof)
        receipt = self.receipt()[1]
        self.assertEqual((receipt["test"], receipt["penalty"], receipt["reviewDue"], receipt["unlock"]), (True, ["twoInARow"], True, True))
        self.assertIn("nothing really locks, through 2026-12-17", self.get(f"/{SECRET}/")[2])
        # The day after, the rules are back, but what was missed in the test brings neither a penalty nor a report.
        self.now = datetime(2026, 12, 18, 15, 0, tzinfo=timezone.utc)
        receipt = self.receipt()[1]
        self.assertEqual((receipt["test"], receipt["penalty"], receipt["reviewDue"], receipt["unlock"]), (False, [], False, False))
        self.put_day("2026-12-18", 1)
        self.assertTrue(self.receipt()[1]["unlock"])

    def test_receipt_on_a_rest_day(self):
        self.now = datetime(2026, 12, 24, 15, 0, tzinfo=timezone.utc)  # Thursday
        for day in ("2026-12-21", "2026-12-22", "2026-12-23"):
            self.put_day(day, 1)
        receipt = self.receipt()[1]
        self.assertEqual((receipt["rest"], receipt["mustGoToday"], receipt["done"], receipt["unlock"]), (True, False, False, True))
        self.put_day("2026-12-23", 0)  # Wednesday missed: Thursday becomes a must
        receipt = self.receipt()[1]
        self.assertEqual((receipt["rest"], receipt["mustGoToday"], receipt["unlock"]), (True, True, False))

    def test_receipt_in_vacation_and_zone(self):
        self.now = datetime(2026, 12, 30, 15, 0, tzinfo=timezone.utc)
        receipt = self.receipt()[1]
        self.assertEqual((receipt["vacation"], receipt["unlock"], receipt["done"]), (True, True, False))
        self.now = datetime(2026, 12, 18, 1, 0, tzinfo=timezone.utc)
        self.assertEqual(self.receipt()[1]["day"], "2026-12-17")

    def test_routes(self):
        self.assertEqual(self.get("/health")[0], 204)
        self.assertEqual(self.get("/wrong/today")[0], 404)
        self.assertEqual(self.get(f"/{SECRET}/today")[0], 404)
        self.assertEqual(self.get("/wrong/")[0], 404)
        status, header, pem = self.get("/key")
        self.assertEqual((status, header("Content-Type")), (200, "text/plain"))
        der = base64.b64decode("".join(pem.splitlines()[1:-1]))
        self.assertTrue(pem.startswith("-----BEGIN PUBLIC KEY-----") and der.endswith(public_key(SEED)))

    def test_web_page(self):
        self.week_of_proofs()
        self.assertIn("Write yesterday's review", self.get(f"/{SECRET}/")[2])
        self.put_day("2026-12-09", 0, triggers="Phone in bed; <b>late</b>")
        self.put_day("2026-12-16", 0, triggers="phone in bed, rain")
        self.put_day("2026-12-17", 1, [{"reason": "<script>x</script>", "approved": False, "at": 788000000}])
        status, header, _ = self.get(f"/{SECRET}")  # relative links need the slash
        self.assertEqual((status, header("Location")), (308, f"{SECRET}/"))
        status, header, text = self.get(f"/{SECRET}/")
        self.assertEqual(status, 200)
        self.assertTrue(header("Content-Type").startswith("text/html"))
        self.assertEqual(header("Referrer-Policy"), "no-referrer")
        self.assertIn("3/5", text)
        self.assertIn("Streak", text)
        self.assertIn("&lt;script&gt;x&lt;/script&gt;", text)
        self.assertNotIn("<script>", text)
        self.assertIn("rain · slept late · phone away", text)  # this week's review
        self.assertNotIn("<b>late</b>", text)  # last week's isn't listed, and is escaped anyway
        self.assertIn("phone in bed ×2", text)
        self.assertNotIn("Write yesterday's review", text)
        self.assertIn("Esta semana", self.get(f"/{SECRET}/", "pt-BR")[2])

    def test_load_key(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "signing.key")
            seed = load_key(path)
            self.assertEqual(len(seed), 32)
            self.assertEqual(os.stat(path).st_mode & 0o777, 0o600)
            self.assertEqual(load_key(path), seed)

    def test_food_estimate_from_text(self):
        self.answer = {"items": [
            {"name": "Feijão preto com caldo", "grams": 140, "portion": "1 concha", "match": "taco:feijao-preto-caseiro",
             "per100g": {"kcal": 1, "protein": 1, "carbs": 1, "fat": 1}, "confidence": 0.9},
            {"name": "Arroz branco", "grams": 5000, "match": "taco:inventado",
             "per100g": {"kcal": 128, "protein": 2.5, "carbs": 28, "fat": -1}, "confidence": 1.4},
            {"name": "Farofa", "grams": 0, "match": "mfp:farofa",
             "per100g": {"kcal": 0, "protein": 0, "carbs": 0, "fat": 0}, "confidence": -0.2}],
            "note": "Óleo no feijão"}
        status, body = self.estimate({"text": " uma concha de feijão, arroz e farofa ", "meal": "lunch"})
        self.assertEqual(status, 200)
        bean, rice, farofa = body["items"]
        self.assertEqual(bean, {"name": "Feijão preto com caldo", "grams": 140, "portion": "1 concha",
                                "match": "taco:feijao-preto-caseiro", "confidence": 0.9,
                                "per100g": {"kcal": 90, "protein": 4.5, "carbs": 12, "fat": 2.5}})
        self.assertNotIn("match", rice)  # an id the catalog doesn't have
        self.assertEqual((rice["grams"], rice["confidence"], rice["per100g"]["fat"], rice["per100g"]["kcal"]), (3000, 1, 0, 128))
        self.assertEqual((farofa["grams"], farofa["confidence"], farofa["per100g"]["kcal"]), (1, 0, 406))
        self.assertEqual(body["note"], "Óleo no feijão")

        sent, key = self.sent[0]
        self.assertEqual((key, sent["model"]), ("key", DEFAULT_MODEL))
        self.assertEqual(sent["output_config"]["format"]["type"], "json_schema")
        catalog = sent["system"][-1]
        self.assertEqual(catalog["cache_control"], {"type": "ephemeral"})
        self.assertIn("taco:feijao-preto-caseiro | Feijão preto caseiro | - | 90/4.5/12/2.5 | 1 concha=140g", catalog["text"])
        self.assertIn("mfp:farofa | Farofa pronta | Yoki | 406/1.5/80/9 | -", catalog["text"])
        content = sent["messages"][0]["content"]
        self.assertEqual([c["type"] for c in content], ["text"])
        self.assertIn("almoço", content[0]["text"])
        self.assertIn("Descrição: uma concha de feijão, arroz e farofa", content[0]["text"])

    def test_food_estimate_from_photo(self):
        status, body = self.estimate({"image": JPEG})
        self.assertEqual((status, body), (200, {"items": []}))
        content = self.sent[0][0]["messages"][0]["content"]
        self.assertEqual(content[0], {"type": "image", "source": {"type": "base64", "media_type": "image/jpeg", "data": JPEG}})
        self.assertEqual(content[1]["type"], "text")
        self.assertEqual(self.sent[0][0]["system"][-1]["cache_control"], {"type": "ephemeral"})

    def test_food_estimate_refuses(self):
        self.assertEqual(self.estimate({"text": "arroz"}, secret="wrong")[0], 404)
        for body in (b"not json", [], {}, {"text": "  "}, {"text": 3}, {"text": "arroz", "meal": "brunch"},
                     {"image": "not base64!"}, {"image": base64.b64encode(b"\x89PNG....").decode()},
                     {"image": "/9j/" + "A" * 5_000_000}):
            self.assertEqual(self.estimate(body)[0], 400, body if len(str(body)) < 100 else "big image")
        self.assertEqual(self.sent, [])
        self.food = make_estimator(FOODS, "")
        self.assertEqual(self.estimate({"text": "arroz"}), (503, {"error": "ANTHROPIC_API_KEY is not set"}))

    def test_food_estimate_upstream_failures(self):
        for answer in (TimeoutError(), OSError("down"), {"items": [{"name": "x"}]}):
            self.answer = answer
            self.assertEqual(self.estimate({"text": "arroz"})[0], 502)
        self.call = lambda body, key: {"stop_reason": "refusal", "content": []}
        self.food = make_estimator(FOODS, "key", call=self.call)
        self.assertEqual(self.estimate({"text": "arroz"})[0], 502)



    def unlock(self):
        return json.loads(json.loads(self.get(f"/{read_token(SECRET)}/today")[2])["receipt"])["unlock"]

    def test_once_a_phone_is_enrolled_days_and_places_need_its_signature(self):
        day, done = "commitment-2026-12-17.json", '{"proof":1}'
        place = json.dumps({"kind": "home", "day": "2026-12-18", "at": 1, "cancel": False, "place": {"latitude": 1, "longitude": 2}})
        self.assertEqual(self.put(day, '{"proof":0}'), 204)  # an app without a key, before any is enrolled
        self.assertEqual(self.put("device-key.json", phone_key(PHONE)), 204)
        self.assertEqual(self.put("device-key.json", phone_key(PHONE)), 204)
        self.assertEqual(self.put("device-key.json", phone_key(OTHER_PHONE)), 409)
        rules = json.dumps({"kind": "trainingDays", "day": "2026-12-21", "at": 1, "cancel": False, "trainingDays": [1]})
        for name, body in ((day, done), ("place-1.json", place), ("rules-1.json", rules)):
            self.assertEqual(self.put(name, body), 403, name)
            self.assertEqual(self.signed(name, body, d=OTHER_PHONE), 403, name)
        now = int(self.now.timestamp() * 1000)
        signature = phone_signature(PHONE, signed_bytes(day, str(now), done.encode()))
        headers = {"X-Lift-Signed-At": str(now), "X-Lift-Signature": signature}
        for name, body, changed in (("commitment-2026-12-16.json", done, {}), (day, '{"proof":3}', {}),
                                    (day, done, {"X-Lift-Signed-At": str(now + 1)}), (day, done, {"X-Lift-Signed-At": "soon"}),
                                    (day, done, {"X-Lift-Signature": "not base64!"}), (day, done, {"X-Lift-Signature": ""})):
            self.assertEqual(self.put(name, body, headers={**headers, **changed}), 403, (name, body, changed))
        self.assertFalse(self.unlock())
        self.assertEqual(self.signed(day, done), 204)
        self.assertEqual(self.signed("place-1.json", place), 204)
        self.assertEqual(self.signed("rules-1.json", rules), 204)
        self.assertEqual(self.signed("rules-1.json", rules, at=int(self.now.timestamp() * 1000) - 1), 403)  # replayed
        self.assertTrue(self.unlock())
        self.assertEqual(self.put("my-foods.json", "[]"), 204)  # other files don't need it

    def test_a_signed_request_cannot_be_replayed_or_dated_far_ahead(self):
        day, now = "commitment-2026-12-17.json", int(self.now.timestamp() * 1000)
        self.assertEqual(self.put("device-key.json", phone_key(PHONE)), 204)
        approved = '{"proof":1,"emergencies":[{"at":1,"reason":"x","approved":true}]}'
        self.assertEqual(self.signed(day, '{"proof":1}', at=now - 2000), 204)
        self.assertEqual(self.signed(day, approved, at=now - 1000), 204)
        for at in (now - 2000, now - 1000):
            self.assertEqual(self.signed(day, '{"proof":1}', at=at), 403)
        self.assertFalse(self.unlock())
        self.assertEqual(self.signed(day, approved), 204)  # sent again after a lost answer: signed anew
        self.assertEqual(self.signed(day, approved, at=now + 3_600_000), 403)
        self.assertEqual(self.signed(day, approved, at=now + 1000), 204)

    def test_forget_device_lets_another_phone_enrol(self):
        self.assertFalse(forget_device(self.path))
        self.assertEqual(self.put("device-key.json", phone_key(PHONE)), 204)
        self.assertTrue(forget_device(self.path))
        self.assertEqual(self.put("device-key.json", phone_key(OTHER_PHONE)), 204)
        self.assertEqual(self.signed("commitment-2026-12-17.json", '{"proof":1}'), 403)
        self.assertEqual(self.signed("commitment-2026-12-17.json", '{"proof":1}', d=OTHER_PHONE), 204)

    def test_only_a_valid_key_enrols_even_over_an_older_servers_row(self):
        for body in ("{}", '{"publicKey":3}', '{"publicKey":"!"}',
                     json.dumps({"publicKey": base64.b64encode(b"\4" + bytes(64)).decode()})):
            self.assertEqual(self.put("device-key.json", body), 422, body)
        db = connect(self.path)
        with db:
            db.execute("INSERT INTO files VALUES ('device-key.json', '', '', '{\"publicKey\":\"abc\"}', x'')")
        db.close()
        self.assertEqual(self.put("commitment-2026-12-17.json", '{"proof":1}'), 204)
        self.assertEqual(self.put("device-key.json", phone_key(PHONE)), 204)
        self.assertEqual(self.put("commitment-2026-12-17.json", '{"proof":1}'), 403)

    def test_two_phones_enrolling_at_once_leave_one_key(self):
        statuses = []
        threads = [threading.Thread(target=lambda d=d: statuses.append(self.put("device-key.json", phone_key(d))))
                   for d in range(2, 10)]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join()
        self.assertEqual(sorted(statuses), [204] + [409] * 7)

    def test_the_signed_bytes_are_those_the_app_signs(self):
        # The same vector as Packages/Core/Tests/CoreTests/ServerUploadTests.swift.
        self.assertEqual(signed_bytes("commitment-2026-12-21.json", "1797818400000", b'{"proof":1}'),
                         b'lift-signed-v1\ncommitment-2026-12-21.json\n1797818400000\n{"proof":1}')

    def test_only_validated_names_show_as_place_changes(self):
        self.assertEqual(self.put("place-1x.json", '{"kind":"nowhere"}'), 204)  # any other file
        db = connect(self.path)
        self.assertEqual(db.execute("SELECT count(*) FROM place_changes").fetchone(), (0,))
        db.close()
        self.assertEqual(self.get(f"/{SECRET}/")[0], 200)

    def test_meals_water_and_the_chat_have_views(self):
        food = {"id": "user:1", "name": "Bread", "source": "user", "per100g": {"kcal": 250, "protein": 9, "carbs": 50, "fat": 3},
                "portions": []}
        log = {"entries": [{"id": "E", "food": food, "grams": 40, "meal": "breakfast", "at": 787917600}],
               "myFoods": [food], "water": [{"id": "W", "at": 787917660}]}
        chat = [{"id": "1", "role": "user", "text": "a long request", "shown": "Hi", "at": 787917600},
                {"id": "2", "role": "assistant", "text": "Go.", "at": 787917610},
                {"id": "3", "role": "user", "text": "opening", "shown": "", "at": 787917620},
                {"id": "4", "role": "user", "text": "", "blocks": [], "at": 787917630}]
        self.assertEqual(self.put("food-log.json", json.dumps(log)), 204)
        self.assertEqual(self.put("coach.json", json.dumps(chat)), 204)
        self.assertEqual(self.put("records.json", '{"entries": []}'), 204)
        self.assertEqual(self.put("profile.json", '{"oath": "I go."}'), 204)
        self.assertEqual(self.query("SELECT * FROM meals"),
                         [("2025-12-20 10:00:00", "breakfast", "Bread", None, 40, 100.0, 3.6, 20.0, 1.2, "user")])
        self.assertEqual(self.query("SELECT * FROM water"), [("2025-12-20 10:01:00",)])
        self.assertEqual(self.query("SELECT role, text FROM coach_messages ORDER BY at"), [("user", "Hi"), ("assistant", "Go.")])
        self.assertEqual(self.query("SELECT count(*) FROM workouts"), [(0,)])

    def test_malformed_meals_and_chat_are_refused(self):
        for name, body in [("food-log.json", "{}"), ("food-log.json", '{"entries": [1]}'),
                           ("food-log.json", '{"entries": [], "water": [{}]}'),
                           ("food-log.json", '{"entries": [{"at": 1, "meal": "lunch", "grams": 1, "food": {"name": "x"}}]}'),
                           ("coach.json", "{}"), ("coach.json", "[1]"),
                           ("coach.json", '[{"role": "system", "text": "x", "at": 1}]')]:
            self.assertEqual(self.put(name, body), 422, body)

    def test_what_the_app_no_longer_keeps_stays_here(self):
        def line(at, text):
            return {"role": "user", "text": text, "at": at}

        def night(day, score):
            return {"night": {"day": day}, "score": score}

        for lines in ([line(1, "a"), line(2, "b"), line(3, "c")], [line(2, "B"), line(4, "d")], []):
            self.assertEqual(self.put("coach.json", json.dumps(lines)), 204)
        self.assertEqual(self.query("SELECT text FROM coach_messages"), [("a",), ("B",), ("d",)])
        for nights in ([night("2026-12-01", 70), night("2026-12-02", 71)], [night("2026-12-02", 80), night("2026-12-03", 90)]):
            self.assertEqual(self.put("sleep.json", json.dumps(nights)), 204)
        self.assertEqual(self.query("SELECT day, score FROM nights"), [("2026-12-01", 70), ("2026-12-02", 80), ("2026-12-03", 90)])
        self.assertEqual(self.put("sleep.json", "[{}]"), 422)
        self.assertEqual(len(self.query("SELECT day FROM nights")), 3)

    def test_a_database_from_before_the_meals_still_opens(self):
        self.path += ".old"  # setUp made the other one with every view
        db = sqlite3.connect(self.path)
        db.executescript("CREATE TABLE files (name TEXT PRIMARY KEY, received_at TEXT NOT NULL, app TEXT, info TEXT NOT NULL,"
                         " body BLOB NOT NULL); INSERT INTO files VALUES ('payload.json', '', NULL, '{}', x'7b7d');")
        db.close()
        for view in ("meals", "water", "coach_messages"):
            self.assertEqual(self.query(f"SELECT * FROM {view}"), [])


class ZoneTest(unittest.TestCase):
    def test_days_turn_in_sao_paulo_without_tz(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        # 22h on the 17th in São Paulo, already the 18th in UTC.
        handler = make_handler(str(Path(folder.name) / "lift.db"), SECRET, SEED, server_zone({}),
                               lambda: datetime(2026, 12, 18, 1, 0, tzinfo=timezone.utc))
        server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        with urllib.request.urlopen(f"http://127.0.0.1:{server.server_port}/{read_token(SECRET)}/today") as response:
            receipt = json.loads(json.load(response)["receipt"])
        self.assertEqual((receipt["day"], receipt["validUntil"]), ("2026-12-17", "2026-12-18T00:00:00-03:00"))
        self.assertEqual(server_zone({"TZ": "UTC"}), ZoneInfo("UTC"))


CALL = {"model": "claude-opus-5-5", "max_tokens": 4000, "messages": []}


class ClaudeProxyTest(unittest.TestCase):
    """POST /<secret>/claude against a fake Anthropic API."""

    def start(self, handler):
        server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        return server.server_port

    def setUp(self):
        self.seen, self.answer = [], (200, b'{"content":[{"type":"text","text":"Vai."}]}')
        test = self

        class Upstream(BaseHTTPRequestHandler):
            def do_POST(self):
                test.seen.append((self.headers, self.rfile.read(int(self.headers["Content-Length"]))))
                status, body = test.answer
                self.send_response(status)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *_):
                pass

        upstream = f"http://127.0.0.1:{self.start(Upstream)}/v1/messages"
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        db = str(Path(folder.name) / "lift.db")
        zone = ZoneInfo("UTC")
        self.port = self.start(make_handler(db, SECRET, SEED, zone, claude_key="server-key", claude_url=upstream))
        self.keyless = self.start(make_handler(db, SECRET, SEED, zone))

    def post(self, body, port=None, secret=SECRET, headers=None):
        connection = http.client.HTTPConnection("127.0.0.1", port or self.port)
        connection.request("POST", f"/{secret}/claude", body, headers or {})
        response = connection.getresponse()
        result = response.status, response.read()
        connection.close()
        return result

    def test_forwards_with_the_servers_key(self):
        # Every field the app sends.
        body = json.dumps(dict(CALL, system=[], tools=[{"name": "get_body", "description": "", "input_schema": {}}],
                               tool_choice={"type": "none"}, output_config={"effort": "low"}, fallbacks="default",
                               cache_control={"type": "ephemeral"})).encode()
        status, reply = self.post(body, headers={"anthropic-version": "2026-10-21", "anthropic-beta": "b", "x-api-key": "phone"})
        self.assertEqual((status, reply), self.answer)
        headers, sent = self.seen[0]
        self.assertEqual(sent, body)
        self.assertEqual((headers["x-api-key"], headers["anthropic-version"], headers["anthropic-beta"]), ("server-key", "2026-10-21", "b"))

    def test_passes_errors_through(self):
        self.answer = (529, b'{"type":"error"}')
        self.assertEqual(self.post(json.dumps(CALL)), self.answer)

    def test_takes_only_what_the_app_sends(self):
        calls = [dict(CALL, model="claude-fable-5-2"), dict(CALL, model=["claude-opus-5-5"]), dict(CALL, max_tokens=4001),
                 dict(CALL, max_tokens=0), dict(CALL, max_tokens="100"), dict(CALL, max_tokens=True),
                 dict(CALL, speed="fast"), dict(CALL, fallbacks=[{"model": "claude-fable-5-2"}]),
                 dict(CALL, tools=[{"type": "web_search_20250305", "name": "web_search"}]),
                 {"messages": []}, []]
        bodies = [json.dumps(c) for c in calls]
        bodies += ["not json", "[" * 100_000, json.dumps(CALL)[:-1] + ',"model":"claude-opus-5-5"}']
        for body in bodies:
            status, reply = self.post(body)
            self.assertEqual(status, 400, body[:200])
            self.assertIn("error", json.loads(reply))
        self.assertEqual(self.seen, [])

    def test_refuses(self):
        self.assertEqual(self.post(b"{}", secret="wrong")[0], 404)
        self.assertEqual(self.post(b"{}", port=self.keyless)[0], 503)
        # Only the length: the server answers before reading, so a real 1 MB body can break the pipe mid-send.
        self.assertEqual(self.post(b"", headers={"Content-Length": "1000001"})[0], 413)
        self.assertEqual(self.seen, [])


if __name__ == "__main__":
    unittest.main()
