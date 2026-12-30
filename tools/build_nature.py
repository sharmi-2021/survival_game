"""Builds assets/models/forest_kit.glb: trees, plants, rocks and the camp.

Usage:  python3 tools/build_nature.py assets/models/forest_kit.glb
Needs:  pip install bpy numpy

Every object is original. Object names are the contract with
scripts/world/vegetation.gd, so a hand-made model can replace any of them as
long as it keeps the name. Material names decide which Godot material is used.
Vertex colour: R = wind sway, G = ambient occlusion, B = random phase.
"""
import math
import random
import sys

import bpy
import bmesh
from mathutils import Euler, Matrix, Vector, noise

OUT = sys.argv[1]
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
MATS = {}


def mat(name):
    if name not in MATS:
        MATS[name] = bpy.data.materials.new(name)
    return MATS[name]


class Builder:
    """Collects polygons with uv, colour and normal, then writes one mesh."""

    def __init__(self):
        self.v, self.f, self.uv, self.col, self.nrm, self.mi, self.mats = [], [], [], [], [], [], []

    def poly(self, pts, uvs, cols, nrms, material):
        if material not in self.mats:
            self.mats.append(material)
        i = len(self.v)
        self.v += [tuple(p) for p in pts]
        self.nrm += [Vector(n).normalized() for n in nrms]
        self.f.append(list(range(i, i + len(pts))))
        self.uv.append(uvs)
        self.col.append(cols)
        self.mi.append(self.mats.index(material))

    def tube(self, path, radii, sides, material, sway=(0, 0), vscale=0.5, flare=0.0, seed=0, cap=False):
        rings = []
        dist = 0.0
        for k, p in enumerate(path):
            t = (path[min(k + 1, len(path) - 1)] - path[max(k - 1, 0)]).normalized()
            a = t.cross(Vector((0.123, 1, 0.05))).normalized()
            b = t.cross(a)
            if k:
                dist += (p - path[k - 1]).length
            ring = []
            for s in range(sides + 1):
                w = 2 * math.pi * s / sides
                d = a * math.cos(w) + b * math.sin(w)
                r = radii[k]
                if flare and k < 3:
                    r *= 1 + flare * (1 - k / 3) * (0.5 + 0.5 * math.sin(w * 5 + seed))
                f = k / (len(path) - 1)
                ring.append((p + d * r, (s / sides * max(1, round(radii[0] * 6)), dist * vscale), d,
                             (sway[0] + (sway[1] - sway[0]) * f, 0.55 + 0.45 * min(1, dist * 0.8), 0.5, 1)))
            rings.append(ring)
        for r0, r1 in zip(rings, rings[1:]):
            for s in range(sides):
                q = [r0[s], r0[s + 1], r1[s + 1], r1[s]]
                self.poly([x[0] for x in q], [x[1] for x in q], [x[3] for x in q], [x[2] for x in q], material)
        if cap:
            for ring, sign in ((rings[0], -1), (rings[-1], 1)):
                t = (path[-1] - path[0]).normalized() * sign
                c = [x[0] for x in ring[:-1]]
                if sign < 0:
                    c = c[::-1]
                n = len(c)
                uv = [(0.5 + 0.4 * math.cos(2 * math.pi * i / n), 0.5 + 0.4 * math.sin(2 * math.pi * i / n)) for i in range(n)]
                self.poly(c, uv, [(0, 0.9, .5, 1)] * n, [t] * n, "Wood")

    def card(self, base, direction, up, length, width, segs, droop, material, sway, ao, normal_from, spread=0.75):
        """A bent leaf card. v runs from the stem (0) to the tip (1)."""
        d, rows, p = direction.normalized(), [], base.copy()
        phase = random.random()
        for k in range(segs + 1):
            side = d.cross(up).normalized() * width * 0.5
            rows.append((p - side, p + side, k / segs))
            p = p + d * (length / segs)
            d = (d + Vector((0, 0, -droop / segs))).normalized()
        for (a0, b0, t0), (a1, b1, t1) in zip(rows, rows[1:]):
            pts = [a0, b0, b1, a1]
            ts = [t0, t0, t1, t1]
            self.poly(pts, [(0, t0), (1, t0), (1, t1), (0, t1)],
                      [(sway[0] + (sway[1] - sway[0]) * t, ao[0] + (ao[1] - ao[0]) * t, phase, 1) for t in ts],
                      [((q - normal_from).normalized() * spread + Vector((0, 0, 1 - spread))) for q in pts], material)

    def finish(self, name):
        me = bpy.data.meshes.new(name)
        me.from_pydata(self.v, [], self.f)
        for m in self.mats:
            me.materials.append(mat(m))
        uv = me.uv_layers.new(name="UVMap")
        cl = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        li = 0
        for p, uvs, cols, mi in zip(me.polygons, self.uv, self.col, self.mi):
            p.material_index = mi
            p.use_smooth = True
            for u, c in zip(uvs, cols):
                uv.data[li].uv = u
                cl.data[li].color = c
                li += 1
        me.normals_split_custom_set_from_vertices([tuple(n) for n in self.nrm])
        ob = bpy.data.objects.new(name, me)
        scene.collection.objects.link(ob)
        print(f"{name:14s} {sum(len(p.vertices) - 2 for p in me.polygons)} triangles")
        return ob


def wobble_path(h, n, lean, seed):
    return [Vector((lean * (k / n) ** 2 + 0.10 * noise.noise(Vector((k * .5, seed, 0))) * min(1, k),
                    0.10 * noise.noise(Vector((k * .5, seed, 9))) * min(1, k), h * k / n)) for k in range(n + 1)]


# --------------------------------------------------------------------- trees
def pine(name, seed, h, radius, reach, lod):
    random.seed(seed)
    b = Builder()
    n = 5 if lod else 9
    path = wobble_path(h, n, random.uniform(-.3, .3), seed)
    path[0].z = -0.6
    b.tube(path, [radius * (1 - k / n) ** 0.85 + 0.015 for k in range(n + 1)], 5 if lod else 9, "Bark", (0, 0.35), 0.45, 0.0 if lod else 0.5, seed)
    z, k = h * random.uniform(0.17, 0.24), 0
    step, per = (h / 11, 5) if lod else (h / 24, 5)
    while z < h * 0.985:
        t = z / h
        fi = t * n
        i = min(int(fi), n - 1)
        c = path[i].lerp(path[i + 1], fi - i)
        ln = reach * ((1 - t) ** 0.8 * 0.95 + 0.10) * min(1, 0.55 + (t - 0.17) * 3.2)
        for q in range(per):
            a = k * 1.1 + q * 2 * math.pi / per + random.uniform(-.25, .25)
            l = ln * random.uniform(0.8, 1.15)
            d = Vector((math.cos(a), math.sin(a), 0.42 * t - 0.12 + random.uniform(-.08, .08)))
            b.card(c, d, Vector((0, 0, 1)), l, l * (0.98 if lod else 0.80), 1 if lod else 3, 0.42 * (1 - t * .6), "LeafPine",
                   (0.35 * t, 0.35 * t + 0.5), (0.35, 1.0), Vector((c.x, c.y, z - l * 0.8)))
        z += step * (1.12 - 0.35 * t)
        k += 1
    for q in range(2 if lod else 3):                              # leader
        a = q * math.pi / (2 if lod else 3)
        b.card(path[-1] - Vector((0, 0, h * .085)), Vector((0, 0, 1)), Vector((math.cos(a), math.sin(a), 0)),
               h * .1, h * .06, 1, 0, "LeafPine", (0.35, 0.6), (0.8, 1), path[-1] - Vector((0, 0, 1.5)))
    b.finish(name)


def broadleaf(name, seed, h, radius, crown, lod):
    random.seed(seed)
    b = Builder()
    n = 4 if lod else 7
    trunk_h = h * 0.62
    path = wobble_path(trunk_h, n, random.uniform(-.8, .8), seed)
    path[0].z = -0.6
    b.tube(path, [radius * (1 - 0.62 * k / n) for k in range(n + 1)], 5 if lod else 10, "Bark", (0, 0.2), 0.4, 0.0 if lod else 0.7, seed)
    centre = Vector((path[-1].x, path[-1].y, h * 0.68))
    tips = []
    limbs = 7
    for q in range(limbs):
        a = q * 2 * math.pi / limbs * 1.0 + random.uniform(-.35, .35)
        st = path[max(2, n - 1 - q % 3)] if not lod else path[-1 - q % 2]
        out = crown * random.uniform(0.55, 0.9)
        end = Vector((centre.x + math.cos(a) * out, centre.y + math.sin(a) * out, h * random.uniform(0.55, 0.86)))
        if q == 0:
            end = Vector((centre.x, centre.y, h * 0.93))
        m = 2 if lod else 4
        lp = [st.lerp(end, j / m) + Vector((0, 0, 0.5 * math.sin(math.pi * j / m))) for j in range(m + 1)]
        r0 = radius * 0.42
        b.tube(lp, [r0 * (1 - 0.85 * j / m) for j in range(m + 1)], 3 if lod else 6, "Bark", (0.15, 0.4), 0.6)
        tips += [lp[-1], lp[-1], lp[-2]]
    cards = 62 if lod else 190
    size = 2.5 if lod else 1.75
    for k in range(cards):
        tip = tips[k % len(tips)]
        off = Vector((random.gauss(0, 1), random.gauss(0, 1), random.gauss(0, .62))) * crown * 0.27
        p = tip + off
        out = (p - centre)
        d = (out.normalized() + Vector((random.uniform(-.7, .7), random.uniform(-.7, .7), random.uniform(-.25, .5)))).normalized()
        up = Vector((random.uniform(-1, 1), random.uniform(-1, 1), random.uniform(-.2, 1))).normalized()
        depth = min(1.0, out.length / crown)
        s = size * random.uniform(0.75, 1.2)
        b.card(p - d * s * .5, d, up, s, s, 1, 0, "LeafBroad", (0.3, 0.75), (0.30 + 0.45 * depth, 0.45 + 0.55 * depth),
               centre - Vector((0, 0, crown * .5)), 0.85)
    b.finish(name)


for lod, sfx in ((0, ""), (1, "_lod1")):
    pine("pine_a" + sfx, 3, 14.5, 0.27, 3.5, lod)
    pine("pine_b" + sfx, 8, 11.0, 0.21, 2.9, lod)
    broadleaf("oak_a" + sfx, 5, 11.0, 0.34, 4.2, lod)
    broadleaf("oak_b" + sfx, 21, 8.0, 0.20, 3.0, lod)

random.seed(4)                                                    # dead snag
b = Builder()
p = wobble_path(7.5, 7, 0.5, 40)
p[0].z = -0.6
b.tube(p, [0.24 * (1 - .8 * k / 7) for k in range(8)], 8, "Bark", (0, .1), .45, .6, 3)
for q in range(8):
    s = p[2 + q % 5]
    a = q * 2.4
    e = s + Vector((math.cos(a), math.sin(a), random.uniform(.1, .7))) * random.uniform(.7, 1.9)
    b.tube([s, s.lerp(e, .5) + Vector((0, 0, .12)), e], [.06, .04, .012], 4, "Bark", (0.05, .3), .8)
b.finish("snag")

# -------------------------------------------------------------------- plants
random.seed(12)
b = Builder()
for k in range(16):
    a = k * 2.4
    el = 0.35 + 0.9 * (k / 16)
    d = Vector((math.cos(a) * math.cos(el), math.sin(a) * math.cos(el), math.sin(el)))
    s = random.uniform(.8, 1.15)
    b.card(Vector((d.x * .1, d.y * .1, -.08)), d, Vector((-math.sin(a), math.cos(a), random.uniform(-.8, .8))), s, s, 1, 0,
           "LeafBroad", (0.05, .7), (.35, 1), Vector((0, 0, -.3)))
b.finish("bush")
b = Builder()
for k in range(10):
    a = k * 2 * math.pi / 10 + random.uniform(-.25, .25)
    d = Vector((math.cos(a), math.sin(a), random.uniform(.8, 1.3)))
    b.card(Vector((0, 0, -.03)), d, Vector((0, 0, 1)), random.uniform(.65, .95), .34, 4, 1.7, "LeafFern", (0, .8), (.35, 1), Vector((0, 0, -.6)), .5)
b.finish("fern")
b = Builder()
for k in range(3):
    a = k * math.pi / 3 + .2
    b.card(Vector((math.cos(a + 1.3) * .05, math.sin(a + 1.3) * .05, -.04)), Vector((random.uniform(-.12, .12), random.uniform(-.12, .12), 1)),
           Vector((math.cos(a), math.sin(a), 0)), .5, .62, 1, 0, "LeafGrass", (0, 1), (.4, 1), Vector((0, 0, -3)), .2)
b.finish("grass")


# --------------------------------------------------------------------- rocks
def rock(name, seed, sub, stretch, ratio):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1)
    random.seed(seed)
    planes = [(Vector((random.gauss(0, 1), random.gauss(0, 1), random.gauss(0, 1))).normalized(), random.uniform(.62, .9)) for _ in range(13)]
    for v in bm.verts:
        d = v.co.normalized()
        r = min([1.0] + [h / max(d.dot(n), 1e-3) for n, h in planes if d.dot(n) > .2])
        r *= 1 + .10 * noise.noise(d * 2.2 + Vector((seed, 0, 0))) + .045 * noise.noise(d * 6 + Vector((seed, 0, 0)))
        v.co = Vector((d.x * r * stretch[0], d.y * r * stretch[1], d.z * r * stretch[2]))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    m = ob.modifiers.new("d", "DECIMATE")
    m.ratio = ratio
    bpy.ops.object.modifier_apply(modifier="d")
    me = ob.data
    me.materials.append(mat("Rock"))
    cl = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    for p in me.polygons:
        p.use_smooth = True
        for li in p.loop_indices:
            z = me.vertices[me.loops[li].vertex_index].co.z / stretch[2]
            cl.data[li].color = (0, .45 + .55 * min(1, max(0, z + .7)), 0, 1)
    print(f"{name:14s} {len(me.polygons)} triangles")


rock("rock_a", 1, 4, (1.15, .9, .75), .16)
rock("rock_b", 2, 4, (.9, 1.2, 1.0), .16)
rock("rock_c", 3, 3, (1.0, .85, .55), .3)

# ---------------------------------------------------------------------- props
b = Builder()
pts = [Vector((x, .10 * noise.noise(Vector((x, 0, 0))), .22 + .05 * noise.noise(Vector((x, 5, 0))))) for x in (-2.6, -1.7, -.8, .1, 1, 1.8, 2.5)]
b.tube(pts, [.31, .30, .29, .275, .26, .25, .235], 10, "Bark", (0, 0), .45, 0, 0, True)
b.tube([Vector((.4, 0, .3)), Vector((.6, .1, .75)), Vector((.75, .15, 1.0))], [.07, .05, .02], 5, "Bark", (0, 0), .8)
b.finish("log")

random.seed(9)
b = Builder()                                                     # lean-to shelter
W, H, DEP = 1.75, 2.05, 2.3
for x in (-W, W):
    b.tube([Vector((x, 0, -.4)), Vector((x * 1.01, .02, H * .5)), Vector((x, 0, H + .22))], [.075, .07, .055], 7, "Bark", vscale=.9, cap=True)
b.tube([Vector((-W - .35, -.02, H)), Vector((0, 0, H - .05)), Vector((W + .35, .02, H + .03))], [.065, .07, .06], 7, "Bark", vscale=.9, cap=True)
for k in range(17):
    x = -W - .12 + k * (2 * W + .24) / 16
    if k in (11,):                                                # gap: the camp is abandoned
        continue
    j = random.uniform(-.06, .06)
    top = Vector((x + j, -.28 + random.uniform(-.12, .08), H + .19))
    bot = Vector((x - j, DEP, random.uniform(-.12, -.05)))
    b.tube([bot, bot.lerp(top, .5) + Vector((0, 0, random.uniform(-.03, .03))), top], [.085, .08, .062], 6, "Bark", vscale=.9, cap=True)
for k in range(58):                                               # brush covering
    t, x = random.random(), random.uniform(-W, W)
    if 0.7 < x < 1.15:
        continue
    q = Vector((x, DEP * (1 - t) - .1, H * t + .24))
    b.card(q, Vector((random.uniform(-.35, .35), .75, -.62)), Vector((0, .65, .75)), random.uniform(.75, 1.1), .8, 2, .1, "LeafPine", (0, .1), (.55, .95), Vector((x, 0, -3)), .3)
b.finish("shelter")

b = Builder()                                                     # cold fire pit
for k in range(4):
    a = k * .8 + .3
    d = Vector((math.cos(a), math.sin(a), 0))
    b.tube([d * -.36 + Vector((0, 0, .05)), Vector((0, 0, .13)), d * .36 + Vector((0, 0, .05))], [.045, .05, .04], 6, "Char", vscale=1, cap=True)
b.finish("firepit")

b = Builder()                                                     # supply crate
S = .36


def slab(c, sx, sy, sz):
    cs = [Vector((x * sx, y * sy, z * sz)) + c for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]
    for ids, nn in (((0, 1, 3, 2), (-1, 0, 0)), ((4, 6, 7, 5), (1, 0, 0)), ((0, 4, 5, 1), (0, -1, 0)),
                    ((2, 3, 7, 6), (0, 1, 0)), ((0, 2, 6, 4), (0, 0, -1)), ((1, 5, 7, 3), (0, 0, 1))):
        o = random.random()
        lenu = 1.2
        b.poly([cs[i] for i in ids], [(o, 0), (o + .2, 0), (o + .2, lenu), (o, lenu)], [(0, .85, .5, 1)] * 4, [nn] * 4, "Wood")


for face in range(4):
    a = face * math.pi / 2
    n = Vector((round(math.cos(a)), round(math.sin(a)), 0))
    for k in range(4):
        z = .09 + k * .165
        slab(n * S + Vector((0, 0, z)), .018 if n.x else S, .018 if n.y else S, .075)
for x in (-1, 1):
    for y in (-1, 1):
        slab(Vector((x * S, y * S, .335)), .038, .038, .345)
for k in range(4):
    slab(Vector((-S + .1 + k * .175, 0, .69)), .082, S + .02, .016)
b.finish("crate")

for i, ob in enumerate(scene.objects):
    ob.location = (0, 0, 0)
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_animations=False,
                          export_vertex_color="ACTIVE", export_normals=True)
