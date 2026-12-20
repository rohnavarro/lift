"""Set detection and rep counting. Only numpy: this is what gets ported to Swift."""

import json
from dataclasses import dataclass

import numpy as np

ACC, ROT, GRAV = slice(0, 3), slice(3, 6), slice(6, 9)
GROUPS = (ACC, 0.02), (ROT, 0.1), (GRAV, 0.03)  # below these levels a sensor is mostly noise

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


def without_drift(x, width):
    """Subtracts the average of the `width` rows around each one, or of those that exist near the ends."""
    sums = np.vstack([np.zeros(x.shape[1]), np.cumsum(x, 0)])
    i = np.arange(len(x))
    start, end = np.maximum(0, i - width // 2), np.minimum(len(x), i + width // 2 + 1)
    return x - (sums[end] - sums[start]) / (end - start)[:, None]


def rep_signal(x, rate):
    """(signal, period in samples): the clearest view of the movement, and how long one rep takes.

    Lifting and lowering can look alike to one sensor, which would count a rep twice. A rep is over when
    every sensor repeats at once: halfway through, the rotation has the opposite sign.
    """
    n = len(x)
    low, high = int(MIN_REP_S * rate), min(int(MAX_REP_S * rate), n // 2)
    groups = []
    for group, quietest in GROUPS:
        smooth = lowpass(x[:, group], rate, CUTOFF_HZ)
        smooth = smooth - smooth.mean(0)
        if np.sqrt((smooth**2).sum(1).mean()) >= quietest:
            groups.append(smooth)
    if not groups:
        return None
    # The overlap shrinks with the lag, which rightly favors one rep over two.
    auto = sum(sum(np.correlate(c, c, "full")[n - 1 :] for c in g.T) / (g**2).sum() for g in groups)
    peaks = [i for i in range(low, high) if auto[i - 1] < auto[i] >= auto[i + 1]]
    top = max((auto[i] for i in peaks), default=0)
    if top <= 0:
        return None
    # The first strong peak is one rep; later ones are multiples of it.
    period = next(i for i in peaks if auto[i] >= 0.7 * top)

    def regularity(signal):
        return signal[period:] @ signal[:-period] / (signal @ signal)

    # Raising the arm or slowly tilting it can outweigh the reps, so only what changes within a rep counts here.
    groups = [without_drift(g, period * 3 // 2) for g in groups]
    signals = [g @ np.linalg.svd(g, full_matrices=False)[2][0] for g in groups]
    return max(signals, key=regularity), period


def find_peaks(signal, distance, height):
    """Highest local maxima above `height`, at least `distance` samples apart."""
    found = [i for i in range(1, len(signal) - 1) if signal[i - 1] < signal[i] >= signal[i + 1] and signal[i] > height]
    kept = []
    for i in sorted(found, key=lambda i: -signal[i]):
        if all(abs(i - j) >= distance for j in kept):
            kept.append(i)
    return sorted(kept)


def drop_moves_around_the_set(x, peaks, period):
    """Getting into position and putting the weight down peak too, but with the device held unlike in the other reps."""
    if len(peaks) < 4:
        return peaks  # too few to tell what is typical
    reach = max(1, period // 8)
    postures = np.array([x[max(0, i - reach) : i + reach + 1, GRAV].mean(0) for i in peaks])
    is_rep = np.flatnonzero(np.linalg.norm(postures - np.median(postures, 0), axis=1) <= 0.8)
    return peaks[is_rep[0] : is_rep[-1] + 1] if len(is_rep) else peaks


def oddness(x, rate, peaks, period):
    """How much the half rep before each peak differs from the typical one, relative to the size of the movement."""
    rows = np.array(peaks)[:, None] + np.arange(-(period // 2), 1)
    recorded = rows >= 0
    total, used = np.zeros(len(peaks)), 0
    for group, quietest in GROUPS:
        smooth = lowpass(x[:, group], rate, CUTOFF_HZ)
        if np.sqrt(smooth.var(0).sum()) < quietest:
            continue
        moves = np.where(recorded[:, :, None], smooth[rows.clip(0)], np.nan)
        if group == GRAV:  # how the device is held drifts during a set
            moves -= np.nanmean(moves, 1, keepdims=True)
        typical = np.nanmedian(moves, 0)
        total += np.nanmean(((moves - typical) ** 2).sum(2), 1) / typical.var(0).sum()
        used += 1
    return total / used


def drop_release(x, rate, peaks, period):
    """Letting go of the weight peaks too, about when the next rep would, but nothing before that peak is like a rep."""
    if len(peaks) < 4:
        return peaks
    odd = oddness(x, rate, peaks, period)
    # When every rep is a bit different, being different doesn't make the last one a release.
    limit = max(2.5, 2.5 * np.median(odd))
    end = len(peaks)
    while end > 3 and odd[end - 1] > limit:
        end -= 1
    return peaks[:end]


def count_reps(x, rate):
    """(peak indexes, (start, end)) for the set inside a recording."""
    span = find_set(x, rate)
    if span is None:
        return [], None
    found = rep_signal(x[slice(*span)], rate)
    if found is None:
        return [], span
    signal, period = found
    # The axis sign is arbitrary; use the side with the higher peaks, not counting the odd extreme one.
    if -np.percentile(signal, 2) > np.percentile(signal, 98):
        signal = -signal
    peaks = find_peaks(signal, 0.7 * period, 0.35 * np.percentile(signal, 98))
    peaks = drop_moves_around_the_set(x[slice(*span)], peaks, period)
    peaks = drop_release(x[slice(*span)], rate, peaks, period)
    return [span[0] + i for i in peaks], span
