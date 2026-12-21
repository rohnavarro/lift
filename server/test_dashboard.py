import json
import re
import unittest
from datetime import datetime

import test_lift_server as server
from lift_server import read_token

SECRET = server.SECRET


def swift(local):
    """Seconds since 2001, as the app sends dates, from a time in São Paulo."""
    return datetime.fromisoformat(local + "-03:00").timestamp() - 978307200


class DashboardTest(unittest.TestCase):
    """Today is Thursday 2026-12-17."""

    setUp, call, put, get, put_day, rule = (server.ServerTest.setUp, server.ServerTest.call, server.ServerTest.put,
                                            server.ServerTest.get, server.ServerTest.put_day, server.ServerTest.rule)

    def workout(self, name, local, *exercises):
        body = {"title": "Upper", "startedAt": swift(local), "endedAt": swift(local) + 3600,
                "exercises": [{"name": exercise, "sets": sets} for exercise, sets in exercises]}
        self.assertEqual(self.put(name, json.dumps(body)), 204)

    def data(self, language=None):
        status, header, text = self.get(f"/{SECRET}/data", language)
        self.assertEqual(status, 200)
        self.assertEqual((header("Referrer-Policy"), header("Cache-Control")), ("no-referrer", "no-store"))
        self.assertIsNone(re.search(r"<script|https?:|url\(|@import|src=", text))
        return text

    def section(self, text, title):
        return next(s for s in text.split("<section>") if s.startswith(f"<h2>{title}"))

    def test_only_the_secret_opens_it(self):
        for path in ("/wrong/data", f"/{read_token(SECRET)}/data", f"/{SECRET}/data/", "/data"):
            self.assertEqual(self.get(path)[0], 404, path)

    def test_links_both_ways(self):
        self.assertIn('<a href="data">', self.get(f"/{SECRET}/")[2])
        self.assertIn('<a href="./">', self.data())

    def test_empty_database(self):
        text = self.data()
        for message in ("No day recorded yet.", "No weighing yet.", "No body fat reading yet.", "No set in the last",
                        "No set with a weight", "No set with weight and reps", "No counted set"):
            self.assertIn(message, text)
        self.assertNotIn("<svg", text)
        self.assertIn("Nenhuma pesagem ainda.", self.data("pt-BR"))

    def test_one_point_is_said_not_drawn(self):
        self.put("weighings.json", json.dumps([{"date": swift("2026-12-16T08:00:00"), "weightKg": 80.25}]))
        self.workout("A.json", "2026-12-16T18:00:00", ("Supino", [{"reps": 6, "weightKg": 50}]))
        text = self.data("pt-BR")
        self.assertIn("Só uma pesagem até agora: 80,2 kg (16/12)", text)
        self.assertIn("Só um treino até agora: 60,0 kg (16/12)", text)
        self.assertIn("Só uma semana com carga até agora: 300 kg (14/12)", text)
        self.assertNotIn("<svg", text)

    def test_gaps_break_the_line(self):
        days = ["2026-10-01", "2026-10-02", "2026-12-15", "2026-12-16"]
        self.put("weighings.json", json.dumps(
            [{"date": swift(f"{d}T08:00:00"), "weightKg": 80} for d in days] + [{"date": swift("2026-12-17T08:00:00")}]))
        weight = self.section(self.data(), "Weight")
        self.assertEqual((weight.count("<polyline"), weight.count("<circle")), (2, 4))

    def test_escapes_names_from_files(self):
        name = "<script>\"&'</script>"
        for i, day in enumerate(("2026-12-10", "2026-12-15")):
            self.workout(f"{i}.json", f"{day}T18:00:00", (name, [{"reps": 8, "weightKg": 30, "counted": 8, "confirmed": True}]))
        text = self.data()
        self.assertNotIn(name, text)
        self.assertIn("<h3>&lt;script&gt;&quot;&amp;&#x27;&lt;/script&gt;</h3>", self.section(text, "Estimated 1RM"))
        self.assertIn("2 of 2 sets right · 100%", self.section(text, "How often"))

    def test_weeks_turn_at_midnight_in_the_zone(self):
        # Sunday 23h in São Paulo is already Monday in UTC.
        self.workout("A.json", "2026-12-13T23:00:00", ("Press", [{"reps": 7, "weightKg": 20}]))
        self.workout("B.json", "2026-12-14T00:30:00", ("Press", [{"reps": 5, "weightKg": 20}]))
        sets = self.section(self.data(), "Sets per week")
        self.assertIn("<tr><td>Dec 14</td><td>100</td><td>1</td></tr><tr><td>Dec 7</td><td>140</td><td>1</td></tr>", sets)

    def test_working_sets_only(self):
        for i, day in enumerate(("2026-12-08", "2026-12-15")):
            self.workout(f"{i}.json", f"{day}T18:00:00",
                         ("Press", [{"reps": 7, "weightKg": 20}, {"reps": 10, "weightKg": 100, "type": "warmup"},
                                    {"reps": 0, "weightKg": 90}, {"reps": 5, "weightKg": "heavy"}]),
                         ("Barra assistida", [{"reps": 5, "weightKg": 40}]))
        text = self.data()
        self.assertIn("<tr><td>Dec 14</td><td>340</td><td>3</td></tr>", self.section(text, "Sets per week"))
        strength = self.section(text, "Estimated 1RM")
        self.assertIn("latest: 24.7 kg", strength)  # 20 × (1 + 7/30)
        self.assertNotIn("assistida", strength)

    def test_calendar(self):
        for day, proof in [("2026-12-10", 1), ("2026-12-14", 1), ("2026-12-15", 0), ("2026-12-16", 0)]:
            self.put_day(day, proof)
        calendar = self.section(self.data(), "Last 12 weeks")
        for said in ("Dec 9, before the first record", "Dec 10, done", "Dec 13, rest, penalty day", "Dec 15, missed", "Dec 16, missed",
                     "Dec 17, rest, penalty day, today", "Dec 18, planned"):
            self.assertIn(f'aria-label="{said}"', calendar)
        self.assertEqual(calendar.count("<tr>"), 13)

    def test_calendar_judges_each_week_with_its_own_rules(self):
        for day, proof in [("2026-12-07", 1), ("2026-12-08", 1), ("2026-12-09", 1), ("2026-12-14", 1)]:
            self.put_day(day, proof)
        # From Monday 12-14 only Monday trains, and the vacation of 12-29 is gone: the week before keeps its five days.
        made = {"at": swift("2026-12-10T12:00:00")}
        self.assertEqual(self.put("rules-1.json", json.dumps(self.rule("trainingDays", "2026-12-14", trainingDays=[1]) | made)), 204)
        self.assertEqual(self.put("rules-2.json", json.dumps(self.rule("vacations", "2026-12-14", vacations=[["2026-12-24", "2026-12-26"]]) | made)), 204)
        calendar = self.section(self.data(), "Last 12 weeks")
        for said in ("Dec 11, missed", "Dec 12, missed", "Dec 15, rest", "Dec 16, rest", "Dec 17, rest, today"):
            self.assertIn(f'aria-label="{said}"', calendar)


if __name__ == "__main__":
    unittest.main()
