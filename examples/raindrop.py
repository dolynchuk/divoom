"""Raindrop: a one-minute day in the life of a little rain droplet, in ten scenes.

Usage: python3 raindrop.py OUT.json
The droplet's colours are tagged to bounce on kicks and the flowers' colours to sway on snares.
"""
import json, math, random, sys

OUT = sys.argv[1]
random.seed(3)
W = 16
PAL = {
    # droplet (bounces)
    "B": "2f8cff", "h": "bfe6ff", "p": "ff6fa8", "T": "e0405a", "k": "000000",
    # weather and sky
    "c": "9aa4b0", "C": "5d6670", "r": "4fc3ff", "W": "ffffff", "y": "ffc81a",
    "R": "ff2a2a", "O": "ff8a00", "Y": "ffe600", "E": "25d04a", "V": "3a5bff",
    "D": "3b2a8a", "e": "a83c7a", "o": "ff6a3a", "a": "ffb03a", "m": "fff2b0", "S": "e8f0ff", "L": "c8ff4a",
    # ground, water
    "g": "2fae3a", "P": "1f5fbf", "Q": "7fd0ff",
    # flowers (sway)
    "G": "1d9a2a", "f": "ff5fa0", "v": "c070ff", "F": "ffe04a",
    # extras
    "u": "ff9a3c", "H": "ff3b6b", "n": "f0f0ff", "z": "8fd8ff",
}
BOUNCE = ["2f8cff", "bfe6ff", "ff6fa8", "e0405a"]
SWAY = ["1d9a2a", "ff5fa0", "c070ff", "ffe04a"]

NORMAL = ["....B....", "...BBB...", "...BhB...", "..BhBBB..", ".BBBBBBB.", ".BBBBBBB.", "BBBBBBBBB",
          "BBBBBBBBB", "BBBBBBBBB", ".BBBBBBB.", "..BBBBB.."]
SQUASH = ["....BBB....", "..BBhBBBB..", ".BhBBBBBBB.", "BBBBBBBBBBB", "BBBBBBBBBBB", "BBBBBBBBBBB",
          ".BBBBBBBBB.", "..BBBBBBB.."]
STRETCH = ["...B...", "...B...", "..BBB..", "..BhB..", "..hBB..", ".BBBBB.", ".BBBBB.", "BBBBBBB",
           "BBBBBBB", "BBBBBBB", "BBBBBBB", ".BBBBB.", "..BBB.."]
FACE = {"n": (5, 2, 6, 8, 4, 7), "s": (3, 3, 7, 5, 5, 4), "t": (7, 1, 5, 10, 3, None)}
BODY = {"n": NORMAL, "s": SQUASH, "t": STRETCH}
HX, HY = 4, 4  # standing spot, bottom row at y=14


def blank():
    return [["."] * W for _ in range(W)]


def put(c, x, y, ch):
    if 0 <= x < W and 0 <= y < W:
        c[y][x] = ch


def hero(c, x, y, body="n", eyes="open", mouth="smile", arms=None):
    rows = [list(r) for r in BODY[body]]
    er, lx, rx, mr, mc, cr = FACE[body]

    def s(r, cc, ch):
        if 0 <= r < len(rows) and 0 <= cc < len(rows[0]) and rows[r][cc] != ".":
            rows[r][cc] = ch
    if eyes == "open":
        for ex in (lx, rx): s(er, ex, "k"); s(er + 1, ex, "k")
    elif eyes == "blink" or eyes == "sleep":
        for ex in (lx, rx): s(er + 1, ex, "k")
        if eyes == "sleep":
            for ex in (lx, rx): s(er + 1, ex - 1, "k")
    elif eyes == "happy":
        for ex in (lx, rx): s(er, ex, "k"); s(er + 1, ex - 1, "k"); s(er + 1, ex + 1, "k")
    elif eyes in ("left", "right", "up"):
        dx = {"left": -1, "right": 1, "up": 0}[eyes]
        dy = -1 if eyes == "up" else 0
        for ex in (lx, rx): s(er + dy, ex + dx, "k"); s(er + 1 + dy, ex + dx, "k")
    if cr is not None and eyes not in ("happy", "sleep"):
        s(cr, lx - 1, "p"); s(cr, rx + 1, "p")
    if mouth == "smile":
        s(mr, mc - 1, "k"); s(mr, mc + 1, "k"); s(mr + 1, mc, "k")
    elif mouth == "o":
        s(mr, mc, "k"); s(mr + 1, mc, "k")
    elif mouth == "grin":
        for dx in (-1, 0, 1): s(mr, mc + dx, "k")
        s(mr + 1, mc, "T")
    elif mouth == "yawn":
        s(mr, mc, "k"); s(mr + 1, mc, "k"); s(mr, mc - 1, "k"); s(mr, mc + 1, "k"); s(mr + 1, mc - 1, "T"); s(mr + 1, mc + 1, "k")
    for ry, row in enumerate(rows):
        for rx_, ch in enumerate(row):
            if ch != ".":
                put(c, x + rx_, y + ry, ch)
    if body == "n" and arms:
        for dx, dy in ARMS[arms]:
            put(c, x + dx, y + dy, "B")


# Arm pixels relative to the standing body's top-left; shoulders sit at rows 6 to 8.
ARMS = {
    "down": [(-1, 8), (9, 8)],
    "out": [(-1, 7), (-2, 7), (9, 7), (10, 7)],
    "up": [(-1, 5), (-2, 4), (-2, 3), (9, 5), (10, 4), (10, 3)],
    "left_up": [(-1, 5), (-2, 4), (-2, 3), (9, 8), (10, 9)],
    "right_up": [(-1, 8), (-2, 9), (9, 5), (10, 4), (10, 3)],
    "disco_r": [(-1, 8), (-2, 9), (9, 5), (10, 4), (11, 3), (12, 2)],
    "disco_l": [(-1, 5), (-2, 4), (-3, 3), (-4, 2), (9, 8), (10, 9)],
    "hips": [(-1, 6), (-2, 7), (-1, 8), (9, 6), (10, 7), (9, 8)],
    "clap": [(-1, 6), (-1, 5), (0, 4), (9, 6), (9, 5), (8, 4)],
    "roof": [(-1, 6), (-2, 5), (-2, 4), (-1, 3), (9, 6), (10, 5), (10, 4), (9, 3)],
    "dance_l": [(-1, 5), (-2, 4), (-2, 3), (9, 7), (10, 7)],
    "dance_r": [(-1, 7), (-2, 7), (9, 5), (10, 4), (10, 3)],
    "wave_up": [(-1, 8), (9, 5), (10, 4), (10, 3)],
    "wave_mid": [(-1, 8), (9, 6), (10, 6), (11, 5)],
}


def ground(c, ch="g"):
    for x in range(W):
        c[15][x] = ch


def cloud(c, x, y=0, ch="c"):
    for dx, dy in [(1, 0), (2, 0), (4, 0), (5, 0), (0, 1), (1, 1), (2, 1), (3, 1), (4, 1), (5, 1), (6, 1), (1, 2), (2, 2), (3, 2), (4, 2), (5, 2)]:
        put(c, x + dx, y + dy, ch)


def rain(c, t, cols):
    for i, x in enumerate(cols):
        y = 3 + ((t * 2 + i * 3) % 11)
        put(c, x, y, "r")
        if y + 1 < 15:
            put(c, x, y + 1, "r")


def sun(c, x, y, rays):
    for dx, dy in [(1, 0), (2, 0), (0, 1), (1, 1), (2, 1), (3, 1), (0, 2), (1, 2), (2, 2), (3, 2), (1, 3), (2, 3)]:
        put(c, x + dx, y + dy, "y")
    if rays:
        for p in [(x - 1, y), (x + 4, y), (x - 1, y + 3), (x + 4, y + 3)]:
            put(c, *p, "y")


def flower(c, x, height, petal="f", bloom=True):
    for i in range(height):
        put(c, x, 14 - i, "G")
    if bloom and height >= 2:
        top = 14 - height
        put(c, x, top, "F")
        for dx, dy in [(-1, 0), (1, 0), (0, -1)]:
            put(c, x + dx, top + dy, petal)
    if height >= 3:
        put(c, x + 1, 13, "G")


ARC = ["R", "O", "Y", "E", "V"]


def rainbow(c, n):
    for i, ch in enumerate(ARC[:n]):
        for x in range(i, 12 - i):
            e = min(x - i, 11 - i - x)
            put(c, x, 1 + i + max(0, 2 - e), ch)


def heart(c, x, y):
    for dx, dy in [(0, 0), (2, 0), (0, 1), (1, 1), (2, 1), (1, 2)]:
        put(c, x + dx, y + dy, "H")


def note(c, x, y):
    for p in [(x, y), (x, y + 1), (x, y + 2), (x - 1, y + 2), (x + 1, y)]:
        put(c, *p, "n")


def zee(c, x, y):
    for p in [(x, y), (x + 1, y), (x + 1, y + 1), (x, y + 2), (x + 1, y + 2)]:
        put(c, *p, "z")


def butterfly(c, x, y, open_):
    put(c, x, y, "k")
    put(c, x, y + 1, "k")
    if open_:
        for p in [(x - 1, y), (x - 2, y), (x - 1, y + 1), (x + 1, y), (x + 2, y), (x + 1, y + 1)]:
            put(c, *p, "u")
    else:
        for p in [(x - 1, y), (x + 1, y)]:
            put(c, *p, "u")


def rows(c):
    return ["".join(r) for r in c]


scenes = []


def scene(transition="cut", energy=0.5, on_beat=False, loop_from=None):
    s = {"type": "animation", "frames": [], "durations": [], "transition": transition, "energy": energy}
    if on_beat:
        s["on_beat"] = True
    if loop_from is not None:
        s["loop_from"] = loop_from
    scenes.append(s)
    return s


def add(s, c, ms):
    s["frames"].append(rows(c)); s["durations"].append(ms)


# 1. Storm, then the droplet falls and lands
s = scene("fade", 0.5)
for t in range(26):
    c = blank(); ground(c)
    cloud(c, 0, 0, "C"); cloud(c, 5, 0, "c"); cloud(c, 10, 0, "C")
    rain(c, t, [1, 3, 6, 8, 11, 13])
    if t in (12, 14):
        for y in range(3, 15):
            for x in range(W):
                if c[y][x] == ".":
                    c[y][x] = "W" if t == 12 else "."
    add(s, c, 60 if t in (12, 13, 14) else 120)

# 2. Fall, land, look around: same scene as the storm, so rain, the fall and the landing always play as one.
for y in (-12, -7, -2, 2):
    c = blank(); ground(c); cloud(c, 5); hero(c, 5, y, "t", "open", "o"); add(s, c, 80)
c = blank(); ground(c); cloud(c, 5); hero(c, 3, 7, "s", "blink", "o")
for p in [(1, 14), (14, 14), (0, 13), (15, 13)]:
    put(c, *p, "r")
add(s, c, 200)
for eyes, mouth, ms in [("open", "o", 500), ("blink", "o", 100), ("left", "smile", 450), ("right", "smile", 450), ("up", "smile", 400), ("open", "smile", 300), ("blink", "smile", 100)]:
    c = blank(); ground(c); cloud(c, 5); hero(c, HX, HY, "n", eyes, mouth); add(s, c, ms)

# 3. Puddle splash
s = scene("cut", 0.6)


def puddle(c, ripple=0):
    for x in range(8, 16):
        c[15][x] = "P"
    if ripple:
        for x in (11 - ripple, 12 + ripple):
            put(c, x, 14, "Q")


for x, body, y, ms in [(HX, "s", 7, 120), (HX + 2, "t", 0, 90), (HX + 3, "n", -1, 140), (HX + 4, "t", 1, 90), (HX + 4, "s", 7, 160)]:
    c = blank(); ground(c); puddle(c); hero(c, x - (1 if body == "s" else 0), y, body, "happy" if body != "s" else "blink", "grin"); add(s, c, ms)
drops = [(-1, -2), (1, -2), (-2, -1), (2, -1)]
for k in range(1, 6):
    c = blank(); ground(c); puddle(c, ripple=min(k, 4)); hero(c, HX + 4, HY, "n", "happy", "grin")
    for dx, dy in drops:
        put(c, 12 + dx * k, 11 + dy * k + k * k // 3, "r")
    add(s, c, 110)
for ms in (500, 100, 500):
    c = blank(); ground(c); puddle(c); hero(c, HX + 4, HY, "n", "blink" if ms == 100 else "happy", "grin"); add(s, c, ms)

# 4. Garden walk, then a flower grows
s = scene("slide_left", 0.45)
field = [(3, 4, "f"), (9, 3, "v"), (15, 5, "f"), (21, 3, "v"), (27, 4, "f"), (33, 2, "f")]
for t in range(30):
    c = blank(); ground(c)
    sun(c, 12, 0, t % 4 < 2)
    for fx, fh, col in field:
        x = fx - t
        if -1 <= x <= 16:
            flower(c, x, fh, col)
    bob = 1 if t % 2 else 0
    hero(c, HX, HY - bob, "n", "right", "smile"); add(s, c, 130)
c0 = None
for h in range(0, 7):
    c = blank(); ground(c); sun(c, 12, 0, h % 2 == 0)
    if h:
        flower(c, 13, min(h, 5), "v", bloom=h >= 5)
    hero(c, HX, HY, "n", "right", "o" if h < 5 else "grin", arms="out")
    if h < 5:
        for i in range(2):
            put(c, 12 - i, 9 + h % 3 + i, "r")
    add(s, c, 260)
c = blank(); ground(c); sun(c, 12, 0, True); flower(c, 13, 5, "v"); hero(c, HX, HY, "n", "happy", "grin", arms="up"); heart(c, 12, 2); add(s, c, 700)

# 5. Butterfly
s = scene("dissolve", 0.25)
for t in range(36):
    c = blank(); ground(c); flower(c, 13, 5, "v"); flower(c, 1, 3, "f")
    ang = t / 36 * 2 * math.pi
    bx = int(round(7.5 + 6 * math.cos(ang)))
    by = int(round(3.5 + 2.5 * math.sin(2 * ang)))
    if t >= 32:
        bx, by = 13, 7
    butterfly(c, bx, by, t % 2 == 0)
    eyes = "left" if bx < 6 else ("right" if bx > 9 else "up")
    if t % 12 == 11:
        eyes = "blink"
    hero(c, HX, HY, "n", eyes, "smile" if t < 32 else "grin"); add(s, c, 140)

# 6. Sun and rainbow
s = scene("wipe", 0.75)
for n in range(1, 6):
    c = blank(); ground(c); sun(c, 12, 0, n % 2 == 0); rainbow(c, n); hero(c, HX, HY, "n", "up", "o"); add(s, c, 200)


def sky6(c, rays=False):
    ground(c); sun(c, 12, 0, rays); rainbow(c, 5)


c = blank(); sky6(c); hero(c, HX, HY, "n", "happy", "grin"); add(s, c, 600)
for j in range(2):
    c = blank(); sky6(c, True); hero(c, HX - 1, HY + 3, "s", "happy", "grin"); add(s, c, 140)
    c = blank(); sky6(c); hero(c, HX + 1, HY - 3, "t", "happy", "grin"); add(s, c, 90)
    c = blank(); sky6(c, True); hero(c, HX, HY - 4, "n", "happy", "grin", arms="up"); heart(c, 1 + j * 11, 1); add(s, c, 240)
    c = blank(); sky6(c); hero(c, HX + 1, HY - 1, "t", "open", "o"); add(s, c, 90)
    c = blank(); sky6(c, True); hero(c, HX - 1, HY + 3, "s", "blink", "grin"); add(s, c, 140)
    c = blank(); sky6(c); hero(c, HX, HY, "n", "happy", "grin"); add(s, c, 300)

# 7. Two dance routines, one pose per beat
FLOOR = ["R", "O", "Y", "E", "V"]


def disco(c, beat):
    for x in range(W):
        c[15][x] = FLOOR[(x // 2 + beat) % len(FLOOR)]
    for i, (nx, ny) in enumerate([(1, 12), (14, 9), (2, 5), (13, 2)]):
        note(c, nx, (ny - beat * 2 + i * 4) % 13)


ROUTINES = [
    # (arms, sideways lean, lift, eyes, mouth)
    [("up", 0, 0, "happy", "grin"), ("out", 0, 0, "open", "smile"), ("left_up", -1, 0, "left", "smile"), ("right_up", 1, 0, "right", "smile"),
     ("disco_r", 1, 0, "right", "grin"), ("hips", 0, 0, "open", "smile"), ("disco_l", -1, 0, "left", "grin"), ("hips", 0, 0, "blink", "smile")],
    [("clap", 0, 0, "happy", "o"), ("out", 0, 0, "open", "grin"), ("clap", 0, 0, "happy", "o"), ("roof", 0, 1, "happy", "grin"),
     ("roof", 0, 0, "happy", "grin"), ("dance_l", -1, 0, "left", "smile"), ("dance_r", 1, 0, "right", "smile"), ("up", 0, 2, "happy", "grin")],
]
for energy, routine in zip((0.95, 1.0), ROUTINES):
    s = scene("cut", energy, on_beat=True)
    for beat, (arms, dx, lift, eyes, mouth) in enumerate(routine * 2):
        c = blank(); disco(c, beat)
        hero(c, HX + dx, HY - lift, "n", eyes, mouth, arms=arms)
        add(s, c, 480)

# 7b. Close-ups: zoom in on the face, then sing or pull cute faces
FACE_BODY = [
    "......BB........",
    ".....BBBB.......",
    "....BBhBBB......",
    "...BBhBBBBB.....",
    "..BBhBBBBBBBB...",
    ".BBBBBBBBBBBBB..",
    ".BBBBBBBBBBBBBB.",
    "BBBBBBBBBBBBBBBB",
    "BBBBBBBBBBBBBBBB",
    "BBBBBBBBBBBBBBBB",
    "BBBBBBBBBBBBBBBB",
    "BBBBBBBBBBBBBBBB",
    "BBBBBBBBBBBBBBBB",
    ".BBBBBBBBBBBBBB.",
    "..BBBBBBBBBBBB..",
    "....BBBBBBBB....",
]
EYES = {
    "open": [(0, 0, "W"), (1, 0, "k"), (2, 0, "k"), (0, 1, "k"), (1, 1, "k"), (2, 1, "k"), (0, 2, "k"), (1, 2, "k"), (2, 2, "k")],
    "look_l": [(0, 0, "k"), (1, 0, "W"), (2, 0, "k"), (0, 1, "k"), (1, 1, "k"), (2, 1, "k"), (0, 2, "k"), (1, 2, "k"), (2, 2, "B")],
    "blink": [(0, 2, "k"), (1, 2, "k"), (2, 2, "k")],
    "happy": [(1, 1, "k"), (0, 2, "k"), (2, 2, "k")],
    "heart": [(0, 0, "H"), (2, 0, "H"), (0, 1, "H"), (1, 1, "H"), (2, 1, "H"), (1, 2, "H")],
    "star": [(1, 0, "Y"), (0, 1, "Y"), (1, 1, "Y"), (2, 1, "Y"), (1, 2, "Y")],
    "wide": [(0, 0, "W"), (1, 0, "W"), (2, 0, "k"), (0, 1, "W"), (1, 1, "k"), (2, 1, "k"), (0, 2, "k"), (1, 2, "k"), (2, 2, "k")],
}
MOUTHS = {
    "smile": [(0, 0, "k"), (3, 0, "k"), (1, 1, "k"), (2, 1, "k")],
    "sing_s": [(1, 0, "k"), (2, 0, "k"), (1, 1, "k"), (2, 1, "k")],
    "sing_l": [(1, 0, "k"), (2, 0, "k"), (0, 1, "k"), (1, 1, "T"), (2, 1, "T"), (3, 1, "k"), (1, 2, "k"), (2, 2, "k")],
    "sing_w": [(0, 0, "k"), (1, 0, "k"), (2, 0, "k"), (3, 0, "k"), (0, 1, "k"), (1, 1, "T"), (2, 1, "T"), (3, 1, "k")],
    "tongue": [(0, 0, "k"), (1, 0, "k"), (2, 0, "k"), (3, 0, "k"), (1, 1, "T"), (2, 1, "T"), (1, 2, "T")],
    "kiss": [(1, 0, "p"), (2, 0, "p"), (1, 1, "p"), (2, 1, "p")],
    "cat": [(0, 0, "k"), (1, 1, "k"), (2, 0, "k"), (3, 1, "k"), (4, 0, "k")],
    "o": [(1, 0, "k"), (2, 0, "k"), (0, 1, "k"), (3, 1, "k"), (1, 2, "k"), (2, 2, "k")],
    "line": [(0, 0, "k"), (1, 0, "k"), (2, 0, "k"), (3, 0, "k")],
}


def closeup(left="open", right=None, mouth="smile", cheeks=1, extras=()):
    c = blank()
    for y, row in enumerate(FACE_BODY):
        for x, ch in enumerate(row):
            if ch != ".":
                c[y][x] = ch
    for ex, eye in ((3, left), (10, right or left)):
        for dx, dy, ch in EYES[eye]:
            put(c, ex + dx, 6 + dy, ch)
    for y in range(10, 10 + cheeks):
        for x in (1, 2, 13, 14)[:4 if cheeks else 0]:
            if cheeks == 2 or x in (2, 13):
                put(c, x, y, "p")
    mx = 6 if mouth != "cat" else 5
    for dx, dy, ch in MOUTHS[mouth]:
        put(c, mx + dx, 11 + dy, ch)
    for kind, x, y in extras:
        if kind == "note":
            note(c, x, y)
        elif kind == "heart":
            heart(c, x, y)
        elif kind == "sparkle":
            put(c, x, y, "S")
    return c


def zoom(src, cx, cy, scale):
    c = blank()
    for y in range(W):
        for x in range(W):
            sx = int(round(cx + (x - 7.5) / scale)); sy = int(round(cy + (y - 7.5) / scale))
            if 0 <= sx < W and 0 <= sy < W:
                c[y][x] = src[sy][sx]
    return c


wide = blank(); ground(wide); hero(wide, HX, HY, "n", "open", "smile")
SING = [
    closeup("open", mouth="sing_s", extras=[("note", 1, 1)]),
    closeup("happy", mouth="sing_l", extras=[("note", 13, 0)]),
    closeup("happy", mouth="sing_w", extras=[("note", 14, 2)]),
    closeup("open", mouth="o", extras=[("note", 1, 0)]),
    closeup("blink", mouth="sing_l", extras=[("note", 13, 1)]),
    closeup("happy", mouth="sing_s"),
    closeup("star", mouth="sing_w", extras=[("sparkle", 0, 3), ("sparkle", 15, 3)]),
    closeup("happy", mouth="smile"),
]
CUTE = [
    closeup("open", mouth="smile"),
    closeup("open", "blink", mouth="tongue"),
    closeup("heart", mouth="smile", extras=[("heart", 0, 0)]),
    closeup("happy", mouth="cat", cheeks=2),
    closeup("wide", mouth="o"),
    closeup("blink", mouth="kiss", extras=[("heart", 13, 1)]),
    closeup("look_l", mouth="line", cheeks=2),
    closeup("happy", mouth="tongue", cheeks=2),
]
for energy, faces in ((0.8, SING), (0.55, CUTE)):
    s = scene("cut", energy, on_beat=True, loop_from=3)
    for z in (1.0, 1.6, 2.4):
        add(s, zoom(wide, HX + 4, HY + 7, z), 160)
    for f in faces * 2:
        add(s, f, 480)

# 8. Sunset
s = scene("fade", 0.15)
SKY = ["D", "D", "D", "e", "e", "e", "o", "o", "o", "a", "a", "a", "a", "a"]
for t in range(28):
    c = blank()
    for y, ch in enumerate(SKY):
        for x in range(W):
            c[y][x] = ch
    sy = 9 + t // 7
    for dx, dy in [(1, 0), (2, 0), (0, 1), (1, 1), (2, 1), (3, 1), (0, 2), (1, 2), (2, 2), (3, 2)]:
        if sy + dy <= 13:
            put(c, 11 + dx, sy + dy, "y")
    for bx0, by in [(0, 2), (5, 4)]:
        bx = (bx0 + t // 2) % 18 - 1
        put(c, bx, by + (t % 2), "W"); put(c, bx + 1, by + 1 - (t % 2), "W"); put(c, bx + 2, by + (t % 2), "W")
    c[14] = list("gggggggggggggggg") if False else c[14]
    ground(c)
    hero(c, HX, HY, "n", "blink" if t % 9 == 8 else "open", "smile"); add(s, c, 170)

# 9. Night: stars, fireflies, yawn, sleep
s = scene("fade", 0.05)
stars = [(1, 1), (5, 0), (9, 2), (3, 4), (14, 5), (12, 1), (7, 5)]
flies = [(1, 9), (13, 11), (11, 8)]
for t in range(44):
    c = blank(); ground(c, "G")
    for dx, dy in [(1, 0), (2, 0), (0, 1), (0, 2), (1, 3), (2, 3)]:
        put(c, 12 + dx, 1 + dy, "m")
    for i, (sx, sy) in enumerate(stars):
        if (t + i * 3) % 7 != 0:
            put(c, sx, sy, "S")
    for i, (fx, fy) in enumerate(flies):
        x = fx + int(round(1.5 * math.sin(t / 4 + i)))
        y = fy + int(round(math.cos(t / 3 + i)))
        if (t + i) % 5 != 0:
            put(c, x, y, "L")
    if t < 8:
        eyes, mouth = "open", "smile"
    elif t < 14:
        eyes, mouth = "blink", "yawn"
    elif t < 18:
        eyes, mouth = "open", "smile"
    else:
        eyes, mouth = "sleep", "o"
    hero(c, HX, HY + (1 if t >= 18 and t % 6 < 3 else 0), "n" if t < 18 else "n", eyes, mouth)
    if t >= 20:
        zy = 6 - (t - 20) % 7
        zee(c, 12, zy)
    add(s, c, 180)

# 10. Morning, wave goodbye, hop off
s = scene("fade", 0.35)
for t in range(8):
    c = blank(); ground(c); sun(c, 0, 7 - t // 2, t % 2 == 0)
    hero(c, HX, HY, "n", "sleep" if t < 3 else "open", "o" if t < 5 else "smile"); add(s, c, 220)
c = blank(); ground(c); sun(c, 0, 3, True); hero(c, HX + 1, HY - 2, "t", "blink", "yawn"); add(s, c, 500)
for k in range(6):
    c = blank(); ground(c); sun(c, 0, 3, k % 2 == 0)
    hero(c, HX, HY, "n", "happy", "grin", arms="wave_up" if k % 2 == 0 else "wave_mid"); add(s, c, 220)
x = HX
for k in range(4):
    c = blank(); ground(c); sun(c, 0, 3, True); hero(c, x - 1, HY + 3, "s", "right", "smile"); add(s, c, 100)
    x += 3
    c = blank(); ground(c); sun(c, 0, 3, False); hero(c, x, HY - 2, "n", "right", "smile"); add(s, c, 140)
c = blank(); ground(c); sun(c, 0, 3, True); add(s, c, 800)

for sc in scenes:
    for f in sc["frames"]:
        assert len(f) == 16 and all(len(r) == 16 for r in f), f
        for r in f:
            for ch in r:
                assert ch == "." or ch in PAL, ch

GLOW = {"2fae3a": "bass", "1d9a2a": "sub", "9aa4b0": "mid", "5d6670": "lowmid", "ffc81a": "highmid", "ffe600": "highmid", "25d04a": "bass", "3a5bff": "low", "ff2a2a": "bass", "ff8a00": "low"}
PARTICLES = [{"kind": "rain", "color": "4fc3ff", "band": "high", "density": 1.0}, {"kind": "rain", "color": "bfe6ff", "band": "air", "density": 0.35}]
show = {"palette": PAL, "loop": True, "scenes": scenes, "react_layers": {"bounce": BOUNCE, "sway": SWAY, "glow": GLOW, "particles": PARTICLES}, "director": "match"}
json.dump(show, open(OUT, "w"))
total = sum(sum(sc["durations"]) for sc in scenes) / 1000
print(f"{len(scenes)} scenes, {sum(len(sc['frames']) for sc in scenes)} frames, {total:.1f} s")
if "--print" in sys.argv:
    for i in (6, 8, 9):
        print(f"scene {i + 1}")
        print("\n".join(scenes[i]["frames"][len(scenes[i]["frames"]) // 2]))
        print()
