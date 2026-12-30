"""Synthesises every sound in assets/audio from scratch (original audio).

Usage:  python3 tools/build_audio.py assets/audio
Needs:  pip install numpy
"""
import sys
import wave

import numpy as np

OUT = sys.argv[1]
SR = 22050
rng = np.random.default_rng(11)


def save(name, a, peak=0.8):
    a = a / max(np.abs(a).max(), 1e-9) * peak
    with wave.open(f"{OUT}/{name}.wav", "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((a * 32767).astype("<i2").tobytes())


def shaped(sec, fn):
    """Noise with spectrum fn(freq). Periodic, so it loops without a click."""
    n = int(sec * SR)
    f = np.fft.rfftfreq(n, 1 / SR)
    s = np.fft.rfft(rng.standard_normal(n)) * fn(np.maximum(f, 1))
    a = np.fft.irfft(s, n)
    return a / a.std()


def band(lo, hi, tilt=0.0):
    return lambda f: (f / lo) ** tilt / (1 + (lo / f) ** 4) / (1 + (f / hi) ** 4)


def lfo(sec, cycles, phase=0.0):
    return np.sin(2 * np.pi * cycles * np.arange(int(sec * SR)) / (sec * SR) + phase)


def env(n, attack, decay):
    t = np.arange(n) / SR
    return np.minimum(t / attack, 1) * np.exp(-t / decay)


# loops ---------------------------------------------------------------------
T = 14
gust = 0.6 + 0.25 * lfo(T, 1) + 0.15 * lfo(T, 3, 1.3)
wind = shaped(T, band(90, 420, -0.5)) * gust
leaves = shaped(T, band(1800, 5200, -0.3)) * np.clip(gust - 0.35, 0, 1) ** 1.5 * 0.34
save("amb_wind", wind + leaves, 0.6)

T = 7
flow = shaped(T, band(250, 1600, -0.6)) * (0.85 + 0.15 * lfo(T, 5))
n = int(T * SR)
bub = np.zeros(n)
for _ in range(420):                                              # bubbles
    f0, d = rng.uniform(350, 1500), rng.uniform(0.015, 0.05)
    m = int(d * 5 * SR)
    t = np.arange(m) / SR
    b = np.sin(2 * np.pi * (f0 * t + f0 * 2.5 * t * t)) * np.exp(-t / d) * np.minimum(t / 0.003, 1)
    i = rng.integers(n)
    bub[(i + np.arange(m)) % n] += b * rng.uniform(0.2, 1)
save("amb_river", flow * 0.45 + bub * 0.7, 0.6)

T = 6
save("amb_waterfall", shaped(T, band(70, 900, -0.7)) + 0.35 * shaped(T, band(1200, 5000, -0.4)), 0.7)

# birds ---------------------------------------------------------------------


def chirp(f0, f1, d, wob=0.0, wr=30):
    t = np.arange(int(d * SR)) / SR
    f = f0 + (f1 - f0) * (t / d) + wob * np.sin(2 * np.pi * wr * t)
    ph = 2 * np.pi * np.cumsum(f) / SR
    return (np.sin(ph) + 0.18 * np.sin(2 * ph)) * np.sin(np.pi * np.minimum(t / d, 1)) ** 0.7


def song(parts):
    out = np.concatenate([np.concatenate([p, np.zeros(int(g * SR))]) for p, g in parts])
    for dl, g in ((0.09, 0.25), (0.17, 0.15), (0.29, 0.08)):       # forest echo
        k = int(dl * SR)
        out = np.concatenate([out, np.zeros(k)])
        out[k:] += out[:-k] * g
    return out


save("bird_1", song([(chirp(3300, 4200, .11), .05), (chirp(4300, 3500, .13), .07), (chirp(3300, 4400, .1), .04), (chirp(4500, 3300, .2), .1)]), 0.5)
save("bird_2", song([(chirp(2600, 2500, .22), .12), (chirp(2150, 2100, .34), .2)]), 0.5)
save("bird_3", song([(chirp(4600, 5200, .05), .035)] * 9), 0.4)
save("bird_4", song([(chirp(3000, 3600, .3, 350, 26), .1), (chirp(3700, 2800, .25, 250, 32), .1)]), 0.45)
save("bird_5", song([(chirp(620, 560, .32), .14), (chirp(560, 520, .22), .1), (chirp(560, 500, .42), .1)]), 0.5)   # dove

# footsteps -----------------------------------------------------------------
for i in range(4):
    n = int(0.26 * SR)
    thud = shaped(0.26, band(60, 260)) * env(n, 0.004, 0.035)
    crunch = shaped(0.26, band(900, 4200, -0.3)) * env(n, 0.008, 0.05)
    grains = np.zeros(n)
    for _ in range(26):
        k = rng.integers(0, int(0.14 * SR))
        m = int(rng.uniform(.002, .009) * SR)
        grains[k:k + m] += rng.standard_normal(m) * np.hanning(m) * rng.uniform(.3, 1.4)
    save(f"step_ground_{i + 1}", thud + 0.35 * crunch + 0.55 * grains, 0.55)
for i in range(3):
    n = int(0.2 * SR)
    a = shaped(0.2, band(120, 500)) * env(n, .002, .025) + 0.5 * shaped(0.2, band(1500, 5000)) * env(n, .001, .018)
    save(f"step_rock_{i + 1}", a, 0.5)
for i in range(3):
    n = int(0.5 * SR)
    a = shaped(0.5, band(400, 2600, -0.4)) * env(n, .02, .10)
    for _ in range(14):
        f0, k = rng.uniform(500, 1700), rng.integers(int(.03 * SR), int(.3 * SR))
        m = int(.06 * SR)
        t = np.arange(m) / SR
        a[k:k + m] += 0.8 * np.sin(2 * np.pi * (f0 * t + 5000 * t * t)) * np.exp(-t / .015)
    save(f"step_water_{i + 1}", a, 0.5)
n = int(0.3 * SR)
save("jump", shaped(0.3, band(500, 2200, -0.5)) * np.sin(np.pi * np.arange(n) / n) ** 2, 0.25)
n = int(0.4 * SR)
save("land", shaped(0.4, band(45, 220)) * env(n, .003, .06) + 0.4 * shaped(0.4, band(700, 3500, -.3)) * env(n, .006, .06), 0.75)

# interface -----------------------------------------------------------------
n = int(0.09 * SR)
t = np.arange(n) / SR
save("ui_click", np.sin(2 * np.pi * 190 * t) * np.exp(-t / .015) + .3 * shaped(.09, band(900, 3000)) * np.exp(-t / .006), 0.45)

T = 32                                                            # menu theme
n = T * SR
t = np.arange(n) / SR
mus = np.zeros(n)
chords = [(55.0, 110.0, 164.81, 220.0, 261.63), (43.65, 87.31, 174.61, 220.0, 261.63),
          (49.0, 98.0, 146.83, 246.94, 293.66), (41.2, 82.41, 164.81, 196.0, 246.94)]
seg = n // 4
for c, notes in enumerate(chords):
    m = int(seg * 1.5)
    e = np.sin(np.pi * np.arange(m) / m) ** 1.2
    tt = np.arange(m) / SR
    s = sum(np.sin(2 * np.pi * f * tt * (1 + dt) + rng.uniform(0, 6)) / (1 + k * .55) * (1 + .2 * np.sin(2 * np.pi * (.13 + .05 * k) * tt))
            for k, f in enumerate(notes) for dt in (-.0016, .0017))
    np.add.at(mus, (c * seg + np.arange(m)) % n, s * e)
for k, (at, f) in enumerate([(3, 659.26), (4.2, 523.25), (11.4, 440), (12.5, 523.25), (19.2, 493.88), (20.6, 587.33), (27.2, 493.88), (28.6, 392)]):
    m = int(4 * SR)
    tt = np.arange(m) / SR
    note = (np.sin(2 * np.pi * f * tt) + .3 * np.sin(4 * np.pi * f * tt)) * np.exp(-tt / 1.1) * np.minimum(tt / .02, 1)
    for d, g in ((0, 1), (.42, .4), (.84, .16)):
        np.add.at(mus, (int((at + d) * SR) + np.arange(m)) % n, note * g * .9)
mus += .35 * shaped(T, band(80, 300, -.5)) * (.6 + .4 * lfo(T, 2))
save("menu_theme", mus, 0.6)
print("audio written to", OUT)
