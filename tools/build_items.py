"""Builds assets/models/items.glb: tools, weapons, food and camp items.

Usage:  python3 tools/build_items.py assets/models/items.glb assets/icons [only,these,icons]
Needs:  pip install bpy numpy

Every object is original. Object names match the "mesh" entries in
scripts/items/item_db.gd. Items point along +Y in Blender (forward, -Z, in
Godot) with the origin where the hand holds them. Colours are vertex colours.
"""
import math
import random
import sys

import bpy
import bmesh
from mathutils import Matrix, Vector, noise

OUT = sys.argv[1]
ICONS = sys.argv[2] if len(sys.argv) > 2 else None
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
MAT = bpy.data.materials.new("Item")
MAT.use_nodes = True
_vc = MAT.node_tree.nodes.new("ShaderNodeVertexColor")
_vc.layer_name = "Col"
MAT.node_tree.links.new(_vc.outputs["Color"], next(n for n in MAT.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"])
random.seed(4)

WOOD, BARK, PALE = (0.17, 0.095, 0.045), (0.085, 0.055, 0.032), (0.42, 0.29, 0.16)
STONE, IRON, BRASS = (0.20, 0.20, 0.19), (0.055, 0.058, 0.062), (0.48, 0.31, 0.09)
CORD, LEATHER = (0.36, 0.26, 0.14), (0.12, 0.062, 0.030)
V = Vector


class Item:
    def __init__(self, name):
        self.name, self.bm = name, bmesh.new()
        self.col = self.bm.verts.layers.float_color.new("Col")

    def paint(self, verts, color, vary=0.22, tip=None):
        for v in verts:
            n = 1 + vary * noise.noise(v.co * 38) + vary * 0.6 * noise.noise(v.co * 120)
            c = tip(v.co) if tip else color
            v[self.col] = (*(x * n for x in c), 1)
        return verts

    def rod(self, a, b, r0, r1, color, sides=8, vary=0.22, tip=None):
        a, b = V(a), V(b)
        d = b - a
        m = Matrix.Translation((a + b) / 2) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4()
        r = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=sides, radius1=r0, radius2=max(r1, 1e-4), depth=d.length, matrix=m)
        return self.paint(r["verts"], color, vary, tip)

    def path(self, pts, radii, color, sides=6, vary=0.2, tip=None):
        pts, prev, made = [V(p) for p in pts], None, []
        for k, p in enumerate(pts):
            t = (pts[min(k + 1, len(pts) - 1)] - pts[max(k - 1, 0)]).normalized()
            a = t.cross(V((0.31, 0.17, 1)) if abs(t.z) < 0.9 else V((1, 0.2, 0))).normalized()
            b = t.cross(a)
            r = radii[k] if isinstance(radii, (list, tuple)) else radii
            ring = [self.bm.verts.new(p + (a * math.cos(2 * math.pi * i / sides) + b * math.sin(2 * math.pi * i / sides)) * r) for i in range(sides)]
            made += ring
            if prev:
                for i in range(sides):
                    self.bm.faces.new([prev[i], prev[(i + 1) % sides], ring[(i + 1) % sides], ring[i]])
            else:
                self.bm.faces.new(ring[::-1])
            prev = ring
        self.bm.faces.new(prev)
        return self.paint(made, color, vary, tip)

    def box(self, center, size, color, bevel=0.0, turn=None, vary=0.2):
        m = Matrix.Translation(center) @ (turn.to_4x4() if turn else Matrix()) @ Matrix.Diagonal((*size, 1))
        vs = bmesh.ops.create_cube(self.bm, size=1.0, matrix=m)["verts"]
        if bevel:
            es = list({e for v in vs for e in v.link_edges})
            vs = bmesh.ops.bevel(self.bm, geom=es + vs, offset=bevel, segments=2, profile=0.6, affect="EDGES")["verts"]
        return self.paint(vs, color, vary)

    def ball(self, center, radii, color, sub=2, rough=0.0, turn=None, vary=0.15, tip=None):
        m = Matrix.Translation(center) @ (turn.to_4x4() if turn else Matrix()) @ Matrix.Diagonal((*radii, 1))
        vs = bmesh.ops.create_icosphere(self.bm, subdivisions=sub, radius=1.0, matrix=m)["verts"]
        if rough:
            for v in vs:
                d = v.co - V(center)
                v.co += d * rough * noise.noise(d * (1.6 / max(radii)) + V(center) * 9 + V((3, 1, 7)))
        return self.paint(vs, color, vary, tip)

    def leaf(self, base, tip_, width, color, fold=0.25):
        base, tip_ = V(base), V(tip_)
        d = tip_ - base
        side = d.cross(V((0, 0, 1))).normalized() * width
        up = side.cross(d).normalized() * width * fold
        rows = [[base] * 1, [base + d * .35 - side + up, base + d * .35, base + d * .35 + side + up], [base + d * .7 - side * .7 + up, base + d * .7, base + d * .7 + side * .7 + up], [tip_]]
        vs = [[self.bm.verts.new(p) for p in r] for r in rows]
        f = self.bm.faces.new
        f([vs[0][0], vs[1][1], vs[1][0]])
        f([vs[0][0], vs[1][2], vs[1][1]])
        for i in (0, 1):
            f([vs[1][i], vs[1][i + 1], vs[2][i + 1], vs[2][i]])
        f([vs[2][0], vs[2][1], vs[3][0]])
        f([vs[2][1], vs[2][2], vs[3][0]])
        return self.paint([v for r in vs for v in r], color, 0.3)

    def wrap(self, y0, y1, r, color=CORD, turns=5):
        for i in range(turns):
            y = y0 + (y1 - y0) * (i + .5) / turns
            self.rod((0, y - abs(y1 - y0) / turns * .46, 0), (0, y + abs(y1 - y0) / turns * .46, 0), r, r, color, 8)

    def done(self, sharp=40):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces[:])
        for f in self.bm.faces:
            f.smooth = True
        for e in self.bm.edges:
            if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(sharp):
                e.smooth = False
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        me.materials.append(MAT)
        me.color_attributes.active_color = me.color_attributes["Col"]
        me.color_attributes.render_color_index = 0
        ob = bpy.data.objects.new(self.name, me)
        scene.collection.objects.link(ob)
        print(f"{self.name:14s} {sum(len(p.vertices) - 2 for p in me.polygons)} triangles")


def rx(d):
    return Matrix.Rotation(math.radians(d), 3, "X")


def ry(d):
    return Matrix.Rotation(math.radians(d), 3, "Y")


def rz(d):
    return Matrix.Rotation(math.radians(d), 3, "Z")


# ---------------------------------------------------------------- resources
i = Item("wood")
i.path([(-.02, -.36, .025), (.01, -.1, .035), (-.01, .15, .03), (.02, .38, .03)], [.024, .027, .023, .017], BARK, 7, .4)
i.path([(.06, -.30, .02), (.05, 0, .03), (.09, .30, .025)], [.019, .020, .014], BARK, 6, .4)
i.path([(0, .12, .035), (-.06, .22, .05), (-.08, .30, .045)], [.011, .009, .005], BARK, 5, .4)
i.done()

i = Item("stone")
i.ball((0, 0, .055), (.10, .125, .07), STONE, 2, .55, vary=.35)
i.ball((.13, .05, .03), (.05, .045, .04), STONE, 1, .4, vary=.35)
i.done(25)

i = Item("leaves")
for k in range(13):
    a = k * 2.4
    i.leaf((.02 * math.cos(a), .02 * math.sin(a), .01 + k * .004), (.20 * math.cos(a), .20 * math.sin(a), .05 + .012 * (k % 4)), .04, (.075, .16, .03) if k % 3 else (.12, .19, .04))
i.done()

i = Item("rope")
for k in range(4):
    r = .085 + .012 * (k % 2)
    i.path([(r * math.cos(w * math.pi / 9), r * math.sin(w * math.pi / 9), .02 + k * .021 + .003 * math.sin(w)) for w in range(19)], .0125, CORD, 6, .35)
i.path([(.085, 0, .08), (.13, .05, .05), (.15, .12, .015)], .011, CORD, 6, .35)
i.done()

i = Item("berries")
for k in range(9):
    a, r = k * 2.4, .018 * math.sqrt(k)
    i.ball((r * math.cos(a), r * math.sin(a), .025 + .012 * (k % 3)), (.019,) * 3, (.38, .016, .03), 1, vary=.3)
for a in (0.4, 2.3, 4.4):
    i.leaf((0, 0, .02), (.085 * math.cos(a), .085 * math.sin(a), .035), .024, (.06, .15, .03))
i.done(60)

i = Item("berry_sprig")                                          # scattered over a berry bush
for k in range(46):
    a, h = k * 2.39996, random.uniform(.28, .92)
    r = .60 * math.sqrt(max(0.05, 1 - ((h - .5) / .55) ** 2)) * random.uniform(.86, 1.0)
    c = V((r * math.cos(a), r * math.sin(a), h))
    for q in range(3):
        i.ball(c + V((random.uniform(-.03, .03), random.uniform(-.03, .03), random.uniform(-.03, .02))), (.021,) * 3, (.42, .014, .03), 1, vary=.25)
i.done(60)

i = Item("apple")


def apple_color(c):
    return (.34, .05, .022) if noise.noise(c * 14) > -.12 else (.36, .30, .06)


for v in i.ball((0, 0, .037), (.041, .041, .038), (0, 0, 0), 2, tip=apple_color):
    if math.hypot(v.co.x, v.co.y) < .012:
        v.co.z -= .010 if v.co.z > .03 else -.006
i.rod((0, 0, .06), (.006, 0, .088), .0025, .002, BARK, 5)
i.leaf((.004, 0, .08), (.045, .01, .088), .012, (.08, .18, .04))
i.done(60)

i = Item("herb")
for k in range(15):
    a, up = k * 2.4, .10 + .16 * ((k * 7) % 5) / 5
    i.leaf((.01 * math.cos(a), .01 * math.sin(a), .01), (.15 * math.cos(a), .15 * math.sin(a), up), .032, (.10, .24, .10))
for k in range(4):
    a = k * 1.7
    top = V((.05 * math.cos(a), .05 * math.sin(a), .34 + .03 * k))
    i.path([(0, 0, 0), top * .55, top], .004, (.10, .20, .06), 5)
    for q in range(6):
        w = q * math.pi / 3
        i.leaf(top, top + V((.035 * math.cos(w), .035 * math.sin(w), .012)), .012, (.66, .62, .78))
    i.ball(top + V((0, 0, .006)), (.010, .010, .008), (.55, .38, .05), 1)
i.done()

# ---------------------------------------------------------------- food and water
for name, raw in (("raw_meat", True), ("cooked_meat", False)):
    i = Item(name)

    def meat(c, raw=raw):
        n = noise.noise(c * 30 + V((0, c.x * 60, 0)))
        if raw:
            return (.50, .34, .27) if n > .28 or c.z > .062 else (.34, .035, .032)
        return (.045, .02, .010) if n > .22 else (.17, .068, .026)
    i.ball((0, .02, .035), (.075, .115, .036), (0, 0, 0), 3, .35, tip=meat, vary=.15)
    i.rod((0, -.07, .035), (0, -.17, .040), .013, .012, (.62, .54, .40))
    i.ball((-.010, -.175, .04), (.018, .016, .016), (.62, .54, .40), 1)
    i.ball((.012, -.175, .04), (.018, .016, .016), (.62, .54, .40), 1)
    i.done(50)

for name, raw in (("raw_fish", True), ("cooked_fish", False)):
    i = Item(name)
    back, side = ((.055, .085, .075), (.42, .44, .40)) if raw else ((.05, .025, .012), (.24, .115, .045))

    def scales(c, back=back, side=side):
        t = max(0, min(1, (c.z - .025) * 22))
        return tuple(a + (b - a) * t for a, b in zip(side, back))
    i.path([(0, y, .032) for y in (-.13, -.09, -.02, .05, .11, .145)], [.010, .020, .034, .036, .024, .006], (0, 0, 0), 10, tip=scales)
    i.leaf((0, -.115, .032), (0, -.215, .085), .004, back)
    i.leaf((0, -.115, .032), (0, -.215, -.005), .004, back)
    for s in (-1, 1):
        i.box((0, -.16, .036 + s * .022), (.006, .075, .034), back, turn=rx(s * -28))
        i.ball((s * .020, .108, .040), (.005, .006, .006), (.01, .01, .01), 1)
    i.box((0, .02, .074), (.005, .075, .022), back, turn=rx(-8))
    i.done(50)

i = Item("fruit_salad")
i.rod((0, 0, 0), (0, 0, .055), .055, .095, WOOD, 14)
for k in range(11):
    a, r = k * 2.4, .024 * math.sqrt(k)
    i.ball((r * math.cos(a), r * math.sin(a), .066), (.020,) * 3, (.42, .02, .03) if k % 3 else (.50, .36, .10), 1)
i.done()

for name, band in (("flask_empty", LEATHER), ("flask_river", (.16, .17, .07)), ("flask_clean", (.05, .20, .32))):
    i = Item(name)
    i.path([(0, 0, z) for z in (0, .012, .10, .15, .172, .176, .20)], [.040, .047, .047, .036, .018, .016, .016], (.30, .32, .31), 14, .08)
    i.rod((0, 0, .198), (0, 0, .222), .020, .020, (.03, .03, .03), 12)
    i.path([(0, 0, .035), (0, 0, .085)], .0495, band, 14, .15)
    i.done()

i = Item("bandage")
i.rod((-.05, 0, .035), (.05, 0, .035), .035, .035, (.62, .58, .49), 16, .12)
i.rod((-.051, 0, .035), (.051, 0, .035), .013, .013, (.30, .27, .22), 10)
i.box((0, .055, .006), (.095, .09, .006), (.62, .58, .49))
i.leaf((-.02, .06, .012), (.03, .09, .016), .014, (.10, .24, .10))
i.done()

# ---------------------------------------------------------------- tools and weapons (origin = grip)
i = Item("stone_axe")
i.path([(0, -.13, -.006), (0, .05, 0), (0, .25, .004), (0, .43, -.002)], [.017, .015, .015, .019], WOOD, 9, .35)


def edge(c):
    return (.36, .36, .34) if c.z < -.125 else STONE


for v in i.ball((0, .365, -.045), (.022, .055, .115), (0, 0, 0), 3, .16, vary=.35, tip=edge):
    if v.co.z < -.10:
        v.co.x *= .35
        v.co.y = .365 + (v.co.y - .365) * 1.9
for k, dy in enumerate((-.045, .045)):
    for z in (-.03, .022):
        i.path([(.026, .365 + dy, z), (0, .365 + dy * 1.25, z), (-.026, .365 + dy, z), (-.026, .365 - dy, z * .7), (.026, .365 - dy, z * .7)], .006, CORD, 5)
i.wrap(-.06, .05, .0185, LEATHER, 6)
i.done(35)

i = Item("stone_knife")
i.rod((0, -.06, 0), (0, .055, 0), .013, .014, WOOD, 8)
i.wrap(.02, .07, .0165, CORD, 5)
for v in i.ball((0, .145, 0), (.007, .105, .024), STONE, 3, .15, vary=.4):
    v.co.x *= 1 - .7 * min(1, abs(v.co.z) / .022)
i.done(30)

i = Item("spear")
i.path([(0, -.85, .004), (0, -.3, -.004), (0, .3, .003), (0, .78, 0)], [.013, .015, .014, .012], WOOD, 8, .35)
for v in i.ball((0, .90, 0), (.011, .135, .034), STONE, 3, .12, vary=.4):
    k = max(0, (v.co.y - .88) / .155)
    v.co.z *= 1 - .75 * k
    v.co.x *= 1 - .6 * min(1, abs(v.co.z) / .03)
i.wrap(.70, .83, .0165, CORD, 9)
i.wrap(-.06, .06, .0175, LEATHER, 5)
i.done(30)

for name, pull in (("bow", 0.0), ("bow_drawn", 0.40)):
    i = Item(name)
    bend = .10 + pull * .28
    limb = []
    for k in range(17):
        z = -.66 + k * 1.32 / 16
        u = abs(z) / .66
        limb.append((0, .015 - bend * u * u * 1.9 + .045 * max(0, u - .82) / .18, z * (1 - pull * .16 * u)))
    i.path(limb, [.006 + .011 * (1 - (abs(k - 8) / 8) ** 1.6) for k in range(17)], WOOD, 8, .3)
    i.rod((0, .014, -.055), (0, .014, .055), .019, .019, LEATHER, 10)
    a, b = V(limb[0]) + V((0, -.004, .03)), V(limb[-1]) + V((0, -.004, -.03))
    nock = V((0, -.16 - pull, 0)) if pull else (a + b) / 2
    i.path([a, nock, b], .0026, (.55, .50, .40), 5, .05)
    i.done()

i = Item("arrow")                                               # origin at the nock
i.rod((0, 0, 0), (0, .70, 0), .0046, .0046, PALE, 6)
for v in i.ball((0, .725, 0), (.004, .038, .013), STONE, 2):
    v.co.z *= 1 - .7 * max(0, (v.co.y - .72) / .04)
for k in range(3):
    a = k * 2.094 + .5
    i.box((.014 * math.cos(a), .075, .014 * math.sin(a)), (.022, .10, .0012), (.45, .40, .33) if k else (.35, .06, .03), turn=ry(-math.degrees(a)))
i.done()

i = Item("rifle")                                               # origin at the pistol grip
i.path([(0, -.335, -.075), (0, -.24, -.060), (0, -.12, -.026), (0, -.03, -.010), (0, .08, .012), (0, .30, .016), (0, .47, .020)],
       [.043, .040, .027, .022, .026, .024, .016], WOOD, 12, .28)
i.box((0, -.345, -.075), (.040, .014, .105), (.02, .018, .017), .004)
i.rod((0, .05, .040), (0, .88, .040), .0125, .0085, IRON, 12, .1)
i.box((0, .10, .036), (.030, .20, .036), IRON, .006, vary=.1)
i.rod((.014, .045, .044), (.062, .035, .026), .005, .005, IRON, 8, .1)
i.ball((.066, .034, .024), (.011,) * 3, IRON, 1, vary=.1)
i.box((0, .11, -.020), (.022, .075, .045), IRON, .004, vary=.1)
i.path([(0, .055, -.012), (0, .045, -.042), (0, .005, -.044), (0, -.012, -.022)], .0032, IRON, 6, .1)
i.box((0, .85, .056), (.004, .018, .020), IRON, vary=.1)
i.box((0, .20, .060), (.018, .010, .014), IRON, vary=.1)
i.path([(0, .43, -.002), (0, .22, -.07), (0, -.08, -.115), (0, -.27, -.095)], .006, LEATHER, 5)
i.done(35)

i = Item("cartridge")
for k, (x, y) in enumerate(((0, 0), (.02, .008), (.006, .021), (-.016, .012), (.022, -.016))):
    i.rod((x, y, 0), (x, y, .050), .0062, .0062, BRASS, 9, .08)
    i.rod((x, y, .050), (x, y, .070), .0050, .0012, (.30, .13, .06), 9, .08)
i.done()

i = Item("torch")
i.path([(0, -.14, 0), (0, .12, .004), (0, .36, 0)], [.014, .015, .018], WOOD, 8, .35)
i.path([(0, .30, 0), (0, .33, 0), (0, .42, 0), (0, .47, 0)], [.022, .034, .036, .018], (.11, .085, .055), 9, .6)
for y in (.33, .37, .41):
    i.rod((0, y - .006, 0), (0, y + .006, 0), .037, .037, CORD, 9, .3)
i.done()

i = Item("fishing_rod")
i.path([(0, -.22, 0), (0, .3, 0), (0, .9, .012), (0, 1.35, .045)], [.014, .012, .008, .004], PALE, 7, .3)
i.wrap(-.10, .08, .0165, LEATHER, 6)
i.path([(0, 1.35, .045), (0, 1.36, -.25), (0, 1.352, -.55)], .0014, (.6, .6, .55), 4)
i.done()

i = Item("float")
i.ball((0, 0, .012), (.030, .030, .034), (.55, .05, .03), 2)
i.ball((0, 0, -.012), (.029, .029, .030), (.6, .56, .48), 2)
i.rod((0, 0, .03), (0, 0, .095), .004, .003, PALE, 5)
i.done(60)

# ---------------------------------------------------------------- camp
i = Item("campfire")
for k in range(12):
    a = k * math.tau / 12
    i.ball((.50 * math.cos(a), .50 * math.sin(a), .05), (.115, .09, .085), STONE, 2, .45, rz(math.degrees(a)), .35)
for k in range(6):
    a = k * math.tau / 6 + .2
    i.path([(.40 * math.cos(a), .40 * math.sin(a), .035), (.06 * math.cos(a + .5), .06 * math.sin(a + .5), .34)], [.043, .034], BARK, 7, .5,
           tip=lambda c: (.018, .015, .013) if c.z > .17 else BARK)
i.ball((0, 0, .0), (.40, .40, .035), (.035, .032, .030), 2, .3, vary=.5)
i.done()

i = Item("storage_box")
for z in (.07, .20, .33):
    for s in (-1, 1):
        i.box((0, s * .255, z), (.84, .03, .118), WOOD, .006, vary=.4)
        i.box((s * .405, 0, z), (.03, .48, .118), WOOD, .006, vary=.4)
for k in range(4):
    i.box((0, -.19 + k * .127, .415), (.88, .118, .03), PALE, .006, vary=.4)
for s in (-1, 1):
    i.box((s * .28, 0, .437), (.07, .54, .018), WOOD, .004, vary=.4)
    for q in (-1, 1):
        i.box((s * .40, q * .25, .2), (.055, .055, .40), WOOD, .006, vary=.4)
i.path([(-.09, -.275, .30), (-.05, -.31, .25), (.05, -.31, .25), (.09, -.275, .30)], .010, CORD, 6)
i.box((0, 0, .03), (.80, .48, .02), BARK)
i.done()

i = Item("shelter")                                              # icon only: the real one is in forest_kit.glb
for s in (-1, 1):
    i.path([(s * .62, .42, 0), (s * .62, .36, .86)], .03, BARK)
i.path([(-.74, .36, .86), (.74, .36, .86)], .03, BARK)
for k in range(7):
    i.path([(-.66 + k * .22, .42, .92), (-.66 + k * .22, -.66, .0)], .022, BARK)
for r_ in range(6):
    for k in range(9):
        y, z = .30 - r_ * .16, .86 - r_ * .135
        i.leaf((-.68 + k * .17, y + .06, z + .06), (-.66 + k * .17, y - .20, z - .13), .075, (.075, .15, .03) if (k + r_) % 2 else (.11, .17, .04))
i.done()

# ---------------------------------------------------------------- guns (origin = pistol grip, +Y = muzzle)
STEEL, POLY, OLIVE, TAN = (0.075, 0.078, 0.084), (0.030, 0.031, 0.033), (0.075, 0.095, 0.045), (0.26, 0.19, 0.11)
WALNUT = (0.20, 0.085, 0.035)


def grip(i, color, tilt=14, length=.105, y=0.0, z=-.030):
    i.box((0, y - .006, z), (.030, .044, length), color, .007, rx(tilt))


def trigger(i, y=.045, z=-.012):
    i.path([(0, y + .026, z), (0, y + .020, z - .032), (0, y - .020, z - .034), (0, y - .030, z - .010)], .0030, STEEL, 6, .1)
    i.rod((0, y, z + .004), (0, y + .006, z - .022), .0026, .0022, STEEL, 6)


def magazine(i, y, z, length, depth=.034, color=POLY, curve=0.0, width=.022):
    parts = 6
    for k in range(parts):
        u = (k + .5) / parts
        i.box((0, y + curve * u * u, z - length * u), (width, depth, length / parts * 1.25), color, .003, rx(math.degrees(math.atan2(2 * curve * u, length))), .12)


def rail(i, y0, y1, z):
    n = int((y1 - y0) / .018)
    for k in range(n):
        i.box((0, y0 + (k + .5) * (y1 - y0) / n, z), (.018, .010, .007), STEEL, vary=.1)


def red_dot(i, y, z):
    i.box((0, y, z), (.022, .052, .010), POLY, .002)
    i.path([(0, y - .022, z + .024), (0, y + .024, z + .024)], .019, POLY, 14, .1)
    i.rod((0, y - .0225, z + .024), (0, y - .0232, z + .024), .015, .015, (.02, .10, .14), 14, .05)
    i.rod((0, y + .0245, z + .024), (0, y + .0252, z + .024), .015, .015, (.16, .05, .02), 14, .05)


i = Item("pistol")
grip(i, POLY, 12, .100, -.004, -.036)
i.box((0, .052, .014), (.026, .165, .022), POLY, .004)
i.box((0, .050, .036), (.027, .185, .026), STEEL, .005, vary=.1)
for k in range(5):
    i.box((0, -.030 + k * .007, .037), (.0285, .003, .020), POLY)
i.rod((0, .14, .036), (0, .150, .036), .0085, .0085, POLY, 10)
i.box((0, .135, .052), (.004, .008, .006), TAN)
i.box((0, -.034, .052), (.016, .007, .006), POLY)
trigger(i, .040, .004)
i.done(35)

i = Item("revolver")
grip(i, WALNUT, 24, .105, -.012, -.030)
i.box((0, .030, .018), (.022, .090, .052), STEEL, .006, vary=.1)
i.rod((0, .012, .024), (0, .066, .024), .0235, .0235, IRON, 12, .1)
for k in range(6):
    a = k * math.tau / 6
    i.rod((.021 * math.cos(a), .016, .024 + .021 * math.sin(a)), (.021 * math.cos(a), .070, .024 + .021 * math.sin(a)), .0045, .0045, POLY, 6)
i.rod((0, .066, .036), (0, .232, .036), .0115, .0105, STEEL, 12, .1)
i.box((0, .145, .020), (.011, .150, .014), STEEL, .003, vary=.1)
i.box((0, .222, .052), (.004, .016, .010), (.40, .10, .03))
i.box((0, -.026, .050), (.008, .018, .020), IRON, .002, rx(-25))
trigger(i, .036, -.004)
i.done(35)

i = Item("smg")
grip(i, POLY, 12)
i.box((0, .070, .026), (.036, .270, .050), STEEL, .006, vary=.1)
i.box((0, .240, .024), (.038, .130, .040), POLY, .008)
for k in range(4):
    i.box((0, .195 + k * .028, .024), (.0395, .010, .018), (.012, .012, .013))
i.rod((0, .30, .026), (0, .372, .026), .0135, .0135, IRON, 12, .1)
magazine(i, .110, .004, .175, .030, POLY, .030)
i.box((0, .150, -.012), (.030, .040, .032), POLY, .005)
i.path([(0, -.065, .030), (0, -.225, .026)], .0085, STEEL, 8, .1)
i.path([(0, -.065, .006), (0, -.222, -.030)], .0065, STEEL, 8, .1)
i.box((0, -.232, -.004), (.026, .014, .088), POLY, .005)
rail(i, -.04, .17, .054)
red_dot(i, .065, .062)
trigger(i, .048, -.002)
i.done(35)

i = Item("shotgun")
i.path([(0, -.335, -.070), (0, -.24, -.056), (0, -.12, -.026), (0, -.03, -.012), (0, .03, .002)], [.041, .038, .027, .021, .023], WALNUT, 12, .28)
i.box((0, -.343, -.071), (.042, .016, .104), (.10, .03, .02), .004)
i.box((0, .095, .020), (.036, .190, .056), IRON, .007, vary=.1)
i.box((.0185, .095, .026), (.002, .066, .022), POLY)
i.rod((0, .19, .036), (0, .72, .036), .0145, .0135, IRON, 12, .1)
i.rod((0, .19, .008), (0, .64, .008), .0135, .0135, IRON, 12, .1)
i.rod((0, .255, .008), (0, .430, .008), .0275, .0265, WALNUT, 12, .25)
for k in range(7):
    i.rod((0, .268 + k * .024, .008), (0, .274 + k * .024, .008), .0288, .0288, (.10, .045, .02), 12)
i.box((0, .625, .022), (.020, .016, .046), IRON, .003)
i.ball((0, .705, .054), (.004,) * 3, (.55, .40, .12), 1)
for k in range(4):
    i.rod((-.027, .055 + k * .026, .004), (-.027, .055 + k * .026, .050), .0085, .0085, (.42, .04, .03), 8, .1)
trigger(i, .042, -.006)
i.done(35)

i = Item("assault_rifle")
grip(i, POLY, 16)
i.box((0, .070, .024), (.034, .230, .048), OLIVE, .006, vary=.12)
i.box((0, .110, .002), (.030, .070, .040), OLIVE, .005, vary=.12)
i.box((0, .315, .028), (.044, .280, .046), POLY, .010)
for k in range(6):
    for s in (-1, 1):
        i.box((s * .0215, .215 + k * .040, .028), (.003, .022, .016), (.010, .010, .011))
i.rod((0, .44, .030), (0, .625, .030), .0095, .0085, IRON, 10, .1)
i.rod((0, .610, .030), (0, .668, .030), .0135, .0135, POLY, 10, .1)
magazine(i, .110, -.012, .190, .058, POLY, .050, .024)
i.path([(0, -.040, .028), (0, -.160, .024)], .017, POLY, 10, .1)
i.box((0, -.225, .000), (.034, .135, .088), OLIVE, .012, rx(6), .12)
i.box((0, -.297, -.008), (.036, .014, .108), POLY, .005)
rail(i, -.02, .44, .053)
red_dot(i, .075, .061)
i.box((0, .420, .068), (.006, .012, .030), POLY)
trigger(i, .044, -.002)
i.done(35)

i = Item("machine_gun")
grip(i, POLY, 16)
i.box((0, .085, .026), (.046, .290, .070), IRON, .007, vary=.12)
i.box((0, .085, .064), (.040, .240, .012), POLY, .004)
i.box((0, .330, .012), (.050, .190, .042), TAN, .010, vary=.15)
i.rod((0, .23, .036), (0, .730, .036), .0165, .0135, IRON, 12, .1)
for k in range(9):
    i.rod((0, .440 + k * .026, .036), (0, .448 + k * .026, .036), .0205, .0205, POLY, 12)
i.rod((0, .725, .036), (0, .775, .036), .018, .018, POLY, 10)
i.box((-.004, .120, -.072), (.090, .130, .105), OLIVE, .010, vary=.15)
for k in range(8):
    i.rod((-.028 - .004 * k, .120, -.018 + k * .008), (-.028 - .004 * k, .160, -.018 + k * .008), .0050, .0044, BRASS, 6)
i.box((0, -.185, .004), (.042, .230, .080), TAN, .014, rx(5), .15)
i.box((0, -.302, -.006), (.044, .014, .112), POLY, .005)
for s in (-1, 1):
    i.path([(s * .012, .640, .016), (s * .040, .520, -.012), (s * .046, .440, -.016)], .0065, STEEL, 7, .1)
i.path([(0, .200, .072), (0, .170, .112), (0, .080, .112), (0, .055, .072)], .0070, POLY, 7)
trigger(i, .046, -.006)
i.done(35)

i = Item("sniper")
i.path([(0, -.330, -.064), (0, -.24, -.052), (0, -.13, -.030)], [.044, .040, .026], POLY, 12, .12)
grip(i, POLY, 18, .110, -.004, -.034)
i.box((0, -.200, .004), (.034, .150, .026), TAN, .010, vary=.15)
i.box((0, -.338, -.060), (.040, .018, .112), (.012, .012, .012), .005)
i.box((0, .110, .012), (.044, .330, .048), TAN, .012, vary=.18)
i.box((0, .350, .012), (.040, .180, .038), TAN, .012, vary=.18)
i.box((0, .080, .036), (.030, .200, .028), IRON, .006, vary=.1)
i.rod((0, .18, .040), (0, .900, .040), .0140, .0105, IRON, 12, .1)
i.rod((0, .890, .040), (0, .965, .040), .0165, .0165, POLY, 12)
i.rod((.014, .010, .040), (.062, .000, .020), .005, .005, STEEL, 8, .1)
i.ball((.067, -.001, .017), (.011,) * 3, POLY, 1)
magazine(i, .105, -.010, .080, .066)
for y in (.030, .130):
    i.box((0, y, .062), (.016, .018, .026), POLY, .003)
i.path([(0, y, .092) for y in (-.095, -.045, -.030, .150, .175, .255)], [.0215, .0215, .0150, .0150, .0255, .0255], POLY, 16, .08)
i.rod((0, -.0955, .092), (0, -.0965, .092), .017, .017, (.03, .09, .13), 14, .05)
i.rod((0, .2555, .092), (0, .2565, .092), .021, .021, (.10, .05, .16), 14, .05)
i.rod((0, .060, .104), (0, .060, .124), .009, .009, STEEL, 10, .1)
for s in (-1, 1):
    i.path([(s * .010, .430, -.010), (s * .030, .320, -.022), (s * .034, .230, -.024)], .0055, STEEL, 7, .1)
trigger(i, .044, -.012)
i.done(35)

i = Item("ak47")
ORANGE = (.26, .105, .035)
grip(i, ORANGE, 18, .105, -.004, -.032)
i.box((0, .085, .018), (.036, .270, .046), IRON, .005, vary=.1)
i.path([(0, -.045, .040), (0, .06, .046), (0, .20, .044)], .0185, IRON, 10, .1)
for k in range(6):
    i.box((0, -.02 + k * .034, .0625), (.026, .006, .004), POLY)
i.box((0, .300, .012), (.044, .180, .040), ORANGE, .010, vary=.25)
i.box((0, .290, .044), (.034, .150, .024), ORANGE, .008, vary=.25)
i.rod((0, .20, .024), (0, .640, .024), .0095, .0090, IRON, 10, .1)
i.rod((0, .37, .047), (0, .470, .047), .0085, .0085, IRON, 10, .1)
i.box((0, .470, .036), (.020, .022, .036), IRON, .003)
i.box((0, .605, .042), (.010, .020, .046), IRON, .002)
i.box((0, .605, .070), (.004, .008, .016), POLY)
i.rod((0, .630, .024), (0, .672, .024), .0125, .0125, POLY, 10, .1)
i.box((0, .195, .064), (.016, .050, .012), IRON, .002, rx(6))
magazine(i, .125, .000, .215, .060, (.050, .052, .056), .105, .026)
i.path([(0, -.050, .012), (0, -.16, -.004), (0, -.285, -.030)], [.022, .027, .040], ORANGE, 10, .25)
i.box((0, -.292, -.032), (.036, .014, .098), IRON, .004)
i.rod((.018, .090, .032), (.044, .088, .034), .0045, .0045, IRON, 7)
trigger(i, .046, -.004)
i.done(35)

i = Item("m4")
grip(i, POLY, 18)
i.box((0, .080, .026), (.034, .220, .050), (.050, .052, .056), .006, vary=.1)
i.box((0, .118, .000), (.030, .066, .036), (.050, .052, .056), .005, vary=.1)
i.rod((0, .19, .030), (0, .400, .030), .0265, .0245, POLY, 14, .1)
for k in range(8):
    i.rod((0, .205 + k * .024, .030), (0, .212 + k * .024, .030), .0278, .0278, (.014, .014, .015), 14)
i.rod((0, .40, .030), (0, .580, .030), .0090, .0085, IRON, 10, .1)
i.rod((0, .575, .030), (0, .622, .030), .0125, .0125, POLY, 10, .1)
i.path([(0, .420, .030), (0, .440, .075), (0, .455, .030)], .0050, IRON, 6)
i.path([(0, -.010, .056), (0, .000, .092), (0, .120, .092), (0, .145, .056)], .0075, POLY, 8)
i.box((0, .000, .098), (.014, .024, .016), POLY, .003)
magazine(i, .118, -.014, .165, .056, (.105, .108, .112), .030, .023)
i.rod((0, -.030, .026), (0, -.215, .026), .0135, .0135, IRON, 10, .1)
i.box((0, -.205, .008), (.032, .120, .070), POLY, .012, rx(4))
i.box((0, -.268, .000), (.034, .012, .098), (.014, .014, .015), .004)
i.box((0, .300, -.030), (.026, .034, .060), POLY, .008)
trigger(i, .044, -.002)
i.done(35)

i = Item("mp40")
grip(i, (.10, .045, .025), 14, .100)
i.rod((0, -.050, .026), (0, .235, .026), .0215, .0215, STEEL, 14, .1)
i.box((0, .090, .004), (.032, .290, .026), (.075, .034, .020), .007, vary=.2)
i.rod((0, .235, .026), (0, .455, .026), .0095, .0085, IRON, 10, .1)
i.rod((0, .235, .026), (0, .262, .026), .0175, .0150, IRON, 12, .1)
i.box((0, .435, .046), (.005, .020, .024), IRON, .002)
i.path([(0, .270, .010), (0, .440, .012)], .0050, STEEL, 6)
magazine(i, .205, .000, .235, .030, STEEL, .0, .022)
i.box((0, .205, -.004), (.032, .046, .046), STEEL, .005)
for s in (-1, 1):
    i.path([(s * .017, -.030, .014), (s * .015, -.150, .008), (s * .013, -.250, -.010)], .0055, STEEL, 7, .1)
i.box((0, -.258, -.012), (.040, .012, .095), STEEL, .005)
i.rod((-.020, .150, .034), (-.048, .150, .036), .0050, .0050, IRON, 7)
trigger(i, .046, -.004)
i.done(35)

i = Item("svd")
i.path([(0, -.060, .010), (0, -.16, .008), (0, -.315, -.002)], [.018, .019, .021], ORANGE, 10, .25)
i.path([(0, -.055, -.050), (0, -.17, -.064), (0, -.315, -.086)], [.016, .015, .019], ORANGE, 10, .25)
i.box((0, -.320, -.042), (.036, .030, .125), ORANGE, .008, vary=.25)
i.box((0, -.338, -.042), (.038, .012, .130), POLY, .005)
grip(i, ORANGE, 20, .090, -.012, -.026)
i.box((0, .100, .020), (.036, .280, .046), IRON, .006, vary=.1)
i.box((0, .345, .022), (.046, .220, .046), ORANGE, .012, vary=.25)
for k in range(4):
    for s in (-1, 1):
        i.box((s * .0225, .280 + k * .044, .032), (.003, .026, .012), (.012, .012, .013))
i.rod((0, .44, .030), (0, .850, .030), .0100, .0085, IRON, 12, .1)
i.rod((0, .840, .030), (0, .915, .030), .0130, .0110, POLY, 12, .1)
i.box((0, .780, .050), (.005, .020, .030), IRON, .002)
magazine(i, .115, .000, .110, .072, STEEL, .020, .026)
i.box((-.012, .060, .060), (.014, .090, .022), POLY, .003)
i.path([(0, y, .088) for y in (-.090, -.040, -.020, .110, .140, .200)], [.0190, .0190, .0145, .0145, .0210, .0210], POLY, 16, .08)
i.rod((0, -.0905, .088), (0, -.0915, .088), .015, .015, (.03, .09, .13), 14, .05)
i.rod((0, .2005, .088), (0, .2015, .088), .018, .018, (.10, .05, .16), 14, .05)
trigger(i, .044, -.004)
i.done(35)

i = Item("double_barrel")
i.path([(0, -.330, -.074), (0, -.24, -.060), (0, -.12, -.028), (0, -.03, -.012), (0, .05, .004)], [.043, .039, .027, .021, .024], WALNUT, 12, .3)
i.box((0, -.338, -.075), (.040, .014, .104), POLY, .004)
i.box((0, .085, .018), (.046, .110, .050), STEEL, .008, vary=.15)
for s in (-1, 1):
    i.rod((s * .0125, .13, .034), (s * .0125, .680, .034), .0145, .0125, IRON, 12, .1)
    i.rod((s * .0125, .6795, .034), (s * .0125, .6805, .034), .0095, .0095, (.004, .004, .004), 12, 0)
    i.path([(s * .012, .030, .040), (s * .014, .012, .060)], .0055, STEEL, 7)
i.path([(0, .15, .012), (0, .28, .010), (0, .400, .018)], [.024, .023, .014], WALNUT, 10, .3)
i.ball((0, .668, .050), (.004,) * 3, (.55, .40, .12), 1)
trigger(i, .048, -.006)
i.done(35)

# ---------------------------------------------------------------- ammunition boxes
for name, body, band, tip_, r_, h_ in (("light_ammo", (.30, .24, .10), (.52, .40, .12), (.45, .20, .10), .0065, .030),
                                       ("medium_ammo", (.07, .13, .06), (.55, .50, .30), (.35, .22, .08), .0058, .046),
                                       ("shell", (.38, .06, .035), (.60, .52, .36), (.46, .04, .03), .0100, .052)):
    i = Item(name)
    i.box((0, 0, .032), (.120, .085, .064), body, .005, vary=.15)
    i.box((0, 0, .030), (.1215, .0865, .018), band, .001, vary=.1)
    for k in range(3):
        x = -.034 + k * .034
        i.rod((x, -.066, .0), (x, -.066, h_ * .62), r_ * 1.35, r_ * 1.35, BRASS, 9, .08)
        i.rod((x, -.066, h_ * .62), (x, -.066, h_ * 1.35), r_ * 1.3, r_ * (.3 if name != "shell" else 1.3), tip_, 9, .08)
    i.done(40)

# ---------------------------------------------------------------- equipment. Worn ones face +Y and are centred on the body part
i = Item("helmet")
rows = 9
rings = []
for k in range(rows):
    ring = []
    for q in range(28):
        a = q * math.tau / 28
        front = max(0.0, math.sin(a))                              # +Y = face
        back = max(0.0, -math.sin(a))
        low = -.055 + .085 * front ** .7 - .035 * back             # open face, covered neck
        t = k / (rows - 1)
        z = low + (.128 - low) * (1 - (1 - t) ** 1.8)
        w = math.sqrt(max(0.0, 1 - (max(z, 0) / .130) ** 2)) * (1.0 + .06 * (1 - t) ** 3)
        ring.append(i.bm.verts.new((.121 * w * math.cos(a), .146 * w * math.sin(a), z)))
    rings.append(ring)
for a_, b_ in zip(rings, rings[1:]):
    for q in range(28):
        i.bm.faces.new([a_[q], a_[(q + 1) % 28], b_[(q + 1) % 28], b_[q]])
i.bm.faces.new(rings[-1])
i.paint([v for r in rings for v in r], OLIVE, .25)
i.path([v.co * 1.012 for v in rings[0]] + [rings[0][0].co * 1.012], .0055, POLY, 6)
i.box((0, .138, .062), (.040, .018, .034), POLY, .004, rx(-14))
for s in (-1, 1):
    i.box((s * .120, -.005, .010), (.012, .080, .024), POLY, .004)
    i.path([(s * .112, .030, -.018), (s * .088, .070, -.080), (s * .030, .098, -.118), (0, .100, -.122)], .0050, LEATHER, 6)
i.done(45)

i = Item("vest")
levels = [(-.185, .182, .150), (-.12, .186, .154), (-.02, .200, .158), (.075, .206, .157)]
prev = None
made = []
for z, rx_, ry_ in levels + [(z, a - .016, b - .016) for z, a, b in levels[::-1]]:
    ring = [i.bm.verts.new((rx_ * math.copysign(abs(math.cos(q * math.tau / 32)) ** .8, math.cos(q * math.tau / 32)), ry_ * math.copysign(abs(math.sin(q * math.tau / 32)) ** .75, math.sin(q * math.tau / 32)), z)) for q in range(32)]
    made += ring
    if prev:
        for q in range(32):
            i.bm.faces.new([prev[q], prev[(q + 1) % 32], ring[(q + 1) % 32], ring[q]])
    prev = ring
i.paint(made, (.055, .068, .040), .3)
i.box((0, .148, .105), (.235, .026, .105), (.055, .068, .040), .010, rx(8), .3)
i.box((0, .162, .010), (.250, .022, .200), (.070, .085, .050), .010, vary=.3)
for x in (-.082, 0, .082):
    i.box((x, .184, -.075), (.070, .034, .098), (.085, .098, .058), .008, vary=.3)
    i.box((x, .190, -.034), (.072, .030, .022), (.050, .060, .036), .005, vary=.3)
i.box((-.070, .180, .065), (.075, .020, .050), (.085, .098, .058), .006, vary=.3)
i.rod((.085, .188, .030), (.085, .188, .105), .017, .017, POLY, 10)
i.rod((.085, .188, .105), (.085, .188, .165), .0035, .0030, POLY, 6)
for s in (-1, 1):
    i.path([(s * .100, .135, .150), (s * .112, .095, .215), (s * .112, .010, .238), (s * .108, -.080, .205), (s * .104, -.132, .075)], .017, (.060, .072, .044), 7, .3)
i.done(40)

CANVAS2 = (.115, .125, .070)
for worn in (False, True):
    i = Item("big_pack_worn" if worn else "big_pack")
    if not worn:                                                    # stands on the ground
        i.box((0, 0, .29), (.36, .22, .56), CANVAS2, .045, vary=.35)
        i.box((0, .005, .58), (.38, .25, .07), (.085, .092, .052), .025, vary=.35)
        for s in (-1, 1):
            i.path([(s * .10, .105, .54), (s * .12, .165, .40), (s * .12, .150, .20), (s * .13, .100, .08)], .014, LEATHER, 6)
    # pockets, straps and a bedroll. Worn: around the pack that the survivor already carries
    c, y0 = (V((0, 0, .0)), -.115) if worn else (V((0, 0, .27)), -.13)
    for s in (-1, 1):
        x = .235 if worn else .205
        i.box(c + V((s * x, 0, -.07)), (.075, .150, .230), (.095, .105, .058), .022, vary=.35)
        i.box(c + V((s * x, 0, .050)), (.080, .156, .035), (.070, .078, .044), .010, vary=.35)
    i.box(c + V((0, y0 - .035, -.075)), (.270, .080, .250), (.095, .105, .058), .024, vary=.35)
    i.box(c + V((0, y0 - .037, .060)), (.278, .086, .036), (.070, .078, .044), .010, vary=.35)
    top = .350 if worn else .405
    i.rod(c + V((-.24, 0, top)), c + V((.24, 0, top)), .056, .056, (.105, .060, .036), 14, .25)
    for s in (-1, 1):
        a = c + V((s * .13, 0, top))
        i.path([a + V((0, .060 * math.cos(q * math.tau / 12), .060 * math.sin(q * math.tau / 12))) for q in range(13)], .007, LEATHER, 5)
    i.done(40)

i = Item("medkit")
i.box((0, 0, .075), (.230, .110, .150), (.030, .20, .105), .018, vary=.12)
i.box((0, 0, .078), (.234, .114, .010), (.015, .09, .05), .002)
i.box((0, -.0565, .075), (.026, .004, .080), (.78, .76, .70))
i.box((0, -.0565, .075), (.080, .004, .026), (.78, .76, .70))
i.box((0, 0, .1515), (.026, .070, .004), (.78, .76, .70))
i.box((0, 0, .1515), (.070, .026, .004), (.78, .76, .70))
i.path([(-.045, 0, .148), (-.040, 0, .178), (.040, 0, .178), (.045, 0, .148)], .007, POLY, 7)
i.done(40)

i = Item("matches")
i.box((0, 0, .018), (.105, .066, .034), (.50, .075, .035), .003, vary=.12)
i.box((0, .034, .018), (.098, .002, .026), (.055, .030, .022))
i.box((0, -.034, .018), (.098, .002, .026), (.055, .030, .022))
i.box((0, 0, .0356), (.066, .042, .001), (.70, .56, .20))
i.leaf((0, -.012, .037), (.002, .016, .038), .010, (.60, .12, .02))
for k in range(4):
    a = V((-.030 + k * .022, -.066 - .006 * (k % 2), .004))
    i.rod(a, a + V((.010, -.062, 0)), .0028, .0028, PALE, 5)
    i.ball(a + V((0, .004, 0)), (.0050, .0062, .0050), (.45, .035, .02), 1)
i.done(40)

i = Item("parachute")                                            # over a supply drop, origin at the crate
rings = []
for k in range(7):
    t = k / 6 * 1.35
    rings.append([i.bm.verts.new((1.9 * math.sin(t + .02) * math.cos(q * math.tau / 24) * (1 + .03 * (q % 2)), 1.9 * math.sin(t + .02) * math.sin(q * math.tau / 24) * (1 + .03 * (q % 2)), 2.5 + 1.25 * math.cos(t))) for q in range(24)])
for a_, b_ in zip(rings, rings[1:]):
    for q in range(24):
        i.bm.faces.new([a_[q], a_[(q + 1) % 24], b_[(q + 1) % 24], b_[q]])
for r_ in rings:
    for q, v in enumerate(r_):
        i.paint([v], (.52, .16, .035) if (q // 3) % 2 else (.62, .56, .44), .1)
for q in range(0, 24, 3):
    i.path([rings[-1][q].co.copy(), (.28 * math.cos(q * math.tau / 24), .20 * math.sin(q * math.tau / 24), .45)], .007, CORD, 4)
i.done(60)

i = Item("canned_food")
i.rod((0, 0, 0), (0, 0, .105), .040, .040, (.38, .39, .38), 18, .08)
i.rod((0, 0, .014), (0, 0, .091), .0412, .0412, (.52, .20, .04), 18, .12)
i.rod((0, 0, .044), (0, 0, .066), .0418, .0418, (.62, .52, .30), 18, .1)
i.rod((0, 0, .105), (0, 0, .108), .0425, .0425, (.45, .46, .45), 18, .08)
i.path([(.004, 0, .110), (.016, .010, .112), (.028, 0, .112), (.016, -.010, .112), (.004, 0, .110)], .0022, (.55, .55, .55), 5)
i.done(45)

i = Item("energy_drink")
i.rod((0, 0, .006), (0, 0, .125), .030, .030, (.035, .20, .28), 18, .10)
i.rod((0, 0, 0), (0, 0, .008), .024, .030, (.45, .46, .45), 18, .08)
i.rod((0, 0, .125), (0, 0, .136), .030, .023, (.45, .46, .45), 18, .08)
for k in range(3):
    i.box((-.006 + k * .006, -.0300, .085 - k * .020), (.014, .003, .026), (.80, .62, .08), turn=ry(28))
i.done(45)

# ---------------------------------------------------------------- animal tracks, pressed into the ground
MUD = (.026, .018, .011)
i = Item("track_hoof")
for s in (-1, 1):
    i.ball((s * .016, 0, 0), (.013, .036, .004), MUD, 1, turn=rz(s * 7))
i.done()
i = Item("track_paw")
i.ball((0, -.012, 0), (.026, .022, .004), MUD, 1)
for x, y in ((-.028, .018), (-.010, .034), (.010, .034), (.028, .018)):
    i.ball((x, y, 0), (.009, .013, .004), MUD, 1)
i.done()

CANVAS, CANVAS_DARK = (.17, .19, .09), (.10, .115, .055)
STEEL, RUST = (.10, .11, .12), (.22, .10, .045)


def sheet(i, corners, color, thick=.03, cuts=6, sag=0.0, vary=.25):
    """A cloth or metal sheet between four corners, with some thickness."""
    a, b, c, d = (V(p) for p in corners)
    n = (b - a).cross(d - a).normalized() * thick
    grid = []
    for side in (0, 1):
        rows = []
        for u in range(cuts + 1):
            row = []
            for v in range(cuts + 1):
                x, y = u / cuts, v / cuts
                q = (a.lerp(b, x)).lerp(d.lerp(c, x), y)
                q.z -= sag * math.sin(math.pi * x) * math.sin(math.pi * y)
                row.append(i.bm.verts.new(q + n * side))
            rows.append(row)
        grid.append(rows)
        for u in range(cuts):
            for v in range(cuts):
                f = [rows[u][v], rows[u + 1][v], rows[u + 1][v + 1], rows[u][v + 1]]
                i.bm.faces.new(f if side else f[::-1])
    i.paint([v for rows in grid for row in rows for v in row], color, vary)
    edge = [(u, 0) for u in range(cuts)] + [(cuts, v) for v in range(cuts)] + [(u, cuts) for u in range(cuts, 0, -1)] + [(0, v) for v in range(cuts, 0, -1)]
    for (u, v), (x, y) in zip(edge, edge[1:] + edge[:1]):
        i.bm.faces.new([grid[0][u][v], grid[0][x][y], grid[1][x][y], grid[1][u][v]])


i = Item("tent")                                                 # open towards +Y
W, L, H = 1.25, 1.35, 1.45
sheet(i, [(-W, -L, .02), (-W, L, .02), (0, L * .96, H), (0, -L * .96, H)], CANVAS, .02, 7, .10)
sheet(i, [(W, L, .02), (W, -L, .02), (0, -L * .96, H), (0, L * .96, H)], CANVAS, .02, 7, .10)
sheet(i, [(W * .96, -L * .97, .02), (-W * .96, -L * .97, .02), (-.02, -L * .94, H - .03), (.02, -L * .94, H - .03)], CANVAS_DARK, .015, 5)
for s_ in (-1, 1):                                               # door flaps, tied back
    sheet(i, [(s_ * W * .97, L * .98, .02), (s_ * W * .60, L * 1.04, .02), (s_ * .10, L * .98, H * .90), (s_ * .06, L * .96, H - .04)], CANVAS_DARK, .015, 4)
sheet(i, [(-W * .9, -L * .9, .02), (W * .9, -L * .9, .02), (W * .9, L * .9, .02), (-W * .9, L * .9, .02)], (.09, .085, .06), .02, 2)
i.box((-.45, -.05, .09), (.62, 1.75, .13), (.16, .055, .035), .05, vary=.3)
i.box((-.45, -.72, .19), (.46, .30, .12), (.42, .38, .28), .05)
for y in (L * .97, -L * .95):
    i.rod((0, y, 0), (0, y, H + .10), .022, .020, WOOD)
for s_ in (-1, 1):
    for y in (L, -L):
        i.path([(s_ * W * .5, y, H * .5), (s_ * (W + .55), y * 1.18, .03)], .007, CORD, 4)
        i.rod((s_ * (W + .57), y * 1.19, -.05), (s_ * (W + .52), y * 1.17, .12), .014, .018, BARK, 6)
i.done(50)

i = Item("sandbags")                                             # cover, 2.4 m wide
for row, count in ((0, 5), (1, 4), (2, 5), (3, 4)):
    for k in range(count):
        x = (k - (count - 1) / 2) * .48
        for y in ((-.17, .17) if row < 2 else (0,)):
            i.ball((x, y + random.uniform(-.015, .015), .12 + row * .205), (.265, .185, .125), (.25, .205, .125), 2, .12, rz(random.uniform(-7, 7)), .3)
i.done(70)

i = Item("gate_frame")                                           # opening 5 m wide, 4 m high, faces +Y
for s_ in (-1, 1):
    i.box((s_ * 2.85, 0, 2.35), (.70, .70, 4.7), STEEL, .05, vary=.35)
    for z in (.5, 1.6, 2.7, 3.8):
        i.box((s_ * 2.85, 0, z), (.78, .78, .12), RUST, .02, vary=.4)
    for k in range(9):                                           # palisade beside the gate
        x = s_ * (3.42 + k * .42)
        h = 3.5 + .28 * math.sin(k * 2.3 + s_)
        i.rod((x, 0, -.8), (x, .02 * math.sin(k * 5), h), .215, .20, WOOD, 9, .45)
        i.rod((x, 0, h - .02), (x, 0, h + .42), .20, .01, PALE, 9, .3)
    for z in (1.0, 2.6):
        i.box((s_ * 5.05, .24, z), (3.7, .12, .20), BARK, .02, vary=.4)
i.box((0, 0, 4.42), (6.4, .80, .50), STEEL, .05, vary=.35)
i.box((0, .43, 4.42), (3.4, .05, .34), (.55, .40, .05), .01, vary=.25)
for k in range(8):
    i.box((-1.55 + k * .44, .462, 4.42), (.17, .02, .34), (.02, .02, .02), 0, ry(28))
for s_ in (-1, 1):
    i.box((s_ * 2.85, .1, 4.95), (.42, .42, .36), (.9, .62, .25), .05)
i.box((3.02, .46, 1.30), (.34, .24, .46), (.42, .33, .06), .02)          # the lock box
for k in range(3):
    i.box((2.93 + k * .09, .59, 1.36), (.05, .02, .13), (.02, .02, .02))
i.done(35)

i = Item("gate_door")                                            # one leaf, 2.5 m wide, slides sideways
i.box((0, 0, 2.05), (2.5, .16, 4.1), STEEL, .02, vary=.4)
for z in (.35, 2.05, 3.75):
    i.box((0, .11, z), (2.44, .09, .24), RUST, .02, vary=.4)
for x in (-1.1, 0, 1.1):
    i.box((x, .11, 2.05), (.20, .08, 3.9), RUST, .02, vary=.4)
for z in (1.2, 2.9):
    for s_ in (-1, 1):
        i.box((s_ * .55, .10, z), (1.62, .06, .13), STEEL, .01, ry(s_ * 50), vary=.4)
i.done(35)

i = Item("gate_key")
i.box((0, 0, .008), (.086, .125, .012), (.60, .045, .03), .006, vary=.1)
i.box((0, .036, .0150), (.066, .024, .002), (.75, .68, .50))
i.box((-.018, -.014, .0150), (.026, .032, .003), BRASS, vary=.1)
for k in range(3):
    i.box((.018, -.004 - k * .013, .0150), (.030, .005, .002), (.75, .68, .50))
i.path([(.018 * math.cos(w * math.pi / 5), .076 + .018 * math.sin(w * math.pi / 5), .010) for w in range(11)], .0035, IRON, 6)
i.done(40)

i = Item("flashlight")
i.rod((0, -.09, 0), (0, .07, 0), .019, .019, (.05, .055, .05), 14)
i.rod((0, .07, 0), (0, .11, 0), .020, .034, (.05, .055, .05), 14)
i.rod((0, .11, 0), (0, .135, 0), .034, .034, IRON, 14)
i.rod((0, .1351, 0), (0, .137, 0), .029, .029, (1.0, .93, .62), 14, .02)
i.box((0, .02, .020), (.012, .026, .008), (.5, .10, .03), .002)
for k in range(6):
    i.rod((0, -.08 + k * .018, 0), (0, -.072 + k * .018, 0), .0206, .0206, IRON, 14)
i.done(40)
i = Item("glow_wall")                                            # quick cover, three panels, 2.9 m wide
def glow(co):
    e = max(0, 1 - abs((co.z * 1.55 + .18) % 1 - .5) * 7)          # bright bands across dark crystal
    low = min(1, max(0, co.z / 1.9))
    dark = (.012 + .02 * low, .10 + .13 * low, .15 + .14 * low)
    return tuple(a + (b - a) * e for a, b in zip(dark, (.16, .80, .74)))
for px, py, turn in ((-.97, -.17, .34), (0, 0, 0), (.97, -.17, -.34)):
    m = Matrix.Rotation(turn, 3, "Z")
    at = lambda x, y, z: m @ V((x, y, z)) + V((px, py, 0))
    for k in range(4):                                             # tall crystal plates, each its own height
        x, h = -.395 + k * .263, 1.80 + .15 * math.sin(k * 2.7 + px * 5)
        zs = [-.5, 0] + [n * .1 for n in range(1, int((h - .2) / .1) + 1)]
        i.path([at(x, 0, z) for z in zs], .175, None, 6, .10, glow)
        i.rod(at(x, 0, zs[-1]), at(x, .03, h), .172, .05, None, 6, .10, lambda co: (.10, .52, .50))
    for y in (-.19, .19):                                          # metal foot
        i.rod(at(-.56, y, .08), at(.56, y, .08), .075, .075, IRON, 6)
i.done(40)


bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_animations=False, export_vertex_color="ACTIVE")

# ---------------------------------------------------------------- icons for the bag
if ICONS:
    ONLY = sys.argv[3].split(",") if len(sys.argv) > 3 else []           # draw just these
    GUNS = ("pistol", "revolver", "smg", "shotgun", "assault_rifle", "machine_gun", "sniper", "ak47", "m4", "mp40", "svd", "double_barrel")
    NO_ICON = ("berry_sprig", "big_pack_worn", "parachute", "bow_drawn", "float", "track_hoof", "track_paw", "sandbags", "gate_frame", "gate_door")
    UPRIGHT = ("shelter", "herb", "flask_empty", "flask_river", "flask_clean", "campfire", "storage_box", "cartridge", "fruit_salad", "apple", "bow", "light_ammo", "medium_ammo", "shell", "medkit", "canned_food", "energy_drink", "big_pack", "matches", "tent", "glow_wall")
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 24
    scene.cycles.use_denoising = False
    scene.render.film_transparent = True
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "Standard"
    scene.render.resolution_x = scene.render.resolution_y = 128
    world = bpy.data.worlds.new("W")
    scene.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.75, 0.82, 0.9, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 1.3
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 5
    sun.rotation_euler = (0.7, 0.5, 0.2)
    scene.collection.objects.link(sun)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.type = "ORTHO"
    scene.collection.objects.link(cam)
    scene.camera = cam
    obs = [o for o in scene.objects if o.type == "MESH"]
    for o in obs:
        if o.name in NO_ICON or (ONLY and o.name not in ONLY):
            continue
        for q in obs:
            q.hide_render = q is not o
        if o.name in UPRIGHT:
            view = V((0.55, -1, 0.75)) if o.name != "bow" else V((1, 0.02, 0.05))
        else:
            view = V((0.8, -0.8, 1.1)) if max(o.dimensions) < 0.45 else V((1, 0.05, 0.35))
        cam.rotation_euler = (-view).to_track_quat("-Z", "Y").to_euler()
        if o.name in ("stone_axe", "stone_knife", "spear", "rifle", "torch", "fishing_rod", "arrow", "bow"):
            cam.rotation_euler = ((-view).to_track_quat("-Z", "Y").to_matrix() @ rz(-42)).to_euler()     # diagonal, so long items fill the square
        elif o.name in GUNS:                                         # from the side, muzzle to the left
            cam.rotation_euler = ((-V((-1, -.05, .28))).to_track_quat("-Z", "Y").to_matrix() @ rz(28)).to_euler()
        elif o.name == "tent":
            cam.rotation_euler = (-V((.75, 1, .55))).to_track_quat("-Z", "Y").to_euler()
        elif o.name in ("helmet", "vest"):
            cam.rotation_euler = (-V((-.55, 1, .45))).to_track_quat("-Z", "Y").to_euler()
        m = cam.rotation_euler.to_matrix()
        pts = [m.transposed() @ v.co for v in o.data.vertices]
        lo = [min(p[k] for p in pts) for k in range(3)]
        hi = [max(p[k] for p in pts) for k in range(3)]
        cam.location = m @ V(((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, hi[2] + 1))
        cam.data.ortho_scale = max(hi[0] - lo[0], hi[1] - lo[1]) * 1.10
        scene.render.filepath = f"{ICONS}/{o.name}.png"
        bpy.ops.render.render(write_still=True)
