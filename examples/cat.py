"""Disco Cat: an orange tabby who dances, DJs, sings and naps, in ten scenes that follow the music.

Usage: python3 cat.py OUT.json [--print]
The cat's colours are tagged to bounce on kicks and its tail to sway on snares.
"""
import json, math, sys

OUT = sys.argv[1]
W = 16
PAL = {
    # cat (bounces)
    "O": "ff9a2e", "d": "c8641e", "w": "fff1dc", "k": "000000", "i": "ff9fc0", "p": "ff6f9a",
    "G": "8cff5a", "T": "e0405a", "h": "c8d0dc", "u": "5a5a7a", "U": "ff3b6b",
    # tail (sways)
    "t": "f08a2a",
    # night and city
    "D": "0b1236", "N": "1a2766", "M": "fff2b0", "Y": "ffe600", "b": "191630", "l": "ffcf5a", "B": "2a2450",
    # stage
    "q": "12081f", "j": "2a1a48", "S": "e8f0ff", "n": "8a90b0",
    "R": "ff2a2a", "A": "ff8a00", "E": "25d04a", "V": "3a5bff", "P": "c040ff", "C": "20e0ff",
    # plain backdrops: background, halo, floor
    "1": "0e0820", "2": "24143e", "3": "060e26", "4": "13224a", "5": "05191c", "6": "0f343a", "7": "1c0612", "8": "3a1028",
    # props
    "H": "ff3b6b", "z": "8fd8ff", "x": "6a4428", "c": "34344a", "r": "ff1e3c", "y": "7a3ad8", "m": "4a3a8a",
}
BOUNCE = ["ff9a2e", "c8641e", "fff1dc", "ff9fc0", "ff6f9a", "8cff5a", "e0405a", "c8d0dc", "5a5a7a", "ff3b6b"]
SWAY = ["f08a2a"]

# The cat is a rig: head, torso, legs, arms and tail, so poses can squash, stretch, sway the hips and bob the head.
HEAD = [
    ".OO....OO.",
    ".OiO..OiO.",
    "OOOOddOOOO",
    "OOOOOOOOOO",
    "OOOOOOOOOO",
    "OwwwwwwwwO",
    ".OwwwwwwO.",
]
HEAD_BACK = [
    ".OO....OO.",
    ".OOO..OOO.",
    "OOOOddOOOO",
    "OOOOddOOOO",
    "OOOOddOOOO",
    "OOOOOOOOOO",
    ".OOOddOOO.",
]
TORSO = {
    "front": ["..OOOOOO..", ".OOwwwwOO.", ".OdwwwwdO.", ".OOwwwwOO."],
    "back": ["..OOOOOO..", ".OOOddOOO.", ".OOOOOOOO.", ".OOOddOOO."],
    "squash": ["..OOOOOO..", "OOOwwwwOOO", "OOdwwwwdOO"],
    "squash_back": ["..OOOOOO..", "OOOOddOOOO", "OOOOOOOOOO"],
}
LEGS = {
    "stand": ["..OdOOdO..", "..ww..ww.."],
    "squash": [".OOdOOdOO.", "ww......ww"],
    "stretch": ["..OdOOdO..", "..O....O..", "..w....w.."],
    "kick_r": ["..OdOOdOO.", "..O.....Ow", "..w......."],
    "kick_l": [".OOdOOdO..", "wO.....O..", ".......w.."],
    "tiptoe": ["..OdOOdO..", "...O..O...", "...w..w..."],
}
CX, FEET = 3, 14  # standing spot and the row the feet rest on

# Arm pixels: shoulders at (0, 1) and (9, 1) relative to the torso's top-left. The last pixel of each arm is a white paw.
ARMS = {
    "down": [[(0, 2), (0, 3)], [(9, 2), (9, 3)]],
    "out": [[(-1, 1), (-2, 1)], [(10, 1), (11, 1)]],
    "up": [[(-1, 0), (-1, -1), (-1, -2)], [(10, 0), (10, -1), (10, -2)]],
    "v": [[(-1, 0), (-2, -1), (-3, -2)], [(10, 0), (11, -1), (12, -2)]],
    "left_up": [[(-1, 0), (-2, -1), (-2, -2)], [(9, 2), (10, 3)]],
    "right_up": [[(0, 2), (-1, 3)], [(10, 0), (11, -1), (11, -2)]],
    "point_r": [[(0, 2), (-1, 3)], [(10, 0), (11, -1), (12, -2), (13, -3)]],
    "point_l": [[(-1, 0), (-2, -1), (-3, -2), (-4, -3)], [(9, 2), (10, 3)]],
    "hips": [[(-1, 1), (-1, 2), (0, 3)], [(10, 1), (10, 2), (9, 3)]],
    "clap": [[(-1, 0), (0, -1), (1, -2)], [(10, 0), (9, -1), (8, -2)]],
    "roof": [[(-1, 0), (-1, -1), (0, -2)], [(10, 0), (10, -1), (9, -2)]],
    "paws": [[(1, 1), (2, 1)], [(8, 1), (7, 1)]],
    "swing_l": [[(-1, 1), (-2, 2), (-3, 2)], [(10, 1), (10, 2), (9, 2)]],
    "swing_r": [[(-1, 1), (-1, 2), (0, 2)], [(10, 1), (11, 2), (12, 2)]],
    "wave_r": [[(-1, 1), (-2, 2)], [(10, 1), (11, 0), (11, -1)]],
}
# Tail pixels relative to the torso's top-left; the hips sit at row 3.
TAILS = {
    "r": [(9, 3), (10, 3), (11, 2), (11, 1), (12, 0)],
    "l": [(0, 3), (-1, 3), (-2, 2), (-2, 1), (-3, 0)],
    "up": [(8, 4), (9, 4), (10, 3), (10, 2), (10, 1), (9, 0)],
    "down": [(9, 4), (10, 5), (11, 5), (12, 4)],
    "mid": [(4, 4), (5, 5), (5, 6), (6, 7)],
    "r_up": [(9, 4), (10, 3), (10, 2), (10, 1), (11, 0)],
    "l_up": [(0, 4), (-1, 3), (-1, 2), (-1, 1), (-2, 0)],
}


def blank(fill="."):
    return [[fill] * W for _ in range(W)]


def put(c, x, y, ch):
    if 0 <= x < W and 0 <= y < W:
        c[y][x] = ch


def stamp(c, x, y, rows_):
    for ry, row in enumerate(rows_):
        for rx, ch in enumerate(row):
            if ch != ".":
                put(c, x + rx, y + ry, ch)


def face_features(head, eyes, mouth):
    rows_ = [list(r) for r in head]

    def s(r, cc, ch):
        if rows_[r][cc] != ".":
            rows_[r][cc] = ch
    for ex in (2, 7):
        inward = 1 if ex == 2 else -1
        if eyes == "open":
            s(3, ex, "G"); s(4, ex, "k")
        elif eyes == "blink":
            s(4, ex, "k"); s(4, ex + inward, "k")
        elif eyes == "happy":
            s(3, ex, "k"); s(4, ex - 1, "k"); s(4, ex + 1, "k")
        elif eyes in ("left", "right"):
            dx = -1 if eyes == "left" else 1
            s(3, ex + dx, "G"); s(4, ex + dx, "k")
        elif eyes == "wide":
            s(3, ex, "G"); s(4, ex, "G"); s(3, ex + inward, "k"); s(4, ex + inward, "k")
        elif eyes == "heart":
            s(3, ex - 1, "U"); s(3, ex + 1, "U"); s(4, ex, "U")
    s(5, 4, "p"); s(5, 5, "p")
    if mouth == "smile":
        s(6, 3, "k"); s(6, 6, "k")
    elif mouth == "w":
        s(6, 3, "k"); s(6, 6, "k"); s(5, 3, "k"); s(5, 6, "k")
    elif mouth == "o":
        s(6, 4, "k"); s(6, 5, "k")
    elif mouth == "open":
        s(6, 3, "k"); s(6, 4, "T"); s(6, 5, "T"); s(6, 6, "k")
    return ["".join(r) for r in rows_]


def cat(c, x, eyes="open", mouth="smile", arms="down", tail="r", stance="stand", hip=0, head=(0, 0),
        view="front", phones=False, lift=0):
    """Draws the cat standing at column x with its feet on FEET - lift."""
    legs = LEGS[stance]
    squash = stance == "squash"
    torso = TORSO[("squash" if squash else view) + ("_back" if squash and view == "back" else "")]
    feet = FEET - lift
    leg_top = feet - len(legs) + 1
    torso_top = leg_top - len(torso)
    tx = x + hip
    if isinstance(tail, (int, float)):
        tail = ("l", "l_up", "r_up", "r")[min(3, max(0, int(round((tail + 1) * 1.5))))]
    if tail:
        for i, (px, py) in enumerate(TAILS[tail]):
            put(c, tx + px, torso_top + py, "d" if i == len(TAILS[tail]) - 1 else "t")
    stamp(c, x, leg_top, legs)
    stamp(c, tx, torso_top, torso)
    hx, hy = tx + head[0], torso_top - 6 + head[1]
    stamp(c, hx, hy, HEAD_BACK if view == "back" else face_features(HEAD, eyes, mouth))
    if view == "front":
        for wx in (-1, 10):
            put(c, hx + wx, hy + 4, "h"); put(c, hx + wx, hy + 6, "h")
    if phones:
        for px in range(1, 9):
            put(c, hx + px, hy + 1 if px in (1, 8) else hy, "u")
        for py in (3, 4):
            put(c, hx, hy + py, "U"); put(c, hx + 9, hy + py, "U")
    if isinstance(arms, tuple):
        for side, angle in ((-1, arms[0]), (1, arms[1])):
            a = math.radians(angle)
            sx = -0.6 if side < 0 else 9.6
            pts = []
            for r in (0, 1.1, 2.2, 3.2):
                p = (int(math.floor(sx + side * math.cos(a) * r + 0.5)), int(math.floor(1.4 - math.sin(a) * r + 0.5)))
                if p not in pts:
                    pts.append(p)
            for i, (ax, ay) in enumerate(pts):
                put(c, tx + ax, torso_top + ay, "w" if i == len(pts) - 1 else "d")
    elif arms:
        for arm in ARMS[arms]:
            for i, (ax, ay) in enumerate(arm):
                put(c, tx + ax, torso_top + ay, "w" if i == len(arm) - 1 else "d")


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


# Plain backdrops: a dark wall, a soft halo that breathes on the beat, and a coloured floor.
THEMES = [("1", "2", "P"), ("3", "4", "C"), ("5", "6", "E"), ("7", "8", "R")]


def plain(c, theme=0, pulse=0.0):
    bg, halo, floor = THEMES[theme % len(THEMES)]
    r = 6.2 + pulse
    for y in range(W):
        for x in range(W):
            c[y][x] = halo if ((x - 7.5) ** 2 + ((y - 8.5) * 1.1) ** 2) <= r * r else bg
    for x in range(W):
        c[15][x] = floor


def note(c, x, y, ch="Y"):
    put(c, x, y, ch); put(c, x + 1, y, ch); put(c, x + 1, y + 1, ch); put(c, x, y + 2, ch); put(c, x + 1, y + 2, ch)


def heart(c, x, y):
    put(c, x, y, "H"); put(c, x + 2, y, "H")
    for dx in range(3):
        put(c, x + dx, y + 1, "H")
    put(c, x + 1, y + 2, "H")


def zee(c, x, y):
    put(c, x, y, "z"); put(c, x + 1, y, "z"); put(c, x + 1, y + 1, "z"); put(c, x, y + 2, "z"); put(c, x + 1, y + 2, "z")


# Dance moves are continuous: each gives arm angles and body amounts at any beat time b, sampled four times per beat.
def smooth(x):
    x = max(0.0, min(1.0, x))
    return x * x * (3 - 2 * x)


def wave_sin(b, beats=2.0, shift=0.0):
    return math.sin(2 * math.pi * (b - shift) / beats)


def groove(b):
    return dict(L=-60 + 30 * wave_sin(b), R=-60 - 30 * wave_sin(b), hip=1.0, bounce=1.0, tail=1.0)


def roof(b):
    pump = 95 + 25 * math.cos(2 * math.pi * (b % 1))
    return dict(L=pump, R=pump, hip=0.4, bounce=1.0, tail=0.6)


def seesaw(b):
    return dict(L=25 + 55 * wave_sin(b), R=25 - 55 * wave_sin(b), hip=1.0, bounce=0.8, tail=1.0)


def point(b):
    k = int(b // 2) % 2
    u = smooth((b % 2) / 0.6)
    a, z = (-55, 60), (60, -55)
    src, dst = (z, a) if k == 0 else (a, z)
    side = (2 * u - 1) * (1 if k == 0 else -1)
    return dict(L=src[0] + (dst[0] - src[0]) * u, R=src[1] + (dst[1] - src[1]) * u, hip=side, hip_fixed=True,
                bounce=0.7, tail=0.8, look="right" if side > 0.3 else "left" if side < -0.3 else "open")


def clap(b):
    near = smooth(1 - abs((b % 2) - 1) / 0.6)
    return dict(L=-35 + 165 * near, R=-35 + 165 * near, hip=1.0, bounce=0.9, tail=1.0, mouth="o" if near > 0.8 else "w")


def jump(b):
    """Two counts: crouch to load up, then spring on the next downbeat and land on its and."""
    p = b % 2
    if p < 1:
        load = smooth(p / 0.75)
        return dict(L=-60 - 30 * load, R=-60 - 30 * load, hip=0, bounce=0, tail=0.3, force="squash", eyes="wide", mouth="o")
    if p < 1.5:
        return dict(L=115, R=115, hip=0, bounce=0, tail=0.0, force="stretch", lift=1, eyes="happy", mouth="open")
    return dict(L=40, R=40, hip=0, bounce=0, tail=-0.4, force="squash" if p < 1.75 else "stand", eyes="happy", mouth="w")


MOVES = {"groove": groove, "roof": roof, "seesaw": seesaw, "point": point, "clap": clap, "jump": jump}


def pose_at(routine, b):
    """Blends into each new move over one beat so arms and hips glide instead of snapping."""
    start = 0
    prev = None
    for name, beats in routine:
        if b < start + beats:
            cur = MOVES[name](b - start)
            if prev and b - start < 1 and "force" not in cur:
                old = MOVES[prev[0]](b - start + prev[1])
                u = smooth(b - start)
                for k in ("L", "R", "hip", "bounce", "tail"):
                    cur[k] = old.get(k, 0) + (cur.get(k, 0) - old.get(k, 0)) * u
            return cur
        prev = (name, beats)
        start += beats
    return MOVES[routine[-1][0]](b - start)


def body_at(m, b, lag=0.0):
    """Stance and hip position at beat time b: stretched on the beat, squashed on the and."""
    if "force" in m and lag == 0:
        return m["force"], 0
    s = -math.cos(2 * math.pi * (b % 1)) * m.get("bounce", 1)
    stance = "stretch" if s < -0.5 else "squash" if s > 0.5 else "stand"
    hip = m["hip"] if m.get("hip_fixed") else m["hip"] * wave_sin(b)
    return stance, int(round(hip))


def dance_frame(c, routine, b, theme, face=None):
    m = pose_at(routine, b)
    stance, hip = body_at(m, b)
    lag_m = pose_at(routine, max(b - 0.25, 0))
    lag_stance, lag_hip = body_at(lag_m, max(b - 0.25, 0), lag=0.25)
    head = (lag_hip - hip, 1 if lag_stance == "squash" else 0)
    beat_phase = b % 1
    count = int(b) % 8
    eyes = m.get("eyes") or m.get("look") or ("happy" if beat_phase < 0.25 and count in (0, 4) else "blink" if abs(b % 8 - 3.5) < 0.1 else "open")
    mouth = m.get("mouth") or ("open" if beat_phase < 0.25 and count in (0, 4) else "w")
    if face:
        eyes, mouth = face(b, eyes, mouth)
    plain(c, theme, 0.6 if beat_phase < 0.25 else 0)
    cat(c, CX, eyes, mouth, (m["L"], m["R"]), m.get("tail", 1) * wave_sin(b, shift=0.5), stance, hip, head, lift=m.get("lift", 0))


def dance_scene(routine, theme, energy, transition="cut", loops=2, face=None, extra=None):
    s = scene(transition, energy, on_beat=True)
    s["steps_per_beat"] = 4
    beats = sum(n for _, n in routine)
    for _ in range(loops):
        for q in range(beats * 4):
            b = q / 4
            c = blank()
            dance_frame(c, routine, b, theme, face)
            if extra:
                extra(c, b)
            add(s, c, 125)
    return s


# 1. Walk on: a relaxed strut into the light
s = scene("fade", 0.3)
for i, x in enumerate(range(-10, CX + 1)):
    c = blank(); plain(c, 0)
    step = i % 2
    cat(c, x, "right", "w", (-60 + 25 * (1 if step else -1), -60 - 25 * (1 if step else -1)), 0.8 if step else -0.8,
        "stand" if step else "tiptoe", head=(0, step))
    add(s, c, 170)
for eyes, ms in (("open", 500), ("blink", 120), ("open", 400), ("happy", 600)):
    c = blank(); plain(c, 0); cat(c, CX, eyes, "w", "paws", 0.6); add(s, c, ms)

# 2. Easy groove: arms swing low, hips sway, head nods a quarter beat behind
dance_scene([("groove", 8)], 0, 0.45, "dissolve")

# 3 to 6. Dance routines, eight counts each, on different coloured floors
dance_scene([("groove", 4), ("seesaw", 4)], 1, 0.7)
dance_scene([("roof", 4), ("point", 2), ("jump", 2)], 2, 0.85)
dance_scene([("clap", 4), ("seesaw", 2), ("jump", 2)], 3, 0.95)
dance_scene([("point", 4), ("roof", 2), ("jump", 2)], 1, 1.0)


# 7. Sleepy sway: sitting, eyes closed, rocking slowly
def sleepy(c, b):
    if int(b * 2) % 4 < 2:
        zee(c, 13, 3 - int(b) % 3)


sleep_routine = [("groove", 8)]
s = scene("fade", 0.08, on_beat=True)
s["steps_per_beat"] = 2
for q in range(32):
    b = q / 2
    c = blank(); plain(c, 1)
    hip = int(round(0.9 * wave_sin(b, beats=4)))
    lag = int(round(0.9 * wave_sin(b - 0.5, beats=4)))
    cat(c, CX, "blink", "o", "paws", 0.4 * wave_sin(b, beats=4), "squash", hip, (lag - hip, 1))
    sleepy(c, b)
    add(s, c, 250)

# 6 and 7. Close-ups: the camera pushes in on the face, then it sings or pulls cute faces
def big_head():
    c = blank("q")
    for y in range(W):
        for x in range(W):
            if ((x - 7.5) / 7.6) ** 2 + ((y - 9.6) / 6.6) ** 2 <= 1:
                c[y][x] = "O"
    for side in (0, 1):
        for y in range(0, 6):
            for x in range(0, 6):
                if x >= y // 2 and x <= 5 - y // 3 and y >= x - 2 and 1 <= x:
                    xx = x if side == 0 else 15 - x
                    if c[y][xx] == "q":
                        c[y][xx] = "O"
        for y, x in ((2, 2), (3, 2), (3, 3), (4, 3)):
            xx = x if side == 0 else 15 - x
            c[y][xx] = "i"
    for x in (6, 7, 8, 9):
        c[4][x] = "d"
    for x in (7, 8):
        c[5][x] = "d"
    for y in range(W):
        for x in range(W):
            if ((x - 7.5) / 4.2) ** 2 + ((y - 12.6) / 2.6) ** 2 <= 1 and c[y][x] == "O":
                c[y][x] = "w"
    return c


BIG_EYES = {
    "open": [(0, 0, "G"), (1, 0, "G"), (2, 0, "G"), (0, 1, "G"), (1, 1, "k"), (2, 1, "G"), (0, 2, "G"), (1, 2, "k"), (2, 2, "G"), (0, 0, "S")],
    "look_l": [(0, 0, "S"), (1, 0, "G"), (2, 0, "G"), (0, 1, "k"), (1, 1, "G"), (2, 1, "G"), (0, 2, "k"), (1, 2, "G"), (2, 2, "G")],
    "blink": [(0, 2, "k"), (1, 2, "k"), (2, 2, "k")],
    "happy": [(1, 1, "k"), (0, 2, "k"), (2, 2, "k")],
    "heart": [(0, 0, "U"), (2, 0, "U"), (0, 1, "U"), (1, 1, "U"), (2, 1, "U"), (1, 2, "U")],
    "wide": [(0, 0, "G"), (1, 0, "k"), (2, 0, "G"), (0, 1, "k"), (1, 1, "k"), (2, 1, "k"), (0, 2, "G"), (1, 2, "k"), (2, 2, "G"), (0, 0, "S")],
    "star": [(1, 0, "Y"), (0, 1, "Y"), (1, 1, "Y"), (2, 1, "Y"), (1, 2, "Y")],
    "squint": [(0, 1, "k"), (1, 2, "k"), (2, 1, "k")],
}
BIG_MOUTHS = {
    "w": [(0, 0, "k"), (1, 1, "k"), (2, 0, "k"), (3, 1, "k"), (4, 0, "k")],
    "sing_s": [(1, 0, "k"), (2, 0, "k"), (3, 0, "k"), (1, 1, "T"), (2, 1, "T"), (3, 1, "T")],
    "sing_l": [(0, 0, "k"), (1, 0, "k"), (2, 0, "k"), (3, 0, "k"), (4, 0, "k"), (1, 1, "T"), (2, 1, "T"), (3, 1, "T"), (2, 2, "T")],
    "o": [(1, 0, "k"), (2, 0, "k"), (3, 0, "k"), (2, 1, "k")],
    "mlem": [(0, 0, "k"), (1, 1, "k"), (2, 0, "k"), (3, 1, "k"), (4, 0, "k"), (2, 1, "T"), (2, 2, "T")],
    "flat": [(1, 0, "k"), (2, 0, "k"), (3, 0, "k")],
}


def face(left="open", right=None, mouth="w", blush=True, extras=()):
    c = big_head()
    for ex, eye in ((3, left), (10, right or left)):
        for dx, dy, ch in BIG_EYES[eye]:
            put(c, ex + dx, 7 + dy, ch)
    put(c, 7, 11, "p"); put(c, 8, 11, "p")
    for dx, dy, ch in BIG_MOUTHS[mouth]:
        put(c, 5 + dx, 12 + dy, ch)
    if blush:
        for x in (2, 13):
            put(c, x, 11, "p")
    for x0, dir_ in ((0, 1), (15, -1)):
        put(c, x0, 11, "h"); put(c, x0 + dir_, 11, "h"); put(c, x0, 13, "h")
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
            c[y][x] = src[sy][sx] if 0 <= sx < W and 0 <= sy < W else "q"
    return c


wide = blank(); plain(wide, 0); cat(wide, CX, "open", "w", (-60, -60), 1.0)
SING = [
    face("open", mouth="sing_s", extras=[("note", 0, 0)]),
    face("happy", mouth="sing_l", extras=[("note", 14, 1)]),
    face("happy", mouth="sing_l", extras=[("note", 13, 0)]),
    face("open", mouth="o", extras=[("note", 0, 1)]),
    face("blink", mouth="sing_l", extras=[("note", 14, 0)]),
    face("happy", mouth="sing_s"),
    face("star", mouth="sing_l", extras=[("sparkle", 0, 4), ("sparkle", 15, 4)]),
    face("happy", mouth="w"),
]
CUTE = [
    face("open", mouth="w"),
    face("open", "blink", mouth="mlem"),
    face("heart", mouth="w", extras=[("heart", 0, 0)]),
    face("squint", mouth="w"),
    face("wide", mouth="o", blush=False),
    face("blink", mouth="mlem", extras=[("heart", 13, 0)]),
    face("look_l", mouth="flat"),
    face("happy", mouth="mlem"),
]
for energy, faces in ((0.6, SING),):
    s = scene("cut", energy, on_beat=True, loop_from=3)
    for z in (1.0, 1.6, 2.4):
        add(s, zoom(wide, CX + 4.5, 6, z), 160)
    for f in faces * 2:
        add(s, f, 480)

# 9. Finale: everything together
dance_scene([("seesaw", 2), ("clap", 2), ("point", 2), ("jump", 2)], 2, 0.9, "dissolve")

for sc in scenes:
    for f in sc["frames"]:
        assert len(f) == 16 and all(len(r) == 16 for r in f), f
        for r in f:
            for ch in r:
                assert ch == "." or ch in PAL, ch

show = {"palette": PAL, "loop": True, "scenes": scenes, "react_layers": {"bounce": BOUNCE, "sway": SWAY}, "director": "match"}
json.dump(show, open(OUT, "w"))
total = sum(sum(sc["durations"]) for sc in scenes) / 1000
print(f"{len(scenes)} scenes, {sum(len(sc['frames']) for sc in scenes)} frames, {total:.1f} s")
if "--print" in sys.argv:
    for i, k in ((0, -1), (2, 2), (3, 4), (4, 1), (5, 5), (6, 5), (8, 3)):
        print(f"scene {i + 1}")
        print("\n".join(scenes[i]["frames"][k]))
        print()
