#!/usr/bin/env python3
"""Generates claude-says-hi.json: one continuous Claude mascot performance with no text breaks.

The mascot walks in, waves, types, thinks, gets an idea, drinks coffee, dances, sends hearts,
dozes off, wakes up, celebrates and walks away. Every action flows into the next.
"""
import json
import os

PALETTE = {
    ".": "000000",
    "o": "e8673a",  # body
    "w": "ffffff",  # mouth, bubble text, mug
    "g": "30d158",  # speech bubble, check mark
    "p": "ff2d55",  # hearts
    "y": "ffd60a",  # bulb, sparkles, exclamation
    "d": "5a4310",  # unlit bulb
    "s": "8e8e93",  # metal, dust, keyboard
    "k": "3a3a3c",  # laptop frame
    "c": "64d2ff",  # code on screen
    "m": "8b4513",  # coffee
    "l": "636366",  # steam
    "v": "bf5af2",  # music notes, z's
}


def blank():
    return [["."] * 16 for _ in range(16)]


def put(c, x, y, ch):
    if 0 <= x < 16 and 0 <= y < 16:
        c[y][x] = ch


def stamp(c, x, y, art, ch=None):
    for dy, row in enumerate(art):
        for dx, a in enumerate(row):
            if a != ".":
                put(c, x + dx, y + dy, ch or a)


ARMS = {
    "down": [(-1, 0), (-2, 0)],
    "up": [(-1, -1), (-2, -2), (-2, -3)],
    "reach": [(-1, 1), (-2, 2)],
    "tap": [(-1, 1), (-2, 1)],
    "chin": [(-1, 0), (-1, -1)],
}

EYES = {
    "open": [(2, 0), (2, 1), (7, 0), (7, 1)],
    "blink": [(1, 1), (2, 1), (7, 1), (8, 1)],
    "happy": [(1, 1), (2, 0), (3, 1), (6, 1), (7, 0), (8, 1)],
    "up": [(2, -1), (2, 0), (7, -1), (7, 0)],
    "right": [(3, 0), (3, 1), (8, 0), (8, 1)],
    "left": [(1, 0), (1, 1), (6, 0), (6, 1)],
    "wink": [(1, 1), (2, 0), (3, 1), (7, 0), (7, 1)],
    "wide": [(1, 0), (2, 0), (1, 1), (2, 1), (7, 0), (8, 0), (7, 1), (8, 1)],
}


def mascot(c, x, y=6, eyes="open", mouth="smile", arm_l="down", arm_r="down", legs=0, crouch=False):
    top = y + (1 if crouch else 0)
    for dy in range(7 - (1 if crouch else 0)):
        for dx in range(10):
            put(c, x + dx, top + dy, "o")
    ey = top + (1 if crouch else 2)
    for ex, ey_ in EYES[eyes]:
        put(c, x + ex, ey + ey_, ".")
    my = top + (4 if crouch else 5)
    if mouth == "smile":
        put(c, x + 4, my, "w"); put(c, x + 5, my, "w")
    elif mouth == "open":
        for dx in (4, 5):
            put(c, x + dx, my - 1, "w"); put(c, x + dx, my, "w")
    elif mouth == "o":
        put(c, x + 4, my, "w")
    ay = top + (3 if crouch else 4)
    for dx, dy in ARMS[arm_l]:
        put(c, x + dx, ay + dy, "o")
    for dx, dy in ARMS[arm_r]:
        put(c, x + 9 - dx, ay + dy, "o")
    feet = [0, 2, 7, 9] if legs == 0 else [1, 3, 6, 8]
    for fx in feet:
        for ly in ([y + 7] if crouch else [y + 7, y + 8]):
            put(c, x + fx, ly, "o")


# Props

HEART_S = ["p.p", "ppp", ".p."]
HEART_B = [".p.p.", "ppppp", "ppppp", ".ppp.", "..p.."]
QMARK = ["www", "..w", ".ww", "...", ".w."]
BANG = ["y", "y", "y", ".", "y"]
NOTE_A = [".vv", ".v.", "vv.", "vv."]
NOTE_B = ["vv.", "v..", "v..", "vv."]
Z = ["vvv", ".v.", "vvv"]
CHECK = ["......g", ".....gg", "g...gg.", "gg.gg..", ".ggg...", "..g...."]


def bubble_hi(c, x=9, y=0, small=False):
    if small:
        stamp(c, x + 2, y + 2, ["gg", "gg"]); return
    stamp(c, x, y, [".ggggg.", "ggggggg", "ggggggg", "ggggggg", ".ggggg.", ".g....."])
    stamp(c, x + 1, y + 1, ["w.w.w", "www.w", "w.w.w"])


def bulb(c, lit, x=5, y=0):
    stamp(c, x, y, [".yyy.", "yyyyy", "yyyyy", ".yyy."], "y" if lit else "d")
    stamp(c, x + 1, y + 4, ["sss"])


def sparkle(c, x, y, phase):
    art = [[".y.", "yyy", ".y."], ["...", ".y.", "..."], ["y.y", "...", "y.y"]][phase % 3]
    stamp(c, x - 1, y - 1, art)


CODE_LINES = [["cc.", "c.c"], ["ccc", "c.."], [".cc", "cc."], ["c.c", "ccc"]]


def laptop(c, t):
    stamp(c, 12, 7, ["kkkk", "k..k", "k..k", "kkkk"])
    stamp(c, 13, 8, CODE_LINES[t % 4][0][:2].ljust(2, "."))
    stamp(c, 13, 9, CODE_LINES[t % 4][1][:2].ljust(2, "."))
    stamp(c, 10, 12, ["ssssss"])


def mug(c, x, y, steam_phase=None):
    stamp(c, x, y, ["mmm", "www", "www"])
    put(c, x + 3, y + 1, "w")
    if steam_phase is not None:
        stamp(c, x, y - 3, [["l..", ".l.", "l.."], [".l.", "l..", ".l."]][steam_phase % 2])


def dust(c):
    stamp(c, 0, 14, ["s..", ".s."]); stamp(c, 13, 14, ["..s", ".s."])


# Show builder


class Show:
    def __init__(self):
        self.frames, self.durations = [], []

    def add(self, ms, *drawers):
        c = blank()
        for d in drawers:
            d(c)
        self.frames.append(["".join(r) for r in c])
        self.durations.append(ms)

    def walk(self, x_from, x_to, ms=90, **kw):
        step = 1 if x_to >= x_from else -1
        for i, x in enumerate(range(x_from, x_to + step, step)):
            legs = i % 2
            self.add(ms, lambda c, x=x, legs=legs: mascot(c, x, y=6 - legs, legs=legs, **kw))


def build():
    s = Show()

    # Walk in and look around.
    s.walk(-11, 3)
    s.add(110, lambda c: mascot(c, 3, crouch=True))
    for eyes, ms in [("open", 500), ("left", 350), ("right", 350), ("open", 200), ("blink", 110), ("open", 300), ("happy", 400)]:
        s.add(ms, lambda c, e=eyes: mascot(c, 3, eyes=e))

    # Wave hello with a speech bubble.
    s.add(90, lambda c: (mascot(c, 3, eyes="happy"), bubble_hi(c, small=True)))
    for i in range(12):
        s.add(170, lambda c, i=i: (mascot(c, 3, eyes="happy", mouth="open" if i % 3 != 2 else "smile",
                                          arm_r="up" if i % 2 == 0 else "down"), bubble_hi(c)))

    # Shuffle left and type on a laptop.
    s.walk(3, 1, ms=110)
    for t in range(18):
        blink = t == 11
        s.add(130, lambda c, t=t, blink=blink: (laptop(c, t // 2),
              mascot(c, 1, eyes="blink" if blink else "right", mouth="smile" if t % 6 < 4 else "none",
                     arm_r="reach" if t % 2 == 0 else "tap")))

    # Stop and think.
    for t in range(10):
        s.add(160, lambda c, t=t: (laptop(c, 0), mascot(c, 1, eyes="up", mouth="none", arm_r="reach"),
                                   stamp(c, 5 + (t // 2) % 2, 0, QMARK)))

    # Idea: bulb flickers on, sparkles, two happy jumps.
    s.walk(1, 3, ms=110)
    s.add(400, lambda c: (mascot(c, 3, eyes="up", mouth="none"), bulb(c, False)))
    for lit, ms in [(True, 70), (False, 70), (True, 70), (False, 90)]:
        s.add(ms, lambda c, lit=lit: (mascot(c, 3, eyes="up", mouth="none"), bulb(c, lit)))
    for i in range(8):
        s.add(120, lambda c, i=i: (mascot(c, 3, eyes="happy", mouth="open"), bulb(c, True),
                                   sparkle(c, 2, 2, i), sparkle(c, 13, 1, i + 1), sparkle(c, 14, 5, i + 2)))
    for _ in range(2):
        s.add(140, lambda c: mascot(c, 3, eyes="happy", crouch=True))
        s.add(110, lambda c: (mascot(c, 3, y=4, eyes="happy", mouth="open", arm_l="up", arm_r="up", legs=1), sparkle(c, 1, 1, 1), sparkle(c, 14, 1, 1)))
        s.add(140, lambda c: (mascot(c, 3, y=3, eyes="happy", mouth="open", arm_l="up", arm_r="up", legs=1), sparkle(c, 1, 1, 0), sparkle(c, 14, 1, 0)))
        s.add(110, lambda c: (mascot(c, 3, y=4, eyes="happy", mouth="open", arm_l="up", arm_r="up", legs=1), sparkle(c, 1, 1, 2), sparkle(c, 14, 1, 2)))
        s.add(140, lambda c: (mascot(c, 3, eyes="happy", crouch=True), dust(c)))
    s.add(300, lambda c: mascot(c, 3, eyes="wink"))

    # Coffee break: mug comes up, sip, steam drifts.
    s.walk(3, 4, ms=120)
    for t in range(16):
        sip = 4 <= t % 8 < 7
        s.add(170, lambda c, t=t, sip=sip: (
            mascot(c, 4, eyes="happy" if sip else "open", mouth="none" if sip else "smile", arm_l="up" if sip else "down"),
            mug(c, 0, 6 if sip else 9, steam_phase=t)))
    s.add(250, lambda c: mascot(c, 4, eyes="happy", mouth="open"))

    # Dance: side steps, alternating arms, notes floating up.
    for t in range(24):
        x = [3, 4, 3, 2][t % 4]
        left_up = (t // 2) % 2 == 0
        s.add(150, lambda c, t=t, x=x, left_up=left_up: (
            mascot(c, x, y=6 - (t % 2), eyes="happy", mouth="open" if t % 4 < 2 else "smile",
                   arm_l="up" if left_up else "down", arm_r="down" if left_up else "up", legs=t % 2),
            stamp(c, 1, 4 - (t % 6), NOTE_A) if t % 12 < 6 else None,
            stamp(c, 12, 4 - ((t + 3) % 6), NOTE_B) if (t + 6) % 12 < 6 else None))

    # Hearts float up, then one big heart beats.
    starts = [(2, 0), (12, 6), (7, 12), (3, 18), (11, 22)]
    for t in range(32):
        def draw(c, t=t):
            mascot(c, 3, y=6 if (t // 4) % 2 == 0 else 5, eyes="happy",
                   arm_l="up" if t >= 26 else "down", arm_r="up" if t >= 26 else "down")
            if t >= 26:
                stamp(c, 5, 0, HEART_B) if t % 2 == 0 else stamp(c, 6, 1, HEART_S)
                return
            for hx, start in starts:
                age = t - start
                if 0 <= age < 7:
                    stamp(c, hx - 1, 3 - age, HEART_S)
        s.add(110, draw)

    # Doze off: eyes close, breathing, z's drift up.
    for eyes, ms in [("open", 300), ("blink", 250), ("open", 200), ("blink", 400)]:
        s.add(ms, lambda c, e=eyes: mascot(c, 3, eyes=e, mouth="none"))
    for t in range(20):
        s.add(180, lambda c, t=t: (mascot(c, 3, eyes="blink", mouth="o" if (t // 5) % 2 else "none", crouch=(t // 5) % 2 == 1),
                                   stamp(c, 11, 4 - (t % 5), Z) if t % 10 < 5 else None,
                                   stamp(c, 13, 3 - ((t + 2) % 5), [".v", "v."]) if (t + 5) % 10 < 5 else None))

    # Wake up with a start.
    s.add(120, lambda c: mascot(c, 3, y=3, eyes="wide", mouth="o", arm_l="up", arm_r="up", legs=1))
    s.add(100, lambda c: mascot(c, 3, eyes="wide", mouth="o", crouch=True))
    s.add(400, lambda c: (mascot(c, 3, eyes="wide", mouth="o"), stamp(c, 7, 0, BANG)))
    s.add(250, lambda c: mascot(c, 3, eyes="blink"))
    s.add(300, lambda c: mascot(c, 3, eyes="happy"))

    # Celebrate: a check mark draws itself, sparkles, arms pump.
    order = [(0, 2), (0, 3), (1, 3), (1, 4), (2, 4), (2, 5), (3, 4), (3, 3), (4, 3), (4, 2), (5, 2), (5, 1), (6, 1), (6, 0)]
    for n in range(2, len(order) + 1, 2):
        s.add(70, lambda c, n=n: (mascot(c, 3, eyes="up", mouth="open"),
                                  [put(c, 5 + cx, cy, "g") for cx, cy in order[:n]]))
    for t in range(10):
        s.add(140, lambda c, t=t: (mascot(c, 3, y=6 - (t % 2), eyes="happy", mouth="open",
                                          arm_l="up" if t % 2 == 0 else "down", arm_r="up" if t % 2 == 0 else "down", legs=t % 2),
                                   stamp(c, 5, 0, CHECK), sparkle(c, 2, 2, t), sparkle(c, 14, 4, t + 1)))

    # Wave goodbye and walk off. The app splices live scenes in before this part.
    s.split = len(s.frames)
    for i in range(8):
        s.add(170, lambda c, i=i: mascot(c, 3, eyes="happy", mouth="open" if i % 2 else "smile", arm_r="up" if i % 2 == 0 else "down"))
    s.walk(3, 17)
    s.add(900)
    return s


s = build()
show = {
    "palette": PALETTE,
    "loop": True,
    "scenes": [
        {"name": "main", "type": "animation", "frames": s.frames[:s.split], "durations": s.durations[:s.split], "transition": "fade"},
        {"name": "goodbye", "type": "animation", "frames": s.frames[s.split:], "durations": s.durations[s.split:]},
    ],
}
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "claude-says-hi.json")
with open(out, "w") as f:
    json.dump(show, f)
print(out, len(s.frames), "frames,", round(sum(s.durations) / 1000, 1), "seconds")
