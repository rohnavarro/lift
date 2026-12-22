"""Weekly commitment status. Mirrors Core/Commitment.swift; both are tested against
Packages/Core/Tests/CoreTests/fixtures/commitment-cases.json, so change them together.

Days are "yyyy-MM-dd" strings; proofs map day -> int (none 0, leftHome 1, atGym 2, workout 3)."""
from datetime import date, timedelta

MINIMUM_PROOF = 1
# What rules every day before the user's first change; Core's CommitmentRules.startingTrainingDays and startingVacations.
STARTING_TRAINING_DAYS = [1, 2, 3, 5, 6]  # Monday is 1; a planned day skipped is a miss; the weekly goal is how many
STARTING_VACATIONS = [("2026-12-29", "2027-01-09")]  # both ends included

# Core's CommitmentRules.testUntil: through this day nothing locks, the penalties are only announced.
TEST_UNTIL = "2027-01-10"


class Rules:
    """The training days and vacations in force on each day. `changes` are the files the app sends (`rules-<ms>.json`),
    oldest first: {"kind": "trainingDays" | "vacations", "day": the day it counts from, "trainingDays": [...] | "vacations": [[from, to], ...]}.
    A day is judged with the last change counting from it or earlier, so a change never reaches a day before its own."""

    def __init__(self, changes=()):
        self.changes = list(changes)

    def latest(self, kind, day):
        best = None
        for change in self.changes:
            if change["kind"] == kind and change["day"] <= day and (best is None or change["day"] >= best["day"]):
                best = change
        return best

    def training_days(self, day):
        change = self.latest("trainingDays", day)
        return set(change["trainingDays"] if change else STARTING_TRAINING_DAYS)

    def weekly_goal(self, day):
        return len(self.training_days(day))

    def vacations(self, day):
        change = self.latest("vacations", day)
        return [tuple(v) for v in change["vacations"]] if change else STARTING_VACATIONS


def is_vacation(day, rules):
    return any(a <= day <= b for a, b in rules.vacations(day))


def is_training_day(day, rules):
    return not is_vacation(day, rules) and date.fromisoformat(day).isoweekday() in rules.training_days(day)


def add_days(n, day):
    return (date.fromisoformat(day) + timedelta(days=n)).isoformat()


def week(day):
    """Monday to Sunday around `day`."""
    return [add_days(i, add_days(-date.fromisoformat(day).weekday(), day)) for i in range(7)]


def status(today, proofs, rules):
    def counts(day):
        return proofs.get(day, 0) >= MINIMUM_PROOF

    def started(day):
        return bool(proofs) and day >= min(proofs)

    def open_days(day):
        return [d for d in week(day) if not is_vacation(d, rules)]

    def goal(day):
        return -(-rules.weekly_goal(week(day)[0]) * len(open_days(day)) // 7)

    def done(day):
        return sum(1 for d in open_days(day) if d <= day and counts(d))

    def lost(day):
        """As of the end of `day`, the days left in its week cannot reach the goal."""
        return goal(day) - done(day) > sum(1 for d in open_days(day) if d > day)

    yesterday, before = add_days(-1, today), add_days(-2, today)
    missed = started(yesterday) and is_training_day(yesterday, rules) and not counts(yesterday)
    left = sum(1 for d in open_days(today) if d >= today)
    vacation = is_vacation(today, rules)
    done_today = counts(today)
    penalty = []
    if started(before) and is_training_day(before, rules) and not counts(before) and not is_vacation(yesterday, rules) and not counts(yesterday):
        penalty.append("twoInARow")
    if started(yesterday) and lost(yesterday) and not (week(before) == week(yesterday) and lost(before)):
        penalty.append("weekLost")
    return {
        "done": done(today), "goal": goal(today), "isVacation": vacation, "missedYesterday": missed,
        "mustGoToday": not vacation and not done_today and (missed or goal(today) - done(today) >= left),
        "doneToday": done_today, "plannedToday": is_training_day(today, rules), "penalty": [] if vacation or before <= TEST_UNTIL < today else penalty,
    }
