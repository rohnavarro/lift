"""Writes the synthetic recordings the Swift tests replay (50 Hz, deterministic).

python synthetic.py [folder]

Next to the CSVs goes truth.json: when each rep's movement ended, per set.
Names with "heldout" use seeds that no detector setting was tuned on.
"""

import json
import sys
import uuid
from pathlib import Path

import numpy as np

RATE = 50
MOVES = {"curl": ("biceps_curl", 0.4, 2.0), "press": ("overhead_press", 0.45, 0.15), "sled": ("leg_press", 0.5, 0.0)}
TEMPO = {"fast": 1.6, "slow": 3.5}


def rest(seconds):
    return np.zeros(round(seconds * RATE))


def bump(n):
    return (1 - np.cos(2 * np.pi * np.arange(n) / n)) / 2


def ramp(seconds):
    n = round(seconds * RATE)
    return (1 - np.cos(np.pi * np.arange(n) / n)) / 2


def timeline(spec, rng):
    """(position 0..1 per sample, [[end of each rep in seconds] per set])."""
    parts, truth = [rest(spec.get("lead", 2))], []
    size = lambda: sum(map(len, parts))
    if spec.get("fidget"):
        parts += [0.25 * bump(RATE), rest(4)]
    for number, (reps, rep_s) in enumerate(spec["sets"]):
        if number:
            parts.append(rest(6))
        ends = []
        for _ in range(reps):
            if "phases" in spec:
                up, hold, down = (seconds * rng.uniform(0.85, 1.15) for seconds in spec["phases"])
                parts += [ramp(up), rest(hold) + 1, 1 - ramp(down), rest(0.2)]
            else:
                parts.append(bump(int(RATE * rep_s * rng.uniform(0.85, 1.15))))
            ends.append(size() / RATE)
            parts.append(rest(0.3))
        truth.append(ends)
    parts.append(rest(5))
    return np.concatenate(parts), truth


def motion(position, range_m, tilt, rng, wobble=0):
    """Acceleration, rotation and gravity of a limb moving `range_m` and tilting `tilt` rad.

    `wobble` turns the wrist (rad/s) the same way in the middle of lifting and of lowering.
    """
    x = rng.normal(0, 0.01, (len(position), 9))
    x[:, 2] += np.gradient(np.gradient(position * range_m)) * RATE**2 / 9.81
    angle = position * tilt
    x[:, 3] += np.gradient(angle) * RATE
    x[:, 4] += wobble * np.sin(np.pi * position)
    x[:, 7] += np.sin(angle)
    x[:, 8] -= np.cos(angle)
    return x


def number(v):
    return format(round(float(v), 3), "g")


def write(path, spec, name):
    rng = np.random.default_rng(spec["seed"])
    exercise, range_m, tilt = MOVES[spec["move"]]
    position, truth = timeline(spec, rng)
    x = motion(position, range_m, tilt, rng, spec.get("wobble", 0))
    t = np.arange(len(x)) / RATE
    if spec.get("jitter"):
        t = t + rng.uniform(-0.3, 0.3, len(t)) / RATE
        keep = np.ones(len(t), bool)
        keep[len(t) // 2 : len(t) // 2 + 8] = False  # a 0.16 s gap
        t, x = t[keep], x[keep]
    info = {
        "device": "synthetic", "exercise": exercise, "id": str(uuid.uuid5(uuid.NAMESPACE_URL, name)).upper(),
        "placement": "wrist", "reps": sum(len(ends) for ends in truth), "schema": 1,
        "startedAt": "2026-01-01T00:00:00Z", "wrist": "left",
    }
    lines = ["# " + json.dumps(info, sort_keys=True, separators=(",", ":")), "t,ax,ay,az,rx,ry,rz,gx,gy,gz,qw,qx,qy,qz,hr"]
    for i, (ti, row) in enumerate(zip(t, x)):
        hr = str(100 + i // (5 * RATE)) if i % (5 * RATE) == 0 else ""
        lines.append(",".join([f"{ti:.4f}", *map(number, row), "1", "0", "0", "0", hr]))
    path.write_text("\n".join(lines) + "\n")
    return {"sets": [{"reps": len(ends), "ends": ends} for ends in truth]}


def specs():
    out = {}
    for move in MOVES:
        out[f"synthetic-{move}-fast"] = {"move": move, "sets": [(6, TEMPO["fast"])], "seed": 1}
        out[f"synthetic-{move}-slow"] = {"move": move, "sets": [(4, TEMPO["slow"])], "seed": 2}
        for seed, fast, slow in ((101, 5, 4), (102, 7, 5)):
            out[f"synthetic-heldout-{move}-fast-s{seed}"] = {"move": move, "sets": [(fast, TEMPO["fast"])], "seed": seed}
            out[f"synthetic-heldout-{move}-slow-s{seed}"] = {"move": move, "sets": [(slow, TEMPO["slow"])], "seed": seed}
    out["synthetic-rest"] = {"move": "curl", "sets": [], "seed": 3, "lead": 12}
    out["synthetic-two-sets"] = {"move": "press", "sets": [(4, 2.5), (4, 2.5)], "seed": 4}
    out["synthetic-jitter"] = {"move": "press", "sets": [(5, 2.5)], "seed": 5, "jitter": True}
    out["synthetic-fidget"] = {"move": "curl", "sets": [(5, 2.5)], "seed": 6, "fidget": True}
    # The wrist wobbles twice per rep, which used to count every rep twice.
    for seed in (7, 8, 9):
        out[f"synthetic-wobble-s{seed}"] = {
            "move": "sled", "sets": [(6, None)], "phases": (1.2, 0.5, 1.2), "wobble": 0.2, "seed": seed}
    return out


if __name__ == "__main__":
    folder = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).parent.parent / "Packages/Core/Tests/CoreTests/fixtures")
    folder.mkdir(parents=True, exist_ok=True)
    truth = {name: write(folder / f"{name}.csv", spec, name) for name, spec in specs().items()}
    (folder / "truth.json").write_text(json.dumps(truth, indent=1, sort_keys=True) + "\n")
