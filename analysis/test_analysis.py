"""python -m unittest

The signals here are synthetic: they check the code, not the real-world accuracy.
"""

import unittest
from pathlib import Path

import numpy as np

from reps import count_reps, load

GOLDEN = Path(__file__).parent.parent / "Packages/Core/Tests/CoreTests/golden.csv"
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


class AnalysisTest(unittest.TestCase):
    def test_reads_the_file_written_by_the_app(self):
        rec = load(GOLDEN)
        self.assertEqual((rec.info["exercise"], rec.info["reps"]), ("bench_press", 8))
        self.assertAlmostEqual(rec.rate, 100)
        np.testing.assert_allclose(rec.x[0], [0.1, -0.2, 0.3, 1, 2, 3, 0, 0, -1])
        np.testing.assert_allclose(rec.hr, [[0.01, 121]])

    def test_counts_reps(self):
        movements = {"curl": (0.4, 2.0), "press": (0.45, 0.15), "sled": (0.5, 0.0)}
        for name, (range_m, tilt) in movements.items():
            for reps in (3, 5, 8, 12, 15):
                for rep_s in (1.6, 2.5, 3.5):
                    for seed in range(3):
                        with self.subTest(name, reps=reps, rep_s=rep_s, seed=seed):
                            peaks, span = count_reps(synthetic(reps, rep_s, range_m, tilt, seed=seed), RATE)
                            self.assertEqual(len(peaks), reps)
                            self.assertAlmostEqual(span[0] / RATE, 4, delta=1.5)

    def test_rest_is_not_a_set(self):
        self.assertEqual(count_reps(synthetic(0, 2, 0.4, 1), RATE), ([], None))


if __name__ == "__main__":
    unittest.main()
