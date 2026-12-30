"""Builds assets/models/items.glb: tools, weapons, food and camp items.

Usage:  python3 tools/build_items.py assets/models/items.glb assets/icons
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

bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_animations=False, export_vertex_color="ACTIVE")

# ---------------------------------------------------------------- icons for the bag
if ICONS:
    NO_ICON = ("berry_sprig", "bow_drawn", "float", "track_hoof", "track_paw")
    UPRIGHT = ("shelter", "herb", "flask_empty", "flask_river", "flask_clean", "campfire", "storage_box", "cartridge", "fruit_salad", "apple", "bow")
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
        if o.name in NO_ICON:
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
        m = cam.rotation_euler.to_matrix()
        pts = [m.transposed() @ v.co for v in o.data.vertices]
        lo = [min(p[k] for p in pts) for k in range(3)]
        hi = [max(p[k] for p in pts) for k in range(3)]
        cam.location = m @ V(((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, hi[2] + 1))
        cam.data.ortho_scale = max(hi[0] - lo[0], hi[1] - lo[1]) * 1.10
        scene.render.filepath = f"{ICONS}/{o.name}.png"
        bpy.ops.render.render(write_still=True)
