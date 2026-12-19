"""Set detection and rep counting. Only numpy: this is what gets ported to Swift."""

import json
from dataclasses import dataclass

import numpy as np

ACC, ROT, GRAV = slice(0, 3), slice(3, 6), slice(6, 9)

# First guesses, tuned on synthetic data only. Recalibrate with real recordings.
CUTOFF_HZ = 1.2  # reps are slower than this
ENTER, EXIT = 0.045, 0.03  # activity level that starts / ends a set
MAX_PAUSE_S = 3.0  # a longer pause ends the set
MIN_SET_S = 3.0
MIN_REP_S, MAX_REP_S = 1.0, 8.0


@dataclass
class Recording:
    info: dict
    rate: float  # measured, not requested
    t: np.ndarray
    x: np.ndarray  # acc, rot, gravity (9 columns), evenly resampled
    hr: np.ndarray  # rows of (t, bpm)


def load(path):
    with open(path) as f:
        info = json.loads(f.readline().removeprefix("# "))
        columns = f.readline().strip().split(",")
        raw = np.genfromtxt(f, delimiter=",", ndmin=2)
    if info["schema"] != 1 or columns[0] != "t" or columns[-1] != "hr":
        raise ValueError(f"{path}: unknown format")
    if len(raw) < 2:
        raise ValueError(f"{path}: not enough samples")
    t = raw[:, 0]
    rate = 1 / np.median(np.diff(t))
    grid = np.arange(t[0], t[-1], 1 / rate)
    x = np.column_stack([np.interp(grid, t, raw[:, i]) for i in range(1, 10)])
    return Recording(info, rate, grid, x, raw[~np.isnan(raw[:, -1])][:, [0, -1]])


def lowpass(x, rate, cutoff):
    """Second-order Butterworth, causal, one column per signal."""
    k = np.tan(np.pi * cutoff / rate)
    norm = 1 / (1 + np.sqrt(2) * k + k * k)
    b = k * k * norm
    a1, a2 = 2 * (k * k - 1) * norm, (1 - np.sqrt(2) * k + k * k) * norm
    y = np.empty_like(x)
    x1 = x2 = y1 = y2 = x[0]  # start settled, no step transient
    for i, x0 in enumerate(x):
        y[i] = b * (x0 + 2 * x1 + x2) - a1 * y1 - a2 * y2
        x1, x2, y1, y2 = x0, x1, y[i], y1
    return y


def activity(x, rate):
    """One-second RMS of movement, mixing g and rad/s."""
    power = (x[:, ACC] ** 2).sum(1) + (0.1**2) * (x[:, ROT] ** 2).sum(1)
    n = max(1, round(rate))
    return np.sqrt(np.convolve(power, np.ones(n) / n, mode="same"))


def find_set(x, rate):
    """(start, end) sample indexes of the longest active stretch, or None."""
    level = activity(x, rate)
    best, start, last = None, None, 0
    for i, value in enumerate(np.append(level, np.zeros(int(MAX_PAUSE_S * rate) + 2))):
        if start is None:
            if value > ENTER:
                start = last = i
        elif value > EXIT:
            last = i
        elif i - last > MAX_PAUSE_S * rate:
            if best is None or last - start > best[1] - best[0]:
                best = (start, last)
            start = None
    return best if best and best[1] - best[0] >= MIN_SET_S * rate else None


def rep_signal(x, rate):
    """(signal, period in samples): the most periodic view of the movement."""
    candidates = []
    for group in (ACC, ROT, GRAV):
        smooth = lowpass(x[:, group], rate, CUTOFF_HZ)
        smooth = smooth - smooth.mean(0)
        _, _, axes = np.linalg.svd(smooth, full_matrices=False)
        signal = smooth @ axes[0]
        energy = signal @ signal
        if energy < 1e-9:
            continue
        n = len(signal)
        # The overlap shrinks with the lag, which rightly favors one rep over two.
        auto = np.correlate(signal, signal, "full")[n - 1 :] / energy
        low, high = int(MIN_REP_S * rate), min(int(MAX_REP_S * rate), n // 2)
        peaks = [i for i in range(low, high) if auto[i - 1] < auto[i] >= auto[i + 1]]
        if not peaks:
            continue
        top = max(auto[i] for i in peaks)
        # The first strong peak is one rep; later ones are multiples of it.
        period = next(i for i in peaks if auto[i] >= 0.8 * top)
        candidates.append((auto[period], signal, period))
    if not candidates:
        return None
    _, signal, period = max(candidates, key=lambda c: c[0])
    return signal, period


def find_peaks(signal, distance, height):
    """Highest local maxima above `height`, at least `distance` samples apart."""
    found = [i for i in range(1, len(signal) - 1) if signal[i - 1] < signal[i] >= signal[i + 1] and signal[i] > height]
    kept = []
    for i in sorted(found, key=lambda i: -signal[i]):
        if all(abs(i - j) >= distance for j in kept):
            kept.append(i)
    return sorted(kept)


def count_reps(x, rate):
    """(peak indexes, (start, end)) for the set inside a recording."""
    span = find_set(x, rate)
    if span is None:
        return [], None
    found = rep_signal(x[slice(*span)], rate)
    if found is None:
        return [], span
    signal, period = found
    # The axis sign is arbitrary; use the side with the sharper, higher peaks.
    if -signal.min() > signal.max():
        signal = -signal
    peaks = find_peaks(signal, 0.6 * period, 0.35 * np.percentile(signal, 98))
    return [span[0] + i for i in peaks], span
