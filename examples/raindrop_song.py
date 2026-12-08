"""Original chill lo-fi loop for the raindrop show: 32 beats that last exactly two animation loops (20.9 s)."""
import math, random, struct, sys, wave

OUT = sys.argv[1]
SR = 44100
LEN = 20.9
BEAT = LEN / 32
N = int(SR * LEN)
buf = [0.0] * N
random.seed(7)

def hz(note):
    names = {"C":0,"C#":1,"D":2,"Eb":3,"E":4,"F":5,"F#":6,"G":7,"Ab":8,"A":9,"Bb":10,"B":11}
    n, o = note[:-1], int(note[-1])
    return 440 * 2 ** ((names[n] + 12 * (o + 1) - 69) / 12)

def add(start, dur, f, amp, kind):
    i0 = int(start * SR)
    n = int(dur * SR)
    for i in range(n):
        j = (i0 + i) % N  # wrap so the loop seam stays seamless
        t = i / SR
        if kind == "keys":  # soft electric piano with a slow tremolo
            env = min(1, t / 0.01) * math.exp(-t * 1.6)
            v = math.sin(2*math.pi*f*t) + 0.25*math.sin(4*math.pi*f*t)*math.exp(-t*4) + 0.1*math.sin(6*math.pi*f*t)*math.exp(-t*8)
            v *= 0.85 + 0.15 * math.sin(2*math.pi*4.5*t)
        elif kind == "bass":
            env = min(1, t / 0.02) * math.exp(-t * 1.2)
            v = math.sin(2*math.pi*f*t) + 0.2*math.sin(4*math.pi*f*t)
        elif kind == "drip":  # plucky raindrop bell for the melody
            env = min(1, t / 0.003) * math.exp(-t * 5)
            v = math.sin(2*math.pi*f*t + 0.6*math.sin(2*math.pi*f*2*t)*math.exp(-t*10))
        elif kind == "kick":
            env = math.exp(-t * 18)
            v = math.sin(2*math.pi*(50 + 90*math.exp(-t*30))*t)
        elif kind == "hat":
            env = math.exp(-t * 60)
            v = random.uniform(-1, 1)
        elif kind == "snare":
            env = math.exp(-t * 22)
            v = 0.7*random.uniform(-1, 1) + 0.3*math.sin(2*math.pi*190*t)
        buf[j] += amp * env * v

chords = [  # one chord per bar
    ["F3","A3","C4","E4"], ["E3","G3","B3","D4"], ["D3","F3","A3","C4"], ["C3","E3","G3","B3"],
    ["Bb2","D3","F3","A3"], ["A2","C3","E3","G3"], ["D3","F3","A3","C4"], ["G2","B2","D3","F3"],
]
roots = ["F2","E2","D2","C2","Bb1","A1","D2","G1"]
# Melody on an eighth-note grid: (bar, eighth, note, length in eighths).
melody = [
    (0,0,"C5",2),(0,3,"A4",1),(0,4,"G4",2),(0,6,"A4",2),
    (1,1,"B4",1),(1,2,"D5",3),(1,6,"G4",2),
    (2,0,"F4",1),(2,1,"A4",1),(2,2,"C5",2),(2,5,"D5",1),(2,6,"C5",2),
    (3,0,"E5",4),(3,5,"D5",1),(3,6,"B4",2),
    (4,0,"A4",2),(4,2,"F4",1),(4,3,"A4",1),(4,4,"C5",3),(4,7,"D5",1),
    (5,0,"E5",2),(5,2,"C5",2),(5,4,"G4",3),
    (6,0,"F4",1),(6,1,"A4",1),(6,2,"D5",1),(6,3,"F5",2),(6,6,"E5",1),(6,7,"D5",1),
    (7,0,"B4",3),(7,4,"D5",1),(7,5,"F5",1),(7,6,"G5",2),
]
swing = 0.06 * BEAT
for bar in range(8):
    b0 = bar * 4 * BEAT
    for k, n in enumerate(chords[bar]):
        add(b0 + k*0.018, 4*BEAT, hz(n), 0.07, "keys")
        add(b0 + 2.5*BEAT + k*0.018, 1.5*BEAT, hz(n), 0.035, "keys")
    add(b0, 2.6*BEAT, hz(roots[bar]), 0.22, "bass")
    add(b0 + 2.5*BEAT, 1.4*BEAT, hz(roots[bar]), 0.15, "bass")
    for beat in range(4):
        t = b0 + beat*BEAT
        if beat in (0, 2): add(t, 0.4, 0, 0.35, "kick")
        if beat in (1, 3): add(t, 0.25, 0, 0.09, "snare")
        add(t, 0.08, 0, 0.035, "hat")
        add(t + BEAT/2 + swing, 0.08, 0, 0.022, "hat")
for bar, e, n, l in melody:
    t = bar*4*BEAT + e*BEAT/2 + (swing if e % 2 else 0)
    add(t, l*BEAT/2 + 0.5, hz(n), 0.13, "drip")
    add(t + 0.75*BEAT, 0.6, hz(n), 0.035, "drip")  # echo

# soft rain bed
for i in range(N):
    buf[i] += 0.006 * random.uniform(-1, 1)
peak = max(abs(x) for x in buf)
with wave.open(OUT, "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
    w.writeframes(b"".join(struct.pack("<h", int(32000 * math.tanh(1.2 * x / peak) / math.tanh(1.2))) for x in buf))
print("wrote", OUT)
