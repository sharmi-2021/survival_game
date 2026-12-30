"""Builds assets/models/survivor.glb (mesh, skeleton, animations) with Blender.

Usage:  python3 tools/build_character.py <makehuman data dir> <output.glb> [preview_dir]
Needs:  pip install bpy numpy   (bpy = the official Blender Python module)

Source geometry: MakeHuman base mesh, targets and default rig weights (CC0 1.0).
Everything else (clothes, boots, backpack, colours, animations) is original.
"""
import json
import math
import os
import sys

import bpy
import bmesh
import numpy as np
from mathutils import Matrix, Quaternion, Vector, noise

DATA, OUT = sys.argv[1], sys.argv[2]
PREVIEW = sys.argv[3] if len(sys.argv) > 3 else None
FPS = 30

# ------------------------------------------------------------------ load mesh
verts, groups, group = [], {}, None
for line in open(f"{DATA}/3dobjs/base.obj"):
    if line.startswith("v "):
        verts.append([float(x) for x in line.split()[1:4]])
    elif line.startswith("g "):
        group = line.split()[1]
    elif line.startswith("f "):
        groups.setdefault(group, []).append(
            [int(p.split("/")[0]) - 1 for p in line.split()[1:]])
V = np.array(verts)


def apply_target(name, amount):
    for line in open(f"{DATA}/targets/macrodetails/{name}.target"):
        if line[0] == "#" or not line.strip():
            continue
        i, x, y, z = line.split()
        V[int(i)] += np.array([float(x), float(y), float(z)]) * amount


apply_target("universal-male-young-averagemuscle-averageweight", 1.0)
for eth in ("caucasian", "asian", "african"):
    apply_target(f"{eth}-male-young", 1 / 3)

# MakeHuman is Y up in decimetres. Blender is Z up in metres, facing -Y.
P = np.stack([V[:, 0], -V[:, 2], V[:, 1]], 1) * 0.1
body_idx = np.unique(np.array(groups["body"]).ravel())
P[:, 2] -= P[body_idx, 2].min()
P *= 1.78 / P[body_idx, 2].max()

# ------------------------------------------------------------------ skeleton
rig = json.load(open(f"{DATA}/rigs/default.mhskel"))
weights = json.load(open(f"{DATA}/rigs/default_weights.mhw"))["weights"]


def joint(name):
    return P[rig["joints"][name]].mean(0)


def head_of(bone):
    return joint(rig["bones"][bone]["head"])


def tail_of(bone):
    return joint(rig["bones"][bone]["tail"])


def grip_point(s):
    """Middle of the closed fist."""
    knuckle, thumb, wrist = head_of(f"finger3-1.{s}"), head_of(f"finger1-2.{s}"), head_of(f"wrist.{s}")
    down = np.array([-1.0 if s == "L" else 1.0, 0, -1.0]) / math.sqrt(2)      # towards the palm
    return knuckle * 0.8 + wrist * 0.1 + thumb * 0.1 + down * 0.028


BONES = [  # name, parent, head source, tail source
    ("Hips", None, head_of("spine05"), head_of("spine04")),
    ("Spine", "Hips", head_of("spine04"), head_of("spine02")),
    ("Chest", "Spine", head_of("spine02"), head_of("neck01")),
    ("Neck", "Chest", head_of("neck01"), head_of("head")),
    ("Head", "Neck", head_of("head"), tail_of("head")),
]
for s in "LR":
    BONES += [
        (f"Shoulder.{s}", "Chest", head_of(f"clavicle.{s}"), head_of(f"upperarm01.{s}")),
        (f"UpperArm.{s}", f"Shoulder.{s}", head_of(f"upperarm01.{s}"), head_of(f"lowerarm01.{s}")),
        (f"LowerArm.{s}", f"UpperArm.{s}", head_of(f"lowerarm01.{s}"), head_of(f"wrist.{s}")),
        (f"Hand.{s}", f"LowerArm.{s}", head_of(f"wrist.{s}"), head_of(f"finger3-1.{s}")),
        (f"Fingers1.{s}", f"Hand.{s}", head_of(f"finger3-1.{s}"), head_of(f"finger3-2.{s}")),
        (f"Fingers2.{s}", f"Fingers1.{s}", head_of(f"finger3-2.{s}"), tail_of(f"finger3-3.{s}")),
        (f"Thumb.{s}", f"Hand.{s}", head_of(f"finger1-2.{s}"), tail_of(f"finger1-3.{s}")),
        # Held items hang on this bone. Its rest pose points forward, whatever the hand does.
        (f"Grip.{s}", f"Hand.{s}", grip_point(s), grip_point(s) + np.array([0, -0.06, 0])),
        (f"UpperLeg.{s}", "Hips", head_of(f"upperleg01.{s}"), head_of(f"lowerleg01.{s}")),
        (f"LowerLeg.{s}", f"UpperLeg.{s}", head_of(f"lowerleg01.{s}"), head_of(f"foot.{s}")),
        (f"Foot.{s}", f"LowerLeg.{s}", head_of(f"foot.{s}"), head_of(f"toe2-1.{s}")),
        (f"Toes.{s}", f"Foot.{s}", head_of(f"toe2-1.{s}"), tail_of(f"toe2-3.{s}")),
    ]
HEAD = {b[0]: np.array(b[2]) for b in BONES}
TAIL = {b[0]: np.array(b[3]) for b in BONES}
PARENT = {b[0]: b[1] for b in BONES}
ORDER = [b[0] for b in BONES]


def map_bone(src):
    side = src[-2:] if src[-2:] in (".L", ".R") else ""
    n = src[:-2] if side else src
    if n in ("root", "spine05", "pelvis"):
        return "Hips"
    if n in ("spine04", "spine03"):
        return "Spine"
    if n in ("spine02", "spine01", "breast"):
        return "Chest"
    if n.startswith("neck"):
        return "Neck"
    for a, b in (("clavicle", "Shoulder"), ("shoulder", "Shoulder"), ("upperarm", "UpperArm"),
                 ("lowerarm", "LowerArm"), ("wrist", "Hand"), ("metacarpal", "Hand"),
                 ("finger1-1", "Hand"), ("finger1", "Thumb"), ("upperleg", "UpperLeg"),
                 ("lowerleg", "LowerLeg"), ("foot", "Foot"), ("toe", "Toes")):
        if n.startswith(a):
            return b + side
    if n.startswith("finger"):
        return ("Fingers1" if n.endswith("-1") else "Fingers2") + side
    return "Head"


W = np.zeros((len(P), len(ORDER)))
for src, pairs in weights.items():
    col = ORDER.index(map_bone(src))
    for i, w in pairs:
        W[int(i), col] += w
W /= np.maximum(W.sum(1, keepdims=True), 1e-6)
W[W.sum(1) < 0.5, ORDER.index("Head")] = 1.0

hip_z = HEAD["UpperLeg.L"][2]
ankle_z = HEAD["Foot.L"][2]
eye_c = P[np.unique(np.array(groups["helper-l-eye"]).ravel())].mean(0)

# -------------------------------------------------------------- mesh building
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = FPS

arm_data = bpy.data.armatures.new("Skeleton")
arm = bpy.data.objects.new("Survivor", arm_data)
scene.collection.objects.link(arm)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="EDIT")
for name, parent, h, t in BONES:
    b = arm_data.edit_bones.new(name)
    b.head, b.tail = Vector(h), Vector(t)
    b.roll = 0
    if parent:
        b.parent = arm_data.edit_bones[parent]
bpy.ops.object.mode_set(mode="OBJECT")

MATS = {}


def material(name, rough, double=False):
    if name in MATS:
        return MATS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.use_backface_culling = not double
    nodes, links = m.node_tree.nodes, m.node_tree.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = rough
    col = nodes.new("ShaderNodeVertexColor")
    col.layer_name = "Col"
    links.new(col.outputs["Color"], bsdf.inputs["Base Color"])
    MATS[name] = m
    return m


OBJECTS = []


def make_object(name, co, faces, w, mat, color_fn, smooth=0, subdiv=0,
                offset_fn=None, noise_fn=None, uv_scale=1.0, cut=None, decimate=1.0):
    """co/w are per source vertex; faces index them. Returns the new object."""
    used = np.unique(np.concatenate([np.array(f) for f in faces]))
    remap = {int(o): i for i, o in enumerate(used)}
    bm = bmesh.new()
    dl = bm.verts.layers.deform.verify()
    bv = []
    for o in used:
        v = bm.verts.new(co[o])
        for b in np.argsort(-w[o])[:4]:
            if w[o, b] > 0.01:
                v[dl][int(b)] = float(w[o, b])
        bv.append(v)
    for f in faces:
        try:
            bm.faces.new([bv[remap[i]] for i in f])
        except ValueError:
            pass
    bm.normal_update()
    if smooth:
        inner = [v for v in bm.verts if not v.is_boundary]
        for _ in range(smooth):
            bmesh.ops.smooth_vert(bm, verts=inner, factor=0.5, use_axis_x=True,
                                  use_axis_y=True, use_axis_z=True)
        bm.normal_update()
    if offset_fn:
        moves = [(v, v.normal * offset_fn(v.co)) for v in bm.verts]
        for v, d in moves:
            v.co += d
    for _ in range(subdiv):
        bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=1, use_grid_fill=True, smooth=1.0)
        bm.normal_update()
    if noise_fn:
        moves = [(v, v.normal * noise_fn(v.co)) for v in bm.verts]
        for v, d in moves:
            v.co += d
    bm.normal_update()
    if cut:                                                      # straight, turned-up edge
        bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:],
                               plane_co=cut[0], plane_no=cut[1], clear_inner=True)
        for v in bm.verts:
            d = (v.co - cut[0]).dot(cut[1])
            if d < 0.034:
                v.co += Vector((v.normal.x, v.normal.y, 0)) * 0.005
        bm.normal_update()
    cl = bm.loops.layers.float_color.new("Col")
    uv = bm.loops.layers.uv.new("UVMap")
    for f in bm.faces:
        f.smooth = True
        f.normal_update()
        n = f.normal
        ax = max(range(3), key=lambda k: abs(n[k]))
        for lp in f.loops:
            c = lp.vert.co
            lp[cl] = (*color_fn(c, lp.vert.normal), 1.0)
            u = (c.y, c.z) if ax == 0 else (c.x, c.z) if ax == 1 else (c.x, c.y)
            lp[uv].uv = (u[0] * uv_scale, u[1] * uv_scale)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    for b in ORDER:
        ob.vertex_groups.new(name=b)
    if decimate < 1.0:
        md = ob.modifiers.new("Decimate", "DECIMATE")
        md.ratio = decimate
        bpy.context.view_layer.objects.active = ob
        bpy.ops.object.modifier_apply(modifier="Decimate")
    ob.parent = arm
    ob.modifiers.new("Armature", "ARMATURE").object = arm
    OBJECTS.append(ob)
    return ob


def lerp(a, b, t):
    t = min(max(t, 0.0), 1.0)
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def sstep(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)


def fbm(c, s, o=3):
    return noise.fractal(Vector(c) * s, 1.0, 2.0, o)


def cloth_color(base, dark):
    def fn(c, n):
        t = 0.5 + 0.35 * fbm(c, 7) + 0.25 * fbm(c, 40, 2)
        col = lerp(dark, base, t)
        mud = sstep(0.55, 0.12, c.z) * (0.45 + 0.4 * fbm(c, 9))
        return lerp(col, (0.10, 0.065, 0.035), mud)
    return fn


body_faces = groups["body"]
tights = groups["helper-tights"]


def fz(f):
    return P[f][:, 2].mean()


def dom(f):
    return ORDER[int(W[f].sum(0).argmax())]


# --- skin: head, neck and hands only (the rest is hidden under clothing)
ARM = ("UpperArm", "LowerArm", "Shoulder")


def wrist_side(f, slack):
    """Distance of a face past the wrist joint, along the forearm (metres)."""
    c = P[f].mean(0)
    s = "L" if c[0] > 0 else "R"
    d = HEAD[f"Hand.{s}"] - HEAD[f"LowerArm.{s}"]
    d /= np.linalg.norm(d)
    return float((c - HEAD[f"Hand.{s}"]) @ d) > slack


neck_z = HEAD["Neck"][2]
skin_faces = [f for f in body_faces
              if (dom(f) in ("Head", "Neck") and fz(f) > neck_z - 0.045)
              or (abs(P[f][:, 0].mean()) > 0.3 and fz(f) > hip_z - 0.3 and wrist_side(f, -0.035))]
head_top = P[body_idx, 2].max()
brow_z = eye_c[2] + 0.026


def skin_color(c, n):
    base = lerp((0.36, 0.185, 0.105), (0.47, 0.255, 0.155), 0.5 + 0.5 * fbm(c, 25))
    if c.z > neck_z:
        fx, fy = abs(c.x), c.y
        front = sstep(-0.02, -0.08, fy)
        # beard shadow, brows, lips, eye sockets
        beard = sstep(eye_c[2] - 0.045, eye_c[2] - 0.075, c.z) * sstep(neck_z + 0.03, neck_z + 0.065, c.z)
        beard *= sstep(0.03, -0.03, fy)
        base = lerp(base, (0.055, 0.035, 0.025), 0.62 * beard * (0.8 + 0.4 * fbm(c, 120, 2)))
        hair = sstep(eye_c[2] - 0.02, eye_c[2] + 0.005, c.z) * sstep(HEAD["Head"][1] - 0.035, HEAD["Head"][1] - 0.015, fy)
        base = lerp(base, (0.03, 0.02, 0.014), 0.92 * hair)
        arch = brow_z - 0.10 * abs(fx - 0.036) ** 1.0 * 0.6
        brow = front * sstep(0.0075, 0.003, abs(c.z - arch)) * sstep(0.012, 0.018, fx) * sstep(0.062, 0.052, fx)
        base = lerp(base, (0.03, 0.02, 0.014), 0.85 * brow)
    return base


make_object("Skin", P, skin_faces, W, material("Skin", 0.62), skin_color, subdiv=0, decimate=0.6)

# --- eyes
for side in "lr":
    fs = groups[f"helper-{side}-eye"]
    ids = np.unique(np.array(fs).ravel())
    c0 = P[ids].mean(0)
    r = np.abs(P[ids] - c0).max()

    def eye_color(c, n, c0=c0, r=r):
        d = math.hypot(c.x - c0[0], c.z - c0[2]) / r
        if c.y > c0[1]:
            return (0.5, 0.45, 0.42)
        return (0.01, 0.008, 0.006) if d < 0.2 else (0.09, 0.045, 0.018) if d < 0.46 else (0.62, 0.58, 0.54)
    make_object(f"Eye_{side}", P, fs, W, material("Eye", 0.12), eye_color, subdiv=1, decimate=0.5)

# --- jacket
hem = hip_z - 0.035
jacket_faces = [f for f in tights if fz(f) > hem and not (
    abs(P[f][:, 0].mean()) > 0.3 and wrist_side(f, -0.012))]


def folds(c, amp):
    n1 = noise.noise(Vector((c.x * 9, c.y * 9, c.z * 26)))
    n2 = noise.noise(Vector((c.x * 23 + 5, c.y * 23, c.z * 40)))
    return amp * (n1 + 0.5 * n2)


def jacket_offset(c):
    base = 0.017 + 0.012 * sstep(hip_z + 0.22, hip_z, c.z)
    return base + (0.006 if abs(c.x) > 0.22 else 0.0)


jacket_col = cloth_color((0.115, 0.125, 0.062), (0.06, 0.068, 0.036))


def jacket_color(c, n):
    col = jacket_col(c, n)
    if c.y < 0 and abs(c.x) < 0.006 and c.z < neck_z:          # zip
        return (0.03, 0.03, 0.03)
    if abs(c.x) > 0.1 and c.z > HEAD["UpperArm.L"][2] - 0.02:   # shoulder yoke
        return lerp(col, (0.05, 0.048, 0.035), 0.75)
    return col


make_object("Jacket", P, jacket_faces, W, material("Cloth", 0.92, True), jacket_color,
            smooth=6, subdiv=1, offset_fn=jacket_offset, noise_fn=lambda c: folds(c, 0.0055), uv_scale=6, decimate=0.5)

# --- trousers
trouser_faces = [f for f in tights if ankle_z + 0.07 < fz(f) < hip_z + 0.09
                 and abs(P[f][:, 0].mean()) < 0.3]


def trouser_offset(c):
    return 0.010 + 0.012 * sstep(0.62, 0.3, c.z)


make_object("Trousers", P, trouser_faces, W, material("Cloth", 0.92, True),
            cloth_color((0.105, 0.083, 0.058), (0.055, 0.044, 0.032)),
            smooth=4, subdiv=1, offset_fn=trouser_offset, noise_fn=lambda c: folds(c, 0.005), uv_scale=6, decimate=0.5)

# --- boots
boot_faces = [f for f in tights if fz(f) < ankle_z + 0.135]


def boot_color(c, n):
    t = 0.5 + 0.5 * fbm(c, 18)
    if c.z < 0.022:
        return (0.018, 0.016, 0.014)
    if c.z > ankle_z + 0.115:
        return (0.16, 0.12, 0.08)
    lace = c.y < HEAD["Foot.L"][1] + 0.0 and abs(abs(c.x) - HEAD["Foot.L"][0]) < 0.02 \
        and c.z > 0.07 and math.sin(c.z * 420) > 0.3
    if lace:
        return (0.30, 0.25, 0.17)
    return lerp((0.06, 0.035, 0.02), (0.115, 0.066, 0.036), t)


boots = make_object("Boots", P, boot_faces, W, material("Leather", 0.6, True), boot_color,
                    smooth=5, subdiv=1, offset_fn=lambda c: 0.012 + 0.007 * sstep(ankle_z + 0.05, ankle_z + 0.12, c.z),
                    uv_scale=6, decimate=0.5)
for v in boots.data.vertices:                                    # flat sole
    if v.co.z < 0.02:
        v.co.z = 0.0

# --- beanie
cap_faces = [f for f in body_faces if dom(f) == "Head"
             and fz(f) > brow_z - 0.01 - 0.25 * (P[f][:, 1].mean() - eye_c[1])]
CUT_N = Vector((0, 0.24, 1)).normalized()
CUT_P = Vector((0, eye_c[1], brow_z + 0.034))


def cap_color(c, n):
    rib = 0.5 + 0.5 * math.sin(math.atan2(c.y - HEAD["Head"][1], c.x) * 60)
    base = lerp((0.13, 0.035, 0.022), (0.21, 0.062, 0.036), rib)
    return lerp(base, (0.09, 0.028, 0.02), 0.6 * sstep(0.040, 0.036, (Vector(c) - CUT_P).dot(CUT_N)))


make_object("Beanie", P, cap_faces, W, material("Cloth", 0.92, True), cap_color, smooth=10, subdiv=1, cut=(CUT_P, CUT_N),
            offset_fn=lambda c: 0.013, noise_fn=lambda c: folds(c, 0.002), uv_scale=8, decimate=0.5)


# --- backpack, bedroll and straps (rigid on the chest)
def rigid(name, bm_builder, mat, color_fn, bone, uv_scale=5.0):
    bm = bmesh.new()
    bm_builder(bm)
    bm.verts.ensure_lookup_table()
    bm.verts.index_update()
    co = np.array([v.co[:] for v in bm.verts])
    fs = [[v.index for v in f.verts] for f in bm.faces]
    bm.free()
    w = np.zeros((len(co), len(ORDER)))
    if isinstance(bone, str):
        w[:, ORDER.index(bone)] = 1
    else:
        w = bone(co)
    return make_object(name, co, fs, w, mat, color_fn, uv_scale=uv_scale)


chest_back = max(P[i][1] for i in np.unique(np.array(jacket_faces).ravel())
                 if abs(P[i][0]) < 0.1 and HEAD["Chest"][2] < P[i][2] < HEAD["Neck"][2] - 0.05) + 0.02
pack_z = (HEAD["Chest"][2] + HEAD["Neck"][2]) / 2 - 0.05


def box(bm, center, size, bevel, bulge=0.0):
    before = set(bm.verts)
    r = bmesh.ops.create_cube(bm, size=1.0)
    vs = r["verts"]
    es = list({e for v in vs for e in v.link_edges})
    for v in vs:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    bmesh.ops.bevel(bm, geom=es + vs, offset=bevel, segments=3, profile=0.6, affect="EDGES")
    seen = [v for v in bm.verts if v not in before]
    for v in seen:
        v.co.y += bulge * (1 - min(1, (v.co.x / size[0] * 2) ** 2)) * (1 if v.co.y > 0 else 0)
        v.co += Vector(center)


def pack(bm):
    box(bm, (0, chest_back + 0.085, pack_z), (0.31, 0.17, 0.46), 0.045, 0.02)
    box(bm, (0, chest_back + 0.185, pack_z - 0.09), (0.23, 0.07, 0.20), 0.025, 0.01)
    box(bm, (0, chest_back + 0.09, pack_z + 0.215), (0.33, 0.20, 0.07), 0.03, 0.01)
    for s in (-1, 1):
        box(bm, (s * 0.17, chest_back + 0.085, pack_z - 0.12), (0.06, 0.11, 0.18), 0.02)


rigid("Backpack", pack, material("Canvas", 0.88), cloth_color((0.17, 0.125, 0.07), (0.09, 0.066, 0.038)), "Chest")


def roll(bm):
    bmesh.ops.create_cone(bm, cap_ends=True, segments=18, radius1=0.062, radius2=0.062, depth=0.40,
                          matrix=Matrix.Translation((0, chest_back + 0.09, pack_z - 0.285)) @ Matrix.Rotation(math.pi / 2, 4, "Y"))
    es = [e for e in bm.edges if len(e.link_faces) == 2 and any(len(f.verts) > 4 for f in e.link_faces)]
    bmesh.ops.bevel(bm, geom=es, offset=0.015, segments=2, affect="EDGES")


def roll_color(c, n):
    if abs(abs(c.x) - 0.11) < 0.012:
        return (0.05, 0.03, 0.02)
    return lerp((0.05, 0.075, 0.085), (0.09, 0.12, 0.13), 0.5 + 0.5 * fbm(c, 20))


rigid("Bedroll", roll, material("Canvas", 0.88), roll_color, "Chest")

# straps follow the jacket surface: cast rays from outside onto the jacket
jacket = bpy.data.objects["Jacket"]
bpy.context.view_layer.update()
from mathutils.bvhtree import BVHTree  # noqa: E402
bvh = BVHTree.FromPolygons([v.co[:] for v in jacket.data.vertices], [p.vertices[:] for p in jacket.data.polygons])


def straps(bm):
    for s in (-1, 1):
        pts, cx, cz = [], s * 0.105, HEAD["UpperArm.L"][2] - 0.13
        cy = HEAD["Chest"][1] - 0.02
        for a in np.linspace(math.radians(35), math.radians(215), 22):
            d = Vector((s * 0.10 * max(0, -math.sin(a)), math.cos(a), math.sin(a)))
            o = Vector((cx, cy, cz)) + d.normalized() * 0.6
            hit, nrm, _, _ = bvh.ray_cast(o, -d.normalized())
            if hit:
                pts.append((hit + nrm * 0.007, nrm))
        prev = None
        for k, (p, nr) in enumerate(pts):
            t = (pts[min(k + 1, len(pts) - 1)][0] - pts[max(k - 1, 0)][0]).normalized()
            side = t.cross(nr).normalized() * 0.022
            ring = [bm.verts.new(p + side + nr * 0.005), bm.verts.new(p - side + nr * 0.005),
                    bm.verts.new(p - side - nr * 0.006), bm.verts.new(p + side - nr * 0.006)]
            if prev:
                for q in range(4):
                    bm.faces.new([prev[q], prev[(q + 1) % 4], ring[(q + 1) % 4], ring[q]])
            prev = ring
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])


def nearest_weights(co):
    """Copies skin weights from the nearest clothing vertex."""
    ids = np.unique(np.array(jacket_faces).ravel())
    return np.stack([W[ids[((P[ids] - c) ** 2).sum(1).argmin()]] for c in co])


rigid("Straps", straps, material("Canvas", 0.88), lambda c, n: (0.05, 0.036, 0.022), nearest_weights)

# ---------------------------------------------------------------- animation
REST = {b: arm_data.bones[b].matrix_local.to_quaternion() for b in ORDER}
HV = {b: Vector(HEAD[b]) for b in ORDER}
Q0 = Quaternion()
X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
for pb in arm.pose.bones:
    pb.rotation_mode = "QUATERNION"


def rot(axis, deg):
    return Quaternion(axis, math.radians(deg))


def bone_dir(b):
    return (Vector(TAIL[b]) - Vector(HEAD[b])).normalized()


LEG_U = (HV["LowerLeg.L"] - HV["UpperLeg.L"]).length
LEG_L = (HV["Foot.L"] - HV["LowerLeg.L"]).length


def key_pose(frame, D, hips_offset):
    """D: armature-space rotation applied to each bone's rest orientation."""
    for b in ORDER:
        par = PARENT[b]
        dq = D.get(b, D[par] if par else Q0)
        D[b] = dq
        parent_q = D[par] if par else Q0
        pb = arm.pose.bones[b]
        q = REST[b].inverted() @ (parent_q.inverted() @ dq) @ REST[b]
        pb.rotation_quaternion = q
        pb.keyframe_insert("rotation_quaternion", frame=frame)
    hips = arm.pose.bones["Hips"]
    hips.location = REST["Hips"].inverted() @ hips_offset
    hips.keyframe_insert("location", frame=frame)


def solve_leg(D, s, hips_offset, ankle, knee_dir):
    """Two-bone IK: aims thigh and shin so the ankle lands on `ankle`."""
    hq = D["Hips"]
    root = HV["Hips"] + hips_offset + hq @ (HV[f"UpperLeg.{s}"] - HV["Hips"])
    v = ankle - root
    dist = min(v.length, (LEG_U + LEG_L) * 0.9985)
    v.normalize()
    cosa = (LEG_U ** 2 + dist ** 2 - LEG_L ** 2) / (2 * LEG_U * dist)
    a = math.acos(max(-1, min(1, cosa)))
    pole = (knee_dir - v * knee_dir.dot(v)).normalized()
    thigh = v * math.cos(a) + pole * math.sin(a)
    knee = root + thigh * LEG_U
    shin = (root + v * dist - knee).normalized()
    D[f"UpperLeg.{s}"] = (hq @ bone_dir_full(f"UpperLeg.{s}", f"LowerLeg.{s}")).rotation_difference(thigh) @ hq
    q = D[f"UpperLeg.{s}"]
    D[f"LowerLeg.{s}"] = (q @ bone_dir_full(f"LowerLeg.{s}", f"Foot.{s}")).rotation_difference(shin) @ q


def bone_dir_full(a, b):
    return (HV[b] - HV[a]).normalized()


def set_arm(D, s, swing, elbow, spread=9.0, inward=8.0, curl=28.0):
    """swing > 0 brings the arm forward (-Y). elbow in degrees of flexion."""
    sx = 1 if s == "L" else -1
    cq = D["Chest"]
    D[f"Shoulder.{s}"] = cq @ rot(X, 0) @ rot(Z, sx * -swing * 0.08)
    up = Vector((sx * math.sin(math.radians(spread)), 0, -math.cos(math.radians(spread))))
    up = rot(X, -swing) @ up
    fore = rot(X, -swing - elbow) @ (rot(Y, sx * inward) @ Vector((sx * math.sin(math.radians(spread)), 0, -math.cos(math.radians(spread)))))
    d0 = bone_dir_full(f"UpperArm.{s}", f"LowerArm.{s}")
    qu = cq @ d0.rotation_difference(up)
    D[f"UpperArm.{s}"] = qu
    f0 = bone_dir_full(f"LowerArm.{s}", f"Hand.{s}")
    fq = (qu @ f0).rotation_difference(cq @ fore) @ qu
    D[f"LowerArm.{s}"] = fq
    D[f"Hand.{s}"] = fq
    hand_axis = (HV[f"Fingers1.{s}"] - HV[f"Hand.{s}"]).normalized()
    palm = (HV[f"Thumb.{s}"] - HV[f"Hand.{s}"]).cross(hand_axis).normalized()
    curl_axis = hand_axis.cross(palm).normalized()
    # choose the sign that folds the fingers towards the palm (inner side of the hand)
    test = Quaternion(curl_axis, 0.5) @ hand_axis
    inner = Vector((-sx, 0, -0.3))
    if (test - hand_axis).dot(inner) < 0:
        curl_axis = -curl_axis
    D[f"Fingers1.{s}"] = fq @ Quaternion(curl_axis, math.radians(curl))
    D[f"Fingers2.{s}"] = fq @ Quaternion(curl_axis, math.radians(curl * 2.3))
    D[f"Thumb.{s}"] = fq @ Quaternion(curl_axis, math.radians(curl * 0.4))


def joint_pos(D, bone, off):
    """Where a joint is, given the armature-space rotations in D."""
    if PARENT[bone] is None:
        return HV[bone] + off
    par = PARENT[bone]
    return joint_pos(D, par, off) + D[par] @ (HV[bone] - HV[par])


def reach(D, s, off, grip, elbow_dir, hand_dir, item, curl=62.0):
    """Two-bone IK that puts the fist at `grip` with the held item turned to `item`."""
    par_chain = ("Spine", "Chest")
    for b in par_chain:
        D.setdefault(b, D["Hips"])
    cq = D["Chest"]
    D[f"Shoulder.{s}"] = cq
    upper, lower = f"UpperArm.{s}", f"LowerArm.{s}"
    lu = (HV[lower] - HV[upper]).length
    ll = (HV[f"Hand.{s}"] - HV[lower]).length
    root = joint_pos(D, upper, off)
    hq = Q0
    for _ in range(4):
        wrist = grip - hq @ (HV[f"Grip.{s}"] - HV[f"Hand.{s}"])
        v = wrist - root
        dist = min(v.length, (lu + ll) * 0.998)
        v.normalize()
        a = math.acos(max(-1, min(1, (lu ** 2 + dist ** 2 - ll ** 2) / (2 * lu * dist))))
        pole = (elbow_dir - v * elbow_dir.dot(v)).normalized()
        up = v * math.cos(a) + pole * math.sin(a)
        fore = (v * dist - up * lu).normalized()
        D[upper] = (cq @ bone_dir_full(upper, lower)).rotation_difference(up) @ cq
        D[lower] = (D[upper] @ bone_dir_full(lower, f"Hand.{s}")).rotation_difference(fore) @ D[upper]
        hq = (D[lower] @ bone_dir_full(f"Hand.{s}", f"Fingers1.{s}")).rotation_difference(
            (fore + hand_dir.normalized() * 0.6).normalized()) @ D[lower]
        # roll the hand about the forearm so the knuckles line up with the item
        axis = (hq @ bone_dir_full(f"Hand.{s}", f"Fingers1.{s}")).normalized()
        want = item @ Vector((0, -1, 0))
        have = hq @ Vector((0, -1, 0))
        want, have = want - axis * want.dot(axis), have - axis * have.dot(axis)
        if want.length > 0.2 and have.length > 0.2:
            ang = have.angle(want) * (1 if have.cross(want).dot(axis) > 0 else -1)
            hq = Quaternion(axis, max(-1.4, min(1.4, ang))) @ hq
    D[f"Hand.{s}"] = hq
    curl_fingers(D, s, hq, curl)
    D[f"Grip.{s}"] = item


def curl_fingers(D, s, fq, curl):
    sx = 1 if s == "L" else -1
    hand_axis = (HV[f"Fingers1.{s}"] - HV[f"Hand.{s}"]).normalized()
    palm = (HV[f"Thumb.{s}"] - HV[f"Hand.{s}"]).cross(hand_axis).normalized()
    curl_axis = hand_axis.cross(palm).normalized()
    if (Quaternion(curl_axis, 0.5) @ hand_axis - hand_axis).dot(Vector((-sx, 0, -0.3))) < 0:
        curl_axis = -curl_axis
    D[f"Fingers1.{s}"] = fq @ Quaternion(curl_axis, math.radians(curl))
    D[f"Fingers2.{s}"] = fq @ Quaternion(curl_axis, math.radians(curl * 2.3))
    D[f"Thumb.{s}"] = fq @ Quaternion(curl_axis, math.radians(curl * 0.4))


def ankle_from_ball(s, ball, pitch):
    """Ankle position when the boot is pitched (degrees, + = toes down) about the ball."""
    off = HV[f"Foot.{s}"] - Vector((HV[f"Toes.{s}"].x, HV[f"Toes.{s}"].y, 0))
    return ball + rot(X, pitch) @ off


def ankle_from_heel(s, heel, pitch):
    off = HV[f"Foot.{s}"] - Vector((HV[f"Foot.{s}"].x, HV[f"Foot.{s}"].y + 0.045, 0))
    return heel + rot(X, pitch) @ off


def new_action(name):
    act = bpy.data.actions.new(name)
    arm.animation_data_create()
    arm.animation_data.action = act
    for pb in arm.pose.bones:
        pb.rotation_quaternion = Q0
        pb.location = (0, 0, 0)
    return act


def finish_action(act):
    act.use_fake_user = True
    tr = arm.animation_data.nla_tracks.new()
    tr.name = act.name
    tr.strips.new(act.name, 0, act)
    tr.mute = True
    arm.animation_data.action = None


def gait(name, period, speed, stance, lift, lean, bob, arm_swing, elbow, heel_pitch, toe_pitch, drop, sway, twist, back):
    act = new_action(name)
    n = 24                       # every gait has 24 frames, so walk and run blend in phase
    half = speed * period * stance / 2
    for f in range(n + 1):
        ph = f / n
        w = 2 * math.pi * ph
        D = {}
        # body: lowest just after each foot strike, twice per cycle
        z = -drop - bob * math.cos(2 * w - 0.9)
        off = Vector((sway * math.sin(w + 0.4), 0, z))
        yaw = twist * math.cos(w)
        D["Hips"] = rot(Z, -yaw) @ rot(X, lean * 0.45) @ rot(Y, 2.2 * math.sin(w + 0.4))
        D["Spine"] = rot(Z, yaw * 0.2) @ rot(X, lean * 0.8)
        D["Chest"] = rot(Z, yaw * 1.1) @ rot(X, lean)
        D["Neck"] = rot(Z, yaw * 0.3) @ rot(X, lean * 0.55)
        D["Head"] = rot(X, lean * 0.15 + 1.0 * math.sin(2 * w))
        for s, sh in (("L", 0.0), ("R", 0.5)):
            p = (ph + sh) % 1.0
            sx = 1 if s == "L" else -1
            x = sx * (0.085 if name == "walk" else 0.06)
            base_y = HV[f"Toes.{s}"].y
            if p < stance:                                  # foot planted, moving back
                u = p / stance
                travel = back - half + 2 * half * u        # -Y is forward
                if u < 0.18:
                    pitch = -heel_pitch * (1 - u / 0.18)
                    heel = Vector((x, HV[f"Foot.{s}"].y + 0.045 + travel, 0))
                    ankle, foot = ankle_from_heel(s, heel, pitch), pitch
                    toe = pitch
                else:
                    foot = toe_pitch * sstep(0.5, 1.0, u)
                    ankle, toe = ankle_from_ball(s, Vector((x, base_y + travel, 0)), foot), foot * 0.15
            else:                                           # swing forward
                u = (p - stance) / (1 - stance)
                e = u * u * (3 - 2 * u) * 0.5 + u * 0.5
                a0 = ankle_from_ball(s, Vector((x, base_y + back + half, 0)), toe_pitch)
                a1 = ankle_from_heel(s, Vector((x, HV[f"Foot.{s}"].y + 0.045 + back - half, 0)), -heel_pitch)
                ankle = a0.lerp(a1, e)
                ankle.z += lift * math.sin(math.pi * u ** 0.8)
                foot = toe_pitch * (1 - sstep(0.0, 0.6, u)) - heel_pitch * sstep(0.55, 1.0, u)
                toe = foot
            solve_leg(D, s, off, ankle, Vector((sx * 0.08, -1, 0)))
            D[f"Foot.{s}"] = rot(X, foot)
            D[f"Toes.{s}"] = rot(X, toe)
            sw = -math.cos(2 * math.pi * p)                 # arm opposes the same-side leg
            set_arm(D, s, arm_swing * sw + elbow * 0.02, elbow + 14 * max(sw, 0),
                    spread=10, inward=8 if name == "walk" else 22, curl=24 if name == "walk" else 45)
        key_pose(f, D, off)
    finish_action(act)


def still(name, frames, fn):
    act = new_action(name)
    for f in range(0, frames + 1, 2):
        D, off = fn(f / frames)
        key_pose(f, D, off)
    finish_action(act)


def stand(D, off, stagger=0.0, width=0.115):
    for s, sx in (("L", 1), ("R", -1)):
        a = HV[f"Foot.{s}"].copy()
        a.x = sx * width
        a.y += -stagger * sx
        solve_leg(D, s, off, a, Vector((sx * 0.25, -1, 0)))
        D[f"Foot.{s}"] = rot(Z, sx * 10)
        D[f"Toes.{s}"] = rot(Z, sx * 10)


def idle(t):
    w = 2 * math.pi * t
    br = math.sin(2 * w)
    off = Vector((0.012 * math.sin(w), 0, -0.018 - 0.003 * br))
    D = {"Hips": rot(Y, 1.2 * math.sin(w)), "Spine": rot(X, 1 + 0.5 * br), "Chest": rot(X, 2.0 - 1.1 * br),
         "Neck": rot(X, 3), "Head": rot(Z, 9 * math.sin(w)) @ rot(X, 1.0 + 1.0 * math.sin(w + 1))}
    stand(D, off, 0.05)
    for s in "LR":
        set_arm(D, s, 2 + 1.2 * br, 14, spread=11, inward=6, curl=24)
    return D, off


def air(t, up):
    w = 2 * math.pi * t
    off = Vector((0, 0, 0))
    D = {"Hips": rot(X, 8 if up else 4), "Spine": rot(X, 10 if up else 12), "Chest": rot(X, 11 if up else 16),
         "Neck": rot(X, 4), "Head": rot(X, -4 if up else 10)}
    fwd = {"L": (-0.20, 0.34), "R": (0.20, 0.14)} if up else {"L": (-0.13, 0.20), "R": (0.10, 0.12)}
    for s, sx in (("L", 1), ("R", -1)):
        y, z = fwd[s]
        a = HV[f"Foot.{s}"] + Vector((0, y, z + 0.01 * math.sin(w)))
        solve_leg(D, s, off, a, Vector((sx * 0.12, -1, 0)))
        D[f"Foot.{s}"] = rot(X, 28 if up else 14)
        D[f"Toes.{s}"] = D[f"Foot.{s}"]
        wob = 4 * math.sin(w + sx)
        set_arm(D, s, (-sx * 28 if up else 12) + wob, 50 if up else 38, spread=22 if up else 48, inward=4, curl=30)
    return D, off


def land(t):
    k = math.sin(math.pi * min(1, t ** 0.55))
    off = Vector((0, 0.03 * k, -0.02 - 0.20 * k))
    D = {"Hips": rot(X, 14 * k), "Spine": rot(X, 22 * k), "Chest": rot(X, 26 * k), "Neck": rot(X, 12 * k), "Head": rot(X, 2 * k)}
    stand(D, off, 0.05)
    for s in "LR":
        set_arm(D, s, 2 + 20 * k, 14 + 34 * k, spread=11 + 18 * k, inward=6, curl=26)
    return D, off


still("idle", 180, idle)
gait("walk", 0.96, 1.7, 0.60, 0.05, 4, 0.014, 21, 16, 17, 38, 0.026, 0.014, 5, 0.03)
gait("run", 0.66, 4.6, 0.32, 0.22, 11, 0.034, 40, 82, 5, 46, 0.055, 0.008, 9, 0.14)
still("jump", 20, lambda t: air(t, True))
still("fall", 30, lambda t: air(t, False))
still("land", 14, land)


# --- hands: aiming, tools, eating (played on the upper body only)
SHOULDER_Z = HEAD["UpperArm.R"][2]


def base_body(twist=0.0, lean=2.0, look=0.0):
    D = {"Hips": Q0, "Spine": rot(Z, twist * 0.4) @ rot(X, lean * 0.5), "Chest": rot(Z, twist) @ rot(X, lean),
         "Neck": rot(Z, twist * 0.4) @ rot(X, lean * 0.4 - look * 0.4), "Head": rot(X, -look * 0.75)}
    return D


def aim_rifle(pitch):
    def fn(t):
        q = rot(X, -pitch)
        pivot = Vector((-0.10, 0.0, SHOULDER_Z))
        D = base_body(-24, 5 - pitch * 0.35, pitch)
        D["Head"] = rot(X, -pitch * 0.8) @ rot(Y, -7)
        grip = pivot + q @ Vector((-0.02, -0.30, 0.015))
        reach(D, "R", Q0 @ Vector((0, 0, 0)), grip, Vector((-1, 0.2, -0.8)), q @ Vector((0.1, -1, 0.1)), q)
        reach(D, "L", Vector((0, 0, 0)), grip + q @ Vector((0.012, -0.29, 0.02)), Vector((0.35, 0, -1)), q @ Vector((-0.2, -1, 0.25)), q, 48)
        return D, Vector((0, 0, 0))
    return fn


def aim_pistol(pitch):
    """Both hands on one grip, arms almost straight."""
    def fn(t):
        q = rot(X, -pitch)
        pivot = Vector((-0.06, 0.0, SHOULDER_Z + 0.02))
        D = base_body(-8, 4 - pitch * 0.35, pitch)
        grip = pivot + q @ Vector((0.0, -0.50, 0.03))
        reach(D, "R", Vector((0, 0, 0)), grip, Vector((-0.7, 0.1, -0.9)), q @ Vector((0.1, -1, 0.1)), q)
        reach(D, "L", Vector((0, 0, 0)), grip + q @ Vector((0.030, -0.005, -0.022)), Vector((0.7, 0.1, -0.9)), q @ Vector((-0.35, -1, 0.1)), q, 52)
        return D, Vector((0, 0, 0))
    return fn


def reload(t):
    """The gun tips up in the right hand while the left one brings a new magazine."""
    raised = sstep(0, 0.14, t) * (1 - sstep(0.88, 1, t))
    q = rot(Y, 24 * raised) @ rot(X, -22 * raised + 8 * (1 - raised))
    D = base_body(-12 * raised, 3, -14 * raised)
    grip = Vector((-0.27, -0.12, 0.95)).lerp(Vector((-0.14, -0.30, 1.22)), raised)
    reach(D, "R", Vector((0, 0, 0)), grip, Vector((-1, 0.3, -0.7)), q @ Vector((0.1, -1, 0.1)), q)
    well = grip + q @ Vector((0.0, -0.11, -0.10))
    belt = Vector((0.20, -0.14, 0.98))
    rest = Vector((0.27, -0.05, 0.92))
    x = track([(0, *rest), (0.16, *well), (0.26, *well), (0.44, *belt), (0.54, *belt), (0.72, *well), (0.84, *well), (1, *rest)], t)
    reach(D, "L", Vector((0, 0, 0)), Vector(x), Vector((0.9, 0.3, -0.6)), Vector((-0.4, -0.7, 0.4)), Q0, 50)
    return D, Vector((0, 0, 0))


def aim_bow(pitch):
    def fn(t):
        q = rot(X, -pitch)
        pivot = Vector((-0.02, 0.0, SHOULDER_Z + 0.02))
        D = base_body(-58, 2 - pitch * 0.25, pitch)
        reach(D, "L", Vector((0, 0, 0)), pivot + q @ Vector((-0.02, -0.66, 0.0)), Vector((1, 0, -0.5)), q @ Vector((0, -1, 0.1)), q)
        reach(D, "R", Vector((0, 0, 0)), pivot + q @ Vector((-0.05, -0.13, 0.03)), Vector((-0.6, 1, 0.12)), q @ Vector((0.2, -1, 0)), q, 40)
        return D, Vector((0, 0, 0))
    return fn


def track(keys, t):
    """Smooth value between (time, value...) keys."""
    for a, b in zip(keys, keys[1:]):
        if t <= b[0]:
            k = sstep(a[0], b[0], t)
            return [x + (y - x) * k for x, y in zip(a[1:], b[1:])]
    return list(keys[-1][1:])


def hand_clip(keys, elbow, off_hand=None):
    """keys: time, grip x y z, item pitch (degrees up), chest twist, chest lean."""
    def fn(t):
        x, y, z, pitch, twist, lean = track(keys, t)
        D = base_body(twist, lean)
        q = rot(X, -pitch)
        reach(D, "R", Vector((0, 0, 0)), Vector((x, y, z)), elbow, q @ Vector((0, -0.6, -0.6)), q)
        if off_hand:
            reach(D, "L", Vector((0, 0, 0)), Vector((x, y, z)) + q @ off_hand, Vector((1, 0.1, -0.6)), q @ Vector((-0.5, -0.6, -0.4)), q)
        else:
            set_arm(D, "L", 12, 40, spread=16, inward=8, curl=30)
        return D, Vector((0, 0, 0))
    return fn


REST_GRIP = (-0.27, -0.12, 0.95, -8, 0, 2)
still("chop", 22, hand_clip([(0, *REST_GRIP), (0.36, -0.24, -0.02, 1.80, 118, 26, -5), (0.44, -0.24, -0.04, 1.80, 112, 26, -5),
                             (0.60, -0.08, -0.52, 1.16, -14, -20, 18), (0.72, -0.08, -0.52, 1.12, -18, -20, 18), (1, *REST_GRIP)], Vector((-1, 0.3, -0.5))))
still("stab", 20, hand_clip([(0, -0.24, -0.02, 1.12, 0, 0, 2), (0.34, -0.27, 0.16, 1.16, 2, 34, 0), (0.54, -0.10, -0.56, 1.24, -2, -30, 14),
                             (0.66, -0.10, -0.56, 1.24, -2, -30, 14), (1, -0.24, -0.02, 1.12, 0, 0, 2)], Vector((-0.8, 0.8, -0.3))))
still("gather", 26, hand_clip([(0, *REST_GRIP), (0.42, -0.10, -0.50, 0.62, -20, -14, 46), (0.62, -0.10, -0.50, 0.60, -20, -14, 48), (1, *REST_GRIP)], Vector((-1, 0.4, 0.2))))
still("eat", 40, hand_clip([(0, *REST_GRIP), (0.30, -0.05, -0.19, 1.50, 55, 0, 3), (0.42, -0.05, -0.17, 1.53, 62, 0, 1),
                            (0.55, -0.05, -0.19, 1.50, 55, 0, 3), (0.70, -0.05, -0.17, 1.53, 62, 0, 1), (1, *REST_GRIP)], Vector((-1, 0, -0.7))))
for tag, angle in (("down", -45), ("mid", 0), ("up", 45)):
    still(f"rifle_{tag}", 2, aim_rifle(angle))
    still(f"bow_{tag}", 2, aim_bow(angle))
    still(f"pistol_{tag}", 2, aim_pistol(angle))
still("reload", 45, reload)


def die(t):
    k = sstep(0, 0.8, t)
    knees = sstep(0, 0.45, t)
    off = Vector((0, -0.55 * k, -0.38 * knees - (hip_z - 0.38 - 0.13) * sstep(0.35, 0.8, t)))
    q = rot(X, 88 * k)
    D = {"Hips": q, "Spine": rot(X, 88 * k + 6 * knees), "Chest": rot(X, 86 * k + 10 * knees * (1 - k)), "Neck": rot(X, 80 * k),
         "Head": rot(X, 84 * k) @ rot(Z, 40 * k)}
    for s, sx in (("L", 1), ("R", -1)):
        bend = 95 * knees * (1 - k) + (14 if s == "L" else 4) * k
        D[f"UpperLeg.{s}"] = q @ rot(X, -bend * 0.35) @ rot(Y, -sx * 7 * k)
        D[f"LowerLeg.{s}"] = q @ rot(X, bend * 0.65) @ rot(Y, -sx * 7 * k)
        D[f"Foot.{s}"] = q @ rot(X, 40 * k + bend * 0.5)
        set_arm(D, s, 10 + 60 * k, 20 + 50 * k, spread=14 + 40 * k, inward=6, curl=26)
    return D, off


still("die", 40, die)


# --- crouching and lying down. Hips stay level while crouching, so the aim poses fit on top.
def crouch(t):
    w = 2 * math.pi * t
    br = math.sin(2 * w)
    off = Vector((0, 0.05, -0.36 - 0.004 * br))
    D = {"Hips": Q0, "Spine": rot(X, 14 + br * 0.5), "Chest": rot(X, 20 - br), "Neck": rot(X, 12), "Head": rot(Z, 7 * math.sin(w)) @ rot(X, 2)}
    for s, sx, y in (("L", 1, -0.20), ("R", -1, 0.24)):
        if s == "L":
            ankle, foot = HV["Foot.L"] + Vector((0.02, y, 0)), 0
        else:
            ankle, foot = ankle_from_ball(s, Vector((sx * 0.11, HV["Toes.R"].y + y, 0)), 42), 42
        solve_leg(D, s, off, ankle, Vector((sx * 0.35, -1, 0)))
        D[f"Foot.{s}"] = rot(X, foot)
        D[f"Toes.{s}"] = rot(X, foot * 0.1)
        set_arm(D, s, 16 + br, 52, spread=14, inward=10, curl=34)
    return D, off


LIE = 0.15                                                   # height of the hips when lying


def lying(chest, head, arms, kick=0.0, roll=0.0):
    """Face down, `chest` and `head` in degrees from upright. arms(D, off) places the hands."""
    off = Vector((0, 0.10, LIE - HV["Hips"].z))
    q = rot(Z, roll) @ rot(X, 88)
    D = {"Hips": q, "Spine": rot(Z, roll * 0.4) @ rot(X, (88 + chest) / 2), "Chest": rot(Z, -roll) @ rot(X, chest),
         "Neck": rot(X, (chest + head) / 2 - 8), "Head": rot(X, head)}
    for s, sx in (("L", 1), ("R", -1)):
        k = max(0.0, kick * sx)
        D[f"UpperLeg.{s}"] = q @ rot(Y, -sx * (9 + 38 * k)) 
        D[f"LowerLeg.{s}"] = q @ rot(Y, -sx * (6 - 40 * k))
        D[f"Foot.{s}"] = D[f"LowerLeg.{s}"] @ rot(Z, sx * 14) @ rot(X, 58)
        D[f"Toes.{s}"] = D[f"Foot.{s}"]
    arms(D, off)
    return D, off


def lying_aim(gun):
    def fn(t):
        def arms(D, off):
            grip = Vector((-0.08, -0.66 if gun == "rifle" else -0.86, 0.30))
            reach(D, "R", off, grip, Vector((-1, 0.1, -0.7)), Vector((0.1, -1, 0.1)), Q0)
            if gun == "rifle":
                reach(D, "L", off, grip + Vector((0.012, -0.27, 0.02)), Vector((0.8, 0, -0.9)), Vector((-0.2, -1, 0.25)), Q0, 48)
            else:
                reach(D, "L", off, grip + Vector((0.03, -0.005, -0.022)), Vector((0.8, 0.1, -0.8)), Vector((-0.35, -1, 0.1)), Q0, 52)
        return lying(58 + 0.6 * math.sin(2 * math.pi * t), 6, arms)
    return fn


def crawl(t):
    w = 2 * math.pi * t
    def arms(D, off):
        for s, sx in (("L", 1), ("R", -1)):
            c = math.cos(w) * sx
            reach(D, s, off, Vector((sx * 0.25, -0.62 - 0.17 * c, 0.09 + 0.07 * max(0, -math.sin(w) * sx))),
                  Vector((sx, 0.2, -0.1)), Vector((0, -1, -0.15)), rot(X, 4), 55)
    return lying(70, 16, arms, kick=math.cos(w), roll=5 * math.cos(w))


def lie_still(t):
    def arms(D, off):
        for s, sx in (("L", 1), ("R", -1)):
            reach(D, s, off, Vector((sx * 0.20, -0.60 - 0.05 * sx, 0.09)), Vector((sx, 0.2, -0.1)), Vector((-sx * 0.3, -1, -0.15)), rot(X, 4), 45)
    return lying(66 + math.sin(2 * math.pi * t), 12, arms)


still("crouch_idle", 90, crouch)
gait("crouch_walk", 1.0, 1.3, 0.62, 0.05, 15, 0.010, 12, 58, 6, 34, 0.30, 0.016, 6, 0.02)
still("prone_idle", 90, lie_still)
still("prone_rifle", 60, lying_aim("rifle"))
still("prone_pistol", 60, lying_aim("pistol"))
still("prone_crawl", 24, crawl)

tris = sum(len(p.vertices) - 2 for o in OBJECTS for p in o.data.polygons)
print("TRIANGLES", tris, "BONES", len(ORDER))

# Join by material so the character draws in few calls.
bpy.ops.object.select_all(action="DESELECT")
for o in OBJECTS:
    o.select_set(True)
bpy.context.view_layer.objects.active = OBJECTS[0]
bpy.ops.object.join()
mesh = bpy.context.view_layer.objects.active
mesh.name = mesh.data.name = "Body"
mesh.data.color_attributes.active_color_index = 0
mesh.data.color_attributes.render_color_index = 0
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_animations=True,
                          export_animation_mode="NLA_TRACKS", export_vertex_color="ACTIVE",
                          export_yup=True, export_optimize_animation_size=True)
print("WROTE", OUT, os.path.getsize(OUT) // 1024, "KB")

# ------------------------------------------------------------------ preview
if PREVIEW:
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 12
    scene.cycles.use_denoising = False
    scene.render.resolution_x, scene.render.resolution_y = 360, 520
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
    if len(sys.argv) > 4:                                        # only the new clips
        shots = [("crouch_idle", 0, 270, 4, .7), ("crouch_idle", 0, 200, 4, .7), ("crouch_walk", 6, 270, 4, .7), ("crouch_walk", 12, 270, 4, .7), ("prone_idle", 0, 270, 4, .3), ("prone_idle", 0, 200, 4, .3),
                 ("prone_rifle", 0, 270, 4, .3), ("prone_rifle", 0, 200, 4, .3), ("prone_pistol", 0, 270, 4, .3), ("prone_crawl", 0, 270, 4, .3), ("prone_crawl", 12, 230, 4, .3), ("prone_crawl", 6, 230, 4, .3)]
        shots += [("pistol_mid", 0, 200, 3, 1.2), ("pistol_mid", 0, 270, 3, 1.2), ("reload", 9, 220, 3, 1.2), ("reload", 22, 220, 3, 1.2), ("reload", 34, 220, 3, 1.2)]
        shots += [("rifle_mid", 0, 200, 3, 1.2), ("rifle_mid", 0, 270, 3, 1.2), ("bow_mid", 0, 200, 3, 1.2), ("bow_mid", 0, 90, 3, 1.2),
                 ("chop", 8, 230, 3.6, 1.1), ("chop", 14, 230, 3.6, 1.1), ("stab", 6, 230, 3.6, 1.1), ("stab", 11, 230, 3.6, 1.1),
                 ("gather", 14, 230, 3.6, .9), ("eat", 16, 200, 2.4, 1.3), ("die", 16, 250, 4.4, .6), ("die", 40, 250, 4.4, .4)]
        rod = bpy.data.objects.new("Rod", bpy.data.meshes.new("Rod"))
        rb = bmesh.new()
        bmesh.ops.create_cone(rb, cap_ends=True, segments=8, radius1=0.02, radius2=0.004, depth=0.8, matrix=Matrix.Translation((0, 0.3, 0)) @ Matrix.Rotation(-math.pi / 2, 4, "X"))
        rb.to_mesh(rod.data)
        rb.free()
        rod.parent, rod.parent_type, rod.parent_bone = arm, "BONE", "Grip.R"
        rod.location = (0, -0.06, 0)
        scene.collection.objects.link(rod)
    if len(sys.argv) <= 4:
        shots = [("idle", 0, 200, 4.4, .92), ("idle", 0, 20, 4.4, .92), ("idle", 0, 200, 1.1, 1.62),
             ("walk", 0, 270, 4.4, .92), ("walk", 7, 270, 4.4, .92), ("walk", 12, 270, 4.4, .92), ("walk", 18, 250, 4.4, .92),
             ("run", 0, 270, 4.4, .92), ("run", 5, 270, 4.4, .92), ("run", 10, 270, 4.4, .92), ("run", 15, 250, 4.4, .92),
             ("jump", 0, 250, 4.4, .92), ("fall", 0, 250, 4.4, .92), ("land", 5, 250, 4.4, .92)]
    shots = shots[:int(os.environ.get('SHOTS', len(shots)))]
    acts = {a.name: a for a in bpy.data.actions}
    for t in arm.animation_data.nla_tracks:
        t.mute = True
    for i, (a, fr, ang, dist, h) in enumerate(shots):
        arm.animation_data.action = acts[a]
        if hasattr(arm.animation_data, "action_slot") and acts[a].slots:
            arm.animation_data.action_slot = acts[a].slots[0]
        scene.frame_set(fr)
        r = math.radians(ang + 90)
        cam.location = (dist * math.cos(r), dist * math.sin(r), h + 0.1 * dist)
        cam.rotation_euler = (Vector((0, 0, h)) - cam.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = f"{PREVIEW}/{i:02d}_{a}.png"
        bpy.ops.render.render(write_still=True)
