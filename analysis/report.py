"""Accuracy per exercise against the labels.

python report.py recordings/ [--plot out/]
"""

import argparse
from collections import defaultdict
from pathlib import Path

import numpy as np

from reps import ACC, BY_PATTERN, GRAV, ROT, count_sets, load


def plot(rec, found, path):
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    fig, axes = plt.subplots(4, 1, sharex=True, figsize=(12, 9), layout="constrained")
    for ax, (name, group) in zip(axes, {"acceleration (g)": ACC, "rotation (rad/s)": ROT, "gravity (g)": GRAV}.items()):
        for column, axis in zip(rec.x[:, group].T, "xyz"):
            ax.plot(rec.t, column, lw=0.8, label=axis)
        if found:
            for t in found.reps:
                ax.axvline(t, color="black", lw=0.6, ls=":")
            ax.axvspan(found.start, found.end, color="green", alpha=0.08)
        ax.set_ylabel(name)
        ax.legend(loc="upper right")
    axes[3].plot(*rec.hr.T, "o-")
    axes[3].set(ylabel="heart rate (bpm)", xlabel="seconds")
    info = rec.info
    fig.suptitle(f"{info.get('exercise') or info['name']} ({info['placement']}): {len(found.reps) if found else 0} counted, {info['reps']} real")
    fig.savefig(path, dpi=110)
    plt.close(fig)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--plot", type=Path, metavar="DIR", help="save one chart per recording")
    args = parser.parse_args()
    files = sorted(args.folder.glob("*.csv"))
    if not files:
        parser.error(f"no CSV files in {args.folder}")
    if args.plot:
        args.plot.mkdir(parents=True, exist_ok=True)

    errors = defaultdict(list)
    print(f"{'file':<58}{'Hz':>5}{'real':>6}{'count':>7}")
    for file in files:
        try:
            rec = load(file)
        except (ValueError, KeyError) as error:
            print(f"{file.name}: skipped ({error})")
            continue
        # Like the app while recording: a short set before the real one is most likely getting into position.
        found = max(count_sets(rec.t, rec.x, rec.rate, **BY_PATTERN), key=lambda s: len(s.reps), default=None)
        count = len(found.reps) if found else 0
        errors[rec.info.get("exercise") or rec.info["name"], rec.info["placement"]].append(count - rec.info["reps"])
        print(f"{file.name:<58}{rec.rate:>5.0f}{rec.info['reps']:>6}{count:>7}")
        if args.plot:
            plot(rec, found, args.plot / f"{file.stem}.png")

    print(f"\n{'exercise':<20}{'placement':<16}{'sets':>5}{'exact':>8}{'±1 rep':>8}{'mean error':>12}")
    for (exercise, placement), values in sorted(errors.items()):
        e = np.abs(values)
        print(f"{exercise:<20}{placement:<16}{len(e):>5}{(e == 0).mean():>8.0%}{(e <= 1).mean():>8.0%}{e.mean():>12.2f}")


if __name__ == "__main__":
    main()
