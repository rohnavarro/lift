"""Accuracy per exercise against the labels.

python report.py recordings/ [--plot out/]
"""

import argparse
from collections import defaultdict
from pathlib import Path

import numpy as np

from reps import ACC, GRAV, ROT, count_reps, load


def plot(rec, peaks, span, path):
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    fig, axes = plt.subplots(4, 1, sharex=True, figsize=(12, 9), layout="constrained")
    for ax, (name, group) in zip(axes, {"acceleration (g)": ACC, "rotation (rad/s)": ROT, "gravity (g)": GRAV}.items()):
        for column, axis in zip(rec.x[:, group].T, "xyz"):
            ax.plot(rec.t, column, lw=0.8, label=axis)
        for i in peaks:
            ax.axvline(rec.t[i], color="black", lw=0.6, ls=":")
        if span:
            ax.axvspan(rec.t[span[0]], rec.t[span[1] - 1], color="green", alpha=0.08)
        ax.set_ylabel(name)
        ax.legend(loc="upper right")
    axes[3].plot(*rec.hr.T, "o-")
    axes[3].set(ylabel="heart rate (bpm)", xlabel="seconds")
    info = rec.info
    fig.suptitle(f"{info.get('exercise') or info['name']} ({info['placement']}): {len(peaks)} counted, {info['reps']} real")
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
        peaks, span = count_reps(rec.x, rec.rate)
        errors[rec.info.get("exercise") or rec.info["name"], rec.info["placement"]].append(len(peaks) - rec.info["reps"])
        print(f"{file.name:<58}{rec.rate:>5.0f}{rec.info['reps']:>6}{len(peaks):>7}")
        if args.plot:
            plot(rec, peaks, span, args.plot / f"{file.stem}.png")

    print(f"\n{'exercise':<20}{'placement':<16}{'sets':>5}{'exact':>8}{'±1 rep':>8}{'mean error':>12}")
    for (exercise, placement), values in sorted(errors.items()):
        e = np.abs(values)
        print(f"{exercise:<20}{placement:<16}{len(e):>5}{(e == 0).mean():>8.0%}{(e <= 1).mean():>8.0%}{e.mean():>12.2f}")


if __name__ == "__main__":
    main()
