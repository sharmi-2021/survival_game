"""Paints every texture in assets/textures from scratch (original artwork).

Usage:  python3 tools/build_textures.py assets/textures
Needs:  pip install numpy pillow scipy
"""
import math
import random
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

OUT = sys.argv[1]
rng = np.random.default_rng(7)
random.seed(7)


def noise(n, beta, sx=1.0, sy=1.0):
    """Tileable 1/f^beta noise, normalised to 0..1. sx/sy stretch it."""
    fy = np.fft.fftfreq(n)[:, None] * n * sy
    fx = np.fft.fftfreq(n)[None, :] * n * sx
    f = np.sqrt(fx ** 2 + fy ** 2)
    f[0, 0] = 1
    spec = np.fft.fft2(rng.standard_normal((n, n))) / f ** beta
    spec[0, 0] = 0
    a = np.fft.ifft2(spec).real
    lo, hi = np.percentile(a, [0.5, 99.5])
    return np.clip((a - lo) / (hi - lo), 0, 1)


def mix(a, b, t):
    return np.asarray(a) + (np.asarray(b) - np.asarray(a)) * np.asarray(t)[..., None]


def save(name, a):
    Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).save(f"{OUT}/{name}.png", optimize=True)


def normal_map(name, h, strength, size=512):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * strength
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * strength
    n = np.stack([-dx, dy, np.ones_like(h)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    im = Image.fromarray(((n * 0.5 + 0.5) * 255).astype(np.uint8))
    im.resize((size, size), Image.LANCZOS).save(f"{OUT}/{name}.png", optimize=True)


def scatter(n, count, draw_fn, img, height):
    """Calls draw_fn(draw, hdraw, x, y) with wrap-around so the result tiles."""
    d, hd = ImageDraw.Draw(img), ImageDraw.Draw(height)
    for k in range(count):
        x, y = random.random() * n, random.random() * n
        state = random.getstate()
        for ox in (-n, 0, n):
            for oy in (-n, 0, n):
                if -90 < x + ox < n + 90 and -90 < y + oy < n + 90:
                    random.setstate(state)
                    draw_fn(d, hd, x + ox, y + oy, k / count)


def rgb(c, f=1.0):
    return tuple(int(max(0, min(255, v * f))) for v in c)


def leaf_poly(x, y, length, width, ang, wob=0.0):
    pts = []
    for t in np.linspace(0, 1, 9):
        pts.append((t, math.sin(math.pi * t ** 0.8) * (1 + wob * math.sin(t * 25))))
    c, s = math.cos(ang), math.sin(ang)
    left = [(x + (t * length) * c - w * width * s, y + (t * length) * s + w * width * c) for t, w in pts]
    right = [(x + (t * length) * c + w * width * s, y + (t * length) * s - w * width * c) for t, w in pts]
    return left + right[::-1]


# ---------------------------------------------------------------- forest floor
N = 1024
base = mix((0.115, 0.085, 0.055), (0.24, 0.18, 0.115), noise(N, 1.0) * 0.6 + noise(N, 0.4) * 0.4)
img = Image.fromarray((base * 255).astype(np.uint8))
hgt = Image.fromarray((noise(N, 1.2) * 90).astype(np.uint8))
LITTER = [(122, 84, 48), (98, 66, 38), (146, 104, 58), (84, 60, 40), (112, 92, 52), (92, 98, 48), (134, 88, 44)]


def litter(d, hd, x, y, k):
    if random.random() < 0.16:                                   # twig
        a, l = random.random() * 6.28, random.uniform(20, 70)
        e = (x + math.cos(a) * l, y + math.sin(a) * l)
        c = rgb((82, 62, 44), random.uniform(0.6, 1.2))
        d.line([(x, y), e], fill=c, width=random.choice((2, 3, 4)))
        hd.line([(x, y), e], fill=int(120 + 110 * k), width=3)
        return
    a, l = random.random() * 6.28, random.uniform(14, 34)
    w = l * random.uniform(0.18, 0.34)
    f = 0.45 + 0.6 * k
    c = random.choice(LITTER)
    p = leaf_poly(x, y, l, w, a, 0.12)
    d.polygon([(q[0] + 2, q[1] + 3) for q in p], fill=rgb((34, 25, 17)))
    d.polygon(p, fill=rgb(c, f * random.uniform(0.8, 1.15)))
    d.line([(x, y), (x + math.cos(a) * l, y + math.sin(a) * l)], fill=rgb(c, f * 0.65), width=1)
    hd.polygon(p, fill=int(70 + 160 * k))


scatter(N, 5200, litter, img, hgt)
a = np.asarray(img.filter(ImageFilter.GaussianBlur(0.6)), float) / 255
a *= (0.72 + 0.5 * noise(N, 1.6))[..., None]
save("ground_forest", a)
normal_map("ground_forest_n", ndimage.gaussian_filter(np.asarray(hgt, float) / 255, 1.2, mode="wrap"), 3.0)

# ---------------------------------------------------------------- grass / moss
base = mix((0.07, 0.085, 0.032), (0.16, 0.17, 0.07), noise(N, 0.9))
img = Image.fromarray((base * 255).astype(np.uint8))
hgt = Image.fromarray((noise(N, 1.0) * 60).astype(np.uint8))
BLADES = [(86, 104, 40), (102, 116, 48), (72, 92, 36), (124, 122, 62), (64, 82, 34), (140, 128, 74)]


def blade(d, hd, x, y, k):
    a, l = random.random() * 6.28, random.uniform(14, 44)
    bend = random.uniform(-0.6, 0.6)
    p1 = (x + math.cos(a) * l * 0.5, y + math.sin(a) * l * 0.5)
    p2 = (p1[0] + math.cos(a + bend) * l * 0.5, p1[1] + math.sin(a + bend) * l * 0.5)
    c = rgb(random.choice(BLADES), (0.42 + 0.68 * k) * random.uniform(0.85, 1.15))
    d.line([(x, y), p1, p2], fill=c, width=random.choice((2, 2, 3)))
    hd.line([(x, y), p1, p2], fill=int(50 + 180 * k), width=2)


scatter(N, 15000, blade, img, hgt)
a = np.asarray(img.filter(ImageFilter.GaussianBlur(0.5)), float) / 255
a *= (0.7 + 0.55 * noise(N, 1.5))[..., None]
save("ground_grass", a)

# ---------------------------------------------------------------- rock
n1, n2, n3 = noise(N, 1.7), noise(N, 1.1, 1.0, 2.2), noise(N, 0.6)
ridge = 1 - np.abs(noise(N, 1.5) * 2 - 1)
crack = np.clip((ridge - 0.955) / 0.045, 0, 1)
h = 0.55 * n1 + 0.3 * n2 + 0.15 * n3 - 0.35 * crack
a = mix((0.20, 0.195, 0.185), (0.47, 0.455, 0.425), np.clip(h * 1.15, 0, 1))
a = mix(a, (0.33, 0.27, 0.20), np.clip(noise(N, 1.8) * 1.6 - 0.95, 0, 0.6))
a = mix(a, (0.19, 0.215, 0.115), np.clip(noise(N, 1.3) * 2.2 - 1.45, 0, 0.7))   # lichen
a *= (1 - 0.6 * crack)[..., None]
save("rock", a)
normal_map("rock_n", ndimage.gaussian_filter(h, 0.8, mode="wrap"), 9.0)

# ---------------------------------------------------------------- bark
B = 512
warp = noise(B, 1.8)
ys, xs = np.mgrid[0:B, 0:B]
v = noise(B, 1.25, 0.55, 5.0)
v = ndimage.map_coordinates(v, [ys, xs + (warp - 0.5) * 60], order=1, mode="wrap")
ridge = np.clip((1 - np.abs(v * 2 - 1)) ** 1.4, 0, 1)
h = ridge * 0.8 + noise(B, 0.7) * 0.2
a = mix((0.085, 0.063, 0.045), (0.36, 0.29, 0.215), h)
a = mix(a, (0.17, 0.20, 0.09), np.clip(noise(B, 1.5) * 2 - 1.35, 0, 0.55))
save("bark", a)
normal_map("bark_n", ndimage.gaussian_filter(h, 0.7, mode="wrap"), 6.0)

# ---------------------------------------------------------------- water, cloud
h = ndimage.gaussian_filter(noise(B, 1.35), 1.5, mode="wrap")
normal_map("water_n", h, 14.0, 256)
c = np.stack([noise(256, 1.7), noise(256, 1.2), noise(256, 0.8)], -1)
save("noise", c)

# ---------------------------------------------------------------- cloth weave
C = 128
y, x = np.mgrid[0:C, 0:C]
wv = 0.5 + 0.25 * np.sin(x * 2 * math.pi / 4) * np.where((y // 4) % 2, 1, -1) + 0.25 * np.sin(y * 2 * math.pi / 4)
normal_map("cloth_n", wv * 0.7 + noise(C, 0.6) * 0.5, 1.2, 128)

# ---------------------------------------------------------------- foliage cards
S = 3                                                             # supersampling


def finish(name, im, size):
    """Downsamples and bleeds colour into transparent pixels (no dark fringes)."""
    im = im.resize((size, size), Image.LANCZOS)
    arr = np.asarray(im, float) / 255
    al = arr[..., 3]
    col = arr[..., :3] * al[..., None]
    out, wsum = col.copy(), al.copy()
    for s in (2, 5, 12, 40):
        b = np.stack([ndimage.gaussian_filter(col[..., i], s) for i in range(3)], -1)
        wb = ndimage.gaussian_filter(al, s)
        need = wsum < 0.02
        out[need] = (b / np.maximum(wb, 1e-6)[..., None])[need]
        wsum[need & (wb > 1e-4)] = 1
    good = al >= 0.02
    out[good] = arr[..., :3][good]
    res = np.dstack([out, al])
    Image.fromarray((np.clip(res, 0, 1) * 255).astype(np.uint8)).save(f"{OUT}/{name}.png", optimize=True)


def canvas(size):
    im = Image.new("RGBA", (size * S, size * S), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im), size * S


# pine branch: stem along the bottom-to-top axis, twigs with dense needles
im, d, n = canvas(512)


def needles(x0, y0, x1, y1, ln, dens, shade):
    L = math.hypot(x1 - x0, y1 - y0)
    a = math.atan2(y1 - y0, x1 - x0)
    d.line([(x0, y0), (x1, y1)], fill=(78, 58, 38, 255), width=int(2.2 * S))
    for i in range(int(L / S * dens)):
        t = random.random()
        px, py = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
        side = random.choice((-1, 1))
        b = a + side * random.uniform(0.35, 1.05)
        l = ln * random.uniform(0.7, 1.15) * (1.1 - 0.45 * t)
        f = shade * random.uniform(0.65, 1.25)
        col = random.choice([(44, 72, 38), (56, 86, 42), (38, 62, 36), (72, 98, 48)])
        d.line([(px, py), (px + math.cos(b) * l, py + math.sin(b) * l)], fill=rgb(col, f) + (255,), width=int(1.5 * S))


for i in range(26):
    t = 0.06 + 0.92 * (i // 2) / 13
    sd = -1 if i % 2 else 1
    y0 = n * (0.99 - 0.93 * t)
    ln = n * 0.47 * (1 - t) ** 0.75 * random.uniform(0.85, 1.08) + n * 0.03
    ang = -math.pi / 2 + sd * random.uniform(0.85, 1.12)
    needles(n / 2, y0, n / 2 + math.cos(ang) * ln, y0 + math.sin(ang) * ln * 0.85, 17 * S, 2.1, 0.8 + 0.3 * t)
needles(n / 2, n * 0.99, n / 2, n * 0.03, 18 * S, 2.2, 1.1)
finish("leaf_pine", im, 512)

# broadleaf cluster
im, d, n = canvas(512)
cx, cy = n / 2, n * 0.98
tips = []
for i in range(19):
    a = -math.pi / 2 + random.uniform(-1.05, 1.05)
    l = n * random.uniform(0.35, 0.86)
    ex, ey = cx + math.cos(a) * l * 0.72, cy + math.sin(a) * l
    d.line([(cx, cy), ((cx + ex) / 2 + random.uniform(-20, 20) * S, (cy + ey) / 2), (ex, ey)], fill=(74, 58, 40, 255), width=2 * S)
    tips.append((ex, ey, a))
for k in range(640):
    ex, ey, a = random.choice(tips)
    t = random.uniform(0.35, 1.02)
    x, y = cx + (ex - cx) * t + random.gauss(0, 20 * S), cy + (ey - cy) * t + random.gauss(0, 20 * S)
    an, l = a + random.uniform(-1.3, 1.3), random.uniform(28, 48) * S
    if not (l < x < n - l and l < y < n - 2):
        continue
    f = 0.55 + 0.6 * k / 640
    c = random.choice([(70, 96, 38), (84, 112, 44), (60, 86, 36), (104, 124, 50), (92, 104, 40)])
    d.polygon(leaf_poly(x, y, l, l * 0.27, an), fill=rgb(c, f) + (255,))
    d.line([(x, y), (x + math.cos(an) * l, y + math.sin(an) * l)], fill=rgb(c, f * 1.25) + (255,), width=S)
finish("leaf_broad", im, 512)

# fern frond
im, d, n = canvas(256)
for i in range(30):
    t = i / 30
    y = n * (0.98 - 0.94 * t)
    l = n * 0.40 * math.sin(math.pi * min(1, (0.16 + t * 0.9))) ** 0.8 * (1.02 - t * 0.75)
    for sd in (-1, 1):
        an = -math.pi / 2 + sd * (1.25 - 0.35 * t)
        c = rgb(random.choice([(74, 104, 40), (88, 118, 46), (64, 92, 36)]), 0.75 + 0.4 * t)
        d.polygon(leaf_poly(n / 2, y, l, 3.4 * S * (1.1 - t * 0.6), an, 0.35), fill=c + (255,))
d.line([(n / 2, n), (n / 2, n * 0.05)], fill=(96, 104, 50, 255), width=2 * S)
finish("leaf_fern", im, 256)

# grass tuft
im, d, n = canvas(256)
for i in range(74):
    k = i / 74
    x = n * random.uniform(0.12, 0.88)
    h = n * random.uniform(0.42, 0.95) * (1 - 0.7 * abs(x / n - 0.5))
    lean = (x / n - 0.5) * n * 0.5 + random.uniform(-0.13, 0.13) * n
    w = random.uniform(2.0, 3.6) * S
    c = random.choice([(92, 112, 44), (106, 122, 50), (78, 100, 38), (138, 134, 72), (84, 106, 42)])
    prev = None
    for q in range(9):
        t = q / 8
        px, py = x + lean * t * t, n - h * (t - 0.12 * t * t)
        ww = w * (1 - t) ** 0.7
        if prev:
            col = rgb(c, (0.42 + 0.75 * t) * (0.7 + 0.45 * k))
            d.polygon([(prev[0] - prev[2], prev[1]), (prev[0] + prev[2], prev[1]), (px + ww, py), (px - ww, py)], fill=col + (255,))
        prev = (px, py, ww)
finish("leaf_grass", im, 256)
print("textures written to", OUT)
