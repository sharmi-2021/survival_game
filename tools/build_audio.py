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

# survival: tools, weapons, food, animals ----------------------------------------


def tone(sec, f0, f1=None, wob=0.0, rate=0.0):
    """Sine that glides from f0 to f1 with optional vibrato."""
    n_ = int(sec * SR)
    f = np.linspace(f0, f1 or f0, n_) * (1 + wob * np.sin(2 * np.pi * rate * np.arange(n_) / SR))
    return np.sin(2 * np.pi * np.cumsum(f) / SR)


def hiss(sec, lo, hi, tilt=0.0):
    return shaped(sec, band(lo, hi, tilt))


def mix(sec, *parts):
    out = np.zeros(int(sec * SR))
    for at, a in parts:
        i = int(at * SR)
        m = min(len(a), len(out) - i)
        out[i:i + m] += a[:m]
    return out


def hit(sec, lo, hi, attack, decay, tilt=0.0):
    a = hiss(sec, lo, hi, tilt)
    return a * env(len(a), attack, decay)


def voice(sec, f0, f1, formants, breath=0.2, wob=0.02, rate=9, attack=0.03, hold=0.6):
    """Buzz through formant filters: grunts, growls and calls."""
    n_ = int(sec * SR)
    f = np.interp(np.linspace(0, 1, n_), np.linspace(0, 1, len(f0)), f0) if isinstance(f0, (list, tuple)) else np.linspace(f0, f1, n_)
    f = f * (1 + wob * np.sin(2 * np.pi * rate * np.arange(n_) / SR) + wob * 0.6 * lfo(sec, 23)[:n_])
    ph = np.cumsum(f) / SR
    buzz = 2 * (ph % 1) - 1 + breath * rng.standard_normal(n_)
    sp = np.fft.rfft(buzz)
    fr = np.fft.rfftfreq(n_, 1 / SR)
    gain = sum(g / (1 + ((fr - c) / w) ** 2) for c, w, g in formants)
    a = np.fft.irfft(sp * gain, n_)
    t_ = np.linspace(0, 1, n_)
    return a * np.minimum(t_ * sec / attack, 1) * np.clip((1 - t_) / (1 - hold), 0, 1) ** 1.3


save("pickup", mix(.28, (0, hit(.2, 700, 3500, .004, .035)), (.05, 0.5 * hit(.2, 300, 1200, .006, .05))), .45)
save("swing", mix(.32, (0, hiss(.32, 400, 1900, -.3) * np.sin(np.pi * np.linspace(0, 1, int(.32 * SR))) ** 3)), .4)
save("chop", mix(.4, (0, hit(.4, 180, 900, .001, .05)), (0, 1.6 * tone(.4, 210, 120) * env(int(.4 * SR), .001, .045)), (.002, .6 * hit(.2, 1800, 5200, .001, .018))), .8)
save("mine", mix(.4, (0, hit(.3, 1500, 6000, .0008, .03)), (0, .8 * tone(.4, 1850) * env(int(.4 * SR), .0008, .06)), (0, tone(.4, 260, 160) * env(int(.4 * SR), .001, .03))), .6)
save("hit_flesh", mix(.35, (0, hit(.3, 90, 700, .002, .05)), (0, 1.5 * tone(.3, 130, 60) * env(int(.3 * SR), .002, .06))), .75)
save("bow_draw", hiss(.7, 250, 1100) * (np.sin(np.linspace(0, 60, int(.7 * SR)) ** 1.3) > .4) * np.linspace(.2, 1, int(.7 * SR)), .22)
save("bow_release", mix(.45, (0, tone(.45, 190, 150, .03, 40) * env(int(.45 * SR), .001, .07)), (0, .5 * hit(.3, 900, 4200, .001, .05))), .6)
save("arrow_hit", mix(.3, (0, hit(.2, 300, 2400, .0008, .022)), (.01, .6 * tone(.28, 95, 88, .1, 32) * env(int(.28 * SR), .002, .09))), .6)
crack = hit(1.9, 60, 6000, .0004, .035) * 2.4 + hit(1.9, 50, 500, .001, .16) * 1.5
echo = mix(1.9, (0, crack), (.17, .30 * hit(1.6, 70, 1500, .02, .25)), (.42, .20 * hit(1.4, 70, 900, .05, .35)), (.75, .10 * hit(1.1, 60, 600, .08, .4)))
save("gunshot", np.tanh(echo * .8), .95)
save("reload", mix(.8, (0, hit(.1, 1500, 6000, .0008, .012)), (.10, .7 * hit(.2, 700, 3000, .02, .05)), (.36, .8 * hit(.2, 700, 3000, .02, .04)), (.52, 1.2 * hit(.1, 1200, 5500, .0008, .015))), .5)
save("eat", mix(.95, *[(k * .24 + rng.uniform(0, .03), hit(.16, 500, 3200, .008, .035)) for k in range(4)]), .5)
save("drink", mix(1.0, *[(k * .3, tone(.12, 260 + 40 * k, 620, .05, 30) * env(int(.12 * SR), .012, .04)) for k in range(3)], (0, .12 * hiss(1.0, 500, 2500) * lfo(1.0, .5))), .5)
save("splash", mix(.8, (0, hit(.8, 500, 5000, .004, .12)), (.03, .5 * hit(.6, 200, 1200, .01, .10))), .6)
save("bite", mix(.7, *[(k * .13, hit(.3, 600, 3500, .003, .05)) for k in range(4)]), .6)
T = 5
crackle = np.zeros(int(T * SR))
for _ in range(150):
    c_ = hit(.03, 900, 7000, .0005, rng.uniform(.002, .008)) * rng.uniform(.1, 1) ** 2
    i = rng.integers(len(crackle))
    crackle[(i + np.arange(len(c_))) % len(crackle)] += c_ * 1.6
save("fire", shaped(T, band(80, 500, -.6)) * (.35 + .1 * lfo(T, 7)) + crackle, .6)
save("craft", mix(.9, (0, hit(.2, 300, 2200, .001, .03)), (.22, .9 * hit(.2, 400, 2600, .001, .03)), (.42, .6 * hiss(.3, 900, 3800) * np.sin(np.pi * np.linspace(0, 1, int(.3 * SR)))), (.74, hit(.15, 250, 1800, .001, .03))), .55)
save("place", mix(.5, (0, hit(.4, 80, 600, .002, .07)), (.12, .7 * hit(.3, 200, 1500, .001, .03)), (.2, .5 * hit(.3, 200, 1800, .001, .03))), .7)
save("open_box", mix(.7, (0, voice(.4, [95, 140, 120], None, [(700, 200, 1), (1500, 300, .6)], .1, .08, 17)), (.38, .8 * hit(.3, 120, 900, .001, .05))), .45)
save("hurt", voice(.38, [150, 175, 120], None, [(650, 130, 1), (1100, 160, .7), (2500, 300, .2)], .25, .02, 11, .012, .35), .6)
save("deer_call", voice(.8, [330, 420, 300], None, [(700, 160, 1), (1500, 260, .7), (3000, 500, .3)], .9, .03, 13, .05, .5), .6)
save("boar_grunt", mix(.8, (0, voice(.28, [80, 105, 70], None, [(320, 110, 1), (900, 200, .5), (2100, 400, .2)], .8, .12, 31, .015, .5)),
                       (.36, voice(.36, [85, 120, 65], None, [(360, 110, 1), (950, 200, .5), (2100, 400, .2)], .8, .12, 29, .015, .5))), .75)
save("wolf_growl", voice(1.3, [62, 78, 70, 84, 60], None, [(280, 90, 1), (760, 160, .6), (1900, 400, .25)], .7, .10, 27, .12, .7), .75)
howl = voice(2.8, [280, 430, 470, 460, 440, 330], None, [(480, 120, 1), (950, 160, .35)], .06, .012, 5.5, .25, .6)
save("wolf_howl", mix(3.6, (0, howl), (.35, .28 * howl), (.75, .14 * howl)), .6)
save("level", mix(1.2, *[(k * .13, tone(.9, f) * env(int(.9 * SR), .006, .22)) for k, f in enumerate((392, 494, 587))]), .35)

# night, weather and enemies ---------------------------------------------------
T = 9
drops = np.zeros(int(T * SR))
for k in range(700):
    at, n = rng.integers(0, len(drops) - 700), 600
    drops[at:at + n] += hit(n / SR, 1500, 7000, .0006, .004)[:n] * rng.uniform(.1, .7)
save("amb_rain", shaped(T, band(600, 6500, -.25)) * (.9 + .1 * lfo(T, 2)) + .5 * drops + .5 * shaped(T, band(120, 500, -.4)), .5)
t = np.arange(int(T * SR)) / SR
night = .10 * shaped(T, band(2500, 7000, -.5))
for f, rate, k, loud in ((4300, 3, 14, .5), (3850, 4, 11, .4), (4720, 2, 17, .3)):             # crickets
    pulse = np.clip(np.sin(2 * np.pi * rate * k / T * 1.0 * t * 1.0), 0, 1) ** 2 * (np.sin(2 * np.pi * round(26 * T) / T * t) > 0)
    night += loud * np.sin(2 * np.pi * f * t) * pulse
save("amb_night", night, .35)
save("owl", mix(2.4, (0, voice(.35, [330, 390, 370], None, [(390, 90, 1)], .10, .01, 6, .05, .6)), (.55, .8 * voice(.18, [370, 380, 370], None, [(390, 90, 1)], .1, .01, 6, .04, .6)),
                (.85, voice(.9, [360, 400, 385, 340], None, [(390, 90, 1)], .10, .02, 7, .08, .6))), .5)
save("thunder", mix(5, (0, .5 * hit(1.2, 90, 1400, .02, .22, -.4)), (.15, hiss(4.6, 28, 150, -.5) * env(int(4.6 * SR), .2, 1.3) * (1 + .5 * lfo(4.6, 5, 1)))), .85)
n = int(4 * SR)
t = np.arange(n) / SR
f = 430 + 210 * np.sin(2 * np.pi * t / 4 - np.pi / 2)
p = np.cumsum(f) / SR
save("siren", (np.sin(2 * np.pi * p) + .4 * np.sin(4 * np.pi * p) + .25 * np.sin(6 * np.pi * p)) + .02 * shaped(4, band(400, 3000)), .5)
save("shout_1", mix(.75, (0, voice(.24, [175, 215, 200], None, [(720, 130, 1), (1250, 180, .8), (2600, 350, .3)], .2, .03, 9, .015, .55)), (.27, voice(.4, [215, 235, 150], None, [(480, 110, 1), (1850, 220, .6), (2600, 300, .3)], .2, .03, 9, .02, .5))), .7)
save("shout_2", voice(.5, [150, 205, 190, 140], None, [(600, 130, 1), (1000, 170, .8), (2500, 350, .3)], .25, .03, 9, .02, .5), .7)
save("groan", voice(.7, [150, 125, 95], None, [(560, 130, 1), (980, 170, .6), (2300, 300, .2)], .4, .03, 9, .02, .45), .6)
save("bullet_near", mix(.22, (0, hiss(.22, 1800, 6500) * env(int(.22 * SR), .004, .03)), (0, .5 * tone(.2, 2600, 900) * env(int(.2 * SR), .003, .03))), .5)
save("click", mix(.12, (0, hit(.1, 1500, 6000, .0006, .008))), .4)
save("gate", mix(3, (0, hiss(3, 60, 420, -.3) * (.7 + .3 * lfo(3, 21))), *[(k * .33, .6 * hit(.3, 200, 1800, .001, .05)) for k in range(9)]), .6)
