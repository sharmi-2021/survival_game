"""Builds the forest animals (mesh, skeleton, animations) with Blender.

Usage:  python3 tools/build_animals.py assets/models [preview_dir]
Needs:  pip install bpy numpy

Every animal is original: a body lofted from ellipses, fused with a voxel remesh.
Animals face +Y in Blender, which becomes -Z (forward) in Godot.
Clips: idle, graze, walk, run, attack, die.
"""
import math
import os
import sys

import bpy
import bmesh
import numpy as np
from mathutils import Matrix, Quaternion, Vector, noise

OUT = sys.argv[1]
PREVIEW = sys.argv[2] if len(sys.argv) > 2 else None
X = Vector((1, 0, 0))


def sstep(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)


def lerp(a, b, t):
    t = min(max(t, 0.0), 1.0)
    return tuple(x + (y - x) * t for x, y in zip(a, b))


# Each animal: rings along the spine and legs as (y, z, half width, half height).
# Legs: (x, [(y, z, radius side, radius front)...] from the body to the hoof).
SPECS = {
    "deer": dict(
        voxel=0.013, tris=3000, scale=1.0,
        spine=[(-0.66, 0.98, .05, .07), (-0.60, 0.97, .13, .17), (-0.42, 0.97, .165, .205), (-0.15, 0.94, .165, .205), (0.15, 0.93, .165, .215),
               (0.38, 0.97, .15, .215), (0.52, 1.03, .10, .17)],
        neck=[(0.42, 1.02, .11, .17), (0.56, 1.18, .075, .115), (0.67, 1.34, .058, .085), (0.73, 1.46, .055, .07)],
        head=[(0.68, 1.47, .055, .06), (0.76, 1.49, .068, .075), (0.85, 1.46, .055, .060), (0.95, 1.41, .036, .042), (1.02, 1.385, .030, .032), (1.04, 1.38, .018, .02)],
        front=(0.10, [(0.36, 0.86, .055, .10), (0.34, 0.66, .040, .055), (0.36, 0.47, .028, .032), (0.35, 0.28, .019, .021), (0.35, 0.10, .020, .022), (0.38, 0.05, .024, .030), (0.39, 0.0, .028, .038)]),
        hind=(0.10, [(-0.46, 0.88, .075, .15), (-0.42, 0.68, .055, .09), (-0.50, 0.50, .030, .042), (-0.56, 0.42, .024, .032), (-0.52, 0.22, .019, .022), (-0.50, 0.09, .020, .022), (-0.47, 0.05, .024, .030), (-0.46, 0.0, .028, .038)]),
        tail=[(-0.64, 1.02, .025, .03), (-0.72, 0.94, .035, .025), (-0.76, 0.85, .012, .012)],
        ear=(0.055, 0.73, 1.53, 0.15, 0.045, 0.75), eye=(0.060, 0.80, 1.495, 0.016),
        antlers=True, coat=((0.17, 0.085, 0.035), (0.26, 0.14, 0.065)), belly=(0.42, 0.34, 0.24), dark=(0.035, 0.025, 0.02),
        walk=(24, 24, 0.9), run=(12, 46, 1.0), graze=78),
    "wolf": dict(
        voxel=0.011, tris=2800, scale=1.0,
        spine=[(-0.50, 0.66, .05, .06), (-0.44, 0.66, .10, .12), (-0.28, 0.67, .115, .135), (-0.05, 0.66, .115, .135), (0.16, 0.65, .13, .165),
               (0.32, 0.67, .125, .17), (0.42, 0.72, .10, .14)],
        neck=[(0.28, 0.70, .13, .175), (0.42, 0.78, .125, .165), (0.52, 0.855, .10, .125)],
        head=[(0.50, 0.87, .08, .085), (0.58, 0.89, .096, .090), (0.65, 0.87, .078, .070), (0.71, 0.848, .046, .048), (0.78, 0.838, .038, .040), (0.815, 0.838, .024, .026)],
        front=(0.085, [(0.28, 0.60, .05, .085), (0.26, 0.45, .036, .046), (0.28, 0.30, .024, .028), (0.27, 0.14, .021, .022), (0.28, 0.05, .024, .028), (0.32, 0.018, .034, .05), (0.33, 0.0, .032, .048)]),
        hind=(0.08, [(-0.34, 0.60, .055, .115), (-0.29, 0.45, .042, .066), (-0.36, 0.33, .026, .034), (-0.43, 0.24, .020, .024), (-0.40, 0.10, .019, .021), (-0.37, 0.03, .030, .044), (-0.36, 0.0, .030, .046)]),
        tail=[(-0.48, 0.69, .03, .03), (-0.58, 0.60, .045, .045), (-0.66, 0.46, .052, .05), (-0.70, 0.33, .035, .03), (-0.71, 0.27, .01, .01)],
        ear=(0.052, 0.555, 0.955, 0.10, 0.042, 0.15), eye=(0.050, 0.665, 0.905, 0.011),
        antlers=False, coat=((0.035, 0.032, 0.030), (0.155, 0.130, 0.105)), belly=(0.30, 0.255, 0.20), dark=(0.012, 0.011, 0.010),
        walk=(22, 24, 0.7), run=(12, 48, 1.0), graze=30),
    "boar": dict(
        voxel=0.012, tris=2600, scale=1.0,
        spine=[(-0.52, 0.55, .06, .08), (-0.44, 0.55, .145, .17), (-0.24, 0.56, .18, .21), (0.0, 0.57, .185, .225), (0.22, 0.60, .185, .245),
               (0.38, 0.61, .16, .22), (0.48, 0.60, .12, .17)],
        neck=[(0.34, 0.61, .16, .22), (0.48, 0.60, .14, .18), (0.58, 0.58, .12, .145)],
        head=[(0.52, 0.58, .125, .16), (0.62, 0.555, .112, .14), (0.71, 0.505, .080, .095), (0.80, 0.455, .058, .066), (0.855, 0.43, .054, .058), (0.862, 0.428, .050, .054)],
        front=(0.11, [(0.28, 0.46, .07, .10), (0.27, 0.32, .045, .055), (0.28, 0.21, .030, .034), (0.27, 0.10, .024, .026), (0.29, 0.035, .028, .036), (0.30, 0.0, .030, .040)]),
        hind=(0.11, [(-0.36, 0.48, .08, .14), (-0.33, 0.35, .055, .075), (-0.38, 0.25, .032, .040), (-0.41, 0.18, .025, .029), (-0.39, 0.08, .023, .026), (-0.37, 0.03, .028, .036), (-0.36, 0.0, .030, .040)]),
        tail=[(-0.52, 0.62, .015, .015), (-0.57, 0.53, .011, .011), (-0.58, 0.42, .016, .014)],
        ear=(0.085, 0.55, 0.69, 0.135, 0.055, 0.35), eye=(0.094, 0.655, 0.585, 0.013),
        antlers=False, tusks=True, coat=((0.020, 0.014, 0.010), (0.082, 0.054, 0.034)), belly=(0.05, 0.036, 0.026), dark=(0.010, 0.008, 0.007),
        walk=(20, 22, 0.7), run=(11, 42, 1.0), graze=26),
    "rabbit": dict(
        voxel=0.0048, tris=1500, scale=1.0,
        spine=[(-0.155, 0.10, .03, .035), (-0.12, 0.11, .060, .075), (-0.07, 0.125, .067, .085), (-0.03, 0.124, .064, .08), (0.03, 0.118, .056, .066), (0.09, 0.115, .043, .052)],
        neck=[(0.06, 0.125, .040, .046), (0.105, 0.155, .034, .036)],
        head=[(0.085, 0.165, .03, .03), (0.115, 0.180, .037, .038), (0.15, 0.172, .029, .029), (0.178, 0.162, .015, .015)],
        front=(0.028, [(0.07, 0.10, .016, .02), (0.072, 0.055, .010, .012), (0.078, 0.018, .009, .011), (0.09, 0.0, .011, .018)]),
        hind=(0.042, [(-0.085, 0.10, .030, .05), (-0.055, 0.055, .022, .034), (-0.10, 0.03, .012, .016), (-0.085, 0.012, .012, .020), (-0.045, 0.0, .014, .024)]),
        tail=[(-0.15, 0.12, .02, .02), (-0.175, 0.135, .024, .024), (-0.19, 0.145, .008, .008)],
        ear=(0.017, 0.098, 0.205, 0.095, 0.017, -0.35), eye=(0.031, 0.128, 0.187, 0.0065),
        antlers=False, coat=((0.12, 0.085, 0.055), (0.25, 0.18, 0.115)), belly=(0.45, 0.40, 0.33), dark=(0.05, 0.035, 0.025),
        walk=(14, 26, 0.7), run=(9, 50, 1.0), graze=22),
}


def loft(bm, rings, x=0.0, sides=14):
    """Closed tube of ellipses. rings: centre (x, y, z), axis, half width, half height."""
    prev = None
    first = None
    pts = [Vector((x, r[0], r[1])) for r in rings]
    for k, (p, r) in enumerate(zip(pts, rings)):
        t = (pts[min(k + 1, len(pts) - 1)] - pts[max(k - 1, 0)]).normalized()
        up = X.cross(t).normalized()
        ring = [bm.verts.new(p + X * (math.cos(2 * math.pi * i / sides) * r[2]) + up * (math.sin(2 * math.pi * i / sides) * r[3])) for i in range(sides)]
        if prev:
            for i in range(sides):
                bm.faces.new([prev[i], prev[(i + 1) % sides], ring[(i + 1) % sides], ring[i]])
        else:
            first = ring
        prev = ring
    bm.faces.new(first[::-1])
    bm.faces.new(prev)


def smooth_rings(rings, steps=4):
    """Catmull-Rom through the rings, for round shapes from few numbers."""
    a = np.array(rings, float)
    a = np.vstack([2 * a[0] - a[1], a, 2 * a[-1] - a[-2]])
    out = []
    for i in range(1, len(a) - 2):
        for k in range(steps):
            t = k / steps
            p = 0.5 * ((2 * a[i]) + (-a[i - 1] + a[i + 1]) * t + (2 * a[i - 1] - 5 * a[i] + 4 * a[i + 1] - a[i + 2]) * t * t
                       + (-a[i - 1] + 3 * a[i] - 3 * a[i + 1] + a[i + 2]) * t ** 3)
            p[2:] = np.maximum(p[2:], 0.004)
            out.append(tuple(p))
    out.append(tuple(a[-2]))
    return out


def build(kind, spec):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = 30
    sp, nk, hd = spec["spine"], spec["neck"], spec["head"]

    # ---------------------------------------------------------- skeleton
    def pt(r, x=0.0):
        return Vector((x, r[0], r[1]))
    mid = sp[len(sp) // 2]
    bones = [("Hips", None, pt(sp[1]), pt(sp[2])), ("Spine", "Hips", pt(sp[2]), pt(mid)), ("Chest", "Spine", pt(mid), pt(sp[-2])),
             ("Neck", "Chest", pt(nk[0]), pt(nk[-1])), ("Head", "Neck", pt(hd[0]), pt(hd[-1])),
             ("Tail", "Hips", pt(spec["tail"][0]), pt(spec["tail"][-1]))]
    legs = {}
    for end, parent, cuts in (("Front", "Chest", (0, 2, 4)), ("Hind", "Hips", (0, 1, 3))):
        x, rings = spec[end.lower()]
        n = len(rings)
        c = [cuts[0], min(cuts[1], n - 3), min(cuts[2], n - 2), n - 1]
        for s, sx in (("L", -1), ("R", 1)):                 # facing +Y, left is -X
            names = [f"{end}{part}.{s}" for part in ("Upper", "Lower", "Foot")]
            for i, name in enumerate(names):
                bones.append((name, parent if i == 0 else names[i - 1], pt(rings[c[i]], sx * x), pt(rings[c[i + 1]], sx * x)))
            legs[end + s] = names
    order = [b[0] for b in bones]
    heads = {b[0]: b[2] for b in bones}
    tails = {b[0]: b[3] for b in bones}
    parent_of = {b[0]: b[1] for b in bones}

    arm_data = bpy.data.armatures.new("Skeleton")
    arm = bpy.data.objects.new(kind.capitalize(), arm_data)
    scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    for name, parent, h, t in bones:
        b = arm_data.edit_bones.new(name)
        b.head, b.tail = h, t
        if parent:
            b.parent = arm_data.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")

    # ---------------------------------------------------------- body
    bm = bmesh.new()
    for rings in (sp, nk, hd, spec["tail"]):
        loft(bm, smooth_rings(rings))
    for end in ("front", "hind"):
        x, rings = spec[end]
        for sx in (-1, 1):
            loft(bm, smooth_rings(rings), sx * x, 10)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new("Body")
    bm.to_mesh(me)
    bm.free()
    body = bpy.data.objects.new("Body", me)
    scene.collection.objects.link(body)
    bpy.context.view_layer.objects.active = body
    m = body.modifiers.new("Remesh", "REMESH")
    m.mode, m.voxel_size = "VOXEL", spec["voxel"]
    m = body.modifiers.new("Smooth", "SMOOTH")
    m.factor, m.iterations = 0.5, 4
    for mod in ("Remesh", "Smooth"):
        bpy.ops.object.modifier_apply(modifier=mod)
    count = sum(len(p.vertices) - 2 for p in body.data.polygons)
    m = body.modifiers.new("Decimate", "DECIMATE")
    m.ratio = spec["tris"] / count
    bpy.ops.object.modifier_apply(modifier="Decimate")

    # ---------------------------------------------------------- extra parts, rigid on the head
    bm = bmesh.new()
    bm.from_mesh(body.data)
    dl = bm.verts.layers.deform.verify()                     # new layers invalidate vertex references, so make them first
    cl = bm.verts.layers.float_color.new("Col")
    extra_from = len(bm.verts)
    colors = {}

    def add(verts, color):
        for v in verts:
            colors[v] = color

    ex, ey, ez, el, ew, back = spec["ear"]
    for sx in (-1, 1):
        base = Vector((sx * ex, ey, ez))
        out = Vector((sx * (0.75 if spec["antlers"] else 0.28), back * -0.4, 1.0)).normalized()
        side = Vector((sx * 0.35, 1, 0)).cross(out).normalized()
        front = out.cross(side).normalized()
        rows = []
        for t, w in ((0, 0.55), (0.3, 1.0), (0.65, 0.8), (1.0, 0.08)):
            c = base + out * (el * t)
            rows.append([bm.verts.new(c - side * ew * w), bm.verts.new(c - front * ew * 0.45 * w), bm.verts.new(c + side * ew * w)])
        for a, b in zip(rows, rows[1:]):
            for i in (0, 1):
                bm.faces.new([a[i], a[i + 1], b[i + 1], b[i]])
        for k, row in enumerate(rows):
            add([row[0], row[2]], lerp(spec["coat"][1], spec["dark"], k / 3))
            add([row[1]], lerp(spec["belly"], spec["coat"][0], 0.4))
        x_, y_, z_, r_ = spec["eye"]
        eye = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=r_ * 1.25, matrix=Matrix.Translation((sx * x_ * 0.93, y_, z_)))["verts"]
        add(eye, (0.30, 0.17, 0.03) if kind == "wolf" else (0.006, 0.005, 0.004))
    if kind == "wolf":
        for sx in (-1, 1):
            x_, y_, z_, r_ = spec["eye"]
            add(bmesh.ops.create_icosphere(bm, subdivisions=1, radius=r_ * 0.7, matrix=Matrix.Translation((sx * (x_ * 0.93 + r_ * .55), y_ + r_ * .45, z_)))["verts"], (0.004, 0.004, 0.004))

    def horn(path, radii, color):
        prev, made = None, []
        for k, (p, r) in enumerate(zip(path, radii)):
            t = (path[min(k + 1, len(path) - 1)] - path[max(k - 1, 0)]).normalized()
            a = t.cross(Vector((0.3, 0.2, 1))).normalized()
            b = t.cross(a)
            ring = [bm.verts.new(p + (a * math.cos(w) + b * math.sin(w)) * r) for w in (0, 1.2566, 2.5133, 3.7699, 5.0265)]
            made += ring
            if prev:
                for i in range(5):
                    bm.faces.new([prev[i], prev[(i + 1) % 5], ring[(i + 1) % 5], ring[i]])
            prev = ring
        add(made, color)

    if spec["antlers"]:
        bone = (0.34, 0.25, 0.15)
        for sx in (-1, 1):
            r = Vector((sx * 0.034, 0.745, 1.55))
            beam = [r, r + Vector((sx * .06, -.07, .12)), r + Vector((sx * .16, -.10, .26)), r + Vector((sx * .21, -.03, .40)), r + Vector((sx * .19, .07, .50))]
            horn(beam, [.017, .015, .013, .010, .003], bone)
            for at, d in ((0.35, (sx * .02, .15, .07)), (1.7, (sx * .05, .10, .16)), (2.8, (sx * .10, -.03, .14))):
                i = int(at)
                p = beam[i].lerp(beam[i + 1], at - i)
                horn([p, p + Vector(d) * 0.55 + Vector((0, 0, -.01)), p + Vector(d)], [.011, .009, .002], bone)
    if spec.get("tusks"):
        for sx in (-1, 1):
            p = Vector((sx * 0.042, 0.785, 0.41))
            horn([p, p + Vector((sx * .042, .02, .015)), p + Vector((sx * .058, .01, .095))], [.015, .012, .002], (0.55, 0.48, 0.36))

    # ---------------------------------------------------------- colour and skin weights
    bm.normal_update()
    top = max(r[1] + r[3] for r in sp)
    low = min(r[1] - r[3] for r in sp[1:-1])
    nose = hd[-1][0]
    seg = [(heads[b], tails[b]) for b in order]
    leg_half = {"Front": spec["front"][0], "Hind": spec["hind"][0]}
    for i, v in enumerate(bm.verts):
        c = v.co
        if v in colors:
            v[cl] = (*colors[v], 1)
            v[dl][order.index("Head")] = 1.0
            continue
        n1 = noise.fractal(c * (9 / max(top, .2)), 1.0, 2.0, 3)
        n2 = noise.noise(Vector((c.x * 60, c.y * 14, c.z * 60)) / max(top, .25))
        t = 0.5 + 0.45 * n1 + 0.45 * n2
        col = lerp(spec["coat"][0], spec["coat"][1], t)
        ridge = sstep(top - 0.12 * top, top, c.z) * sstep(nk[0][0] + 0.12 * top, nk[0][0] - 0.1 * top, c.y)
        col = lerp(col, spec["dark"], 0.55 * ridge)
        under = sstep(0.15, -0.65, v.normal.z) * sstep(low - .35 * top, low + .04, c.z)
        col = lerp(col, spec["belly"], 0.85 * under)
        if c.y < sp[1][0] + 0.01 and kind in ("deer", "rabbit"):
            col = lerp(col, (0.6, 0.55, 0.47), sstep(sp[1][0] + 0.02, sp[0][0], c.y) * (1 if kind == 'deer' else 0.6))
        shin = sstep(low * 0.72, low * 0.35, c.z)
        col = lerp(col, spec["dark"], (0.75 if kind != "rabbit" else 0.15) * shin)
        if kind == "wolf" and c.y > hd[2][0] - 0.02:
            col = lerp(col, spec["belly"], 0.7 * sstep(hd[2][1] + 0.01, hd[2][1] - 0.03, c.z))
        if c.y > nose - 0.022 * (top / 1.1):
            col = (0.012, 0.010, 0.010) if kind != "boar" else (0.16, 0.085, 0.07)
        v[cl] = (*col, 1)
        w = []
        for name, (a, b) in zip(order, seg):
            d = b - a
            u = min(max((c - a).dot(d) / d.length_squared, 0), 1)
            dist = (c - (a + d * u)).length / top
            for e in ("Front", "Hind"):
                if name.startswith(e):
                    if (c.x < 0) == name.endswith(".R"):
                        dist += 0.5 * sstep(0, 0.02 * top, abs(c.x))
                    dist += 0.9 * max(0, abs(c.x) * -1 + leg_half[e] * 0.35) / top
                elif c.z < low and name not in ("Tail",):
                    dist += 0.4 * (low - c.z) / top + 0.06
            if name == "Tail" and c.y > heads["Tail"].y + 0.02 * top:
                dist += 1
            w.append(1 / (dist + 0.012) ** 4)
        w = np.array(w)
        best = np.argsort(-w)[:3]
        total = w[best].sum()
        for b in best:
            if w[b] / total > 0.03:
                v[dl][int(b)] = float(w[b] / total)
    for f in bm.faces:
        f.smooth = True
    bm.to_mesh(body.data)
    bm.free()
    att = body.data.color_attributes["Col"]
    body.data.color_attributes.active_color = att
    body.data.color_attributes.render_color_index = 0
    for b in order:
        body.vertex_groups.new(name=b)
    mat = bpy.data.materials.new("Fur")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    vc = nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Col"
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = 0.9
    mat.node_tree.links.new(vc.outputs["Color"], bsdf.inputs["Base Color"])
    body.data.materials.clear()
    body.data.materials.append(mat)
    body.parent = arm
    body.modifiers.new("Armature", "ARMATURE").object = arm

    # ---------------------------------------------------------- animation
    rest = {b: arm_data.bones[b].matrix_local.to_quaternion() for b in order}
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
    unit = top

    def key(frame, bend, off, turn=Quaternion()):
        """bend: extra rotation of a bone about the animal's X axis, degrees (+ = nose up)."""
        for b in order:
            q = Quaternion(X, math.radians(bend.get(b, 0)))
            if b == "Hips":
                q = turn @ q
            pb = arm.pose.bones[b]
            pb.rotation_quaternion = rest[b].inverted() @ q @ rest[b]
            pb.keyframe_insert("rotation_quaternion", frame=frame)
        pb = arm.pose.bones["Hips"]
        pb.location = rest["Hips"].inverted() @ off
        pb.keyframe_insert("location", frame=frame)

    def clip(name, frames, fn, step=1):
        act = bpy.data.actions.new(name)
        arm.animation_data_create()
        arm.animation_data.action = act
        for f in list(range(0, frames, step)) + [frames]:
            key(f, *fn(f / frames))
        act.use_fake_user = True
        tr = arm.animation_data.nla_tracks.new()
        tr.name = name
        tr.strips.new(name, 0, act)
        tr.mute = True
        arm.animation_data.action = None

    tau = 2 * math.pi

    def idle(t):
        s = math.sin(tau * t)
        return {"Chest": 0.6 * math.sin(tau * 2 * t), "Neck": 3 * s, "Head": -4 * s, "Tail": 6 * math.sin(tau * 3 * t)}, Vector()

    g = spec["graze"]

    def graze(t):
        s, c = math.sin(tau * 3 * t), math.sin(tau * t)
        k = 1.0 if g > 60 else 0.8
        return {"Neck": -g * k + 2 * c, "Head": -g * 0.12 + 3 * s, "Chest": -g * 0.10, "Tail": 10 * math.sin(tau * 2 * t),
                "FrontUpper.L": g * 0.10 + 4, "FrontUpper.R": g * 0.10 - 6}, Vector()

    def legs_at(bend, phase, swing, lift, order_):
        for leg, ph in order_.items():
            p = (phase + ph) % 1.0
            up, lo, ft = legs[leg]
            front = leg.startswith("Front")
            stance = 0.58
            if p < stance:                                    # on the ground, moving back
                a, fold = swing * (1 - 2 * p / stance), 0.0
            else:
                u = (p - stance) / (1 - stance)
                a, fold = swing * (-1 + 2 * (u * u * (3 - 2 * u))), math.sin(math.pi * u)
            bend[up] = a + (fold * lift * 0.35 if front else fold * lift * 0.45)
            bend[lo] = -fold * lift * 1.25 if front else -fold * lift * 0.95
            bend[ft] = -fold * lift * 0.5 if front else fold * lift * 0.55

    def walk(t):
        frames, sw, _ = spec["walk"]
        b = {}
        legs_at(b, t, sw * 0.75, sw * 1.6, {"HindL": 0.0, "FrontL": 0.75, "HindR": 0.5, "FrontR": 0.25})
        s2 = math.sin(tau * 2 * t)
        b.update({"Neck": 3 * s2, "Head": -3 * s2, "Tail": 7 * math.sin(tau * t)})
        return b, Vector((0, 0, 0.008 * unit * s2))

    def run(t):
        frames, sw, _ = spec["run"]
        b = {}
        legs_at(b, t, sw * 0.8, sw * 1.5, {"HindL": 0.0, "HindR": 0.10, "FrontL": 0.55, "FrontR": 0.45})
        s = math.sin(tau * t)
        c = math.cos(tau * t)
        b.update({"Hips": 7 * s, "Spine": -5 * s, "Chest": -8 * s, "Neck": 5 * s - 8, "Head": 2 * s + 6, "Tail": 38 + 10 * c})
        return b, Vector((0, 0, unit * (0.055 * c + 0.01)))

    def attack(t):
        k = math.sin(math.pi * sstep(0, 1, t))
        snap = math.sin(math.pi * min(1, max(0, (t - .3) / .5)))
        if kind == "boar":
            return {"Neck": -20 * k + 46 * snap, "Head": -12 * k + 20 * snap, "Chest": 6 * snap}, Vector((0, 0.16 * snap, 0))
        return {"Hips": 14 * snap, "Neck": 12 * k - 26 * snap, "Head": 24 * snap, "FrontUpper.L": 48 * snap, "FrontUpper.R": 38 * snap, "FrontLower.L": -40 * snap,
                "FrontLower.R": -30 * snap, "HindUpper.L": -20 * snap, "HindUpper.R": -20 * snap, "Tail": 20 * k}, Vector((0, 0.22 * snap * unit, 0.05 * snap * unit))

    half = max(r[2] for r in sp)

    def die(t):
        k = sstep(0, 0.75, t)
        fold = sstep(0, 0.4, t)
        b = {"Neck": -26 * k, "Head": 8 * k, "Tail": -10 * k}
        for leg, names in legs.items():
            sign = 1 if leg.startswith("Front") else -1
            b[names[0]] = sign * 24 * k + (10 if leg.endswith("L") else -6) * k
            b[names[1]] = -(46 if sign > 0 else 30) * fold * (1 - 0.4 * k)
        hip = heads["Hips"]
        off = Vector((0.55 * hip.z * k, 0, (half * 0.95 - hip.z) * sstep(0.1, 0.8, t)))
        return b, off, Quaternion(Vector((0, 1, 0)), math.radians(88 * k))

    clip("idle", 90, idle, 3)
    clip("graze", 90, graze, 3)
    clip("walk", spec["walk"][0], walk)
    clip("run", spec["run"][0], run)
    clip("attack", 18, attack)
    clip("die", 24, die)

    path = f"{OUT}/{kind}.glb"
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_animations=True, export_animation_mode="NLA_TRACKS",
                              export_vertex_color="ACTIVE", export_yup=True, export_optimize_animation_size=True)
    print("WROTE", path, os.path.getsize(path) // 1024, "KB", sum(len(p.vertices) - 2 for p in body.data.polygons), "triangles")
    if not PREVIEW:
        return
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 10
    scene.cycles.use_denoising = False
    scene.render.resolution_x, scene.render.resolution_y = 360, 300
    world = bpy.data.worlds.new("W")
    scene.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.7, 0.8, 0.9, 1)
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3
    sun.rotation_euler = (0.8, 0.2, 0.5)
    scene.collection.objects.link(sun)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.lens = 60
    scene.collection.objects.link(cam)
    scene.camera = cam
    acts = {a.name: a for a in bpy.data.actions}
    n = 0
    for name, frame, ang in (("idle", 0, 0), ("idle", 0, 55), ("graze", 0, 0), ("walk", 5, 0), ("run", 2, 0), ("run", spec["run"][0] // 2, 0), ("attack", 10, 0), ("die", 24, 20)):
        arm.animation_data.action = acts[name]
        if hasattr(arm.animation_data, "action_slot") and acts[name].slots:
            arm.animation_data.action_slot = acts[name].slots[0]
        scene.frame_set(frame)
        r = math.radians(ang)
        d = 3.6 * top
        cam.location = (d * math.cos(r), d * math.sin(r), 0.95 * top)
        cam.rotation_euler = (Vector((0, 0.1 * top, 0.62 * top)) - cam.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = f"{PREVIEW}/{kind}_{n}.png"
        bpy.ops.render.render(write_still=True)
        n += 1


for kind_, spec_ in SPECS.items():
    build(kind_, spec_)
