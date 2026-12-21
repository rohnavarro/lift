import json
import unittest
from pathlib import Path

from commitment import Rules, add_days, is_training_day, is_vacation, status, week

CASES = Path(__file__).resolve().parent.parent / "Packages/Core/Tests/CoreTests/fixtures/commitment-cases.json"


class CommitmentTest(unittest.TestCase):
    def test_shared_cases(self):
        cases = json.loads(CASES.read_text())
        self.assertGreaterEqual(len(cases), 37)
        for c in cases:
            with self.subTest(c["name"]):
                self.assertEqual(status(c["today"], c["proofs"], Rules(c.get("rules", []))), c["expect"])

    def test_without_changes_the_starting_rules_hold(self):
        rules = Rules()
        self.assertEqual(rules.weekly_goal("2026-12-21"), 5)
        self.assertTrue(is_vacation("2026-12-29", rules) and is_vacation("2027-01-09", rules))
        self.assertFalse(is_vacation("2026-12-28", rules) or is_vacation("2027-01-10", rules))
        self.assertTrue(is_training_day("2026-12-21", rules) and not is_training_day("2026-12-24", rules))

    def test_a_change_reaches_only_from_its_day(self):
        rules = Rules([{"kind": "trainingDays", "day": "2026-12-28", "trainingDays": [4]},
                       {"kind": "vacations", "day": "2026-12-22", "vacations": []}])
        self.assertEqual(rules.weekly_goal("2026-12-27"), 5)
        self.assertEqual((rules.weekly_goal("2026-12-28"), rules.training_days("2027-02-01")), (1, {4}))
        self.assertTrue(is_vacation("2026-12-30", Rules()) and not is_vacation("2026-12-30", rules))
        self.assertTrue(is_vacation("2026-12-30", Rules([rules.changes[1] | {"day": "2026-12-31"}])))

    def test_weeks_start_on_monday(self):
        self.assertEqual(week("2026-12-20"), [f"2026-12-{d}" for d in range(14, 21)])
        self.assertEqual(add_days(1, "2026-12-31"), "2027-01-01")


if __name__ == "__main__":
    unittest.main()
