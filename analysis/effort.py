"""Whether the reps slowing down tells how many more were left: the go or no-go of docs/app/esforco.md.

python effort.py lift.db

`lift.db` is a copy of the server's database, only read. The sets to judge are the recordings named in its file
effort-notes.json: [{"file": "...csv", "reserve": 0 to failure or 8 for the easy one, "note": "optional"}].
"""

import argparse
import io
import json
import sqlite3
from collections import defaultdict
from contextlib import closing
from pathlib import Path

import numpy as np

import reps as app

NOTES = "effort-notes.json"
PEAK_HEIGHTS = 0.35, 0.15  # what the app counts with, and the lowest that calibration tries
EASY = 8  # reps left in the easy set
FIRST_REP = 5  # `slowdown` needs five
MAX_ERROR, MAX_SHARE_OF_GUESS, MIN_EASY_ANSWER = 1.0, 0.7, 3


def read(database):
    """(sets noted, as (name, reserve, recording); names skipped for being cut short)."""
    if not Path(database).is_file():
        raise ValueError(f"{database}: no such file")
    with closing(sqlite3.connect(f"{Path(database).resolve().as_uri()}?mode=ro", uri=True)) as db:

        def body(name):
            row = db.execute("SELECT body FROM files WHERE name = ?", (name,)).fetchone()
            if not row:
                raise ValueError(f"{name}: not in the database")
            return row[0].decode()

        notes = json.loads(body(NOTES))
        if not isinstance(notes, list) or not all(isinstance(n, dict) and isinstance(n.get("file"), str) for n in notes):
            raise ValueError(f'{NOTES}: not a list of {{"file", "reserve", "note"}}')
        if len({n["file"] for n in notes}) < len(notes):
            raise ValueError(f"{NOTES}: a recording is named twice")
        sets, cut = [], []
        for note in notes:
            name, reserve = note["file"], note.get("reserve")
            text = body(name)
            if "cortou" in str(note.get("note", "")).lower():
                cut.append(name)
                continue
            if type(reserve) is not int or reserve < 0:
                raise ValueError(f"{NOTES}: {name} has no reserve")
            sets.append((name, reserve, app.parse(io.StringIO(text), name)))
    return sets, cut


def measure(name, reserve, rec, peak_height):
    """What the app would have measured in this recording."""
    before, app.PEAK_HEIGHT = app.PEAK_HEIGHT, peak_height
    try:
        found = max(app.count_sets(rec.t, rec.x, rec.rate, **app.BY_PATTERN), key=lambda s: len(s.reps), default=None)
    finally:
        app.PEAK_HEIGHT = before
    ranges = found.ranges if found else None
    return {
        "file": name, "reserve": reserve, "reps": rec.info["reps"],
        "exercise": (rec.info.get("exercise") or rec.info["name"], rec.info["placement"]),
        "counted": len(found.reps) if found else 0, "found": len(ranges or []),
        "kept": app.fitted(ranges, rec.info["reps"]),
    }


def slowdown(s, k):
    """Of the first `k` reps only, as if the set had ended there."""
    return app.slowdown(s["kept"][:k], k) if s["kept"] else None


def examples(sets):
    """(slowdown, reps left, up to 4) at every rep of sets taken to failure."""
    return [(slow, min(s["reps"] - k, 4)) for s in sets for k in range(FIRST_REP, s["reps"] + 1) if (slow := slowdown(s, k))]


def fit(data):
    """reps left = a + b * slowdown with b <= 0, between 0 and 4, on whichever way of the rep fits `data` better."""
    y = np.array([left for _, left in data], float)
    models = []
    for way in (0, 1):
        x = np.array([slow[way] for slow, _ in data])
        spread = ((x - x.mean()) ** 2).sum()
        b = min((x - x.mean()) @ (y - y.mean()) / spread, 0) if spread > 0 else 0

        def predict(slow, a=y.mean() - b * x.mean(), b=b, way=way):
            return float(np.clip(a + b * slow[way], 0, 4))

        models.append((np.mean([abs(predict(slow) - left) for slow, left in data]), way, predict))
    return min(models)[2]


def judge(sets):
    """The three criteria for one exercise, as (name, passed, the numbers)."""
    measured = [s for s in sets if s["kept"]]
    failure = [s for s in measured if s["reserve"] == 0]
    measures = len(measured) >= 3 and 4 * len(measured) >= 3 * len(sets) and len(failure) >= 2
    results = [("mede", measures, f"{len(measured)} de {len(sets)} séries, {len(failure)} de falha")]

    failure = [s for s in failure if examples([s])]
    errors, guesses = [], []
    for out in failure if len(failure) >= 2 else []:  # each set in turn is left out whole
        train = examples([s for s in failure if s is not out])
        model, guess = fit(train), np.median([left for _, left in train])
        for slow, left in examples([out]):
            errors.append(abs(model(slow) - left))
            guesses.append(abs(guess - left))
    if errors:
        error, baseline = np.mean(errors), np.mean(guesses)
        passed = error <= MAX_ERROR and error <= MAX_SHARE_OF_GUESS * baseline
        results.append(("prevê", bool(passed), f"erro médio {error:.2f} rep, chutando a mediana {baseline:.2f}"))
    else:
        results.append(("prevê", False, "faltam 2 séries de falha com queda medida"))

    ends = [slow for s in measured if s["reserve"] >= EASY and (slow := slowdown(s, s["reps"]))]
    if ends and failure:
        model = fit(examples(failure))
        answers = [model(slow) for slow in ends]
        left = ", ".join(f"{a:.1f}" for a in answers)
        results.append(("não inventa", min(answers) >= MIN_EASY_ANSWER, f"na folgada previu {left} de sobra"))
    else:
        results.append(("não inventa", False, "sem série folgada medida e série de falha"))
    return results


def verdict(passed, exercises):
    if passed >= 2:
        return "Vai: começa a T4."
    if exercises < 3:
        return "Ainda sem decisão: ela é sobre 3 exercícios."
    if passed == 1:
        return "Mais 4 séries em cada um que falhou. Se continuar 1, é não."
    return "Não vai: T4 e T5 canceladas; a pergunta sai do app e o campo fica."


def report(sets, peak_height):
    measured = [measure(*s, peak_height) for s in sets]
    print(f"\nPEAK_HEIGHT {peak_height}")
    print(f"{'arquivo':<52}{'sobra':>6}{'reais':>6}{'contadas':>9}{'medidas':>8}{'queda ida':>11}{'volta':>7}")
    groups = defaultdict(list)
    for s in measured:
        groups[s["exercise"]].append(s)
        slow = slowdown(s, s["reps"])
        out, back = (f"{v:.2f}" for v in slow) if slow else ("—", "—")
        print(f"{s['file']:<52}{s['reserve']:>6}{s['reps']:>6}{s['counted']:>9}{s['found']:>8}{out:>11}{back:>7}")
    passed = 0
    for (exercise, placement), group in sorted(groups.items()):
        results = judge(group)
        print(f"\n{exercise} ({placement})")
        for name, ok, numbers in results:
            print(f"  {name:<13}{'passa' if ok else 'não passa':<11}{numbers}")
        passed += all(ok for _, ok, _ in results)
    print(f"\n{passed} de {len(groups)} exercícios passam. {verdict(passed, len(groups))}")


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("database", type=Path)
    args = parser.parse_args(arguments)
    try:
        sets, cut = read(args.database)
    except (ValueError, KeyError, sqlite3.Error) as error:
        parser.error(str(error))
    if cut:
        print("Ignoradas (cortou):", ", ".join(cut))
    for peak_height in PEAK_HEIGHTS:
        report(sets, peak_height)


if __name__ == "__main__":
    main()
