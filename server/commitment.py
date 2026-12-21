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

    open_days = [d for d in week(today) if not is_vacation(d)]
    goal = -(-WEEKLY_GOAL * len(open_days) // 7)
    done = sum(1 for d in open_days if d <= today and counts(d))
    yesterday = add_days(-1, today)
    started = bool(proofs) and yesterday >= min(proofs)
    missed = started and is_training_day(yesterday) and not counts(yesterday)
    left = sum(1 for d in open_days if d >= today)
    vacation = is_vacation(today)
    done_today = counts(today)
    return {
        "done": done, "goal": goal, "isVacation": vacation, "missedYesterday": missed,
        "mustGoToday": not vacation and not done_today and (missed or goal - done >= left),
        "doneToday": done_today, "plannedToday": is_training_day(today),
    }
