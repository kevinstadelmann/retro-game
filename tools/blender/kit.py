"""Emberhold model kit for Blender (run with Blender's Python module, bpy).

Builds a model from beveled parts, gives each part a procedural material (stone blocks,
planks, plaster, thatch, shingles, metal, cloth), packs every part into one UV atlas,
bakes colour, ambient occlusion and surface normals into textures, then exports a .gltf (JPEG textures)
with one textured surface (plus an optional glowing one) for Godot.

Coordinates: Blender is Z-up; the game's +Z (the front of a building) is Blender's -Y.
One Blender metre is one map tile.
"""
import math
import random

import bpy  # noqa: I001 (bpy first: it provides bmesh and mathutils)
import bmesh
import numpy as np
from mathutils import Euler, Matrix, Vector

rng = random.Random(7)
PARTS = []      # objects that get baked
GLOW = []       # emissive objects (not baked)
MARKS = []      # empties: smoke / light
MATS = {}


def reset(seed=7):
    global PARTS, GLOW, MARKS, MATS
    rng.seed(seed)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    import addon_utils
    addon_utils.enable("cycles", default_set=True)
    PARTS, GLOW, MARKS, MATS = [], [], [], {}


# ------------------------------------------------------------------ materials

def _nodes(name):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs[0], out.inputs[0])
    return m, nt, bsdf


def _coords(nt, axes):
    """Object-space vector remapped: axes is a pair of expressions over x, y, z such as
    ("x+y", "z"), giving a 2D pattern space (u, v) for brick and plank patterns."""
    tc = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(tc.outputs["Object"], sep.inputs[0])
    comb = nt.nodes.new("ShaderNodeCombineXYZ")

    def expr(e, slot):
        terms = e.split("+")
        src = None
        for t in terms:
            o = sep.outputs[{"x": 0, "y": 1, "z": 2}[t]]
            if src is None:
                src = o
            else:
                add = nt.nodes.new("ShaderNodeMath")
                add.operation = "ADD"
                nt.links.new(src, add.inputs[0])
                nt.links.new(o, add.inputs[1])
                src = add.outputs[0]
        nt.links.new(src, comb.inputs[slot])
    expr(axes[0], 0)
    expr(axes[1], 1)
    expr(axes[2] if len(axes) > 2 else "z", 2)
    return comb.outputs[0], tc


def _ramp(nt, fac, stops):
    r = nt.nodes.new("ShaderNodeValToRGB")
    els = r.color_ramp.elements
    while len(els) < len(stops):
        els.new(0.5)
    for e, (p, c) in zip(els, stops):
        e.position = p
        e.color = (*c, 1.0)
    nt.links.new(fac, r.inputs[0])
    return r.outputs[0]


def _mix(nt, a, b, fac, mode="MULTIPLY"):
    mx = nt.nodes.new("ShaderNodeMix")
    mx.data_type = "RGBA"
    mx.blend_type = mode
    if isinstance(fac, float):
        mx.inputs[0].default_value = fac
    else:
        nt.links.new(fac, mx.inputs[0])
    for slot, v in ((6, a), (7, b)):
        if isinstance(v, tuple):
            mx.inputs[slot].default_value = (*v, 1.0)
        else:
            nt.links.new(v, mx.inputs[slot])
    return mx.outputs[2]


def _noise(nt, vec, scale, detail=4.0, rough=0.55, distort=0.0):
    n = nt.nodes.new("ShaderNodeTexNoise")
    n.inputs["Scale"].default_value = scale
    n.inputs["Detail"].default_value = detail
    n.inputs["Roughness"].default_value = rough
    n.inputs["Distortion"].default_value = distort
    if vec is not None:
        nt.links.new(vec, n.inputs["Vector"])
    return n


def _scale_vec(nt, vec, s):
    m = nt.nodes.new("ShaderNodeVectorMath")
    m.operation = "MULTIPLY"
    nt.links.new(vec, m.inputs[0])
    m.inputs[1].default_value = s
    return m.outputs[0]


def _bump(nt, bsdf, height, strength, dist=0.02):
    b = nt.nodes.new("ShaderNodeBump")
    b.inputs["Strength"].default_value = strength
    b.inputs["Distance"].default_value = dist
    nt.links.new(height, b.inputs["Height"])
    nt.links.new(b.outputs[0], bsdf.inputs["Normal"])


def _ground_dirt(nt, col, tint=(0.22, 0.17, 0.12), height=0.35):
    """Darkens and browns the colour near the ground (world Z)."""
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(geo.outputs["Position"], sep.inputs[0])
    mr = nt.nodes.new("ShaderNodeMapRange")
    mr.inputs[1].default_value = 0.0
    mr.inputs[2].default_value = height
    mr.inputs[3].default_value = 0.75
    mr.inputs[4].default_value = 0.0
    nt.links.new(sep.outputs[2], mr.inputs[0])
    nz = _noise(nt, None, 9.0)
    mul = nt.nodes.new("ShaderNodeMath")
    mul.operation = "MULTIPLY"
    nt.links.new(mr.outputs[0], mul.inputs[0])
    nt.links.new(nz.outputs[0], mul.inputs[1])
    mul2 = nt.nodes.new("ShaderNodeMath")
    mul2.operation = "MULTIPLY"
    mul2.inputs[1].default_value = 1.6
    nt.links.new(mul.outputs[0], mul2.inputs[0])
    clamp = nt.nodes.new("ShaderNodeClamp")
    nt.links.new(mul2.outputs[0], clamp.inputs[0])
    return _mix(nt, col, tint, clamp.outputs[0], "MIX")


def hexc(h):
    h = h.lstrip("#")
    return tuple((int(h[i:i + 2], 16) / 255.0) ** 2.2 for i in (0, 2, 4))


def _shade(c, k):
    return tuple(min(1.0, x * k) for x in c)


def mat(name, kind, color, **kw):
    """Procedural material, cached by name. kind: plaster, stone, cobble, planks, beam, thatch,
    shingle, metal, cloth, plain, rock, glow."""
    if name in MATS:
        return MATS[name]
    c = hexc(color) if isinstance(color, str) else color
    m, nt, bsdf = _nodes(name)
    bsdf.inputs["Roughness"].default_value = kw.get("rough", 0.85)
    m["kind"] = kind
    axes = kw.get("axes", ("x+y", "z"))
    if kind == "plaster":
        vec, _ = _coords(nt, ("x", "y", "z"))
        n = _noise(nt, vec, 7.0, 6.0, 0.6)
        col = _ramp(nt, n.outputs[0], [(0.3, _shade(c, 0.82)), (0.7, _shade(c, 1.08))])
        stain = _noise(nt, vec, 2.0, 3.0)
        col = _mix(nt, col, _shade(c, 0.7), _ramp(nt, stain.outputs[0], [(0.55, (0, 0, 0)), (0.75, (0.5, 0.5, 0.5))]), "MIX")
        col = _ground_dirt(nt, col)
        _bump(nt, bsdf, n.outputs[0], 0.25)
    elif kind in ("stone", "cobble"):
        vec, _ = _coords(nt, axes)
        br = nt.nodes.new("ShaderNodeTexBrick")
        bw, bh = kw.get("brick", (0.34, 0.16))
        br.inputs["Brick Width"].default_value = bw
        br.inputs["Row Height"].default_value = bh
        br.inputs["Mortar Size"].default_value = kw.get("mortar", 0.018)
        br.inputs["Mortar Smooth"].default_value = 0.6
        br.inputs["Bias"].default_value = 0.0
        br.offset = 0.5
        br.squash = 1.0
        br.inputs["Color1"].default_value = (*_shade(c, 1.12), 1)
        br.inputs["Color2"].default_value = (*_shade(c, 0.78), 1)
        br.inputs["Mortar"].default_value = (*_shade(c, 0.35), 1)
        nt.links.new(vec, br.inputs["Vector"])
        n = _noise(nt, vec, 18.0, 6.0, 0.6)
        col = _mix(nt, br.outputs["Color"], _ramp(nt, n.outputs[0], [(0.3, (0.75, 0.75, 0.75)), (0.7, (1, 1, 1))]), 1.0)
        if kw.get("moss", True):
            mn = _noise(nt, vec, 3.0, 4.0)
            col = _mix(nt, col, hexc("#4a5a2a"), _ramp(nt, mn.outputs[0], [(0.6, (0, 0, 0)), (0.72, (0.6, 0.6, 0.6))]), "MIX")
        col = _ground_dirt(nt, col)
        h = nt.nodes.new("ShaderNodeMath")
        h.operation = "MULTIPLY_ADD"
        nt.links.new(br.outputs["Fac"], h.inputs[0])
        h.inputs[1].default_value = -1.0
        nt.links.new(n.outputs[0], h.inputs[2])
        _bump(nt, bsdf, h.outputs[0], 0.7)
    elif kind in ("planks", "beam"):
        # grain runs along u; planks are rows across v
        vec, _ = _coords(nt, axes)
        sv = _scale_vec(nt, vec, (1.0, 1.0, 1.0))
        wave = nt.nodes.new("ShaderNodeTexWave")
        wave.wave_type = "BANDS"
        wave.bands_direction = "Y"
        wave.inputs["Scale"].default_value = 9.0
        wave.inputs["Distortion"].default_value = 6.0
        wave.inputs["Detail"].default_value = 3.0
        nt.links.new(_scale_vec(nt, vec, (0.15, 1.0, 1.0)), wave.inputs["Vector"])
        grain = _ramp(nt, wave.outputs["Fac"], [(0.2, _shade(c, 0.78)), (0.8, _shade(c, 1.12))])
        n = _noise(nt, _scale_vec(nt, vec, (0.3, 3.0, 3.0)), 6.0, 5.0)
        col = _mix(nt, grain, _ramp(nt, n.outputs[0], [(0.35, (0.8, 0.8, 0.8)), (0.65, (1, 1, 1))]), 1.0)
        height = wave.outputs["Fac"]
        if kind == "planks":
            br = nt.nodes.new("ShaderNodeTexBrick")
            br.inputs["Brick Width"].default_value = kw.get("plank_len", 1.6)
            br.inputs["Row Height"].default_value = kw.get("plank_w", 0.11)
            br.inputs["Mortar Size"].default_value = 0.008
            br.inputs["Mortar Smooth"].default_value = 0.3
            br.offset = 0.37
            br.inputs["Color1"].default_value = (1.08, 1.08, 1.08, 1)
            br.inputs["Color2"].default_value = (0.82, 0.82, 0.82, 1)
            br.inputs["Mortar"].default_value = (0.25, 0.25, 0.25, 1)
            nt.links.new(sv, br.inputs["Vector"])
            col = _mix(nt, col, br.outputs["Color"], 1.0)
            h = nt.nodes.new("ShaderNodeMath")
            h.operation = "MULTIPLY_ADD"
            nt.links.new(br.outputs["Fac"], h.inputs[0])
            h.inputs[1].default_value = -1.5
            nt.links.new(wave.outputs["Fac"], h.inputs[2])
            height = h.outputs[0]
        col = _ground_dirt(nt, col)
        _bump(nt, bsdf, height, 0.45)
    elif kind == "thatch":
        vec, _ = _coords(nt, axes)
        n = _noise(nt, _scale_vec(nt, vec, (30.0, 2.0, 2.0)), 3.0, 8.0, 0.7)
        streak = _ramp(nt, n.outputs[0], [(0.25, _shade(c, 0.65)), (0.75, _shade(c, 1.2))])
        wave = nt.nodes.new("ShaderNodeTexWave")
        wave.bands_direction = kw.get("course_dir", "Z")
        wave.wave_profile = "SAW"
        wave.inputs["Scale"].default_value = 2 * math.pi / (20.0 * kw.get("course", 0.1))
        wave.inputs["Distortion"].default_value = 1.5
        nt.links.new(vec, wave.inputs["Vector"])
        rows = _ramp(nt, wave.outputs["Fac"], [(0.0, (0.62, 0.62, 0.62)), (0.85, (1, 1, 1))])
        col = _mix(nt, streak, rows, 1.0)
        mn = _noise(nt, vec, 2.5, 3.0)
        col = _mix(nt, col, hexc("#3c3f22"), _ramp(nt, mn.outputs[0], [(0.62, (0, 0, 0)), (0.78, (0.5, 0.5, 0.5))]), "MIX")
        h = nt.nodes.new("ShaderNodeMath")
        h.operation = "ADD"
        nt.links.new(n.outputs[0], h.inputs[0])
        nt.links.new(wave.outputs["Fac"], h.inputs[1])
        _bump(nt, bsdf, h.outputs[0], 0.9)
    elif kind == "shingle":
        vec, _ = _coords(nt, axes)
        br = nt.nodes.new("ShaderNodeTexBrick")
        br.inputs["Brick Width"].default_value = kw.get("tile", (0.2, 0.11))[0]
        br.inputs["Row Height"].default_value = kw.get("tile", (0.2, 0.11))[1]
        br.inputs["Mortar Size"].default_value = 0.012
        br.inputs["Mortar Smooth"].default_value = 0.8
        br.offset = 0.5
        br.inputs["Color1"].default_value = (*_shade(c, 1.15), 1)
        br.inputs["Color2"].default_value = (*_shade(c, 0.75), 1)
        br.inputs["Mortar"].default_value = (*_shade(c, 0.3), 1)
        nt.links.new(vec, br.inputs["Vector"])
        # each course darkens toward its lower edge (the overlap shadow)
        wave = nt.nodes.new("ShaderNodeTexWave")
        wave.bands_direction = "Y"
        wave.wave_profile = "SAW"
        wave.inputs["Scale"].default_value = 2 * math.pi / (20.0 * kw.get("tile", (0.2, 0.11))[1])
        wave.inputs["Distortion"].default_value = 0.0
        wave.inputs["Detail"].default_value = 0.0
        nt.links.new(_scale_vec(nt, vec, (0.0, 1.0, 0.0)), wave.inputs["Vector"])
        lap = _ramp(nt, wave.outputs["Fac"], [(0.0, (0.55, 0.55, 0.55)), (0.6, (1, 1, 1))])
        n = _noise(nt, vec, 14.0, 5.0)
        col = _mix(nt, br.outputs["Color"], lap, 1.0)
        col = _mix(nt, col, _ramp(nt, n.outputs[0], [(0.3, (0.8, 0.8, 0.8)), (0.7, (1.05, 1.05, 1.05))]), 1.0)
        mn = _noise(nt, vec, 2.2, 3.0)
        col = _mix(nt, col, hexc("#45502a"), _ramp(nt, mn.outputs[0], [(0.64, (0, 0, 0)), (0.8, (0.45, 0.45, 0.45))]), "MIX")
        h = nt.nodes.new("ShaderNodeMath")
        h.operation = "MULTIPLY_ADD"
        nt.links.new(br.outputs["Fac"], h.inputs[0])
        h.inputs[1].default_value = -0.6
        nt.links.new(wave.outputs["Fac"], h.inputs[2])
        _bump(nt, bsdf, h.outputs[0], 0.8)
    elif kind == "metal":
        vec, _ = _coords(nt, ("x", "y", "z"))
        n = _noise(nt, _scale_vec(nt, vec, (1.0, 1.0, 12.0)), 20.0, 4.0)
        col = _ramp(nt, n.outputs[0], [(0.3, _shade(c, 0.8)), (0.7, _shade(c, 1.15))])
        rust = _noise(nt, vec, 5.0, 5.0)
        col = _mix(nt, col, hexc("#5a3420"), _ramp(nt, rust.outputs[0], [(0.6, (0, 0, 0)), (0.75, (0.6, 0.6, 0.6))]), "MIX")
        # (no metallic: the colour bake would darken it; the game shades metal by roughness)
        bsdf.inputs["Roughness"].default_value = kw.get("rough", 0.28)
        _bump(nt, bsdf, n.outputs[0], 0.2)
    elif kind == "cloth":
        vec, _ = _coords(nt, ("x", "y", "z"))
        n = _noise(nt, vec, 5.0, 3.0)
        wv = nt.nodes.new("ShaderNodeTexWave")
        wv.inputs["Scale"].default_value = 60.0
        nt.links.new(vec, wv.inputs["Vector"])
        col = _ramp(nt, n.outputs[0], [(0.3, _shade(c, 0.75)), (0.7, _shade(c, 1.1))])
        col = _mix(nt, col, _ramp(nt, wv.outputs["Fac"], [(0.0, (0.9, 0.9, 0.9)), (1.0, (1, 1, 1))]), 1.0)
        _bump(nt, bsdf, n.outputs[0], 0.35)
    elif kind == "rock":
        vec, _ = _coords(nt, ("x", "y", "z"))
        n = _noise(nt, vec, 4.0, 8.0, 0.65)
        v = nt.nodes.new("ShaderNodeTexVoronoi")
        v.inputs["Scale"].default_value = 6.0
        nt.links.new(vec, v.inputs["Vector"])
        col = _ramp(nt, n.outputs[0], [(0.25, _shade(c, 0.6)), (0.75, _shade(c, 1.2))])
        col = _mix(nt, col, _ramp(nt, v.outputs["Distance"], [(0.0, (0.7, 0.7, 0.7)), (0.4, (1, 1, 1))]), 1.0)
        col = _ground_dirt(nt, col)
        _bump(nt, bsdf, n.outputs[0], 0.8)
    elif kind == "leaf":
        vec, _ = _coords(nt, ("x", "y", "z"))
        v = nt.nodes.new("ShaderNodeTexVoronoi")
        v.inputs["Scale"].default_value = kw.get("scale", 22.0)
        nt.links.new(vec, v.inputs["Vector"])
        n = _noise(nt, vec, 4.0, 4.0)
        col = _ramp(nt, v.outputs["Distance"], [(0.0, _shade(c, 1.25)), (0.5, _shade(c, 0.85)), (0.9, _shade(c, 0.55))])
        col = _mix(nt, col, _ramp(nt, n.outputs[0], [(0.3, (0.75, 0.75, 0.75)), (0.7, (1.1, 1.1, 1.0))]), 1.0)
        geo = nt.nodes.new("ShaderNodeNewGeometry")
        sep = nt.nodes.new("ShaderNodeSeparateXYZ")
        nt.links.new(geo.outputs["Normal"], sep.inputs[0])
        col = _mix(nt, col, _ramp(nt, sep.outputs[2], [(0.0, (0.7, 0.7, 0.7)), (1.0, (1.15, 1.12, 0.95))]), 1.0)
        inv = nt.nodes.new("ShaderNodeMath")
        inv.operation = "SUBTRACT"
        inv.inputs[0].default_value = 1.0
        nt.links.new(v.outputs["Distance"], inv.inputs[1])
        _bump(nt, bsdf, inv.outputs[0], 0.9)
    elif kind == "flesh":
        vec, _ = _coords(nt, ("x", "y", "z"))
        n = _noise(nt, vec, kw.get("scale", 9.0), 6.0, 0.6)
        col = _ramp(nt, n.outputs[0], [(0.3, _shade(c, 0.7)), (0.7, _shade(c, 1.15))])
        v = nt.nodes.new("ShaderNodeTexVoronoi")
        v.feature = "DISTANCE_TO_EDGE"
        v.inputs["Scale"].default_value = kw.get("scale", 9.0) * 0.8
        nt.links.new(vec, v.inputs["Vector"])
        veins = _ramp(nt, v.outputs["Distance"], [(0.0, kw.get("vein", (0.35, 0.5, 0.15))), (0.06, (1, 1, 1))])
        col = _mix(nt, col, veins, 0.7)
        bl = _noise(nt, vec, 3.0, 3.0)
        col = _mix(nt, col, _shade(c, 0.5), _ramp(nt, bl.outputs[0], [(0.55, (0, 0, 0)), (0.75, (0.6, 0.6, 0.6))]), "MIX")
        h = nt.nodes.new("ShaderNodeMath")
        h.operation = "ADD"
        nt.links.new(n.outputs[0], h.inputs[0])
        nt.links.new(v.outputs["Distance"], h.inputs[1])
        bsdf.inputs["Roughness"].default_value = 0.5
        _bump(nt, bsdf, h.outputs[0], 0.8)
    elif kind == "glow":
        bsdf.inputs["Base Color"].default_value = (*c, 1)
        bsdf.inputs["Emission Color"].default_value = (*c, 1)
        bsdf.inputs["Emission Strength"].default_value = kw.get("energy", 3.0)
        MATS[name] = m
        return m
    else:  # plain
        vec, _ = _coords(nt, ("x", "y", "z"))
        n = _noise(nt, vec, 10.0, 4.0)
        col = _ramp(nt, n.outputs[0], [(0.3, _shade(c, 0.88)), (0.7, _shade(c, 1.06))])
        _bump(nt, bsdf, n.outputs[0], 0.15)
    nt.links.new(col, bsdf.inputs["Base Color"])
    MATS[name] = m
    return m


# ------------------------------------------------------------------ geometry

def _obj(name, bm, material, loc, rot, bevel, seg, smooth_angle=35.0):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    ob.location = loc
    ob.rotation_euler = Euler([math.radians(a) for a in rot])
    me.materials.append(material)
    if bevel > 0:
        md = ob.modifiers.new("bevel", "BEVEL")
        md.width = bevel
        md.segments = seg
        md.limit_method = "ANGLE"
        md.angle_limit = math.radians(40)
    for p in me.polygons:
        p.use_smooth = True
    me.set_sharp_from_angle(angle=math.radians(smooth_angle))
    (GLOW if material.get("kind") == "glow" else PARTS).append(ob)
    return ob


def box(size, loc, material, rot=(0, 0, 0), bevel=0.02, seg=2, taper=None):
    if max(size) < 0.3:
        seg = 1
    if min(size) < 0.03:
        bevel = min(bevel, 0.004)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if taper:   # shrink the top face
        for v in bm.verts:
            if v.co.z > 0:
                v.co.x *= taper[0]
                v.co.y *= taper[1]
    return _obj("box", bm, material, loc, rot, bevel, seg)


def cyl(r1, r2, h, loc, material, rot=(0, 0, 0), seg=10, bevel=0.015, caps=True):
    """Cylinder or cone centred at loc: r1 is the top radius, r2 the bottom (like the game's)."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=caps, segments=seg, radius1=r2, radius2=r1, depth=h)
    return _obj("cyl", bm, material, loc, rot, bevel if max(r1, r2) > 0.06 else 0.0, 1, 50.0)


def sphere(r, loc, material, scale=(1, 1, 1), sub=2, rough=0.0):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=r)
    for v in bm.verts:
        v.co = Vector((v.co.x * scale[0], v.co.y * scale[1], v.co.z * scale[2]))
        if rough:
            v.co *= 1.0 + (rng.random() - 0.5) * rough
    return _obj("sph", bm, material, loc, (0, 0, 0), 0, 1, 80.0)


def stone(size, loc, material, rough=0.25, rot=(0, 0, 0)):
    """A rough field stone: a subdivided, jittered cube."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.subdivide_edges(bm, edges=bm.edges, cuts=1, use_grid_fill=True)
    for v in bm.verts:
        d = v.co.normalized() * 0.5
        v.co = v.co.lerp(d, 0.45)
        v.co *= 1.0 + (rng.random() - 0.5) * rough
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    return _obj("stone", bm, material, loc, rot, 0, 1, 40.0)


def gable_roof(w, d, h, loc, material, thick=0.06, overhang=0.0, rot=(0, 0, 0), sag=0.0):
    """Gable roof as two slabs with thickness. Ridge along X, width w (X), depth d (Y), height h.
    Subdivided so a sag can bow the slopes slightly (old, lived-in roofs)."""
    bm = bmesh.new()
    hw = d / 2.0
    for side in (-1, 1):
        cuts = 6
        verts = []
        for i in range(cuts + 1):
            t = i / cuts
            row = []
            for j in range(9):
                s = j / 8.0
                x = (s - 0.5) * w
                y = side * hw * (1 - t)
                z = h * t - math.sin(t * math.pi) * sag * (1 - abs(s - 0.5) * 0.6)
                row.append(bm.verts.new((x, y, z)))
            verts.append(row)
        for i in range(cuts):
            for j in range(8):
                f = [verts[i][j], verts[i][j + 1], verts[i + 1][j + 1], verts[i + 1][j]]
                bm.faces.new(f if side > 0 else f[::-1])
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ret = bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=thick)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return _obj("roof", bm, material, loc, rot, 0.0, 1, 30.0)


def gable_wall(w, h, loc, material, rot=(0, 0, 0), thick=0.05):
    """Triangular gable end, width w along X, apex height h, thickness along Y."""
    bm = bmesh.new()
    a = [bm.verts.new((-w / 2, -thick / 2, 0)), bm.verts.new((w / 2, -thick / 2, 0)), bm.verts.new((0, -thick / 2, h))]
    b = [bm.verts.new((-w / 2, thick / 2, 0)), bm.verts.new((w / 2, thick / 2, 0)), bm.verts.new((0, thick / 2, h))]
    bm.faces.new(a)
    bm.faces.new(b[::-1])
    for i in range(3):
        j = (i + 1) % 3
        bm.faces.new([a[j], a[i], b[i], b[j]])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return _obj("gable", bm, material, loc, rot, 0.01, 1)


def rig(ob, code, pivot_h, pivot_fwd=0.0):
    """Marks a part as a limb for the game's walk / attack rig: 1 left leg, 2 right leg,
    3 left arm, 4 right arm, swinging about a pivot at height pivot_h and forward offset
    pivot_fwd (game space: forward is Blender -Y). Stored in a second UV map."""
    ob["rig"] = (code * 4.0 + min(max(pivot_fwd + 1.0, 0.0), 3.9), pivot_h)
    return ob


def mark(kind, loc):
    e = bpy.data.objects.new(kind, None)
    bpy.context.collection.objects.link(e)
    e.location = loc
    MARKS.append(e)
    return e


# ------------------------------------------------------------------ bake + export

def _apply_modifiers(obs):
    dg = bpy.context.evaluated_depsgraph_get()
    for ob in obs:
        if not ob.modifiers:
            continue
        ev = ob.evaluated_get(dg)
        me = bpy.data.meshes.new_from_object(ev)
        ob.modifiers.clear()
        old = ob.data
        ob.data = me
        bpy.data.meshes.remove(old)


def _select(obs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in obs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]


def finish(name, out_dir, size=1024, ao_samples=20):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 1
    scene.render.bake.margin = 6
    bpy.context.view_layer.update()
    _apply_modifiers(PARTS + GLOW)

    for ob in PARTS:
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        mw = ob.matrix_world
        dead = [f for f in bm.faces
                if (mw.to_3x3() @ f.normal).normalized().z < -0.95 and (mw @ f.calc_center_median()).z < 0.015]
        if dead and len(dead) < len(bm.faces):
            bmesh.ops.delete(bm, geom=dead, context="FACES_ONLY")
            bm.to_mesh(ob.data)
        bm.free()

    # ground so the ambient occlusion darkens where walls meet the earth
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=12)
    gme = bpy.data.meshes.new("ground")
    bm.to_mesh(gme)
    ground = bpy.data.objects.new("ground", gme)
    bpy.context.collection.objects.link(ground)

    # one shared atlas for all baked parts
    _select(PARTS)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.004, area_weight=0.0, scale_to_bounds=False)
    bpy.ops.uv.pack_islands(margin=0.004, rotate=True)
    bpy.ops.object.mode_set(mode="OBJECT")

    imgs = {}
    for key, cs in (("col", "sRGB"), ("ao", "Non-Color"), ("nrm", "Non-Color"), ("rgh", "Non-Color")):
        im = bpy.data.images.new(f"{name}_{key}", size, size, alpha=False, float_buffer=(key == "nrm"))
        im.colorspace_settings.name = cs
        imgs[key] = im
    mats_used = {m for o in PARTS for m in o.data.materials}

    def target(im):
        for m in mats_used:
            nt = m.node_tree
            node = nt.nodes.get("bake_target") or nt.nodes.new("ShaderNodeTexImage")
            node.name = "bake_target"
            node.image = im
            nt.nodes.active = node

    _select(PARTS)
    target(imgs["col"])
    bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"}, use_clear=True)
    target(imgs["nrm"])
    bpy.ops.object.bake(type="NORMAL", normal_space="TANGENT", use_clear=True)
    target(imgs["ao"])
    scene.cycles.samples = ao_samples
    bpy.ops.object.bake(type="AO", use_clear=True)
    scene.cycles.samples = 1
    target(imgs["rgh"])
    bpy.ops.object.bake(type="ROUGHNESS", use_clear=True)

    # colour x occlusion into one albedo map
    col = np.empty(size * size * 4, dtype=np.float32)
    ao = np.empty(size * size * 4, dtype=np.float32)
    imgs["col"].pixels.foreach_get(col)
    imgs["ao"].pixels.foreach_get(ao)
    occ = 0.35 + 0.65 * ao
    col[0::4] *= occ[0::4]
    col[1::4] *= occ[0::4]
    col[2::4] *= occ[0::4]
    imgs["col"].pixels.foreach_set(col)
    for key in ("col", "nrm", "rgh"):
        im = imgs[key]
        im.filepath_raw = f"/tmp/{name}_{key}.png"
        im.file_format = "PNG"
        if key == "nrm":
            # store the normal map as 8 bit
            im.name = f"{name}_nrmf"
            im8 = bpy.data.images.new(f"{name}_nrm", size, size, alpha=False)
            im8.colorspace_settings.name = "Non-Color"
            px = np.empty(size * size * 4, dtype=np.float32)
            im.pixels.foreach_get(px)
            im8.pixels.foreach_set(px)
            imgs["nrm"] = im8
            im = im8
            im.filepath_raw = f"/tmp/{name}_{key}.png"
            im.file_format = "PNG"
        im.save()
        im.pack()

    # second UV map: the walk rig (glTF flips V, so store 1 - height)
    for o in PARTS + GLOW:
        if not o.data.uv_layers:
            o.data.uv_layers.new(name="UVMap")
        lay = o.data.uv_layers.new(name="rig")
        u, h = o.get("rig", (0.0, 0.0))
        for d in lay.data:
            d.uv = (u, 1.0 - h)
        o.data.uv_layers["UVMap"].active_render = True
        o.data.uv_layers.active = o.data.uv_layers["UVMap"]

    # swap the procedural materials for one textured material, then merge the parts
    final, nt, bsdf = _nodes(name + "_baked")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = imgs["col"]
    nt.links.new(tex.outputs[0], bsdf.inputs["Base Color"])
    ntex = nt.nodes.new("ShaderNodeTexImage")
    ntex.image = imgs["nrm"]
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(ntex.outputs[0], nmap.inputs["Color"])
    nt.links.new(nmap.outputs[0], bsdf.inputs["Normal"])
    rtex = nt.nodes.new("ShaderNodeTexImage")
    rtex.image = imgs["rgh"]
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(rtex.outputs[0], sep.inputs[0])
    nt.links.new(sep.outputs[1], bsdf.inputs["Roughness"])
    for o in PARTS:
        o.data.materials.clear()
        o.data.materials.append(final)
    bpy.data.objects.remove(ground)
    allobs = PARTS + GLOW
    _select(allobs)
    bpy.ops.object.join()
    merged = bpy.context.view_layer.objects.active
    merged.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    tris = sum(len(p.vertices) - 2 for p in merged.data.polygons)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=f"{out_dir}/{name}.gltf", export_format="GLTF_SEPARATE", use_selection=True,
                              export_apply=True, export_tangents=True, export_image_format="JPEG",
                              export_jpeg_quality=90, export_materials="EXPORT", export_extras=False)
    print(f"[kit] {name}: {tris} tris, {len(PARTS)} parts")
