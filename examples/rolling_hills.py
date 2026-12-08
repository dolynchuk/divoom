#!/usr/bin/env python3
"""Generates rolling-hills.json: a sunny green hill under a blue sky.

Dithered sky, a glowing sun with twinkling rays, shaded clouds drifting at two depths,
textured grass with wind, tufts and flowers, a hazy far hill, and two passing birds.
"""
import json
import math
import os

PALETTE = {
    "A": "0a3aa8", "B": "1552c8", "C": "2a72e0", "D": "4a92f0", "E": "72b2ff",  # sky, top to horizon
    "S": "fff6b0", "s": "ffd23a", "q": "ffe7a0", "r": "ffae1a",              # sun core, rim, glow, rays
    "w": "ffffff", "l": "dce9ff", "m": "93add6", "W": "fff1c8",              # cloud highlight, body, shadow, sunlit edge
    "h": "9be85a", "H": "d0ff86",                                            # grass crest, wind highlight
    "1": "52bf34", "2": "3a9f27", "3": "26801c", "n": "1c6214",              # grass light to dark, fleck
    "f": "2b7a52", "F": "47956a",                                            # far hill, far crest
    "y": "ffd60a", "p": "ff6b9a",                                            # flowers
    "k": "0e1c44",                                                           # birds
}

FRAMES = 96
BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
SUN = (12.5, 2.5)


def threshold(x, y):
    return (BAYER[y % 4][x % 4] + 0.5) / 16


def sky(x, y):
    levels = "ABCDE"
    v = min(y / 9.0 * (len(levels) - 1), len(levels) - 1)
    i = int(v)
    if i + 1 < len(levels) and v - i > threshold(x, y):
        i += 1
    return levels[i]


SUN_DISK = {(12, 1): "s", (13, 1): "s", (11, 2): "s", (12, 2): "S", (13, 2): "S", (14, 2): "s",
            (11, 3): "s", (12, 3): "S", (13, 3): "S", (14, 3): "s", (12, 4): "s", (13, 4): "s",
            (11, 1): "q", (14, 1): "q", (11, 4): "q", (14, 4): "q"}
RAYS = [{(12, 6), (13, 6), (9, 2), (9, 3), (12, 0), (13, 0)}, {(10, 0), (15, 0), (10, 5), (15, 5), (9, 1), (9, 4)}]


def sun(x, y, t):
    if (x, y) in SUN_DISK:
        return SUN_DISK[(x, y)]
    if (x, y) in RAYS[(t // 6) % 2]:
        return "r"
    return None


BIG_PUFFS = [(2.0, 3.0, 1.6), (4.8, 2.0, 2.2), (7.8, 2.5, 1.9), (10.2, 3.2, 1.4)]
SMALL_PUFFS = [(1.4, 2.2, 1.3), (3.4, 1.6, 1.7), (5.4, 2.3, 1.3)]


def in_cloud(puffs, bottom, px, py):
    if py > bottom:
        return False
    return any(math.hypot(px - cx, py - cy) <= r for cx, cy, r in puffs)


def cloud(puffs, bottom, ox, oy, x, y):
    def inside(ix, iy):
        return in_cloud(puffs, bottom, ix + 0.5 - ox, iy + 0.5 - oy)
    if not inside(x, y):
        return None
    if not inside(x, y + 1):
        return "m"
    if not inside(x, y - 1):
        return "W" if not inside(x + 1, y) else "w"
    if not inside(x + 1, y) and not inside(x + 1, y - 1):
        return "W"
    return "l"


def front_top(x):
    return 10.6 - 3.2 * math.exp(-((x - 5) / 4.8) ** 2)


def back_top(x):
    return 11.2 - 3.4 * math.exp(-((x - 13.5) / 3.6) ** 2)


def noise(x, y):
    n = (x * 374761393 + y * 668265263) & 0xFFFFFFFF
    n = (n ^ (n >> 13)) * 1274126177 & 0xFFFFFFFF
    return (n ^ (n >> 16)) / 0xFFFFFFFF


FLOWERS = {(2, 13): "y", (7, 14): "p", (11, 13): "w", (4, 15): "w", (14, 15): "y", (9, 12): "y"}


def grass(x, y, t):
    top = round(front_top(x))
    if y < top - 1:
        return None
    wind = (t // 2) % 26 - 5
    gust = 0 <= x - wind < 3
    if y == top - 1:
        lean = 1 if gust else 0
        if noise(x - lean, 7) > 0.8:
            return "H" if gust else "h"
        return None
    depth = y - top
    if depth == 0:
        return "H" if gust else "h"
    if (x, y) in FLOWERS and depth >= 2:
        return FLOWERS[(x, y)]
    if depth == 1 and gust:
        return "h"
    v = min((depth - 1) / 5 * 2, 2)
    i = int(v)
    if i < 2 and v - i > threshold(x, y):
        i += 1
    if noise(x, y) > 0.93 and depth > 2:
        return "n"
    return "123"[i]


def far_hill(x, y):
    top = round(back_top(x))
    if y < top:
        return None
    return "F" if y == top or (y == top + 1 and threshold(x, y) < 0.4) else "f"


BIRD_UP = ["k.k", ".k."]
BIRD_DOWN = [".k.", "k.k"]


def bird(x, y, bx, by, flap):
    art = BIRD_UP if flap else BIRD_DOWN
    dx, dy = x - bx, y - by
    return 0 <= dy < 2 and 0 <= dx < 3 and art[dy][dx] == "k"


def frame(t):
    rows = []
    big_x = (t // 3) % 32 - 12
    small_x = 18 - (t // 4) % 24
    for y in range(16):
        row = ""
        for x in range(16):
            ch = grass(x, y, t) or far_hill(x, y)
            if ch is None:
                ch = sky(x, y)
                ch = sun(x, y, t) or ch
                ch = cloud(SMALL_PUFFS, 3.2, small_x, 5, x, y) or ch
                ch = cloud(BIG_PUFFS, 4.6, big_x, 0, x, y) or ch
                if 40 <= t < 62 and (bird(x, y, 16 - (t - 40), 4 + (t // 5) % 2, (t // 2) % 2) or
                                     bird(x, y, 20 - (t - 40), 6 + (t // 5 + 1) % 2, (t // 2 + 1) % 2)):
                    ch = "k"
            row += ch
        rows.append(row)
    return rows


show = {
    "palette": PALETTE,
    "loop": True,
    "scenes": [{"type": "animation", "frames": [frame(t) for t in range(FRAMES)], "fps": 8, "transition": "fade", "transition_frames": 12}],
}
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "rolling-hills.json")
with open(out, "w") as f:
    json.dump(show, f)
print(out, FRAMES, "frames,", FRAMES / 8, "seconds per loop")
