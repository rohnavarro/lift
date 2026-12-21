import json
import unittest
from pathlib import Path

from commitment import add_days, status, week

CASES = Path(__file__).resolve().parent.parent / "Packages/Core/Tests/CoreTests/fixtures/commitment-cases.json"


class CommitmentTest(unittest.TestCase):
    def test_shared_cases(self):
        cases = json.loads(CASES.read_text())
        self.assertGreaterEqual(len(cases), 15)
        for c in cases:
            with self.subTest(c["name"]):
                self.assertEqual(status(c["today"], c["proofs"]), c["expect"])

    def test_weeks_start_on_monday(self):
        self.assertEqual(week("2026-12-20"), [f"2026-12-{d}" for d in range(14, 21)])
        self.assertEqual(add_days(1, "2026-12-31"), "2027-01-01")


if __name__ == "__main__":
    unittest.main()
