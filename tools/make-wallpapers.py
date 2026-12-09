#!/usr/bin/env python3
"""Generate the Stealth theme's wallpapers: original, abstract, reproducible.

The Stealth HUD's design language as a desktop: graphite darkness, a sparse
dot lattice, a reticle and one cold steel line. Deterministic (fixed seeds),
so the images are build artifacts of this script and carry its license.

  python3 tools/make-wallpapers.py [outdir] [--size 3840x2400]
"""
import argparse
import math
from pathlib import Path

import numpy as np
from PIL import Image

BG = np.array([10, 13, 16], dtype=np.float32)       # #0a0d10
STEEL = np.array([111, 163, 176], dtype=np.float32)  # #6fa3b0
GRAPHITE = np.array([43, 52, 61], dtype=np.float32)  # #2b343d


def base(w, h, seed, cx=0.62, cy=0.42):
    rng = np.random.default_rng(seed)
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    nx, ny = x / w, y / h
    # A faint cold bloom off-centre, falling to near-black at the edges.
    d = np.sqrt(((nx - cx) * w / h) ** 2 + (ny - cy) ** 2)
    glow = np.exp(-(d / 0.75) ** 2)
    img = BG[None, None, :] + glow[..., None] * (GRAPHITE - BG)[None, None, :] * 0.85
    vign = 1 - 0.35 * np.clip((np.sqrt((nx - 0.5) ** 2 + (ny - 0.5) ** 2) - 0.25) / 0.5, 0, 1)
    img *= vign[..., None]
    # Film grain, very fine.
    img += rng.normal(0, 1.6, (h, w, 1)).astype(np.float32)
    return img, x, y, nx, ny, d


def dots(img, x, y, pitch, radius, strength, mask):
    gx = (x % pitch) - pitch / 2
    gy = (y % pitch) - pitch / 2
    r = np.sqrt(gx * gx + gy * gy)
    dot = np.clip(1 - (r - radius) / 1.2, 0, 1) * mask
    img += dot[..., None] * (STEEL - img) * strength
    return img


def line(img, x, y, x0, y0, x1, y1, width, strength):
    # Distance from each pixel to the segment.
    px, py = x - x0, y - y0
    dx, dy = x1 - x0, y1 - y0
    t = np.clip((px * dx + py * dy) / (dx * dx + dy * dy), 0, 1)
    dist = np.sqrt((px - t * dx) ** 2 + (py - t * dy) ** 2)
    a = np.clip(1 - (dist - width / 2) / 1.2, 0, 1) * strength
    img += a[..., None] * (STEEL - img)
    return img


def ring(img, x, y, cx, cy, r, width, strength, gaps=0):
    dist = np.sqrt((x - cx) ** 2 + (y - cy) ** 2)
    a = np.clip(1 - (np.abs(dist - r) - width / 2) / 1.2, 0, 1) * strength
    if gaps:
        ang = (np.arctan2(y - cy, x - cx) / (2 * math.pi) + 1) % 1
        a *= ((ang * gaps) % 1) < 0.72
    img += a[..., None] * (STEEL - img)
    return img


def save(img, path):
    Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), "RGB").save(path, quality=92, optimize=True)
    print("wrote", path)


def signal_lattice(w, h):
    img, x, y, nx, ny, d = base(w, h, 7)
    pitch = h / 40
    fade = np.clip(1 - d / 0.95, 0, 1) ** 1.6
    img = dots(img, x, y, pitch, h / 1600, 0.16, fade)
    # One horizontal steel scan line, thinning out to both sides.
    yl = h * 0.618
    span = np.clip(1 - np.abs(nx - 0.62) / 0.5, 0, 1) ** 2
    a = np.clip(1 - (np.abs(y - yl) - h / 2400) / 1.2, 0, 1) * span * 0.55
    img += a[..., None] * (STEEL - img)
    return img


def reticle(w, h):
    cx, cy = 0.66 * w, 0.44 * h
    img, x, y, nx, ny, d = base(w, h, 11, 0.66, 0.44)
    fade = np.clip(1 - d / 1.1, 0, 1) ** 2
    img = dots(img, x, y, h / 56, h / 2000, 0.10, fade)
    u = h / 1250
    img = ring(img, x, y, cx, cy, 0.23 * h, 1.4 * u, 0.30, gaps=4)
    img = ring(img, x, y, cx, cy, 0.30 * h, 1.0 * u, 0.12)
    img = ring(img, x, y, cx, cy, 0.012 * h, 1.4 * u, 0.40)
    for a0 in (0, 90, 180, 270):
        r0, r1 = 0.245 * h, 0.285 * h
        ca, sa = math.cos(math.radians(a0)), math.sin(math.radians(a0))
        img = line(img, x, y, cx + ca * r0, cy + sa * r0, cx + ca * r1, cy + sa * r1, 1.4 * u, 0.30)
    # A faint sweep, as in the Stealth hold.
    ang = (np.arctan2(y - cy, x - cx) - math.radians(-32)) % (2 * math.pi)
    rr = np.sqrt((x - cx) ** 2 + (y - cy) ** 2)
    sweep = np.exp(-ang / 0.5) * (rr < 0.23 * h) * 0.10
    img += sweep[..., None] * (STEEL - img)
    return img


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("outdir", nargs="?", default=str(Path(__file__).resolve().parent.parent / "themes/stealth/backgrounds"))
    ap.add_argument("--size", default="3840x2400")
    a = ap.parse_args()
    w, h = (int(v) for v in a.size.split("x"))
    out = Path(a.outdir)
    out.mkdir(parents=True, exist_ok=True)
    save(signal_lattice(w, h), out / "1-signal-lattice.jpg")
    save(reticle(w, h), out / "2-reticle.jpg")


if __name__ == "__main__":
    main()
