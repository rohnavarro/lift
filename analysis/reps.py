"""Set detection and rep counting, as the app does it. Only numpy.

Mirrors Packages/Core/Sources/Core: SetDetector.swift, the defaults of DetectorParameters.swift and the parts of
RepRange.swift that decide which peaks are reps. It gives the count of each finished set (`ended`), not the live
count, and has no calibration. A change to the counting there must be made here too.
"""

import json
from dataclasses import dataclass

import numpy as np

ACC, ROT, GRAV = slice(0, 3), slice(3, 6), slice(6, 9)
QUAT = slice(9, 13)
GROUPS = (ACC, 0.02), (ROT, 0.1), (GRAV, 0.03)  # below these levels a sensor is mostly noise

# First guesses, tuned on synthetic data only. Recalibrate with real recordings.
CUTOFF_HZ = 1.2  # reps are slower than this
ENTER, EXIT = 0.045, 0.03  # activity level that starts / ends a set
MAX_PAUSE_S = 3.0  # a longer pause ends the set
MIN_SET_S = 3.0
MIN_REP_S, MAX_REP_S = 1.0, 8.0
PEAK_HEIGHT, PEAK_DISTANCE = 0.35, 0.7
# While training the app ends a set when the pattern breaks, and waits longer for a pause (`endingByPattern`).
BY_PATTERN = {"max_pause": 6.0, "max_break": 2.5}

MAX_SET_S = 300.0
MAX_GAP_S = 10.0
LONGEST_SETUP_S = 8
LONGEST_FIRST_PAUSE = 2.0  # in reps
LEFT_POSTURE_S, LEFT_POSTURE_MARGIN = 1.0, 0.15


@dataclass
class Recording:
    info: dict
    rate: float  # measured, not requested
    t: np.ndarray
    x: np.ndarray  # acc, rot, gravity and attitude quaternion (13 columns), as recorded
    hr: np.ndarray  # rows of (t, bpm)


@dataclass
class Set:
    reps: list  # when each one was marked (s)
    start: float
    end: float  # of the data that was counted
    ended_at: float  # when the detector noticed
    ranges: list = None  # `rep_ranges` rows as the app keeps them, before `fitted`


def load(path):
    with open(path) as f:
        return parse(f, path)


def parse(f, path):
    """A recording from an open file; `path` only names it in errors."""
    info = json.loads(f.readline().removeprefix("# "))
    columns = f.readline().strip().split(",")
    raw = np.genfromtxt(f, delimiter=",", ndmin=2)
    if info["schema"] != 1 or columns[0] != "t" or columns[-1] != "hr":
        raise ValueError(f"{path}: unknown format")
    if len(raw) < 2:
        raise ValueError(f"{path}: not enough samples")
    t = raw[:, 0]
    rate = 1 / np.median(np.diff(t))
    return Recording(info, rate, t, raw[:, 1:-1], raw[~np.isnan(raw[:, -1])][:, [0, -1]])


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


def highpass(x, rate, cutoff):
    """Second-order Butterworth."""
    k = np.tan(np.pi * cutoff / rate)
    norm = 1 / (1 + np.sqrt(2) * k + k * k)
    a1, a2 = 2 * (k * k - 1) * norm, (1 - np.sqrt(2) * k + k * k) * norm
    y = np.empty_like(x)
    x1 = x2 = y1 = y2 = 0.0
    for i, x0 in enumerate(x):
        y[i] = norm * (x0 - 2 * x1 + x2) - a1 * y1 - a2 * y2
        x1, x2, y1, y2 = x0, x1, y[i], y1
    return y


def without_drift(x, width):
    """Subtracts the average of the `width` rows around each one, or of those that exist near the ends."""
    sums = np.vstack([np.zeros(x.shape[1]), np.cumsum(x, 0)])
    i = np.arange(len(x))
    start, end = np.maximum(0, i - width // 2), np.minimum(len(x), i + width // 2 + 1)
    return x - (sums[end] - sums[start]) / (end - start)[:, None]


def dominant_axis(columns):
    """Principal axis of three columns, by power iteration on their covariance."""
    cov = columns.T @ columns
    v = np.array([1, 0.5, 0.25])
    for _ in range(100):
        w = cov @ v
        norm = np.linalg.norm(w)
        if norm == 0:
            break
        v = w / norm
    return v


def find_peaks(signal, distance, height):
    """Highest local maxima above `height`, at least `distance` samples apart."""
    found = [i for i in range(1, len(signal) - 1) if signal[i - 1] < signal[i] >= signal[i + 1] and signal[i] > height]
    kept = []
    for i in sorted(found, key=lambda i: -signal[i]):
        if all(abs(i - j) >= distance for j in kept):
            kept.append(i)
    return sorted(kept)


def rep_peaks(x, rate):
    """(peak rows, rows per rep) of the clearest view of the movement in `x`, or None.

    Lifting and lowering can look alike to one sensor, which would count a rep twice. A rep is over when every
    sensor repeats at once: halfway through, the rotation has the opposite sign.
    """
    n = len(x)
    low, high = max(1, int(MIN_REP_S * rate)), min(int(MAX_REP_S * rate), n * 3 // 5)
    if low >= high:
        return None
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
    held = [without_drift(g, period * 3 // 2) for g in groups]
    signal = max((g @ dominant_axis(g) for g in held), key=regularity)
    # The axis sign is arbitrary; use the side with the higher peaks, not counting the odd extreme one.
    if -np.percentile(signal, 2) > np.percentile(signal, 98):
        signal = -signal
    found = find_peaks(signal, PEAK_DISTANCE * period, PEAK_HEIGHT * np.percentile(signal, 98))
    found = drop_moves_around_the_set(x, found, period)
    return drop_release(x, rate, found, period), period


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
        total += np.nanmean(((moves - typical) ** 2).sum(2), 1) / max(typical.var(0).sum(), 1e-9)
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


def rep_ranges(world, rate, period, count):
    """Rows of (turning row, cm out, cm back, peak cm/s out, peak cm/s back), one per rep, or None when the device barely moved from its place.

    See `repRanges` in RepRange.swift. `world` has the acceleration of each row in g, z along gravity.
    """
    n = len(world)
    if count <= 0 or n <= period or period < 4:
        return None
    beat = rate / period  # reps per second
    columns = world * 981
    columns = columns - columns.mean(0)
    # Shaking is faster than the reps, and leaning slower.
    steady = lowpass(highpass(columns, rate, 0.5 * beat), rate, min(2.5 * beat, rate / 4))
    forward = dominant_axis(steady * [1, 1, 0])[:2]
    # Gravity makes up and down the more precise one, so it wins a draw.
    is_level = ((steady[:, :2] @ forward) ** 2).sum() > (steady[:, 2] ** 2).sum()
    line = columns[:, :2] @ forward if is_level else columns[:, 2]

    def without_slow_drift(y):
        return highpass(highpass(y, rate, 0.35 * beat)[::-1], rate, 0.35 * beat)[::-1]

    padding = np.zeros(3 * period)  # the zeros around it let the filter settle
    all_speed = without_slow_drift(np.cumsum(np.concatenate([padding, line, padding])) / rate)
    all_positions = without_slow_drift(np.cumsum(all_speed) / rate)
    inside = slice(len(padding), len(padding) + n)
    speed, position = all_speed[inside], all_positions[inside]
    amplitude = np.percentile(position, 90) - np.percentile(position, 10)

    def quietest(i):
        reach = max(1, period // 20)
        start = max(0, i - reach)
        return start + int(np.argmin(np.abs(speed[start : i + reach + 1])))

    def peak_speed(start, end):
        return np.abs(speed[min(start, end) : max(start, end) + 1]).max()

    def distance(start, end):
        if end - start < 3:
            return 0.0
        v = np.cumsum(line[start : end + 1]) / rate
        return abs((v - v[0] - np.linspace(0, v[-1] - v[0], len(v))).sum() / rate)

    # Each rep goes to a far point and back. Which side is far depends on the exercise: it is the one reached first.
    best = None
    for s in (position, -position):
        far = find_peaks(s, 3 * period / 5, np.percentile(s, 50) + 0.1 * amplitude)
        # Standing still before the first rep is not a turning point.
        far = [i for i in far if s[i] - s[max(0, i - period) : i + 1].min() > 0.3 * amplitude]
        if not far or abs(len(far) - count) > 2 or (best and far[0] >= best[0][0]):
            continue
        best = []
        for k, peak in enumerate(far):
            before = far[k - 1] if k > 0 else max(0, peak - period)
            after = far[k + 1] if k + 1 < len(far) else min(n - 1, peak + period)
            start, end = before + int(np.argmin(s[before : peak + 1])), peak + int(np.argmin(s[peak : after + 1]))
            turn = quietest(peak)
            first, last = quietest(start), quietest(end)
            # The filter takes about 6% off the distance.
            out = (distance(first, turn) + 1.06 * (s[peak] - s[start])) / 2
            back = (distance(turn, last) + 1.06 * (s[peak] - s[end])) / 2
            best.append((peak, out, back, peak_speed(first, turn), peak_speed(turn, last)))
    if best is None or np.median([max(row[1], row[2]) for row in best]) < 15:
        return None
    return best


def whole_reps(ranges):
    """Putting the weight down goes out and barely comes back. None for movements too short to tell."""
    if np.median([row[1] for row in ranges]) < 20:
        return None
    usual = np.median([row[2] for row in ranges])
    count = len(ranges)
    while count > max(0, len(ranges) - 2) and ranges[count - 1][2] < 0.6 * usual:
        count -= 1
    return count


def fitted(ranges, reps):
    """`RepRange.fitted`: `rep_ranges` rows cut down to the real number of reps, or None when too far from it."""
    if ranges is None or reps <= 0 or not 0 <= len(ranges) - reps <= 2:
        return None
    kept = list(ranges)
    while len(kept) > reps:
        kept.pop(0 if min(kept[0][1], kept[0][2] or 0) < min(kept[-1][1], kept[-1][2] or 0) else -1)
    turn, out, back, out_speed, _ = kept[-1]
    backs = [row[2] for row in kept if row[2] is not None]
    if back is not None and len(kept) >= 5 and back < 0.75 * np.percentile(backs, 80):
        kept[-1] = turn, out, None, out_speed, None
    return kept


def slowdown(ranges, reps):
    """(out, back), as `RepRange.slowdown`."""
    kept = fitted(ranges, reps)
    if kept is None:
        return None

    def drop(speeds):
        speeds = [v for v in speeds if v is not None]
        if len(speeds) < 5:
            return None
        start = np.median(speeds[:3])
        return 1 - np.mean(speeds[-2:]) / start if start > 0 else None

    out, back = drop([row[3] for row in kept]), drop([row[4] for row in kept])
    return None if out is None or back is None else (out, back)


def clean_ends(peaks, period, world, rate):
    """(peaks of a whole set without those of getting the weight into place or of stopping, its `rep_ranges`)."""
    # Grabbing the weight, when no rep followed it for the time of two.
    while len(peaks) >= 4 and peaks[1] - peaks[0] > LONGEST_FIRST_PAUSE * period:
        peaks = peaks[1:]
    moves = rep_ranges(world, rate, period, len(peaks))
    if moves is None:
        return peaks, None
    outs = [row[1] for row in moves]
    setup_allowed = True
    whole = whole_reps(moves) if len(peaks) >= 4 else None
    if whole is not None and len(peaks) - whole == 1:
        # A rep's top at either end of the set can peak once more as the set starts or stops: the mark nearer the
        # edge is the extra one. A half rep at the end, short both ways, is the extra one however long the user
        # then stood still, and getting the weight into place can still be left out at the start.
        to_end = len(world) - 1 - peaks[-1]
        half_at_end = whole < len(moves) and outs[-1] < 0.6 * np.median(outs)
        setup_allowed = half_at_end
        if not half_at_end and peaks[0] < to_end:
            peaks = peaks[1:]
        elif to_end >= 0.1 * period:
            peaks = peaks[:-1]
    # The first one is only the weight getting to where the set starts: its way out was far shorter than usual,
    # and it came at another pace than the others. Short movements, like curls, aren't measured well enough to tell.
    if setup_allowed and len(peaks) >= 4 and len(moves) >= 4:
        usual, gaps = np.median(outs), np.diff(peaks)
        pace = np.median(gaps)
        if (
            usual >= 30 and outs[0] < 0.4 * usual
            and 2 * abs(peaks[0] - moves[0][0]) < period
            and abs(gaps[0] - pace) > 0.15 * pace
        ):
            peaks, moves = peaks[1:], moves[1:]
    return peaks, moves


def left_posture(x, rate, peaks):
    """The arm came down, or reached for the watch: for a while now, held unlike at any moment of the reps."""
    recent = len(x) - int(LEFT_POSTURE_S * rate)
    if not peaks or peaks[-1] >= recent:
        return False
    distance = np.linalg.norm(x[:, GRAV] - np.median(x[peaks][:, GRAV], 0), axis=1)
    return bool((distance[recent:] > distance[peaks[0] : peaks[-1] + 1].max() + LEFT_POSTURE_MARGIN).all())


def world_acceleration(v):
    """Level x and y come from the attitude, whose quaternion turns the device into the world; without one they are zero."""
    ax, ay, az = v[ACC]
    vertical = v[ACC] @ v[GRAV]
    if len(v) < 13 or not np.isfinite(v[QUAT]).all():
        return np.array([0, 0, vertical])
    w, x, y, z = v[QUAT]
    return np.array([
        (1 - 2 * (y * y + z * z)) * ax + 2 * (x * y - w * z) * ay + 2 * (x * z + w * y) * az,
        2 * (x * y + w * z) * ax + (1 - 2 * (x * x + z * z)) * ay + 2 * (y * z - w * x) * az,
        vertical,
    ])


class Detector:
    """`SetDetector`, fed one recorded sample at a time. Finished sets pile up in `sets`."""

    def __init__(self, rate, max_pause=MAX_PAUSE_S, max_break=None):
        self.rate = min(25, max(rate, 1))
        self.max_pause, self.max_break = max_pause, max_break
        self.preroll = int(self.rate / 2)
        self.window = [0.0] * int(self.rate)
        self.window_sum, self.head = 0.0, 0
        self.times, self.rows, self.world = [], [], []  # one entry per grid row; only the preroll while idle
        self.world_sum, self.world_count = np.zeros(3), 0
        self.active = self.started = False
        self.last_active = self.until_analysis = 0
        self.previous, self.next_grid = None, 0.0
        self.sets = []

    def append(self, t, values):
        """Samples that are out of order, repeated or non-finite are ignored."""
        if not (np.isfinite(t) and np.isfinite(values[:9]).all() and (self.previous is None or t > self.previous[0])):
            return
        step = 1 / self.rate
        self.world_sum += world_acceleration(values)
        self.world_count += 1
        if self.previous is None or t - self.previous[0] > MAX_GAP_S:
            self.end()  # a gap this long loses the set
            self.next_grid = t + step
            self.advance(t, values[:9])
        else:
            a_t, a = self.previous
            while self.next_grid <= t:
                f = (self.next_grid - a_t) / (t - a_t)
                self.advance(self.next_grid, a[:9] + f * (values[:9] - a[:9]))
                self.next_grid += step
        self.previous = t, values

    def advance(self, t, row):
        power = row[ACC] @ row[ACC] + 0.01 * (row[ROT] @ row[ROT])
        self.window_sum += power - self.window[self.head]
        self.window[self.head] = power
        self.head = (self.head + 1) % len(self.window)
        level = (max(self.window_sum, 0) / len(self.window)) ** 0.5

        self.times.append(t)
        self.rows.append(row)
        if self.world_count:
            self.world.append(self.world_sum / self.world_count)
        else:
            self.world.append(self.world[-1] if self.world else np.zeros(3))
        self.world_sum, self.world_count = np.zeros(3), 0
        rows = len(self.rows)
        if not self.active:
            if level <= ENTER:
                self.keep_preroll()
                return
            self.active = True
            self.last_active = rows - 1
        elif level > EXIT:
            self.last_active = rows - 1
        if not self.started and self.last_active >= self.preroll + int(MIN_SET_S * self.rate):
            self.started = True
            self.until_analysis = 0
        if rows - 1 - self.last_active > int(self.max_pause * self.rate) or rows >= MAX_SET_S * self.rate:
            self.end()
        elif self.started and self.max_break is not None:
            self.until_analysis -= 1
            if self.until_analysis <= 0:
                self.until_analysis = int(self.rate / 2)
                self.check_break()

    def set_rows(self):
        """Rows of the set in progress, without the stillness after the last movement."""
        return max(1, self.last_active + 1 - self.preroll)

    def check_break(self):
        """Ends the set when, for a few reps' time, no movement was like the reps so far."""
        rows = len(self.rows)
        found = rep_peaks(np.array(self.rows[: self.set_rows() if self.last_active < rows - 1 else rows]), self.rate)
        if found is None or len(found[0]) < 4:
            return
        peaks, period = found
        left = left_posture(np.array(self.rows), self.rate, peaks)
        if rows - 1 - peaks[-1] > self.max_break * period or left:
            if left or not self.forget_setup():
                self.end()

    def forget_setup(self):
        """Picking up the weight can hide the reps after it. Leaves it out when the reps go on without it."""
        rows = len(self.rows)
        for seconds in range(1, LONGEST_SETUP_S + 1):
            cut = int(seconds * self.rate)
            if rows - cut <= int(2 * MIN_SET_S * self.rate) or self.last_active <= cut:
                return False
            found = rep_peaks(np.array(self.rows[cut:]), self.rate)
            if found and len(found[0]) >= 2 and rows - cut - 1 - found[0][-1] <= self.max_break / 2 * found[1]:
                del self.times[:cut], self.rows[:cut], self.world[:cut]
                self.last_active -= cut
                return True
        return False

    def keep_preroll(self):
        extra = max(0, len(self.rows) - self.preroll - 1)
        del self.times[:extra], self.rows[:extra], self.world[:extra]

    def end(self):
        """Ends a set in progress, recounting it whole."""
        if self.started:
            n = self.set_rows()
            found = rep_peaks(np.array(self.rows[:n]), self.rate)
            peaks, ranges = clean_ends(*found, np.array(self.world[:n]), self.rate) if found else ([], None)
            self.sets.append(Set([self.times[i] for i in peaks], self.times[0], self.times[n - 1], self.times[-1], ranges))
        self.keep_preroll()
        self.active = self.started = False


def count_sets(t, x, rate, **parameters):
    """The sets found in a recording. `x` has 9 or 13 columns; `parameters` can be `BY_PATTERN`."""
    detector = Detector(rate, **parameters)
    for ti, values in zip(t, x):
        detector.append(ti, values)
    detector.end()
    return detector.sets
