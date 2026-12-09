#!/usr/bin/env python3
"""Synthesize the four transition cues into plugin/sounds/ (48 kHz stereo WAV).

Procedural, no samples. Each mode has an engage cue (plays as the charge
starts) and a reveal cue (plays as the desktop comes back). Kept quiet and
short: these accompany a gesture, they don't announce it. Volume is set at
playback (general.volume), so the files peak around -8 dBFS.

  sandevistan-engage  time dilating: accelerating ticks over a rising whine,
                      ending in a reversed-air inhale
  sandevistan-reveal  the surge: a sub drop under a crystalline shimmer
  stealth-engage      systems powering down: a falling filtered hush and
                      relays clicking off, quieter each time
  stealth-reveal      a low, soft bloom with one faint glint
"""

import math
import random
import struct
import sys
import wave
from pathlib import Path

SR = 48000
OUT = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent / "plugin/sounds")
random.seed(2077)


def buf(seconds):
    n = int(SR * seconds)
    return [0.0] * n, [0.0] * n


def env_adsr(i, n, a, r):
    t = i / SR
    total = n / SR
    if t < a:
        return t / a
    if t > total - r:
        return max(0.0, (total - t) / r)
    return 1.0


def add(dst, src, at=0.0, gain=1.0, pan=0.0):
    L, Rr = dst
    off = int(at * SR)
    gl = gain * math.cos((pan + 1) * math.pi / 4)
    gr = gain * math.sin((pan + 1) * math.pi / 4)
    for i, v in enumerate(src):
        j = off + i
        if 0 <= j < len(L):
            L[j] += v * gl
            Rr[j] += v * gr


def lowpass(x, cutoff_fn):
    y, out = 0.0, []
    for i, v in enumerate(x):
        c = cutoff_fn(i)
        a = 1 - math.exp(-2 * math.pi * c / SR)
        y += a * (v - y)
        out.append(y)
    return out


def highpass(x, cutoff):
    a = math.exp(-2 * math.pi * cutoff / SR)
    y, px, out = 0.0, 0.0, []
    for v in x:
        y = a * (y + v - px)
        px = v
        out.append(y)
    return out


def noise(seconds):
    return [random.uniform(-1, 1) for _ in range(int(SR * seconds))]


def tick(freq=3200, decay=0.012, length=0.05):
    n = int(SR * length)
    return [math.sin(2 * math.pi * freq * i / SR) * math.exp(-i / SR / decay) for i in range(n)]


def normalize(st, peak_db=-8.0):
    L, Rr = st
    m = max(max(abs(v) for v in L), max(abs(v) for v in Rr), 1e-9)
    g = 10 ** (peak_db / 20) / m
    # Gentle fades at the edges so nothing clicks.
    n = len(L)
    f = int(0.004 * SR)
    for i in range(n):
        e = min(1.0, i / f, (n - 1 - i) / f)
        L[i] *= g * e
        Rr[i] *= g * e
    return st


def write(name, st):
    OUT.mkdir(parents=True, exist_ok=True)
    L, Rr = st
    with wave.open(str(OUT / f"{name}.wav"), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        frames = bytearray()
        for a, b in zip(L, Rr):
            frames += struct.pack("<hh", int(max(-1, min(1, a)) * 32767), int(max(-1, min(1, b)) * 32767))
        w.writeframes(bytes(frames))
    print(f"wrote {OUT / name}.wav ({len(L) / SR:.2f}s)")


def sandevistan_engage():
    dur = 0.95
    st = buf(dur)
    # Rising whine: exponential sweep with a slow FM shimmer, two detuned voices.
    for det, pan in ((1.0, -0.35), (1.007, 0.35)):
        ph, out = 0.0, []
        n = int(SR * 0.9)
        for i in range(n):
            t = i / SR
            f = 160 * (1400 / 160) ** ((t / 0.9) ** 1.6) * det
            ph += 2 * math.pi * f / SR
            v = math.sin(ph + 0.6 * math.sin(ph * 2.003)) * (t / 0.9) ** 1.4
            out.append(v * env_adsr(i, n, 0.05, 0.05))
        add(st, out, 0.0, 0.22, pan)
    # Accelerating ticks: time dilation.
    t, gap, k = 0.02, 0.16, 0
    while t < 0.82:
        add(st, tick(2600 + k * 90, 0.008), t, 0.35, -0.5 + (k % 2))
        t += gap
        gap = max(0.028, gap * 0.78)
        k += 1
    # Reversed-air inhale into the cover.
    nz = highpass(noise(0.35), 1800)
    inhale = [v * (i / len(nz)) ** 2.5 for i, v in enumerate(nz)]
    add(st, inhale, 0.6, 0.45)
    return normalize(st, -9)


def sandevistan_reveal():
    dur = 1.1
    st = buf(dur)
    # Sub drop.
    ph, out = 0.0, []
    n = int(SR * 0.6)
    for i in range(n):
        t = i / SR
        f = 95 * math.exp(-t * 4) + 42
        ph += 2 * math.pi * f / SR
        out.append(math.sin(ph) * math.exp(-t * 6) * min(1, t / 0.004))
    add(st, out, 0.0, 0.9)
    # Crystalline shimmer: inharmonic partials, stereo-detuned, fast decay.
    for f, g, d in ((2217, 0.20, 0.35), (3325, 0.14, 0.25), (4988, 0.10, 0.18), (7480, 0.05, 0.12)):
        for det, pan in ((1.0, -0.6), (1.004, 0.6)):
            n = int(SR * 0.9)
            add(st, [math.sin(2 * math.pi * f * det * i / SR) * math.exp(-i / SR / d) for i in range(n)], 0.01, g, pan)
    # Whoosh past the listener.
    nz = noise(0.7)
    wh = lowpass(nz, lambda i: 6000 * math.exp(-i / SR * 5) + 300)
    wh = [v * math.exp(-i / SR * 5) for i, v in enumerate(wh)]
    add(st, wh, 0.0, 0.5, 0.2)
    return normalize(st, -8)


def stealth_engage():
    dur = 1.2
    st = buf(dur)
    # Falling hush: noise through a closing low-pass.
    nz = noise(1.15)
    hush = lowpass(nz, lambda i: 4200 * math.exp(-i / SR * 3.2) + 120)
    hush = [v * env_adsr(i, len(hush), 0.08, 0.5) for i, v in enumerate(hush)]
    add(st, hush, 0.0, 0.55)
    # Relays clicking off, each quieter and lower than the last.
    times = (0.10, 0.27, 0.41, 0.60, 0.74, 0.93)
    for k, t in enumerate(times):
        add(st, tick(1900 - k * 180, 0.005, 0.03), t, 0.32 * (0.82 ** k), (-0.6, 0.5, -0.2, 0.7, -0.7, 0.1)[k])
    # Mains hum fading out underneath.
    n = int(SR * 1.15)
    hum = [(math.sin(2 * math.pi * 60 * i / SR) + 0.4 * math.sin(2 * math.pi * 120 * i / SR)) * (1 - i / n) ** 2
           for i in range(n)]
    add(st, hum, 0.0, 0.18)
    return normalize(st, -11)


def stealth_reveal():
    dur = 0.95
    st = buf(dur)
    n = int(SR * 0.9)
    bloom = []
    for i in range(n):
        t = i / SR
        e = (1 - math.exp(-t * 9)) * math.exp(-t * 3.2)
        bloom.append((math.sin(2 * math.pi * 110 * t) + 0.5 * math.sin(2 * math.pi * 164.8 * t)
                      + 0.25 * math.sin(2 * math.pi * 220 * t)) * e)
    add(st, bloom, 0.0, 0.5)
    glint = [math.sin(2 * math.pi * 1760 * i / SR) * math.exp(-i / SR / 0.09) for i in range(int(SR * 0.4))]
    add(st, glint, 0.18, 0.12, 0.4)
    return normalize(st, -12)


if __name__ == "__main__":
    write("sandevistan-engage", sandevistan_engage())
    write("sandevistan-reveal", sandevistan_reveal())
    write("stealth-engage", stealth_engage())
    write("stealth-reveal", stealth_reveal())
