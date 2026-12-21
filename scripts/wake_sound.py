"""Writes iOS/Sounds/wake.wav: 28 s of soft bells that swell from quiet to loud. Public domain."""

import math
import random
import struct
import wave
from pathlib import Path

RATE, SECONDS = 22050, 28  # bells stay under 5 kHz, so half the usual rate is enough
SCALE = [0, 2, 4, 7, 9]  # major pentatonic: any mix of notes sounds consonant
rng = random.Random(7)
mix = [0.0] * (RATE * SECONDS)


def bell(start, freq, gain):
    # inharmonic-ish partials with faster decay up high, like a small struck bell
    for ratio, amp, decay in ((1, 1, 1.6), (2.01, 0.35, 2.4), (3.02, 0.15, 3.5), (4.2, 0.06, 5)):
        first = int(start * RATE)
        for i in range(min(int(2.5 * RATE), len(mix) - first)):
            t = i / RATE
            mix[first + i] += gain * amp * math.exp(-decay * t) * math.sin(2 * math.pi * freq * ratio * t)


beat = 0.0
while beat < SECONDS - 2:
    for _ in range(rng.choice((1, 2, 2, 3))):
        step = rng.choice(SCALE) + 12 * rng.choice((0, 0, 1))
        bell(beat + rng.uniform(0, 0.4), 392 * 2 ** (step / 12), 0.5)
    beat += 1.5

peak = max(abs(s) for s in mix)
frames = bytearray()
for i, s in enumerate(mix):
    t = i / RATE
    swell = 0.15 + 0.55 * t / SECONDS
    edge = min(1, t / 0.3, (SECONDS - t) / 1.0)
    frames += struct.pack("<h", int(32767 * 1.4 * s / peak * swell * edge))

out = Path(__file__).parent.parent / "iOS/Sounds/wake.wav"
with wave.open(str(out), "wb") as f:
    f.setnchannels(1)
    f.setsampwidth(2)
    f.setframerate(RATE)
    f.writeframes(bytes(frames))
