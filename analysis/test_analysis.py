"""python -m unittest

The signals here are synthetic: they check the code, not the real-world accuracy.
"""

import json
import unittest
from pathlib import Path
from unittest import mock

import numpy as np

import reps as app
from reps import BY_PATTERN, count_sets, load

TESTS = Path(__file__).parent.parent / "Packages/Core/Tests/CoreTests"
GOLDEN = TESTS / "golden.csv"
RATE = 100


def synthetic(reps, rep_s, range_m, tilt_rad, rest_s=4, seed=0):
    """Rest, `reps` up-and-down cycles with uneven tempo and a pause between them, rest."""
    rng = np.random.default_rng(seed)
    cycles = []
    for _ in range(reps):
        n = int(RATE * rep_s * rng.uniform(0.85, 1.15))
        cycles += [(1 - np.cos(2 * np.pi * np.arange(n) / n)) / 2, np.zeros(int(RATE * 0.3))]
    rest = np.zeros(rest_s * RATE)
    position = np.concatenate([rest, *cycles, rest])
    x = rng.normal(0, 0.01, (len(position), 9))
    x[:, 2] += np.gradient(np.gradient(position * range_m)) * RATE**2 / 9.81
    angle = position * tilt_rad
    x[:, 3] += np.gradient(angle) * RATE
    x[:, 7] += np.sin(angle)
    x[:, 8] -= np.cos(angle)
    return x


def count(x, rate=RATE, **parameters):
    return count_sets(np.arange(len(x)) / rate, x, rate, **parameters)


def press(tops, bottoms, ups=None, waits={}):
    """Presses of 50 cm with a sensor bias and noise, as in RepRangeTests.swift."""
    height, at = [0.0] * 150, 0.0
    for rep, (top, bottom) in enumerate(zip(tops, bottoms)):
        height += [at] * waits.get(rep, 0)
        for target, length in ((top, ups[rep] if ups else 150), (bottom, 150)):
            height += [at + (target - at) * (1 - np.cos(np.pi * i / length)) / 2 for i in range(length)]
            height += [target] * 20
            at = target
    height += [at] * 400
    height = np.array(height, float)
    for _ in range(3):  # rounded corners: no arm stops at once
        height = np.array([height[max(i - 5, 0) : i + 6].mean() for i in range(len(height))])
    lift = 0.5 * np.diff(height, 2) * 1e4 / 9.81
    t = np.arange(1, len(height) - 1) / RATE
    noise = 0.02 * np.sin(t * 17) + 0.01 * np.sin(t * 31)
    x = np.zeros((len(t), 9))
    x[:, 0], x[:, 1], x[:, 3], x[:, 6] = -lift + 0.004 + noise, noise, 0.5 * lift, -1
    return x


def after(seconds, start, x):
    """`start(t)` gives ax and rx for the first `seconds`, lying like the presses that follow."""
    head = np.zeros((int(seconds * RATE), 9))
    head[:, 6] = -1
    head[:, 0], head[:, 3] = start(np.arange(len(head)) / RATE)
    return np.vstack([head, x])


class AnalysisTest(unittest.TestCase):
    def test_reads_the_file_written_by_the_app(self):
        rec = load(GOLDEN)
        self.assertEqual((rec.info["exercise"], rec.info["reps"]), ("bench_press", 8))
        self.assertAlmostEqual(rec.rate, 100)
        np.testing.assert_allclose(rec.x[0], [0.1, -0.2, 0.3, 1, 2, 3, 0, 0, -1, 1, 0, 0, 0])
        np.testing.assert_allclose(rec.hr, [[0.01, 121]])

    def test_counts_reps(self):
        movements = {"curl": (0.4, 2.0), "press": (0.45, 0.15), "sled": (0.5, 0.0)}
        for name, (range_m, tilt) in movements.items():
            for reps in (3, 5, 8, 12, 15):
                for rep_s in (1.6, 2.5, 3.5):
                    for seed in range(3):
                        with self.subTest(name, reps=reps, rep_s=rep_s, seed=seed):
                            (found,) = count(synthetic(reps, rep_s, range_m, tilt, seed=seed))
                            self.assertEqual(len(found.reps), reps)
                            self.assertAlmostEqual(found.start, 4, delta=1.5)

    def test_rest_is_not_a_set(self):
        self.assertEqual(count(synthetic(0, 2, 0.4, 1)), [])


class SwiftParityTest(unittest.TestCase):
    """The same recordings and movements as the Swift tests, with the counts they expect."""

    def test_fixtures(self):
        truth = json.loads((TESTS / "fixtures/truth.json").read_text())
        self.assertGreaterEqual(len(truth), 20)
        for name, want in truth.items():
            with self.subTest(name):
                rec = load(TESTS / f"fixtures/{name}.csv")
                sets = count_sets(rec.t, rec.x, rec.rate)
                self.assertEqual(len(sets), len(want["sets"]))
                for found, real in zip(sets, want["sets"]):
                    # As in DetectorTests.swift: the first or last rep of the wobble recordings can be off.
                    self.assertAlmostEqual(len(found.reps), real["reps"], delta=1 if "wobble" in name else 0)

    def test_the_ends_of_a_set(self):
        def pickup(turn):
            return lambda t: (0.5 * np.sin(np.pi * t), turn * np.sin(np.pi * t))

        def grab(t):
            grabbing = t < 1.5
            swing = np.where(grabbing, 0.1 * np.sin(2 * np.pi * t / 1.5), 0.04 * np.sin(6 * np.pi * t))
            return swing, np.where(grabbing, 2 * swing, 0)

        eight = press([1] * 8, [0] * 8)
        cases = {
            "weak pickup": (after(2, pickup(3), eight), 8),
            "strong pickup": (after(2, pickup(8), eight), 8),
            "grabbed earlier": (after(6.5, grab, eight), 9),  # one too many, as in the app
            "setup and half rep": (press([0.3] + [1] * 10 + [0.5], [0] * 11 + [0.4]), 10),
        }
        for name, (x, reps) in cases.items():
            with self.subTest(name):
                self.assertEqual([len(s.reps) for s in count(x, **BY_PATTERN)], [reps])

    def test_slowdown(self):
        """The same numbers as `measuresHowMuchTheLastRepsSlowedDown` in RepRangeTests.swift."""

        def slowdown(ups, waits={}):
            # The ranges as the app keeps them: of the finished set's rows, for the peaks before the cleaning.
            with mock.patch.object(app, "clean_ends", wraps=app.clean_ends) as spy:
                count(press([1] * len(ups), [0] * len(ups), ups, waits))
            peaks, period, world, rate = spy.call_args.args
            return app.slowdown(app.rep_ranges(world, rate, period, len(peaks)), len(ups))

        slower = [150] * 8 + [300] * 2  # the last two ways up take twice as long
        steady, tired, paused = slowdown([150] * 10), slowdown(slower), slowdown(slower, {9: 200})
        self.assertTrue(np.all(np.abs(steady) < 0.1), steady)
        self.assertTrue(0.4 < tired[0] < 0.6, tired)
        np.testing.assert_allclose(paused, tired, atol=0.1)
        np.testing.assert_allclose(steady, (-0.040, 0.034), atol=0.02)
        np.testing.assert_allclose(tired, (0.504, 0.042), atol=0.02)
        np.testing.assert_allclose(paused, (0.528, 0.084), atol=0.02)
        self.assertIsNone(slowdown([150] * 4))
        self.assertIsNone(app.slowdown([(0, 40, 40, 50, 50)] * 5, 6))

    def test_set_ends_when_the_pattern_breaks(self):
        t = np.arange(4000) / RATE
        is_rep = (t < 22.5) & ~((t >= 12.5) & (t < 15))
        phase = 2 * np.pi * t / 2.5
        angle = np.where(is_rep, 1 - np.cos(phase), 0)
        fidget = np.where(is_rep, 0, 0.12 * np.sin(2 * np.pi * t / 0.7) * (1 + np.sin(t * 1.7)))
        x = np.zeros((len(t), 9))
        x[:, 0], x[:, 3] = fidget, np.where(is_rep, np.sin(phase) * 2 * np.pi / 2.5, 0)
        x[:, 4], x[:, 7], x[:, 8] = 4 * fidget, np.sin(angle), -np.cos(angle)
        first = count(x, **BY_PATTERN)[0]
        self.assertTrue(22.5 < first.ended_at < 32, first.ended_at)
        self.assertAlmostEqual(len(first.reps), 8, delta=1)

    def test_set_ends_soon_after_the_arm_comes_down(self):
        t = np.arange(5500) / RATE
        rep, end = 3.8, 38.0
        pressing = t < end
        phase = 2 * np.pi * t / rep
        down = np.clip(t - end, 0, 1)
        angle = 0.15 * (1 - np.cos(np.where(pressing, phase, 0))) + 1.4 * down
        fidget = np.where(pressing, 0, 0.08 * np.sin(2 * np.pi * t / 0.9))
        x = np.zeros((len(t), 9))
        x[:, 0] = np.where(pressing, 0.15 * np.cos(phase), fidget)
        x[:, 3] = np.where(pressing, 0.15 * np.sin(phase) * 2 * np.pi / rep, np.where(down < 1, 1.4, 0))
        x[:, 4], x[:, 6], x[:, 8] = 2 * fidget, np.sin(angle), -np.cos(angle)
        first = count(x, **BY_PATTERN)[0]
        self.assertTrue(end < first.ended_at < end + 4, first.ended_at)
        self.assertAlmostEqual(len(first.reps), 10, delta=1)


if __name__ == "__main__":
    unittest.main()
