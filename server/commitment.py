"""Weekly commitment status. Mirrors Core/Commitment.swift; both are tested against
Packages/Core/Tests/CoreTests/fixtures/commitment-cases.json, so change them together.

Days are "yyyy-MM-dd" strings; proofs map day -> int (none 0, leftHome 1, atGym 2, workout 3)."""
from datetime import date, timedelta

WEEKLY_GOAL = 5
MINIMUM_PROOF = 1
VACATIONS = [("2026-12-29", "2027-01-09")]  # both ends included
TRAINING_DAYS = {1, 2, 3, 5, 6}  # Monday is 1; a planned day skipped is a miss


def is_vacation(day):
    return any(a <= day <= b for a, b in VACATIONS)


def is_training_day(day):
    return not is_vacation(day) and date.fromisoformat(day).isoweekday() in TRAINING_DAYS


def add_days(n, day):
    return (date.fromisoformat(day) + timedelta(days=n)).isoformat()


def week(day):
    """Monday to Sunday around `day`."""
    return [add_days(i, add_days(-date.fromisoformat(day).weekday(), day)) for i in range(7)]


def status(today, proofs):
    def counts(day):
        return proofs.get(day, 0) >= MINIMUM_PROOF

    def started(day):
        return bool(proofs) and day >= min(proofs)

    def open_days(day):
        return [d for d in week(day) if not is_vacation(d)]

    def goal(day):
        return -(-WEEKLY_GOAL * len(open_days(day)) // 7)

    def done(day):
        return sum(1 for d in open_days(day) if d <= day and counts(d))

    def lost(day):
        """As of the end of `day`, the days left in its week cannot reach the goal."""
        return goal(day) - done(day) > sum(1 for d in open_days(day) if d > day)

    yesterday, before = add_days(-1, today), add_days(-2, today)
    missed = started(yesterday) and is_training_day(yesterday) and not counts(yesterday)
    left = sum(1 for d in open_days(today) if d >= today)
    vacation = is_vacation(today)
    done_today = counts(today)
    penalty = []
    if started(before) and is_training_day(before) and not counts(before) and not is_vacation(yesterday) and not counts(yesterday):
        penalty.append("twoInARow")
    if started(yesterday) and lost(yesterday) and not (week(before) == week(yesterday) and lost(before)):
        penalty.append("weekLost")
    return {
        "done": done(today), "goal": goal(today), "isVacation": vacation, "missedYesterday": missed,
        "mustGoToday": not vacation and not done_today and (missed or goal(today) - done(today) >= left),
        "doneToday": done_today, "plannedToday": is_training_day(today), "penalty": [] if vacation else penalty,
    }
