"""The speeds and recordings here are invented: they check the code, not the real-world accuracy."""

import contextlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path

import numpy as np

import effort
from test_analysis import TESTS, press

sys.path.append(str(Path(__file__).parent.parent / "server"))
import lift_server  # noqa: E402


def invented(reps, reserve, drop, seed, noise=0.02):
    """A measured set whose last reps before failure slow down by up to `drop`."""
    rng = np.random.default_rng(seed)
    left = np.arange(reps)[::-1] + reserve  # after each rep
    speeds = 50 * (1 - drop * np.clip((5 - left) / 5, 0, 1)) * (1 + noise * rng.standard_normal((2, reps)))
    kept = [(0, 45, 45, out, back) for out, back in speeds.T]
    return {"file": f"{seed}", "reserve": reserve, "reps": reps, "kept": kept}


def exercise(drop, noise=0.02, easy_drop=None, seed=0):
    easy = invented(11, 8, drop, seed, noise)
    if easy_drop:  # slows down as if at failure
        easy["kept"] = invented(11, 0, easy_drop, seed, noise)["kept"]
    return [easy] + [invented(reps, 0, drop, seed + i, noise) for i, reps in enumerate((8, 11, 14), 1)]


def passed(sets):
    return {name: ok for name, ok, _ in effort.judge(sets)}


class Criteria(unittest.TestCase):
    def test_slowing_down_near_failure_passes(self):
        self.assertEqual(passed(exercise(0.55)), {"mede": True, "prevê": True, "não inventa": True})

    def test_flat_speeds_with_noise_do_not(self):
        for seed in range(0, 50, 10):
            self.assertFalse(passed(exercise(0, 0.08, seed=seed))["prevê"])

    def test_an_easy_set_that_slows_down_too_fails_the_third(self):
        results = passed(exercise(0.55, easy_drop=0.55))
        self.assertEqual(results, {"mede": True, "prevê": True, "não inventa": False})

    def test_a_recording_without_a_measure_counts_against_the_first(self):
        sets = exercise(0.55)
        sets[1]["kept"] = None
        self.assertTrue(passed(sets)["mede"])
        sets[2]["kept"] = None
        self.assertFalse(passed(sets)["mede"])

    def test_a_prefix_knows_nothing_of_later_reps(self):
        s = invented(12, 0, 0.55, 1)
        early = effort.slowdown(s, 7)
        s["kept"] = s["kept"][:7] + [(0, 45, 45, 1.0, 1.0)] * 5
        self.assertEqual(effort.slowdown(s, 7), early)


class Database(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "lift.db"

    def fill(self, recordings, notes):
        """A database as the server makes it. The notes skip `describe`, which takes no list by this name."""
        with contextlib.closing(lift_server.connect(self.path)) as db, db:
            for name, body in [*recordings.items(), ("effort-notes.json", json.dumps(notes).encode())]:
                info = lift_server.describe(name, body) if name.endswith(".csv") else body.decode()
                db.execute("INSERT INTO files VALUES (?, '2026-01-01T00:00:00+00:00', NULL, ?, ?)", (name, info, body))

    def run_script(self):
        with contextlib.redirect_stdout(io.StringIO()) as out, contextlib.redirect_stderr(out):
            try:
                effort.main([str(self.path)])
            except SystemExit:
                pass
        return out.getvalue()

    def test_runs_on_the_fixtures_without_changing_the_database(self):
        files = {f.name: f.read_bytes() for f in (TESTS / "fixtures").glob("*.csv")}
        notes = [{"file": name, "reserve": 8 if "slow" in name else 0} for name in files if name != "synthetic-rest.csv"]
        notes[0] = {"file": notes[0]["file"], "note": "Cortou antes do fim"}
        self.fill(files, notes)
        before = self.path.read_bytes()
        out = self.run_script()
        self.assertIn(f"Ignoradas (cortou): {notes[0]['file']}", out)
        self.assertEqual(out.count("exercícios passam"), 2, out)
        self.assertNotIn("synthetic-rest", out)
        self.assertEqual(self.path.read_bytes(), before)

    def test_measures_a_recording(self):
        x = press([1] * 10, [0] * 10, [150] * 8 + [300] * 2)
        head = {"schema": 1, "exercise": "overhead_press", "placement": "wrist", "reps": 10}
        rows = [",".join(map(str, [i / 100, *row, ""])) for i, row in enumerate(x)]
        columns = "t,ax,ay,az,rx,ry,rz,gx,gy,gz,hr"
        self.fill({"a.csv": "\n".join(["# " + json.dumps(head), columns, *rows]).encode()},
                  [{"file": "a.csv", "reserve": 0}])
        s = effort.measure(*effort.read(self.path)[0][0], 0.35)
        self.assertEqual(s["counted"], 10)
        self.assertTrue(0.4 < effort.slowdown(s, 10)[0] < 0.6)

    def test_a_note_naming_a_missing_recording_is_an_error(self):
        self.fill({}, [{"file": "gone.csv", "reserve": 0}])
        self.assertIn("gone.csv: not in the database", self.run_script())


if __name__ == "__main__":
    unittest.main()
