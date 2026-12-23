"""Builds Emberhold's modeled buildings and Gloam into art/models/*.gltf.

    /path/to/python-with-bpy tools/blender/build.py [kind ...]
"""
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
import kit  # noqa: E402
from kit import box, cyl, sphere, stone, gable_roof, gable_wall, mark, mat, rng  # noqa: E402

OUT = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", "..", "art", "models"))


# ---------------------------------------------------------------- shared props

def M():
    """The common palette."""
    return {
        "stone": mat("stone", "stone", "#7a746a"),
        "fstone": mat("fstone", "rock", "#6c675f"),
        "plaster": mat("plaster", "plaster", "#b3a587"),
        "beam_x": mat("beam_x", "beam", "#4a3322", axes=("x", "y+z")),
        "beam_y": mat("beam_y", "beam", "#4a3322", axes=("y", "x+z")),
        "beam_z": mat("beam_z", "beam", "#4a3322", axes=("z", "x+y")),
        "door": mat("door", "planks", "#5a3c24", axes=("z", "x+y"), plank_w=0.06, plank_len=4.0),
        "iron": mat("iron", "metal", "#3c3a38"),
        "thatch": mat("thatch", "thatch", "#7a6442", axes=("x", "y", "z"), course=0.09),
        "glass": mat("glass", "glow", "#ffb860", energy=1.2),
        "log": mat("log", "beam", "#5e4028", axes=("y", "x+z")),
        "cut": mat("cut", "plain", "#a07a50"),
    }


def beam(a, b, t, m):
    """A square timber from a to b (points), thickness t."""
    from mathutils import Vector
    a, b = Vector(a), Vector(b)
    d = b - a
    mid = (a + b) / 2
    L = d.length
    ob = box((t, t, L), mid, m["beam_z"], bevel=0.008)
    ob.rotation_mode = "QUATERNION"
    ob.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(d.normalized())
    return ob


def barrel(x, y, s=1.0):
    m = mat("barrel", "planks", "#6a4a2c", axes=("z", "x+y"), plank_w=0.045, plank_len=4.0)
    cyl(0.1 * s, 0.1 * s, 0.26 * s, (x, y, 0.13 * s), m, seg=14)
    cyl(0.112 * s, 0.112 * s, 0.03 * s, (x, y, 0.05 * s), M()["iron"], seg=14)
    cyl(0.112 * s, 0.112 * s, 0.03 * s, (x, y, 0.21 * s), M()["iron"], seg=14)


def crate(x, y, s=0.2, rz=0.0):
    m = mat("crate", "planks", "#7a5a36", axes=("x+y", "z"), plank_w=0.05, plank_len=4.0)
    box((s, s, s), (x, y, s / 2), m, rot=(0, 0, rz), bevel=0.01)
    for dz in (-1, 1):
        box((s * 1.02, s * 1.02, 0.025), (x, y, s / 2 + dz * s * 0.42), M()["beam_x"], rot=(0, 0, rz), bevel=0.004)


def log_pile(x, y, n=3, rz=0.0):
    import math
    rows = [n, n - 1, n - 2]
    for r, cnt in enumerate(rows):
        for i in range(cnt):
            off = (i - (cnt - 1) / 2) * 0.09
            dx, dy = math.cos(math.radians(rz)) * off, math.sin(math.radians(rz)) * off
            cyl(0.045, 0.045, 0.42, (x + dx, y + dy, 0.045 + r * 0.078), M()["log"], rot=(90, 0, rz), seg=9)


def scatter_stones(cx, cy, rx, ry, n, z=0.0):
    import math
    for i in range(n):
        a = rng.random() * math.tau
        r = 0.7 + rng.random() * 0.35
        s = 0.05 + rng.random() * 0.06
        stone((s * 1.3, s, s * 0.7), (cx + math.cos(a) * rx * r, cy + math.sin(a) * ry * r, z + s * 0.2), M()["fstone"],
              rot=(0, 0, rng.random() * 360))


def window(x, y, z, w=0.16, h=0.15, face="-y", shutters=True):
    """A small window on a wall facing -y / +y / -x / +x."""
    m = M()
    rz = {"-y": 0, "+y": 180, "-x": -90, "+x": 90}[face]
    import math
    from mathutils import Matrix, Vector
    R = Matrix.Rotation(math.radians(rz), 3, "Z")

    def at(dx, dy, dz):
        return Vector((x, y, z)) + R @ Vector((dx, dy, dz))
    box((w, 0.02, h), at(0, 0.0, 0), m["glass"], rot=(0, 0, rz), bevel=0)
    box((w + 0.05, 0.035, 0.03), at(0, -0.01, -h / 2 - 0.01), m["beam_x"], rot=(0, 0, rz), bevel=0.005)
    box((w + 0.03, 0.03, 0.025), at(0, -0.01, h / 2 + 0.01), m["beam_x"], rot=(0, 0, rz), bevel=0.005)
    box((0.02, 0.03, h), at(0, -0.012, 0), m["beam_z"], rot=(0, 0, rz), bevel=0)
    box((w, 0.03, 0.018), at(0, -0.012, 0), m["beam_x"], rot=(0, 0, rz), bevel=0)
    if shutters:
        sh = mat("shutter", "planks", "#3e5a4a", axes=("z", "x+y"), plank_w=0.04, plank_len=4.0)
        for s in (-1, 1):
            box((w * 0.5, 0.018, h * 1.05), at(s * (w * 0.75 + 0.012), -0.012, 0), sh, rot=(0, 0, rz + s * 18), bevel=0.004)


def door(x, y, z0, w=0.3, h=0.46, face="-y"):
    m = M()
    rz = {"-y": 0, "+y": 180, "-x": -90, "+x": 90}[face]
    import math
    from mathutils import Matrix, Vector
    R = Matrix.Rotation(math.radians(rz), 3, "Z")

    def at(dx, dy, dz):
        return Vector((x, y, z0)) + R @ Vector((dx, dy, dz))
    box((w, 0.03, h), at(0, 0, h / 2), m["door"], rot=(0, 0, rz), bevel=0.006)
    for s in (-1, 1):
        box((0.045, 0.05, h + 0.04), at(s * (w / 2 + 0.02), -0.005, h / 2 + 0.01), m["beam_z"], rot=(0, 0, rz), bevel=0.006)
    box((w + 0.12, 0.055, 0.05), at(0, -0.006, h + 0.04), m["beam_x"], rot=(0, 0, rz), bevel=0.006)
    for dz in (0.1, h - 0.1):
        box((w * 0.8, 0.034, 0.025), at(-w * 0.08, -0.004, dz), m["iron"], rot=(0, 0, rz), bevel=0.003)
    sphere(0.015, at(w * 0.33, -0.025, h * 0.5), m["iron"], sub=1)
    box((w + 0.1, 0.12, 0.04), at(0, -0.06, 0.02), m["stone"], rot=(0, 0, rz), bevel=0.01)


# ---------------------------------------------------------------- buildings

def cottage():
    m = M()
    W, D, H = 1.36, 1.08, 0.66    # walls
    z0 = 0.2
    # fieldstone foundation
    box((W + 0.14, D + 0.14, z0), (0, 0, z0 / 2), mat("found", "stone", "#6e695f", brick=(0.16, 0.09), mortar=0.03), bevel=0.02)
    scatter_stones(0, 0, W * 0.62, D * 0.66, 14)
    # plastered walls in a timber frame
    box((W, D, H), (0, 0, z0 + H / 2), m["plaster"], bevel=0.01)
    t = 0.07
    zt = z0 + H
    for sx in (-1, 1):
        for sy in (-1, 1):
            beam((sx * W / 2, sy * D / 2, z0), (sx * W / 2, sy * D / 2, zt), t, m)
    for sy in (-1, 1):
        y = sy * (D / 2 + 0.005)
        beam((-W / 2, y, z0 + 0.03), (W / 2, y, z0 + 0.03), t * 0.9, m)
        beam((-W / 2, y, zt - 0.02), (W / 2, y, zt - 0.02), t * 0.9, m)
        beam((-W / 2 + 0.36, y, z0), (-W / 2 + 0.36, y, zt), t * 0.8, m)
        beam((W / 2 - 0.36, y, z0), (W / 2 - 0.36, y, zt), t * 0.8, m)
        beam((-W / 2, y, z0 + 0.05), (-W / 2 + 0.36, y, zt - 0.04), t * 0.6, m)
        beam((W / 2, y, z0 + 0.05), (W / 2 - 0.36, y, zt - 0.04), t * 0.6, m)
    for sx in (-1, 1):
        x = sx * (W / 2 + 0.005)
        beam((x, -D / 2, zt - 0.02), (x, D / 2, zt - 0.02), t * 0.9, m)
        beam((x, -D / 2, z0 + 0.03), (x, D / 2, z0 + 0.03), t * 0.9, m)
        beam((x, 0, z0), (x, 0, zt), t * 0.8, m)
    # gable ends and the thatched roof, ridge along X
    RH = 0.62
    for sx in (-1, 1):
        gable_wall(D, RH, (sx * W / 2, 0, zt), m["plaster"], rot=(0, 0, 90))
        beam((sx * (W / 2 + 0.01), -D / 2, zt), (sx * (W / 2 + 0.01), 0, zt + RH), t * 0.7, m)
        beam((sx * (W / 2 + 0.01), D / 2, zt), (sx * (W / 2 + 0.01), 0, zt + RH), t * 0.7, m)
        beam((sx * (W / 2 + 0.01), 0, zt), (sx * (W / 2 + 0.01), 0, zt + RH), t * 0.6, m)
    gable_roof(W + 0.34, D + 0.42, RH + 0.2, (0, 0, zt - 0.11), m["thatch"], thick=0.11, sag=0.035)
    cyl(0.07, 0.07, W + 0.36, (0, 0, zt + RH + 0.08), m["thatch"], rot=(0, 90, 0), seg=10)
    # front: door, windows, flower box, a bench
    door(-0.1, -D / 2 - 0.02, z0, 0.28, 0.46)
    window(0.38, -D / 2 - 0.016, z0 + 0.38)
    window(-0.47, -D / 2 - 0.016, z0 + 0.4, 0.13, 0.13)
    window(0.0, D / 2 + 0.016, z0 + 0.4, face="+y", shutters=False)
    window(W / 2 + 0.016, 0.22, z0 + 0.4, 0.13, 0.13, face="+x")
    fb = mat("flowerbox", "planks", "#6a4a2c", axes=("x", "z"), plank_w=0.04)
    box((0.24, 0.07, 0.06), (0.38, -D / 2 - 0.06, z0 + 0.27), fb, bevel=0.006)
    for i in range(5):
        sphere(0.028, (0.29 + i * 0.045, -D / 2 - 0.06, z0 + 0.315), mat("flower" + str(i % 2), "plain", ["#c84a3a", "#e0b040"][i % 2]), sub=1)
    leaf = mat("leaf", "plain", "#4a6a2e")
    for i in range(4):
        sphere(0.025, (0.3 + i * 0.055, -D / 2 - 0.075, z0 + 0.3), leaf, sub=1)
    box((0.34, 0.09, 0.03), (-0.45, -D / 2 - 0.12, 0.2), m["beam_x"], bevel=0.006)
    for s in (-1, 1):
        box((0.04, 0.07, 0.18), (-0.45 + s * 0.13, -D / 2 - 0.12, 0.09), m["beam_z"], bevel=0.004)
    # stone chimney with smoke
    ch = mat("chimney", "stone", "#6a655c", brick=(0.12, 0.07), mortar=0.025)
    box((0.22, 0.22, 1.55), (W / 2 - 0.25, D / 2 - 0.2, 0.78 + 0.2), ch, bevel=0.012, taper=(0.9, 0.9))
    box((0.26, 0.26, 0.05), (W / 2 - 0.25, D / 2 - 0.2, 1.76), m["stone"], bevel=0.01)
    mark("smoke", (W / 2 - 0.25, D / 2 - 0.2, 1.82))
    # yard clutter
    barrel(W / 2 + 0.2, -0.3)
    barrel(W / 2 + 0.22, -0.06, 0.9)
    crate(-W / 2 - 0.2, -0.36, 0.2, 12)
    crate(-W / 2 - 0.16, -0.36, 0.13, 40)
    log_pile(-W / 2 - 0.18, 0.2, 3, 90)
    box((0.04, 0.04, 0.4), (W / 2 + 0.2, 0.3, 0.2), m["beam_z"], rot=(0, 18, 0), bevel=0.004)   # leaning axe handle
    box((0.12, 0.01, 0.06), (W / 2 + 0.26, 0.3, 0.38), m["iron"], rot=(0, 18, 0), bevel=0.003)



def _ring(n, r, a0=0.0):
    import math
    for i in range(n):
        a = a0 + math.tau * i / n
        yield math.cos(a) * r, math.sin(a) * r, math.degrees(a)


def banner(x, y, z, w, h, rz, color="#2f56a8", trim=True):
    """A hanging cloth banner on a crossbar, facing -y after rotation rz."""
    import math
    cl = mat("banner_" + color, "cloth", color)
    gold = mat("gold", "metal", "#c9a868")
    from mathutils import Matrix, Vector
    R = Matrix.Rotation(math.radians(rz), 3, "Z")
    o = Vector((x, y, z))
    box((w, 0.018, h), o + R @ Vector((0, 0, -h / 2)), cl, rot=(0, 0, rz), bevel=0.004)
    # swallowtail cut: two tips
    for s in (-1, 1):
        box((w * 0.42, 0.016, 0.12), o + R @ Vector((s * w * 0.29, 0, -h - 0.05)), cl, rot=(0, 0, rz), bevel=0.003)
    if trim:
        box((w * 0.3, 0.024, w * 0.3), o + R @ Vector((0, -0.006, -h * 0.42)), gold, rot=(45, 0, rz), bevel=0.003)
    box((w + 0.08, 0.03, 0.03), o + R @ Vector((0, 0, 0.01)), M()["beam_x"], rot=(0, 0, rz), bevel=0.004)


def hearth():
    import math
    m = M()
    st = mat("hstone", "stone", "#8a8478", brick=(0.26, 0.13))
    st2 = mat("hstone2", "stone", "#6e695f", brick=(0.4, 0.2), axes=("x", "y"))
    iron = m["iron"]
    gold = mat("gold", "metal", "#c9a868")
    # stepped octagonal plinth with flagstones on top
    cyl(1.55, 1.62, 0.18, (0, 0, 0.09), st2, seg=8, bevel=0.03)
    cyl(1.38, 1.45, 0.16, (0, 0, 0.26), st2, seg=8, bevel=0.03)
    # the drum: a stout round stone keep for the flame
    cyl(1.0, 1.12, 1.15, (0, 0, 0.34 + 0.575), st, seg=16, bevel=0.02)
    cyl(1.12, 1.12, 0.12, (0, 0, 1.5), st2, seg=16, bevel=0.02)          # corbel ring
    flag = mat("flag", "stone", "#857f74", brick=(0.3, 0.3), axes=("x", "y"), moss=False)
    for x, y, a in _ring(16, 1.08):
        box((0.12, 0.16, 0.14), (x, y, 1.39), st2, rot=(0, 0, a), bevel=0.012)
    cyl(1.18, 1.18, 0.12, (0, 0, 1.62), flag, seg=16, bevel=0.02)
    for x, y, a in _ring(10, 1.08, 0.15):                                 # merlons
        box((0.2, 0.34, 0.26), (x, y, 1.81), st, rot=(0, 0, a + 90), bevel=0.02)
    # arched fire-mouths around the drum, glowing from within
    glowm = mat("emberglow", "glow", "#ff8a30", energy=2.2)
    for x, y, a in _ring(4, 1.06, math.radians(45)):
        box((0.26, 0.06, 0.34), (x, y, 0.7), glowm, rot=(0, 0, a + 90), bevel=0)
        box((0.36, 0.12, 0.06), (x * 1.02, y * 1.02, 0.9), st2, rot=(0, 0, a + 90), bevel=0.01)
        for s in (-1, 1):
            nx, ny = -math.sin(math.radians(a)), math.cos(math.radians(a))
            box((0.07, 0.12, 0.42), (x * 1.02 + nx * s * 0.17, y * 1.02 + ny * s * 0.17, 0.66), st2, rot=(0, 0, a + 90), bevel=0.01)
    # iron brazier bowl, coals and the flame
    cyl(0.62, 0.42, 0.32, (0, 0, 1.84), iron, seg=16, bevel=0.01)
    cyl(0.66, 0.66, 0.05, (0, 0, 2.0), iron, seg=16, bevel=0.005)
    for x, y, a in _ring(6, 0.5):
        box((0.06, 0.06, 0.4), (x, y, 1.75), iron, rot=(0, 0, a), bevel=0.005)
    coal = mat("coal", "rock", "#2a1c14")
    for x, y, a in _ring(9, 0.32):
        stone((0.14, 0.12, 0.08), (x, y, 2.02), coal, rot=(0, 0, a))
    fire = mat("fire", "glow", "#ff7a1a", energy=2.2)
    fire2 = mat("fire2", "glow", "#ffc04a", energy=2.6)
    import math as _m
    for i in range(7):
        a = _m.tau * i / 7
        r = 0.22 + (i % 2) * 0.08
        h = 0.45 + (i % 3) * 0.15
        cyl(0.0, 0.13, h, (_m.cos(a) * r, _m.sin(a) * r, 2.02 + h / 2), fire, rot=(_m.sin(a) * -14, _m.cos(a) * 14, 0), seg=6, bevel=0)
    cyl(0.0, 0.26, 0.85, (0, 0, 2.02 + 0.42), fire2, seg=7, bevel=0)
    mark("light", (0, 0, 3.4))
    # steps up to the drum, front
    for i in range(3):
        box((0.7, 0.22, 0.1), (0, -1.5 + i * 0.12, 0.05 + i * 0.1), st2, bevel=0.012)
    # four banner poles round the plinth
    for x, y, a in _ring(4, 1.5, math.radians(45)):
        cyl(0.04, 0.05, 2.5, (x, y, 1.25), m["beam_z"], seg=8)
        cyl(0.0, 0.06, 0.12, (x, y, 2.56), gold, seg=8, bevel=0)
        banner(x * 0.97, y * 0.97, 2.32, 0.42, 0.85, a + 90)
    # braziers of firewood stacked against the plinth
    log_pile(1.15, -1.0, 3, 45)
    log_pile(-1.2, -0.95, 3, -45)
    scatter_stones(0, 0, 1.75, 1.75, 16)


def barracks():
    import math
    m = M()
    st = mat("bstone", "stone", "#6f6a60", brick=(0.24, 0.12))
    quoin = mat("quoin", "stone", "#8a8478", brick=(0.3, 0.15), moss=False)
    roof = mat("blueroof", "shingle", "#34497a", axes=("x", "z"), tile=(0.14, 0.08))
    gold = mat("gold", "metal", "#c9a868")
    steel = mat("steel", "metal", "#a0a6ae")
    W, D = 1.56, 1.02
    box((W + 0.12, D + 0.12, 0.16), (0, 0.1, 0.08), mat("found", "stone", "#6e695f", brick=(0.16, 0.09), mortar=0.03))
    box((W, D, 0.62), (0, 0.1, 0.16 + 0.31), st, bevel=0.01)
    for sx in (-1, 1):                                                  # corner quoins
        for sy in (-1, 1):
            for k in range(4):
                big = (k % 2 == 0)
                box((0.14 if big else 0.1, 0.1 if big else 0.14, 0.13), (sx * (W / 2 - 0.03), 0.1 + sy * (D / 2 - 0.03), 0.24 + k * 0.145), quoin, bevel=0.012)
    # jettied timber upper floor
    z1 = 0.78
    box((W + 0.1, D + 0.1, 0.06), (0, 0.1, z1 + 0.03), m["beam_x"], bevel=0.008)
    box((W + 0.06, D + 0.06, 0.42), (0, 0.1, z1 + 0.27), m["plaster"], bevel=0.008)
    t = 0.06
    for sy in (-1, 1):
        y = 0.1 + sy * (D / 2 + 0.035)
        for x in (-W / 2, -W / 6, W / 6, W / 2):
            beam((x, y, z1 + 0.06), (x, y, z1 + 0.48), t, m)
        beam((-W / 2, y, z1 + 0.47), (W / 2, y, z1 + 0.47), t, m)
        for x0 in (-W / 2, W / 6):
            beam((x0, y, z1 + 0.08), (x0 + W / 3, y, z1 + 0.46), t * 0.7, m)
    for sx in (-1, 1):
        x = sx * (W / 2 + 0.035)
        for y in (0.1 - D / 2, 0.1, 0.1 + D / 2):
            beam((x, y, z1 + 0.06), (x, y, z1 + 0.48), t, m)
        beam((x, 0.1 - D / 2, z1 + 0.47), (x, 0.1 + D / 2, z1 + 0.47), t, m)
    # blue shingled roof, gold trim, dormer and bell turret
    zt = z1 + 0.5
    RH = 0.62
    for sx in (-1, 1):
        gable_wall(D + 0.06, RH, (sx * (W / 2 + 0.02), 0.1, zt), m["plaster"], rot=(0, 0, 90))
        beam((sx * (W / 2 + 0.04), 0.1, zt), (sx * (W / 2 + 0.04), 0.1, zt + RH - 0.05), t, m)
    gable_roof(W + 0.3, D + 0.38, RH + 0.12, (0, 0.1, zt - 0.06), roof, thick=0.06, sag=0.015)
    for sy in (-1, 1):
        box((W + 0.32, 0.05, 0.04), (0, 0.1 + sy * (D + 0.36) / 2, zt - 0.06), gold, bevel=0.005)
    box((0.08, 0.08, W + 0.34), (0, 0.1, zt + RH + 0.08), m["beam_z"], rot=(0, 90, 0), bevel=0.01)
    tx = -0.4
    box((0.32, 0.32, 0.42), (tx, 0.1, zt + RH + 0.1), m["plaster"], bevel=0.01)
    for sx in (-1, 1):
        for sy in (-1, 1):
            box((0.05, 0.05, 0.44), (tx + sx * 0.16, 0.1 + sy * 0.16, zt + RH + 0.1), m["beam_z"], bevel=0.005)
    box((0.14, 0.04, 0.16), (tx, 0.1 - 0.165, zt + RH + 0.14), mat("belldark", "plain", "#1a1410"), bevel=0)
    cyl(0.05, 0.035, 0.08, (tx, 0.1 - 0.15, zt + RH + 0.12), gold, seg=10, bevel=0)
    cyl(0.0, 0.28, 0.32, (tx, 0.1, zt + RH + 0.47), roof, seg=4, rot=(0, 0, 45), bevel=0.0)
    cyl(0.012, 0.012, 0.5, (tx, 0.1, zt + RH + 0.85), m["beam_z"], seg=6, bevel=0)
    box((0.3, 0.012, 0.18), (tx + 0.16, 0.1, zt + RH + 1.0), mat("banner_#2f56a8", "cloth", "#2f56a8"), bevel=0.003)
    # gate front: double door, banners, lamps
    door(-0.18, 0.1 - D / 2 - 0.02, 0.16, 0.26, 0.48)
    door(0.08, 0.1 - D / 2 - 0.02, 0.16, 0.26, 0.48)
    box((0.62, 0.06, 0.06), (-0.05, 0.1 - D / 2 - 0.04, 0.72), gold, bevel=0.006)
    for x in (-0.6, 0.55):
        banner(x, 0.1 - D / 2 - 0.03, 0.7, 0.22, 0.4, 0)
        window(x, 0.1 - D / 2 - 0.07, z1 + 0.27, 0.15, 0.14)
    window(0.1, 0.1 + D / 2 + 0.07, z1 + 0.27, 0.15, 0.14, face="+y")
    for sy in (-0.2, 0.2):                                             # shields along the side
        cyl(0.09, 0.09, 0.025, (W / 2 + 0.015, 0.1 + sy * 1.4, 0.5), mat("banner_#2f56a8", "cloth", "#2f56a8"), rot=(0, 90, 0), seg=12)
        cyl(0.03, 0.03, 0.03, (W / 2 + 0.03, 0.1 + sy * 1.4, 0.5), gold, rot=(0, 90, 0), seg=8, bevel=0)
    # training yard in front: fence, weapon rack, dummy, archery butt
    yz = -0.88
    for k in range(9):
        x = -0.9 + k * 0.225
        if abs(x + 0.05) < 0.2:
            continue
        cyl(0.025, 0.03, 0.3, (x, yz, 0.15), m["log"], seg=6, bevel=0)
    for z in (0.12, 0.25):
        for x0, x1 in ((-0.92, -0.25), (0.15, 0.92)):
            beam((x0, yz, z), (x1, yz, z), 0.03, m)
    for s in (-1, 1):
        beam((-0.75 + s * 0.2, -0.62, 0), (-0.75 + s * 0.2, -0.62, 0.42), 0.04, m)
    beam((-0.98, -0.62, 0.38), (-0.52, -0.62, 0.38), 0.035, m)
    for i in range(4):
        x = -0.88 + i * 0.1
        box((0.018, 0.012, 0.5), (x, -0.6, 0.27), steel, rot=(6, 0, 0), bevel=0)
        box((0.07, 0.018, 0.018), (x, -0.6, 0.12), gold, bevel=0)
    # dummy
    cyl(0.025, 0.025, 0.62, (0.7, -0.62, 0.31), m["log"], seg=6, bevel=0)
    box((0.32, 0.035, 0.035), (0.7, -0.62, 0.48), m["beam_x"], bevel=0)
    hay = mat("hay", "thatch", "#9a8448", axes=("z", "x", "y"), course=0.05)
    cyl(0.09, 0.1, 0.24, (0.7, -0.62, 0.46), hay, seg=10)
    sphere(0.07, (0.7, -0.62, 0.66), hay, sub=1)
    # archery butt
    cyl(0.15, 0.15, 0.08, (0.32, -0.6, 0.2), hay, rot=(78, 0, 0), seg=14)
    cyl(0.1, 0.1, 0.085, (0.32, -0.602, 0.2), mat("ring_red", "cloth", "#a8302a"), rot=(78, 0, 0), seg=14, bevel=0)
    cyl(0.04, 0.04, 0.09, (0.32, -0.604, 0.2), gold, rot=(78, 0, 0), seg=10, bevel=0)
    barrel(W / 2 + 0.14, 0.35)
    crate(W / 2 + 0.16, 0.05, 0.18, 20)


def tower():
    import math
    m = M()
    st = mat("tstone", "stone", "#8a8478", brick=(0.2, 0.1))
    st3 = mat("tstone3", "stone", "#6e695f", brick=(0.3, 0.14))
    roof = mat("blueroof", "shingle", "#34497a", axes=("x", "z"), tile=(0.12, 0.07))
    gold = mat("gold", "metal", "#c9a868")
    cyl(0.5, 0.56, 0.3, (0, 0, 0.15), st3, seg=14)
    cyl(0.36, 0.46, 1.55, (0, 0, 0.3 + 0.775), st, seg=14)
    cyl(0.4, 0.4, 0.07, (0, 0, 0.95), st3, seg=14)
    for a in (0, 120, 240):    # arrow slits
        r = math.radians(a - 90)
        box((0.06, 0.05, 0.2), (math.cos(r) * 0.41, math.sin(r) * 0.41, 1.2), mat("slit", "plain", "#14100c"), rot=(0, 0, a), bevel=0)
    door(0, -0.47, 0.3, 0.18, 0.3)
    # corbels and the timber hoarding
    for x, y, a in _ring(12, 0.4):
        box((0.07, 0.12, 0.1), (x, y, 1.8), st3, rot=(0, 0, a), bevel=0.008)
    cyl(0.6, 0.6, 0.06, (0, 0, 1.88), m["door"], seg=12, bevel=0.008)
    for x, y, a in _ring(12, 0.57):
        box((0.04, 0.04, 0.36), (x, y, 2.08), m["beam_z"], bevel=0.004)
    for z in (1.98, 2.18):
        cyl(0.58, 0.58, 0.035, (0, 0, z), m["beam_x"], seg=12, bevel=0, caps=False)
    planks = mat("hoard", "planks", "#5a4028", axes=("x+y", "z"), plank_w=0.05)
    cyl(0.575, 0.575, 0.16, (0, 0, 2.0), planks, seg=12, bevel=0, caps=False)
    for x, y, a in _ring(8, 0.5):
        cyl(0.02, 0.02, 0.5, (x, y, 2.4), m["beam_z"], seg=5, bevel=0)
    cyl(0.0, 0.78, 0.8, (0, 0, 2.6 + 0.4), roof, seg=12, bevel=0)
    cyl(0.78, 0.78, 0.04, (0, 0, 2.6), gold, seg=12, bevel=0)
    cyl(0.012, 0.012, 0.55, (0, 0, 3.6), m["beam_z"], seg=5, bevel=0)
    box((0.3, 0.012, 0.18), (0.15, 0, 3.75), mat("banner_#2f56a8", "cloth", "#2f56a8"), bevel=0.003)
    box((0.08, 0.08, 0.11), (0.42, -0.25, 2.32), mat("lampglass", "glow", "#ffcf80", energy=2.5), bevel=0)
    mark("light", (0.3, -0.2, 2.4))
    scatter_stones(0, 0, 0.6, 0.6, 7)


def woodcut():
    import math
    m = M()
    wall = mat("shedwall", "planks", "#6a5034", axes=("z", "x+y"), plank_w=0.07, plank_len=4.0)
    roof = mat("woodroof", "shingle", "#6a4c30", axes=("x", "z"), tile=(0.1, 0.06))
    W, D = 0.62, 0.48
    box((W + 0.08, D + 0.08, 0.08), (-0.08, 0.06, 0.04), mat("found", "stone", "#6e695f", brick=(0.16, 0.09), mortar=0.03))
    box((W, D, 0.42), (-0.08, 0.06, 0.08 + 0.21), wall, bevel=0.006)
    for sx in (-1, 1):
        for sy in (-1, 1):
            beam((-0.08 + sx * W / 2, 0.06 + sy * D / 2, 0.08), (-0.08 + sx * W / 2, 0.06 + sy * D / 2, 0.52), 0.05, m)
    for sx in (-1, 1):
        gable_wall(D, 0.28, (-0.08 + sx * W / 2, 0.06, 0.5), wall, rot=(0, 0, 90))
    gable_roof(W + 0.2, D + 0.24, 0.34, (-0.08, 0.06, 0.46), roof, thick=0.04, sag=0.01)
    door(-0.18, 0.06 - D / 2 - 0.015, 0.08, 0.17, 0.3)
    window(0.08, 0.06 - D / 2 - 0.012, 0.32, 0.1, 0.09)
    # sawhorse with a log, a log pile, the chopping block and its axe
    for s in (-1, 1):
        for t in (-1, 1):
            beam((0.3 + s * 0.09, -0.34 + t * 0.06, 0), (0.3 + s * 0.09, -0.34 - t * 0.02, 0.2), 0.02, m)
    cyl(0.04, 0.04, 0.34, (0.3, -0.34, 0.22), m["log"], rot=(0, 90, 0), seg=8, bevel=0)
    log_pile(-0.48, 0.0, 3, 90)
    log_pile(0.35, 0.28, 2, 0)
    cyl(0.08, 0.09, 0.13, (0.1, -0.42, 0.065), m["log"], seg=10, bevel=0)
    cyl(0.078, 0.078, 0.01, (0.1, -0.42, 0.135), m["cut"], seg=10, bevel=0)
    beam((0.1, -0.42, 0.13), (0.18, -0.4, 0.33), 0.016, m)
    box((0.07, 0.012, 0.05), (0.13, -0.41, 0.17), m["iron"], rot=(0, -20, 0), bevel=0)
    for i in range(5):
        a = i * 1.3
        box((0.06, 0.025, 0.025), (0.05 + math.cos(a) * 0.12, -0.3 + math.sin(a) * 0.08, 0.012), m["cut"], rot=(0, 0, i * 47), bevel=0)


def fisher():
    import math
    m = M()
    deckm = mat("deck", "planks", "#7a5a38", axes=("y", "x"), plank_w=0.06)
    wall = mat("hutwall", "planks", "#6a5034", axes=("z", "x+y"), plank_w=0.06, plank_len=4.0)
    for sx in (-1, 1):
        for sy in (-1, 1):
            cyl(0.03, 0.035, 0.3, (sx * 0.4, sy * 0.33, 0.15), m["log"], seg=6, bevel=0)
    box((0.92, 0.78, 0.04), (0, 0, 0.3), deckm, bevel=0.005)
    box((0.56, 0.46, 0.4), (-0.12, 0.08, 0.32 + 0.2), wall, bevel=0.006)
    for sx in (-1, 1):
        gable_wall(0.46, 0.24, (-0.12 + sx * 0.28, 0.08, 0.72), wall, rot=(0, 0, 90))
    gable_roof(0.74, 0.66, 0.3, (-0.12, 0.08, 0.68), m["thatch"], thick=0.06, sag=0.012)
    door(-0.2, 0.08 - 0.245, 0.32, 0.15, 0.27)
    window(0.04, 0.08 - 0.242, 0.55, 0.1, 0.09)
    # drying net between two poles
    for y in (-0.3, 0.3):
        cyl(0.018, 0.018, 0.62, (0.38, y, 0.62), m["log"], seg=6, bevel=0)
    beam((0.38, -0.3, 0.92), (0.38, 0.3, 0.92), 0.02, m)
    net = mat("net", "cloth", "#8a8070")
    box((0.012, 0.56, 0.36), (0.38, 0, 0.72), net, bevel=0)
    # fish on a rack
    beam((0.15, -0.36, 0.62), (0.35, -0.36, 0.62), 0.016, m)
    for k in range(3):
        sphere(0.025, (0.19 + k * 0.07, -0.36, 0.56), mat("fish", "metal", "#9aa8b0"), scale=(0.6, 0.6, 2.2), sub=1)
    # a rowing boat pulled up beside it
    boat = mat("boat", "planks", "#5a3e26", axes=("x", "z"), plank_w=0.04)
    import bmesh
    from kit import _obj
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=12, v_segments=6, radius=0.5)
    for v in bm.verts:
        v.co.x *= 0.5
        v.co.y *= 0.18
        v.co.z = min(v.co.z, 0.0) * 0.16
    _obj("boat", bm, boat, (0.0, -0.58, 0.08), (0, 0, 8), 0, 1, 50)
    beam((-0.2, -0.6, 0.06), (0.22, -0.55, 0.1), 0.015, m)
    cyl(0.07, 0.055, 0.08, (0.2, -0.1, 0.36), mat("basket", "thatch", "#8a6a3a", axes=("z", "x", "y"), course=0.02), seg=10, bevel=0)


def quarry():
    import math
    m = M()
    rockm = mat("qrock", "rock", "#7a766e")
    cutm = mat("cutstone", "stone", "#9a948a", brick=(0.5, 0.5), moss=False)
    for (x, y, z, sx, sy, sz) in ((-0.2, 0.25, 0.18, 0.62, 0.34, 0.42), (0.25, 0.3, 0.12, 0.4, 0.3, 0.3), (-0.42, 0.0, 0.08, 0.3, 0.3, 0.2), (0.05, 0.36, 0.35, 0.36, 0.24, 0.24)):
        stone((sx, sy, sz), (x, y, z), rockm, rough=0.35, rot=(0, 0, rng.random() * 40))
    for i, (x, y, z, r) in enumerate(((0.25, -0.15, 0.07, 10), (0.4, -0.05, 0.07, -8), (0.33, -0.1, 0.21, 22))):
        box((0.14, 0.14, 0.14), (x, y, z), cutm, rot=(0, 0, r), bevel=0.01)
    # tripod hoist with a hanging block
    for a in (0, 120, 240):
        r = math.radians(a)
        beam((-0.1 + math.cos(r) * 0.2, -0.2 + math.sin(r) * 0.2, 0), (-0.1, -0.2, 0.6), 0.025, m)
    box((0.004, 0.004, 0.3), (-0.1, -0.2, 0.43), mat("rope", "plain", "#c8bca0"), bevel=0)
    box((0.1, 0.1, 0.09), (-0.1, -0.2, 0.25), cutm, bevel=0.008)
    # a cart and a pick
    cartm = mat("cart", "planks", "#6a5034", axes=("x", "z"), plank_w=0.05)
    box((0.26, 0.18, 0.1), (-0.32, -0.36, 0.12), cartm, rot=(0, 0, 15), bevel=0.006)
    for s in (-1, 1):
        cyl(0.06, 0.06, 0.02, (-0.32 + s * 0.02, -0.36 + s * 0.1, 0.06), m["door"], rot=(90, 0, 15), seg=10, bevel=0)
    stone((0.1, 0.08, 0.05), (-0.32, -0.36, 0.19), rockm)
    beam((0.05, -0.38, 0.01), (0.22, -0.32, 0.06), 0.016, m)
    box((0.016, 0.1, 0.016), (0.22, -0.32, 0.06), m["iron"], rot=(0, 0, 20), bevel=0)
    scatter_stones(0, 0, 0.45, 0.45, 9)


def manawell():
    import math
    st = mat("mstone", "stone", "#6e695f", brick=(0.22, 0.11))
    mono = mat("monolith", "rock", "#5a5862")
    rune = mat("rune", "glow", "#8a62e8", energy=1.6)
    mana = mat("manapool", "glow", "#5a3cb8", energy=1.2)
    cyl(0.78, 0.86, 0.32, (0, 0, 0.16), st, seg=16)
    cyl(0.7, 0.7, 0.05, (0, 0, 0.34), mat("mcap", "stone", "#8a8478", brick=(0.2, 0.2), axes=("x", "y")), seg=16, caps=False)
    cyl(0.66, 0.66, 0.02, (0, 0, 0.335), mana, seg=16, bevel=0)
    for x, y, a in _ring(16, 0.74):
        box((0.12, 0.16, 0.08), (x, y, 0.36), st, rot=(0, 0, a), bevel=0.01)
    for x, y, a in _ring(4, 0.98, math.radians(45)):
        box((0.18, 0.18, 1.1), (x, y, 0.55), mono, rot=(math.copysign(5, y), -math.copysign(5, x), a), bevel=0.02, taper=(0.7, 0.7))
        box((0.04, 0.2, 0.36), (x * 0.92, y * 0.92, 0.6), rune, rot=(0, 0, a), bevel=0)
    sphere(0.1, (0, 0, 0.75), mat("manaorb", "glow", "#b89cff", energy=2.0), sub=2)
    mark("light", (0, 0, 1.6))
    scatter_stones(0, 0, 1.0, 1.0, 10)


def lantern():
    m = M()
    for x, y, a in _ring(5, 0.12):
        stone((0.1, 0.09, 0.07), (x - 0.1, y, 0.03), m["fstone"], rot=(0, 0, a))
    cyl(0.035, 0.045, 1.3, (-0.1, 0, 0.65), m["beam_z"], seg=8, bevel=0)
    beam((-0.1, 0, 1.27), (0.18, 0, 1.27), 0.04, m)
    beam((-0.1, 0, 1.1), (0.02, 0, 1.25), 0.025, m)
    box((0.003, 0.003, 0.06), (0.15, 0, 1.22), m["iron"], bevel=0)
    box((0.12, 0.12, 0.16), (0.15, 0, 1.1), mat("lampglass", "glow", "#ffcf80", energy=2.5), bevel=0)
    for z in (1.01, 1.19):
        box((0.14, 0.14, 0.02), (0.15, 0, z), m["iron"], bevel=0.003)
    cyl(0.0, 0.1, 0.06, (0.15, 0, 1.23), m["iron"], seg=4, rot=(0, 0, 45), bevel=0)
    mark("light", (0.15, 0, 1.1))


def lorehall():
    import math
    m = M()
    st = mat("bstone", "stone", "#6f6a60", brick=(0.24, 0.12))
    st2 = mat("tstone", "stone", "#8a8478", brick=(0.2, 0.1))
    slate = mat("slate", "shingle", "#40454e", axes=("x", "z"), tile=(0.12, 0.07))
    dome = mat("dome", "shingle", "#34497a", axes=("x+y", "z"), tile=(0.08, 0.06))
    gold = mat("gold", "metal", "#c9a868")
    glow = mat("winglow", "glow", "#ffb24a", energy=1.6)
    W, D, H = 1.34, 0.94, 0.8
    cx = -0.18
    box((W + 0.12, D + 0.12, 0.16), (cx, 0.1, 0.08), st, bevel=0.012)
    box((W, D, H), (cx, 0.1, 0.16 + H / 2), m["plaster"], bevel=0.01)
    for x in (-W / 2, -W / 6, W / 6, W / 2):
        for sy in (-1, 1):
            beam((cx + x, 0.1 + sy * (D / 2 + 0.01), 0.16), (cx + x, 0.1 + sy * (D / 2 + 0.01), 0.16 + H), 0.06, m)
    for sy in (-1, 1):
        beam((cx - W / 2, 0.1 + sy * (D / 2 + 0.01), 0.16 + H - 0.02), (cx + W / 2, 0.1 + sy * (D / 2 + 0.01), 0.16 + H - 0.02), 0.06, m)
    zt = 0.16 + H
    for sx in (-1, 1):
        gable_wall(D, 0.82, (cx + sx * W / 2, 0.1, zt), m["plaster"], rot=(0, 0, 90))
    gable_roof(W + 0.26, D + 0.3, 0.92, (cx, 0.1, zt - 0.06), slate, thick=0.05, sag=0.01)
    box((W + 0.28, 0.04, 0.04), (cx, 0.1 - (D + 0.3) / 2, zt - 0.06), gold, bevel=0.004)
    # tall arched windows full of lamplight
    for x in (-0.48, 0.0):
        box((0.14, 0.02, 0.36), (cx + x + 0.24 - 0.24, 0.1 - D / 2 - 0.012, 0.6), glow, bevel=0)
        cyl(0.07, 0.07, 0.02, (cx + x, 0.1 - D / 2 - 0.012, 0.78), glow, rot=(90, 0, 0), seg=10, bevel=0)
        box((0.2, 0.04, 0.03), (cx + x, 0.1 - D / 2 - 0.02, 0.41), st2, bevel=0.004)
    door(cx + 0.36, 0.1 - D / 2 - 0.02, 0.16, 0.22, 0.42)
    # domed star tower with a brass telescope
    tx, ty = 0.62, 0.28
    cyl(0.3, 0.34, 1.5, (tx, ty, 0.75), st2, seg=14)
    cyl(0.36, 0.36, 0.08, (tx, ty, 1.52), st, seg=14)
    from kit import _obj
    import bmesh
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=14, v_segments=8, radius=0.33)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < -0.01], context="VERTS")
    _obj("dome", bm, dome, (tx, ty, 1.56), (0, 0, 0), 0, 1, 60)
    cyl(0.03, 0.05, 0.45, (tx + 0.12, ty - 0.1, 1.95), gold, rot=(-40, 30, 0), seg=8, bevel=0)
    box((0.1, 0.02, 0.18), (tx, ty - 0.33, 1.1), glow, bevel=0)
    mark("light", (cx, 0.1 - D / 2 - 0.3, 0.6))
    # reading yard: lectern with a book, scroll crates and a banner
    cyl(0.025, 0.04, 0.36, (-0.78, -0.62, 0.18), m["beam_z"], seg=6, bevel=0)
    box((0.18, 0.14, 0.02), (-0.78, -0.62, 0.38), m["beam_x"], rot=(20, 0, 0), bevel=0)
    box((0.16, 0.12, 0.012), (-0.78, -0.625, 0.395), mat("page", "plain", "#e8dcc0"), rot=(20, 0, 0), bevel=0)
    crate(0.1, -0.66, 0.18, 10)
    for k in range(4):
        cyl(0.018, 0.018, 0.16, (0.05 + k * 0.035, -0.66, 0.2), mat("page", "plain", "#e8dcc0"), rot=(0, 90, 0), seg=6, bevel=0)
    cyl(0.014, 0.014, 0.95, (-0.95, -0.3, 0.47), m["beam_z"], seg=6, bevel=0)
    banner(-0.95, -0.3, 0.9, 0.2, 0.34, 90)


def sanctum():
    import math
    st = mat("tstone", "stone", "#8a8478", brick=(0.2, 0.1))
    st3 = mat("tstone3", "stone", "#6e695f", brick=(0.3, 0.14))
    violet = mat("violetroof", "shingle", "#4a3a7a", axes=("x+y", "z"), tile=(0.1, 0.07))
    gold = mat("gold", "metal", "#c9a868")
    win = mat("manawin", "glow", "#7e58d8", energy=1.6)
    m = M()
    cyl(0.84, 0.9, 0.18, (0, 0, 0.09), st3, seg=8, bevel=0.02)
    cyl(0.66, 0.72, 0.7, (0, 0, 0.18 + 0.35), st, seg=8, bevel=0.015)
    for x, y, a in _ring(8, 0.72, math.radians(22.5)):            # buttresses
        box((0.1, 0.16, 0.6), (x, y, 0.45), st3, rot=(0, 0, a), bevel=0.012, taper=(0.6, 1.0))
    cyl(0.74, 0.74, 0.05, (0, 0, 0.9), gold, seg=8, bevel=0)
    cyl(0.0, 0.78, 0.62, (0, 0, 0.92 + 0.31), violet, seg=8, bevel=0)
    cyl(0.2, 0.25, 0.8, (0, 0, 1.3 + 0.4), st, seg=8)
    cyl(0.27, 0.27, 0.03, (0, 0, 1.9), gold, seg=8, bevel=0)
    cyl(0.0, 0.28, 0.5, (0, 0, 2.17), violet, seg=8, bevel=0)
    sphere(0.09, (0, 0, 2.55), mat("crystal", "glow", "#8a62e8", energy=2.0), scale=(0.7, 0.7, 1.5), sub=1)
    door(0, -0.67, 0.18, 0.26, 0.4)
    for a in (-50, 50, 180):
        r = math.radians(a - 90)
        box((0.08, 0.02, 0.2), (math.cos(r) * 0.69, math.sin(r) * 0.69, 0.6), win, rot=(0, 0, a), bevel=0)
    box((0.06, 0.02, 0.14), (0, -0.23, 1.62), win, bevel=0)
    mark("light", (0, -0.3, 2.3))
    # standing rune stones
    for x, y, a in _ring(3, 0.98, 0.5):
        box((0.1, 0.06, 0.36), (x, y, 0.18), st3, rot=(0, 3, a + 90), bevel=0.012, taper=(0.8, 0.8))
        box((0.04, 0.02, 0.12), (x * 0.97, y * 0.97, 0.22), win, rot=(0, 0, a + 90), bevel=0)


def palisade_post():
    stake = mat("stake", "beam", "#5a4028", axes=("z", "x+y"))
    box((0.62, 0.62, 0.06), (0, 0, 0.03), mat("berm", "rock", "#4f3c28"), bevel=0.02)
    cyl(0.11, 0.12, 1.1, (0, 0, 0.55), stake, seg=7, bevel=0)
    cyl(0.0, 0.11, 0.24, (0, 0, 1.22), stake, seg=7, bevel=0)
    box((0.26, 0.26, 0.06), (0, 0, 0.75), M()["iron"], bevel=0.005)


def palisade_arm():
    m = M()
    for k, x in enumerate((0.21, 0.42)):
        stake = mat("stake" + str(k % 2), "beam", ["#5a4028", "#4c3520"][k % 2], axes=("z", "x+y"))
        h = 0.95 + rng.random() * 0.16
        cyl(0.1, 0.11, h, (x, 0, h / 2), stake, seg=7, bevel=0, rot=(0, rng.random() * 6 - 3, 0))
        cyl(0.0, 0.1, 0.22, (x, 0, h + 0.11), stake, seg=7, bevel=0)
    for z in (0.32, 0.76):
        beam((0.0, -0.12, z), (0.5, -0.12, z), 0.06, m)
    box((0.5, 0.56, 0.06), (0.25, 0, 0.03), mat("berm", "rock", "#4f3c28"), bevel=0.02)


def stonewall_post():
    st = mat("wstone", "stone", "#8a8478", brick=(0.3, 0.16))
    st3 = mat("wstone3", "stone", "#6e695f", brick=(0.3, 0.3), axes=("x", "y"))
    box((0.62, 0.62, 1.15), (0, 0, 0.575), st, bevel=0.025)
    box((0.7, 0.7, 0.1), (0, 0, 1.2), st3, bevel=0.015)
    box((0.72, 0.72, 0.12), (0, 0, 0.06), st3, bevel=0.015)


def stonewall_arm():
    st = mat("wstone", "stone", "#8a8478", brick=(0.3, 0.16))
    st3 = mat("wstone3", "stone", "#6e695f", brick=(0.3, 0.3), axes=("x", "y"))
    box((0.5, 0.46, 0.95), (0.25, 0, 0.475), st, bevel=0.015)
    box((0.5, 0.5, 0.06), (0.25, 0, 0.98), st3, bevel=0.01)
    box((0.2, 0.46, 0.2), (0.36, 0, 1.11), st, bevel=0.015)


def nest():
    import math
    sludge = mat("sludge", "rock", "#3a2a34")
    sludge2 = mat("sludge2", "rock", "#4a3040")
    bone = mat("bone", "beam", "#cfc6a8", axes=("z", "x+y"))
    glow = mat("nestglow", "glow", "#5ac82a", energy=1.8)
    sphere(1.0, (0, 0, 0.0), sludge, scale=(1.25, 1.1, 0.45), sub=3, rough=0.12)
    for i in range(7):
        a = math.tau * i / 7 + rng.random() * 0.4
        r = 0.8 + rng.random() * 0.3
        sphere(0.34 + rng.random() * 0.2, (math.cos(a) * r, math.sin(a) * r, 0.0), sludge2 if i % 2 else sludge, scale=(1, 1, 0.6), sub=2, rough=0.2)
    sphere(0.34, (0, 0, 0.42), glow, scale=(1, 1, 0.35), sub=2)
    for i in range(11):
        a = math.tau * i / 11 + rng.random() * 0.3
        r = 0.95 + rng.random() * 0.3
        h = 0.55 + rng.random() * 0.55
        cyl(0.0, 0.07, h, (math.cos(a) * r, math.sin(a) * r, h * 0.42), bone, rot=(-math.sin(a) * 26, math.cos(a) * 26, 0), seg=6, bevel=0)
    for i in range(5):
        a = rng.random() * math.tau
        sphere(0.08 + rng.random() * 0.06, (math.cos(a) * 0.62, math.sin(a) * 0.56, 0.34), glow, sub=1)
    mark("light", (0, 0, 0.8))


KINDS = {"cottage": cottage, "hearth": hearth, "barracks": barracks, "tower": tower, "woodcut": woodcut,
         "fisher": fisher, "quarry": quarry, "manawell": manawell, "lantern": lantern, "lorehall": lorehall,
         "sanctum": sanctum, "palisade_post": palisade_post, "palisade_arm": palisade_arm,
         "stonewall_post": stonewall_post, "stonewall_arm": stonewall_arm, "nest": nest}
SIZES = {"woodcut": 512, "fisher": 512, "quarry": 512, "lantern": 256, "palisade_post": 256, "palisade_arm": 256,
         "stonewall_post": 256, "stonewall_arm": 256, "tower": 512}



# ---------------------------------------------------------------- Gloam
# Built in game space (x right, y up, z forward), leaned forward, then mapped to Blender.

class Body:
    def __init__(self, sc, lean):
        import math
        self.sc, self.lean = sc, lean
        self.c, self.s = math.cos(lean), math.sin(lean)

    def p(self, x, y, z):
        """Game-space point (unleaned body space) -> Blender location."""
        y2 = y * self.c - z * self.s
        z2 = y * self.s + z * self.c
        return (x * self.sc, -z2 * self.sc, y2 * self.sc)

    def h(self, x, y, z):
        """Game-space (height, forward) of a body point after the lean, for rig pivots."""
        y2 = y * self.c - z * self.s
        z2 = y * self.s + z * self.c
        return y2 * self.sc, z2 * self.sc

    def rot(self, rx=0.0, ry=0.0, rz=0.0):
        import math
        return (rx + math.degrees(self.lean), ry, rz)


def _limb(b, a, c, r1, r2, m, code=0, piv=None, seg=7):
    """A tapered limb segment between body points a and c (game space)."""
    from mathutils import Vector
    pa, pc = Vector(b.p(*a)), Vector(c and b.p(*c))
    d = pc - pa
    ob = cyl(r2 * b.sc, r1 * b.sc, d.length, (pa + pc) / 2, m, seg=seg, bevel=0)
    ob.rotation_mode = "QUATERNION"
    ob.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(d.normalized())
    ob.data.polygons.foreach_set("use_smooth", [True] * len(ob.data.polygons))
    if code:
        hy, hz = b.h(*piv)
        kit.rig(ob, code, hy, hz)
    return ob


def husk_body(sc=1.0, lean=0.28, skin="#59604c", dark="#2e3129", brute=False):
    import math
    b = Body(sc, lean)
    flesh = mat("flesh_" + skin, "flesh", skin)
    darkm = mat("flesh_" + dark, "flesh", dark, scale=14.0)
    rags = mat("rags", "cloth", "#3a3226")
    bone = mat("bone", "beam", "#cfc6a8", axes=("z", "x+y"))
    eye = mat("eye", "glow", "#9aff3a", energy=2.5)
    sub = 1
    # torso: gaunt chest, hunched shoulders, spine ridge
    sphere(0.24 * sc, b.p(0, 0.82, 0), flesh, scale=(1.0, 0.65, 1.45), sub=2, rough=0.1).rotation_euler = [math.radians(a) for a in b.rot()]
    sphere(0.26 * sc, b.p(0, 1.06, -0.04), darkm, scale=(1.25, 0.8, 0.6), sub=sub, rough=0.12).rotation_euler = [math.radians(a) for a in b.rot()]
    sphere(0.12 * sc, b.p(0, 0.56, 0), darkm, scale=(1.4, 1.0, 0.8), sub=sub).rotation_euler = [math.radians(a) for a in b.rot()]
    ribs = mat("ribs", "beam", "#8e866e", axes=("x", "y+z"))
    for k in range(3):   # ribs
        box((0.26 * sc, 0.016 * sc, 0.02 * sc), b.p(0, 0.76 + k * 0.08, 0.14), ribs, rot=b.rot(), bevel=0)
    for k in range(4):   # spine knobs
        sphere(0.04 * sc, b.p(0, 0.7 + k * 0.12, -0.16), bone, sub=1)
    # head: low-slung, long jaw, glowing eyes
    sphere(0.16 * sc, b.p(0, 1.2, 0.17), flesh, scale=(0.95, 1.1, 1.0), sub=2, rough=0.12)
    sphere(0.11 * sc, b.p(0, 1.1, 0.26), darkm, scale=(1.0, 1.1, 0.7), sub=1)
    for x in (-0.065, 0.065):
        sphere(0.035 * sc, b.p(x, 1.23, 0.31), eye, sub=1)
    for x in (-0.04, 0.0, 0.04):   # teeth
        cyl(0.0, 0.012 * sc, 0.05 * sc, b.p(x, 1.06, 0.33), bone, rot=b.rot(180, 0, 0), seg=4, bevel=0)
    # legs: thigh, shin, foot (pivot at the hip)
    for code, x in ((1, -0.12), (2, 0.12)):
        piv = (0, 0.5, 0)
        _limb(b, (x, 0.52, 0), (x * 1.1, 0.26, 0.05), 0.075, 0.06, flesh, code, piv)
        _limb(b, (x * 1.1, 0.27, 0.05), (x * 1.1, 0.03, -0.02), 0.055, 0.04, darkm, code, piv)
        box((0.09 * sc, 0.16 * sc, 0.05 * sc), b.p(x * 1.1, 0.02, 0.04), darkm, rot=b.rot(-math.degrees(lean)), bevel=0.01 * sc)
        kit.rig(PARTS_LAST(), code, *b.h(*piv))
    # arms: long, hanging forward, clawed (pivot at the shoulder)
    for code, x in ((3, -0.29), (4, 0.29)):
        piv = (0, 1.08, 0.04)
        sphere(0.085 * sc, b.p(x * 0.93, 1.08, 0.04), darkm, sub=1)
        kit.rig(PARTS_LAST(), code, *b.h(*piv))
        _limb(b, (x * 0.95, 1.08, 0.04), (x * 1.02, 0.8, 0.1), 0.06, 0.05, flesh, code, piv)
        _limb(b, (x * 1.02, 0.81, 0.1), (x * 1.0, 0.52, 0.2), 0.048, 0.04, flesh, code, piv)
        for k in (-1, 0, 1):
            _limb(b, (x * 1.0 + k * 0.025, 0.53, 0.2), (x * 1.0 + k * 0.035, 0.4, 0.27), 0.016, 0.004, bone, code, piv, seg=4)
    # rags hanging from the hips
    for k, x in enumerate((-0.13, 0.0, 0.13)):
        box((0.12 * sc, 0.03 * sc, (0.26 + k % 2 * 0.06) * sc), b.p(x, 0.46, 0.1), rags, rot=b.rot(-6), bevel=0)
    if brute:
        for k in range(3):
            cyl(0.0, 0.06 * sc, 0.35 * sc, b.p((k - 1) * 0.16, 1.24, -0.12), bone, rot=b.rot(-30), seg=5, bevel=0)
        plate = mat("plate", "rock", "#8a8270")
        for x in (-0.28, 0.28):   # shoulder plates of bone
            sphere(0.14 * sc, b.p(x, 1.15, -0.02), plate, scale=(1.0, 1.1, 0.45), sub=1, rough=0.2).rotation_euler = [math.radians(a) for a in b.rot(0, x * 70, 0)]
    return b


def PARTS_LAST():
    return kit.PARTS[-1]


def husk():
    husk_body(0.55, 0.28)


def skitter():
    husk_body(0.55 * 0.62, 0.9, skin="#6a5a48", dark="#3a2e26")


def brute():
    husk_body(0.55 * 2.1, 0.15, skin="#4e5446", dark="#2a2c24", brute=True)


def thornback():
    import math
    b = husk_body(0.55 * 1.15, 0.38, skin="#5a5040", dark="#30291f")
    bone = mat("bone", "beam", "#cfc6a8", axes=("z", "x+y"))
    for k in range(5):
        cyl(0.0, 0.07 * b.sc, (0.34 - k * 0.03) * b.sc, b.p(0, 1.15 - k * 0.15, -0.18), bone, rot=b.rot(-40), seg=5, bevel=0)
    plate = mat("plate", "rock", "#8a8270")
    for x in (-0.3, 0.3):
        sphere(0.17 * b.sc, b.p(x, 1.17, 0), plate, scale=(1.0, 1.15, 0.5), sub=1, rough=0.2).rotation_euler = [math.radians(a) for a in b.rot(0, x * 52, 0)]


def behemoth():
    import math
    b = husk_body(0.55 * 3.4, 0.12, skin="#4a4a40", dark="#262620", brute=True)
    bone = mat("bone", "beam", "#cfc6a8", axes=("z", "x+y"))
    core = mat("core", "glow", "#c6ff6a", energy=5.0)
    sphere(0.1 * b.sc, b.p(0, 0.85, 0.16), core, sub=1)
    for k in range(6):
        a = -1.2 + k * 0.48
        cyl(0.0, 0.04 * b.sc, (0.3 if k in (0, 5) else 0.2) * b.sc, b.p(math.sin(a) * 0.17, 1.38, 0.12 + math.cos(a) * 0.06), bone,
            rot=b.rot(-17, a * 28, 0), seg=5, bevel=0)


def bloater():
    import math
    b = Body(0.55, 0.0)
    skin = mat("flesh_bloat", "flesh", "#5f6a4a", scale=6.0)
    dark = mat("flesh_#2e3129", "flesh", "#2e3129", scale=14.0)
    boil = mat("boil", "glow", "#8ae83a", energy=1.6)
    for code, x in ((1, -0.18), (2, 0.18)):
        _limb(b, (x, 0.36, 0), (x, 0.02, 0), 0.1, 0.08, dark, code, (0, 0.34, 0))
    sphere(0.55 * b.sc, b.p(0, 0.8, 0.04), skin, scale=(1.05, 1.0, 0.95), sub=2, rough=0.08)
    sphere(0.42 * b.sc, b.p(0, 0.66, 0.2), skin, scale=(1.0, 0.8, 0.8), sub=2, rough=0.06)
    sphere(0.17 * b.sc, b.p(0, 1.38, 0.22), dark, sub=2, rough=0.1)
    for x in (-0.07, 0.07):
        sphere(0.04 * b.sc, b.p(x, 1.4, 0.37), mat("eye", "glow", "#9aff3a", energy=2.5), sub=1)
    for k in range(10):
        a = k * 2.4
        hgt = 0.45 + math.fmod(k * 0.37, 0.75)
        sphere((0.06 + math.fmod(k * 0.13, 0.06)) * b.sc, b.p(math.sin(a) * 0.52, hgt, math.cos(a) * 0.5), boil, sub=1)
    for code, x in ((3, -0.52), (4, 0.52)):
        _limb(b, (x, 1.1, 0.12), (x * 1.05, 0.72, 0.18), 0.05, 0.04, dark, code, (0, 1.1, 0.12))


GLOAM = {"husk": husk, "skitter": skitter, "brute": brute, "thornback": thornback, "behemoth": behemoth, "bloater": bloater}
KINDS.update(GLOAM)
SIZES.update({"husk": 256, "skitter": 256, "brute": 512, "thornback": 512, "behemoth": 1024, "bloater": 512})



# ---------------------------------------------------------------- troops
# Same proportions as the old code-built soldiers (raw units, scaled by 0.6 and the kind's size).

def _rg(ob, b, code, piv_y, piv_z=0.0):
    kit.rig(ob, code, *b.h(0, piv_y, piv_z))
    return ob


def _sph(b, r, at, m, scale=(1, 1, 1), sub=2, rough=0.0, rot=(0, 0, 0)):
    import math
    # game (x, y, z) scale -> Blender (x, z, y)
    ob = sphere(r * b.sc, b.p(*at), m, scale=(scale[0], scale[2], scale[1]), sub=sub, rough=rough)
    ob.rotation_euler = [math.radians(a) for a in rot]
    return ob


def _box(b, size, at, m, rot=(0, 0, 0), bevel=0.02):
    # game size (x, y, z) -> Blender (x, z, y); game rotation (rx, ry, rz) -> Blender (rx, -rz, ry)
    return box((size[0] * b.sc, size[2] * b.sc, size[1] * b.sc), b.p(*at), m, rot=(rot[0], -rot[2], rot[1]), bevel=bevel * b.sc)


def _cyl(b, top, bot, h, at, m, rot=(0, 0, 0), seg=10):
    return cyl(top * b.sc, bot * b.sc, h * b.sc, b.p(*at), m, rot=(rot[0], -rot[2], rot[1]), seg=seg, bevel=0)


def troop(kind):
    import math
    variant = kind[7:] if kind.startswith("warden_") else ""   # Warden design studies: warden_a/b/c
    kind = "warden" if variant else kind
    s = {"paladin": 1.28, "warden": 1.42}.get(kind, 1.0)
    b = Body(0.6 * s, 0.0)
    team = mat("team", "cloth", "#2f56a8")
    team_d = mat("teamd", "cloth", "#1f3a78")
    steel = mat("steel", "metal", "#a0a6ae")
    dsteel = mat("dsteel", "metal", "#5c6168")
    gold = mat("gold", "metal", "#c9a868")
    skin = mat("skin", "plain", "#c99a78")
    leather = mat("leather", "cloth", "#5a4a30")
    legm = mat("legcloth", "cloth", "#3a3028")
    bootm = mat("boot", "cloth", "#2a201a")
    armor = steel
    if kind == "paladin":
        armor = mat("palarmor", "metal", "#b4b0a2")
    elif kind == "warden":
        armor = mat("wardarmor", "metal", "#b8873a")
        team = mat("wardteam", "cloth", "#8e2a22")
        team_d = mat("wardteamd", "cloth", "#5e1a16")
        if variant == "b":     # blackened steel, ember-red cloth
            armor = mat("wardarmor_b", "metal", "#3e3a38")
            team = mat("wardteam_b", "cloth", "#a8301e")
            team_d = mat("wardteamd_b", "cloth", "#4a1610")
        elif variant == "c":   # burnished bronze and gold, deep crimson cloak
            armor = mat("wardarmor_c", "metal", "#9a6a34")
            team = mat("wardteam_c", "cloth", "#6e1a22")
            team_d = mat("wardteamd_c", "cloth", "#3e0e14")
    robe = mat("robe", "cloth", "#4a3a7a")
    if kind == "cleric":
        robe = mat("clrobe", "cloth", "#d8cfb8")
    # legs and boots (pivot at the hip)
    for code, x in ((1, -0.13), (2, 0.13)):
        _rg(_cyl(b, 0.1, 0.085, 0.46, (x, 0.3, 0), legm), b, code, 0.52)
        _rg(_sph(b, 0.11, (x, 0.07, 0.04), bootm, scale=(0.9, 0.7, 1.35), sub=1), b, code, 0.52)
        if kind in ("swordsman", "paladin", "warden"):
            _rg(_sph(b, 0.085, (x, 0.34, 0.06), armor, scale=(1, 1.1, 0.8), sub=1), b, code, 0.52)   # knee guard
    if kind in ("mage", "cleric"):
        _cyl(b, 0.24, 0.42, 1.0, (0, 0.5, 0), robe, seg=12)
        _cyl(b, 0.3, 0.3, 0.06, (0, 0.95, 0), gold, seg=12)
        _sph(b, 0.27, (0, 1.1, 0), robe, scale=(1.0, 0.85, 0.7), sub=2)
        if kind == "cleric":
            _box(b, (0.16, 0.95, 0.03), (0, 0.6, 0.27), team, rot=(-12, 0, 0), bevel=0.005)
            _cyl(b, 0.09, 0.09, 0.03, (0, 1.08, 0.2), gold, rot=(90, 0, 0), seg=12)
    else:
        torso = armor if kind != "archer" else leather
        _sph(b, 0.29, (0, 0.82, 0), torso, scale=(1.0, 1.15, 0.7), sub=2)
        _cyl(b, 0.26, 0.28, 0.1, (0, 0.52, 0), mat("belt", "cloth", "#2a1e14"), seg=12)
        _box(b, (0.12, 0.1, 0.04), (0, 0.52, 0.2), gold, bevel=0.01)
        _box(b, (0.36, 0.46, 0.03), (0, 0.72, 0.205), team, rot=(-4, 0, 0), bevel=0.005)  # tabard
        _box(b, (0.1, 0.1, 0.035), (0, 0.82, 0.22), gold, rot=(0, 0, 45), bevel=0.005)
    cape = team_d if kind not in ("archer", "mage", "cleric") else mat("cape_" + kind, "cloth", {"archer": "#3e5230", "mage": "#3a2a62", "cleric": "#a89f88"}[kind])
    _box(b, (0.5, 0.85, 0.04), (0, 0.66, -0.22), cape, rot=(-12, 0, 0), bevel=0.01)
    # shoulders and arms (pivot at the shoulder)
    for code, x in ((3, -0.33), (4, 0.33)):
        if kind in ("swordsman", "paladin", "warden"):
            _sph(b, 0.17, (x, 1.02, 0), dsteel if kind == "swordsman" else armor, scale=(1.1, 0.8, 1.1), sub=2)
            if kind != "swordsman":
                _sph(b, 0.07, (x * 1.05, 1.13, 0), gold, sub=1)
        sleeve = skin if kind == "archer" else (robe if kind in ("mage", "cleric") else armor)
        _rg(_cyl(b, 0.075, 0.065, 0.5, (x, 0.76, 0.02), sleeve), b, code, 1.0)
        if kind == "archer":
            _rg(_cyl(b, 0.08, 0.08, 0.16, (x, 0.62, 0.03), leather), b, code, 1.0)   # bracer
        _rg(_sph(b, 0.07, (x, 0.5, 0.04), skin if kind not in ("mage",) else robe, sub=1), b, code, 1.0)
    # head and neck
    _cyl(b, 0.06, 0.07, 0.12, (0, 1.13, 0), skin)
    _sph(b, 0.19, (0, 1.3, 0), skin, scale=(1, 1.05, 1), sub=2)
    for x in (-0.06, 0.06):
        _sph(b, 0.022, (x, 1.33, 0.17), mat("eyes", "plain", "#1a1410"), sub=1)
    _sph(b, 0.04, (0, 1.29, 0.19), skin, sub=1)   # nose
    if kind == "swordsman":
        _sph(b, 0.215, (0, 1.36, 0), steel, scale=(1, 0.85, 1))
        _box(b, (0.36, 0.05, 0.05), (0, 1.3, 0.17), dsteel, bevel=0.01)
        _cyl(b, 0.23, 0.23, 0.04, (0, 1.29, 0), steel, seg=14)   # brim
        for ob in (_box(b, (0.05, 0.62, 0.44), (-0.43, 0.78, 0.12), team, bevel=0.015),
                   _box(b, (0.06, 0.64, 0.07), (-0.44, 0.78, 0.12), gold, bevel=0.01),
                   _box(b, (0.06, 0.07, 0.46), (-0.44, 0.86, 0.12), gold, bevel=0.01)):
            _rg(ob, b, 3, 1.0)
        # sword tilted forward from the right hand
        tilt = 55
        from mathutils import Vector
        c, sn = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
        base = Vector((0.36, 0.55, 0.15))

        def along(d):
            return tuple(base + Vector((0, c * d, sn * d)))
        for ob in (_box(b, (0.06, 0.7, 0.02), along(0.45), steel, rot=(tilt, 0, 0), bevel=0.005),
                   _box(b, (0.24, 0.05, 0.05), along(0.1), gold, rot=(tilt, 0, 0), bevel=0.008),
                   _box(b, (0.05, 0.15, 0.05), along(0.0), leather, rot=(tilt, 0, 0), bevel=0.008)):
            _rg(ob, b, 4, 1.0)
    elif kind == "paladin":
        _sph(b, 0.225, (0, 1.36, 0), armor, scale=(1, 0.95, 1))
        _box(b, (0.3, 0.04, 0.05), (0, 1.33, 0.2), dsteel, bevel=0.008)
        _box(b, (0.05, 0.22, 0.32), (0, 1.6, -0.02), mat("plume", "cloth", "#a8302a"), bevel=0.02)
        # tower shield on the left arm, war hammer in the right hand: both move with their arm
        _rg(_box(b, (0.07, 0.85, 0.55), (-0.44, 0.72, 0.14), team, bevel=0.02), b, 3, 1.0)
        _rg(_cyl(b, 0.12, 0.12, 0.04, (-0.49, 0.78, 0.14), gold, rot=(0, 0, 90), seg=12), b, 3, 1.0)
        for z in (0.42, -0.14):
            _rg(_box(b, (0.08, 0.87, 0.04), (-0.44, 0.72, z), gold, bevel=0.008), b, 3, 1.0)
        # the hammer leans forward from the hand (like the sword), so the head comes down on the foe
        tilt = 50
        from mathutils import Vector
        c, sn = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
        hb = Vector((0.38, 0.5, 0.12))

        def h_along(d):
            return tuple(hb + Vector((0, c * d, sn * d)))
        _rg(_cyl(b, 0.03, 0.03, 0.95, h_along(0.3), leather, rot=(tilt, 0, 0), seg=6), b, 4, 1.0)
        _rg(_box(b, (0.28, 0.16, 0.16), h_along(0.74), gold, rot=(tilt, 0, 0), bevel=0.02), b, 4, 1.0)
    elif kind == "warden" and variant:
        _warden_variant(b, variant, armor, team, team_d, gold, leather, dsteel, skin)
    elif kind == "warden":
        _sph(b, 0.215, (0, 1.4, -0.06), armor, scale=(1, 0.85, 0.95))
        _box(b, (0.05, 0.14, 0.05), (0, 1.3, 0.18), armor, bevel=0.01)
        for k in range(5):
            a = -0.9 + k * 0.45
            _cyl(b, 0.0, 0.045, 0.2, (math.sin(a) * 0.2, 1.58, math.cos(a) * 0.2 - 0.02), gold, seg=4)
        ember = mat("ember", "glow", "#ff8a30", energy=2.4)
        _sph(b, 0.05, (0, 1.47, 0.15), ember, sub=1)
        tilt = 40
        from mathutils import Vector
        c, sn = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
        base = Vector((0.38, 0.6, 0.18))

        def along(d):
            return tuple(base + Vector((0, c * d, sn * d)))
        for ob in (_box(b, (0.09, 1.0, 0.03), along(0.62), ember, rot=(tilt, 0, 0), bevel=0.0),
                   _box(b, (0.34, 0.06, 0.06), along(0.1), gold, rot=(tilt, 0, 0), bevel=0.01),
                   _box(b, (0.06, 0.22, 0.06), along(-0.04), leather, rot=(tilt, 0, 0), bevel=0.01)):
            _rg(ob, b, 4, 1.0)
    elif kind == "archer":
        _sph(b, 0.23, (0, 1.38, -0.03), mat("hood", "cloth", "#3e5230"), scale=(1, 0.95, 1.15))
        bark = mat("bowwood", "beam", "#5a3a20", axes=("z", "x+y"))
        for k in range(3):
            ob = _box(b, (0.045, 0.42, 0.045), (-0.34, 0.9 + (k - 1) * 0.36, 0.18 - abs(k - 1) * 0.1), bark, rot=((k - 1) * -28, 0, 0), bevel=0.01)
            _rg(ob, b, 3, 1.0)
        _rg(_box(b, (0.008, 1.05, 0.008), (-0.34, 0.9, 0.01), mat("string", "plain", "#d8d0c0"), bevel=0), b, 3, 1.0)
        # an arrow on the string, lying along the bow arm: it points at the target when the archer aims
        shaft = mat("shaft", "beam", "#8a6a44", axes=("z", "x+y"))
        _rg(_box(b, (0.026, 0.62, 0.026), (-0.3, 0.68, 0.08), shaft, bevel=0), b, 3, 1.0)
        _rg(_cyl(b, 0.0, 0.045, 0.09, (-0.3, 0.34, 0.08), mat("arrowhead", "metal", "#9a9a9a"), rot=(180, 0, 0), seg=4), b, 3, 1.0)
        for dx in (-0.025, 0.025):
            _rg(_box(b, (0.006, 0.1, 0.03), (-0.3 + dx, 0.94, 0.08), mat("fletch", "plain", "#d8d0c0"), bevel=0), b, 3, 1.0)
        _cyl(b, 0.1, 0.09, 0.55, (0.12, 0.9, -0.24), leather, rot=(-15, 0, -20), seg=8)
        for k in range(4):
            _box(b, (0.02, 0.18, 0.02), (0.16 + k * 0.03, 1.22, -0.3), mat("fletch", "plain", "#d8d0c0"), rot=(-15, 0, -20), bevel=0)
    elif kind == "mage":
        _cyl(b, 0.36, 0.36, 0.04, (0, 1.46, 0), robe, seg=14)
        _cyl(b, 0.0, 0.22, 0.6, (0.03, 1.75, -0.04), robe, rot=(-14, 0, 8), seg=10)
        _sph(b, 0.1, (0, 1.2, 0.15), mat("beard", "cloth", "#cfc8b8"), scale=(1, 1.6, 0.8), sub=1)
        staff = mat("staff", "beam", "#3d2a1c", axes=("z", "x+y"))
        _cyl(b, 0.03, 0.035, 1.6, (0.36, 0.8, 0.05), staff, seg=6)
        _sph(b, 0.11, (0.36, 1.66, 0.05), mat("orb", "glow", "#ff9a40", energy=2.4), sub=1)
    elif kind == "cleric":
        _sph(b, 0.235, (0, 1.36, -0.04), mat("hoodc", "cloth", "#a89f88"), scale=(1, 0.95, 1.15))
        staff = mat("staff", "beam", "#3d2a1c", axes=("z", "x+y"))
        _cyl(b, 0.03, 0.035, 1.7, (0.36, 0.85, 0.05), staff, seg=6)
        _cyl(b, 0.17, 0.17, 0.04, (0.36, 1.78, 0.05), gold, rot=(90, 0, 0), seg=14)
        _sph(b, 0.085, (0.36, 1.78, 0.09), mat("holy", "glow", "#ffe08a", energy=2.2), sub=1)


def _warden_variant(b, v, armor, team, team_d, gold, leather, dsteel, skin):
    """Three looks for the Ember Warden, all on the same body and rig."""
    import math
    from mathutils import Vector
    ember = mat("ember", "glow", "#ff8a30", energy=2.4)
    if v == "a":
        # Ember Knight: closed great helm with a burning visor slit and a flame crest, broad gold-
        # trimmed pauldrons, a glowing sun sigil on the chest, a longsword with a burning edge
        _sph(b, 0.22, (0, 1.37, 0), armor, scale=(1, 1.12, 1.02))
        _box(b, (0.26, 0.035, 0.04), (0, 1.36, 0.2), ember, bevel=0.0)              # visor slit
        _box(b, (0.04, 0.2, 0.05), (0, 1.27, 0.2), armor, bevel=0.01)              # nasal ridge
        for k in range(5):                                                         # flame crest
            _box(b, (0.04, 0.16 + 0.05 * (2 - abs(k - 2)), 0.06), (0, 1.62 + 0.02 * (2 - abs(k - 2)), -0.16 + k * 0.07), ember if k % 2 == 0 else gold, rot=(-10 + k * 6, 0, 0), bevel=0.0)
        for code, x in ((3, -0.36), (4, 0.36)):
            _rg(_sph(b, 0.2, (x, 1.04, 0), armor, scale=(1.2, 0.75, 1.15), sub=2), b, code, 1.0)
            _rg(_cyl(b, 0.2, 0.2, 0.03, (x, 0.98, 0), gold, seg=14), b, code, 1.0)
        _sph(b, 0.07, (0, 0.88, 0.22), ember, scale=(1, 1, 0.4), sub=1)            # sun sigil
        for k in range(8):
            a = k * math.pi / 4
            _box(b, (0.02, 0.07, 0.02), (math.sin(a) * 0.1, 0.88 + math.cos(a) * 0.1, 0.225), gold, rot=(0, 0, -math.degrees(a)), bevel=0)
        tilt = 42
        c, sn = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
        base = Vector((0.4, 0.55, 0.16))
        al = lambda d: tuple(base + Vector((0, c * d, sn * d)))
        for ob in (_box(b, (0.08, 1.05, 0.025), al(0.66), mat("blade_a", "metal", "#d8d4cc"), rot=(tilt, 0, 0), bevel=0.0),
                   _box(b, (0.11, 1.0, 0.012), al(0.68), ember, rot=(tilt, 0, 0), bevel=0.0),
                   _box(b, (0.42, 0.06, 0.07), al(0.12), gold, rot=(tilt, 0, 0), bevel=0.01),
                   _box(b, (0.06, 0.22, 0.06), al(-0.03), leather, rot=(tilt, 0, 0), bevel=0.01),
                   _sph(b, 0.05, al(-0.16), gold, sub=1)):
            _rg(ob, b, 4, 1.0)
        _box(b, (0.55, 1.0, 0.04), (0, 0.6, -0.25), team_d, rot=(-10, 0, 0), bevel=0.01)   # long cape
    elif v == "b":
        # Ashen Lord: horned helm, a heavy fur mantle, ember cracks in black plate, and a two-handed
        # greatsword resting on the shoulder
        _sph(b, 0.215, (0, 1.38, 0), armor, scale=(1, 1.0, 1.05))
        _box(b, (0.24, 0.03, 0.03), (0, 1.36, 0.2), ember, bevel=0.0)
        horn = mat("horn", "beam", "#d8ccb0", axes=("z", "x+y"))
        for sx in (-1, 1):
            for k in range(3):
                _cyl(b, 0.045 - k * 0.013, 0.06 - k * 0.013, 0.16, (sx * (0.2 + k * 0.08), 1.5 + k * 0.08, -0.02 - k * 0.03), horn, rot=(0, 0, -sx * (60 - k * 25)), seg=6)
        fur = mat("fur", "cloth", "#4a3a2a", scale=20.0)
        _sph(b, 0.34, (0, 1.06, -0.04), fur, scale=(1.25, 0.5, 0.95), sub=2, rough=0.12)
        for k, (x, y) in enumerate(((-0.12, 0.92), (0.1, 0.78), (-0.05, 0.66), (0.14, 0.95))):
            _box(b, (0.015, 0.12, 0.01), (x, y, 0.21), ember, rot=(0, 0, 25 * (1 if k % 2 else -1)), bevel=0)
        for code, x in ((3, -0.35), (4, 0.35)):
            _rg(_sph(b, 0.18, (x, 1.03, 0), armor, scale=(1.15, 0.8, 1.1), sub=2), b, code, 1.0)
            for k in range(3):
                _rg(_cyl(b, 0.0, 0.035, 0.12, (x * 1.1, 1.14, -0.08 + k * 0.08), dsteel, seg=5), b, code, 1.0)   # spikes
        tilt = 160   # blade up over the right shoulder
        c, sn = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
        base = Vector((0.36, 0.55, 0.14))
        al = lambda d: tuple(base + Vector((0, -c * d, -sn * d)))
        for ob in (_box(b, (0.13, 1.4, 0.03), al(0.86), mat("blade_b", "metal", "#6a6a70"), rot=(-tilt + 180 + 0, 0, 0), bevel=0.0),
                   _box(b, (0.03, 1.3, 0.035), al(0.86), ember, rot=(-tilt + 180, 0, 0), bevel=0.0),
                   _box(b, (0.5, 0.07, 0.08), al(0.14), dsteel, rot=(-tilt + 180, 0, 0), bevel=0.01),
                   _box(b, (0.06, 0.3, 0.06), al(-0.04), leather, rot=(-tilt + 180, 0, 0), bevel=0.01)):
            _rg(ob, b, 4, 1.0)
    else:
        # Lanternbearer: a deep hood over a gilded half-mask, a lantern of living ember on a hooked
        # staff in the left hand, a short flame-blade in the right, a gold-edged cloak
        _sph(b, 0.24, (0, 1.38, -0.04), team, scale=(1, 1.05, 1.15))              # hood
        _sph(b, 0.15, (0, 1.32, 0.09), gold, scale=(1, 0.8, 0.7), sub=2)          # half-mask
        for x in (-0.06, 0.06):
            _sph(b, 0.028, (x, 1.35, 0.19), ember, sub=1)
        _box(b, (0.5, 0.06, 0.04), (0, 1.12, 0.06), gold, rot=(-20, 0, 0), bevel=0.01)   # collar
        staff = mat("staff_c", "beam", "#3d2a1c", axes=("z", "x+y"))
        for ob in (_cyl(b, 0.03, 0.035, 1.5, (-0.4, 0.82, 0.16), staff, seg=6),
                   _cyl(b, 0.02, 0.02, 0.2, (-0.4, 1.6, 0.24), mat("iron_c", "metal", "#4a4a4e"), rot=(40, 0, 0), seg=5),
                   _cyl(b, 0.09, 0.11, 0.2, (-0.4, 1.44, 0.34), mat("lanterncage", "metal", "#3a3430"), seg=6),
                   _sph(b, 0.075, (-0.4, 1.44, 0.34), mat("lanternfire", "glow", "#ffb040", energy=3.0), sub=1),
                   _cyl(b, 0.0, 0.11, 0.08, (-0.4, 1.58, 0.34), gold, seg=6)):
            _rg(ob, b, 3, 1.0)
        tilt = 55
        c, sn = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
        base = Vector((0.38, 0.55, 0.15))
        al = lambda d: tuple(base + Vector((0, c * d, sn * d)))
        for ob in (_box(b, (0.08, 0.6, 0.02), al(0.42), ember, rot=(tilt, 0, 0), bevel=0.0),
                   _box(b, (0.26, 0.05, 0.06), al(0.1), gold, rot=(tilt, 0, 0), bevel=0.01),
                   _box(b, (0.05, 0.16, 0.05), al(0.0), leather, rot=(tilt, 0, 0), bevel=0.01)):
            _rg(ob, b, 4, 1.0)
        _box(b, (0.6, 1.0, 0.04), (0, 0.62, -0.24), team_d, rot=(-8, 0, 0), bevel=0.01)
        for x in (-0.3, 0.3):
            _box(b, (0.03, 1.0, 0.05), (x, 0.62, -0.23), gold, rot=(-8, 0, 0), bevel=0.005)


def _tbox(b, size, at, m, rot=(0, 0, 0), taper=(1, 1), bevel=0.008):
    """A game-space box whose top (game +y) is scaled by taper (x, z): for wedge-shaped plates."""
    return box((size[0] * b.sc, size[2] * b.sc, size[1] * b.sc), b.p(*at), m, rot=(rot[0], -rot[2], rot[1]),
               bevel=bevel * b.sc, taper=taper)


def warden_knight():
    """The Ember Warden as a hard-edged knight: lean heroic proportions, faceted plate, a pointed
    great helm with a burning visor, layered pauldrons and a long ember-edged sword."""
    import math
    from mathutils import Vector
    b = Body(0.6 * 1.42, 0.0)
    plate = mat("wk_plate", "metal", "#b8873a")
    dark = mat("wk_dark", "metal", "#3a332c")
    gold = mat("gold", "metal", "#d8b46a")
    cloth = mat("wk_red", "cloth", "#8e2a22")
    cloth_d = mat("wk_redd", "cloth", "#4e1612")
    leather = mat("leather", "cloth", "#4a3a26")
    mail = mat("wk_mail", "metal", "#5a5650")
    ember = mat("ember", "glow", "#ff8a30", energy=2.4)
    hip, sh = 0.64, 1.12
    # legs: sabaton, greave, knee cop, cuisse (pivot at the hip)
    for code, x in ((1, -0.12), (2, 0.12)):
        parts = [
            _tbox(b, (0.12, 0.07, 0.25), (x, 0.035, 0.05), dark, taper=(0.8, 0.6)),
            _tbox(b, (0.115, 0.3, 0.13), (x, 0.22, 0.0), plate, taper=(1.15, 1.1)),
            _tbox(b, (0.025, 0.28, 0.04), (x, 0.22, 0.068), gold, taper=(1, 1), bevel=0.003),
            _tbox(b, (0.1, 0.1, 0.1), (x, 0.39, 0.05), dark, rot=(45, 0, 0)),
            _tbox(b, (0.14, 0.26, 0.15), (x, 0.52, 0.0), plate, taper=(1.15, 1.1)),
        ]
        for ob in parts:
            _rg(ob, b, code, hip)
    # hips: mail skirt, front tassets, a red tabard between them
    _tbox(b, (0.34, 0.16, 0.22), (0, 0.66, 0), mail, taper=(0.9, 0.9))
    for sx in (-1, 1):
        _tbox(b, (0.15, 0.2, 0.03), (sx * 0.1, 0.6, 0.12), plate, rot=(0, 0, sx * 8), taper=(1.2, 1))
        _tbox(b, (0.15, 0.03, 0.035), (sx * 0.1, 0.51, 0.122), gold, rot=(0, 0, sx * 8), bevel=0.003)
    _tbox(b, (0.12, 0.42, 0.02), (0, 0.5, 0.14), cloth, taper=(1.2, 1))
    # torso: belt, a breastplate wider at the chest with a keel ridge, plackart, gorget
    _tbox(b, (0.34, 0.07, 0.22), (0, 0.76, 0), dark)
    _tbox(b, (0.08, 0.07, 0.02), (0, 0.76, 0.115), gold, bevel=0.004)
    _tbox(b, (0.32, 0.36, 0.22), (0, 0.97, 0), plate, taper=(1.32, 1.1))
    _tbox(b, (0.05, 0.34, 0.05), (0, 0.97, 0.11), plate, rot=(-8, 45, 0))      # keel
    for k in range(3):                                                            # lames on the belly
        _tbox(b, (0.3 - k * 0.02, 0.04, 0.02), (0, 0.82 + k * 0.045, 0.115), dark, bevel=0.003)
    _tbox(b, (0.05, 0.05, 0.02), (0, 1.02, 0.135), ember, rot=(0, 0, 45), bevel=0)  # ember heart
    for sx in (-1, 1):                                                            # gold edge on the chest
        _tbox(b, (0.025, 0.36, 0.02), (sx * 0.19, 0.98, 0.1), gold, rot=(0, 0, -sx * 12), bevel=0.003)
    _cyl(b, 0.12, 0.15, 0.1, (0, 1.17, 0), dark, seg=6)                          # gorget
    # arms: layered pauldron, rerebrace, pointed couter, vambrace, gauntlet (pivot at the shoulder)
    for code, sx in ((3, -1), (4, 1)):
        x = sx * 0.29
        parts = [
            _tbox(b, (0.24, 0.07, 0.24), (sx * 0.3, 1.2, 0), plate, rot=(0, 0, -sx * 22), taper=(0.6, 0.8)),
            _tbox(b, (0.22, 0.05, 0.22), (sx * 0.34, 1.12, 0), plate, rot=(0, 0, -sx * 32), taper=(0.9, 0.95)),
            _tbox(b, (0.2, 0.04, 0.2), (sx * 0.37, 1.05, 0), dark, rot=(0, 0, -sx * 40), taper=(0.9, 0.95)),
            _tbox(b, (0.2, 0.02, 0.21), (sx * 0.38, 1.025, 0), gold, rot=(0, 0, -sx * 40), bevel=0.003),
            _tbox(b, (0.1, 0.24, 0.1), (x, 0.92, 0.0), plate, taper=(1.1, 1.1)),
            _tbox(b, (0.09, 0.09, 0.09), (x, 0.78, -0.02), dark, rot=(45, 0, 0)),
            _tbox(b, (0.085, 0.2, 0.09), (x, 0.67, 0.02), plate, taper=(1.25, 1.2)),
            _tbox(b, (0.1, 0.1, 0.11), (x, 0.53, 0.04), dark, taper=(1.1, 1.0)),
        ]
        for ob in parts:
            _rg(ob, b, code, sh)
    # pointed great helm: faceted skull, a beaked visor, a burning slit, a flame crest
    _tbox(b, (0.21, 0.24, 0.23), (0, 1.36, -0.01), plate, taper=(0.8, 0.85))
    _tbox(b, (0.15, 0.2, 0.15), (0, 1.33, 0.07), plate, rot=(0, 45, 0), taper=(0.7, 0.7))   # beak
    _tbox(b, (0.2, 0.025, 0.03), (0, 1.38, 0.12), ember, bevel=0)
    _tbox(b, (0.22, 0.03, 0.24), (0, 1.25, -0.01), gold, bevel=0.004)                   # rim
    for k in range(5):
        hgt = 0.14 + 0.05 * (2 - abs(k - 2))
        _tbox(b, (0.03, hgt, 0.06), (0, 1.48 + hgt / 2, -0.12 + k * 0.055), ember if k % 2 == 0 else gold,
              rot=(-25 + k * 12, 0, 0), taper=(0.4, 0.2), bevel=0)
    # cape: narrow at the shoulders, flaring to the ground
    _tbox(b, (0.6, 1.0, 0.03), (0, 0.6, -0.2), cloth_d, rot=(-6, 0, 0), taper=(0.62, 1), bevel=0.004)
    # longsword with an ember edge, held forward from the right hand
    tilt = 42
    c, sn = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
    base = Vector((0.3, 0.52, 0.14))
    al = lambda d: tuple(base + Vector((0, c * d, sn * d)))
    for ob in (_tbox(b, (0.075, 1.0, 0.02), al(0.62), mat("blade_k", "metal", "#d8d4cc"), rot=(tilt, 0, 0), taper=(1, 1)),
               _tbox(b, (0.075, 0.14, 0.02), al(1.19), mat("blade_k", "metal", "#d8d4cc"), rot=(tilt, 0, 0), taper=(0.05, 1)),
               _tbox(b, (0.02, 1.0, 0.024), al(0.62), ember, rot=(tilt, 0, 0), bevel=0),
               _tbox(b, (0.36, 0.05, 0.06), al(0.1), gold, rot=(tilt, 0, 0)),
               _tbox(b, (0.045, 0.2, 0.045), al(-0.02), leather, rot=(tilt, 0, 0)),
               _tbox(b, (0.07, 0.07, 0.07), al(-0.15), gold, rot=(tilt + 45, 0, 0))):
        _rg(ob, b, 4, sh)



def hard_troop(kind):
    """Every troop in the hard-edged plate style of the Ember Knight: lean heroic proportions,
    faceted wedge-shaped parts instead of round ones. Rig codes and pivots: legs 1/2 at the hip,
    arms 3 (left, shield or bow) and 4 (right, weapon) at the shoulder."""
    import math
    from mathutils import Vector
    s = {"paladin": 1.28, "vanguard": 1.32, "arbalester": 1.08, "warden": 1.42}.get(kind, 1.0)
    b = Body(0.6 * s, 0.0)
    gold = mat("gold", "metal", "#d8b46a")
    leather = mat("leather", "cloth", "#4a3a26")
    ember = mat("ember", "glow", "#ff8a30", energy=2.4)
    blade = mat("blade_k", "metal", "#d8d4cc")
    skin = mat("skin", "plain", "#c99a78")
    look = {
        "warden":    ("#b8873a", "#3a332c", "#8e2a22", "#4e1612"),
        "swordsman": ("#a8aeb6", "#4a4e56", "#2f56a8", "#1f3a78"),
        "paladin":   ("#c8c2b0", "#5a564c", "#2f56a8", "#1f3a78"),
        "vanguard":  ("#5e6672", "#2c3038", "#28498e", "#182f62"),
        "arbalester": ("#7c838c", "#3c4048", "#2f56a8", "#1f3a78"),
        "archer":    ("#6a5236", "#3a2e20", "#3e5230", "#2a3820"),
        "mage":      ("#4a3a7a", "#2a2046", "#3a2a62", "#221840"),
        "cleric":    ("#d8cfb8", "#8a806a", "#c9a868", "#a89f88"),
    }[kind]
    plate = mat("hk_plate_" + kind, "metal" if kind in ("warden", "swordsman", "paladin", "vanguard", "arbalester") else "cloth", look[0])
    dark = mat("hk_dark_" + kind, "metal" if kind in ("warden", "swordsman", "paladin", "vanguard", "arbalester") else "cloth", look[1])
    cloth = mat("hk_cloth_" + kind, "cloth", look[2])
    cloth_d = mat("hk_clothd_" + kind, "cloth", look[3])
    mail = mat("wk_mail", "metal", "#5a5650")
    robed = kind in ("mage", "cleric")
    armored = kind in ("warden", "swordsman", "paladin", "vanguard", "arbalester")
    hip, sh = 0.64, 1.12
    # ---- legs (pivot at the hip)
    for code, x in ((1, -0.12), (2, 0.12)):
        if robed:
            parts = [_tbox(b, (0.11, 0.07, 0.22), (x, 0.035, 0.05), dark, taper=(0.8, 0.6)),
                     _tbox(b, (0.1, 0.3, 0.11), (x, 0.2, 0.0), dark, taper=(1.1, 1.1))]
        else:
            parts = [_tbox(b, (0.12, 0.07, 0.25), (x, 0.035, 0.05), dark if armored else leather, taper=(0.8, 0.6)),
                     _tbox(b, (0.115, 0.3, 0.13), (x, 0.22, 0.0), plate if armored else dark, taper=(1.15, 1.1)),
                     _tbox(b, (0.14, 0.26, 0.15), (x, 0.52, 0.0), plate if armored else cloth_d, taper=(1.15, 1.1))]
            if armored:
                parts += [_tbox(b, (0.1, 0.1, 0.1), (x, 0.39, 0.05), dark, rot=(45, 0, 0))]
                if kind == "warden":
                    parts += [_tbox(b, (0.025, 0.28, 0.04), (x, 0.22, 0.068), gold, bevel=0.003)]
            else:   # archer: tall boots with a turned cuff
                parts += [_tbox(b, (0.13, 0.05, 0.14), (x, 0.36, 0.0), leather)]
        for ob in parts:
            _rg(ob, b, code, hip)
    # ---- body
    if robed:
        # a robe that flares to the ground, a sash, a collar
        _tbox(b, (0.5, 0.62, 0.38), (0, 0.33, 0), plate, taper=(0.62, 0.62))
        _tbox(b, (0.32, 0.36, 0.22), (0, 0.84, 0), plate, taper=(1.25, 1.1))
        _tbox(b, (0.34, 0.06, 0.24), (0, 0.66, 0), gold if kind == "cleric" else dark)
        _tbox(b, (0.1, 0.55, 0.02), (0, 0.4, 0.15), cloth, rot=(-14, 0, 0), taper=(1.4, 1))   # front panel
        _cyl(b, 0.13, 0.17, 0.08, (0, 1.06, 0), dark, seg=6)
    else:
        _tbox(b, (0.34, 0.16, 0.22), (0, 0.66, 0), mail if armored else leather, taper=(0.9, 0.9))
        for sx in (-1, 1):
            _tbox(b, (0.15, 0.2, 0.03), (sx * 0.1, 0.6, 0.12), plate if armored else leather, rot=(0, 0, sx * 8), taper=(1.2, 1))
        _tbox(b, (0.12, 0.42, 0.02), (0, 0.5, 0.14), cloth, taper=(1.2, 1))
        _tbox(b, (0.34, 0.07, 0.22), (0, 0.76, 0), dark if armored else leather)
        _tbox(b, (0.08, 0.07, 0.02), (0, 0.76, 0.115), gold, bevel=0.004)
        chest = plate if armored else mat("brig", "cloth", "#5a4630")
        _tbox(b, (0.32, 0.36, 0.22), (0, 0.97, 0), chest, taper=(1.32, 1.1))
        if armored:
            _tbox(b, (0.05, 0.34, 0.05), (0, 0.97, 0.11), plate, rot=(-8, 45, 0))
            for k in range(3):
                _tbox(b, (0.3 - k * 0.02, 0.04, 0.02), (0, 0.82 + k * 0.045, 0.115), dark, bevel=0.003)
        else:   # archer's studded brigandine and a quiver strap
            for k in range(3):
                for sx in (-1, 0, 1):
                    _tbox(b, (0.025, 0.025, 0.02), (sx * 0.08, 0.86 + k * 0.08, 0.115), gold, bevel=0)
            _tbox(b, (0.05, 0.5, 0.02), (0.0, 0.95, 0.12), leather, rot=(0, 0, 35), bevel=0.003)
        # tabard over the chest for the knights
        if kind in ("swordsman", "paladin", "arbalester"):
            _tbox(b, (0.22, 0.34, 0.02), (0, 0.95, 0.125), cloth, taper=(1.15, 1))
            _tbox(b, (0.06, 0.06, 0.02), (0, 1.0, 0.137), gold, rot=(0, 0, 45), bevel=0)
        if kind == "vanguard":      # gold-edged breastplate with a chevron
            for sx in (-1, 1):
                _tbox(b, (0.2, 0.035, 0.02), (sx * 0.075, 1.0, 0.135), gold, rot=(0, 0, sx * 35), bevel=0.003)
                _tbox(b, (0.025, 0.36, 0.02), (sx * 0.19, 0.98, 0.1), gold, rot=(0, 0, -sx * 12), bevel=0.003)
        if kind == "warden":
            _tbox(b, (0.05, 0.05, 0.02), (0, 1.02, 0.135), ember, rot=(0, 0, 45), bevel=0)
            for sx in (-1, 1):
                _tbox(b, (0.025, 0.36, 0.02), (sx * 0.19, 0.98, 0.1), gold, rot=(0, 0, -sx * 12), bevel=0.003)
        _cyl(b, 0.12, 0.15, 0.1, (0, 1.17, 0), dark, seg=6)
    # ---- arms (pivot at the shoulder)
    for code, sx in ((3, -1), (4, 1)):
        x = sx * 0.29
        parts = []
        if armored:
            big = {"paladin": 1.15, "warden": 1.0, "vanguard": 1.25, "arbalester": 0.8}.get(kind, 0.85)
            parts += [
                _tbox(b, (0.24 * big, 0.07, 0.24 * big), (sx * 0.3, 1.2, 0), plate, rot=(0, 0, -sx * 22), taper=(0.6, 0.8)),
                _tbox(b, (0.22 * big, 0.05, 0.22 * big), (sx * 0.34, 1.12, 0), plate, rot=(0, 0, -sx * 32), taper=(0.9, 0.95)),
                _tbox(b, (0.2 * big, 0.04, 0.2 * big), (sx * 0.37, 1.05, 0), dark, rot=(0, 0, -sx * 40), taper=(0.9, 0.95)),
            ]
            if kind not in ("swordsman", "arbalester"):
                parts += [_tbox(b, (0.2 * big, 0.02, 0.21 * big), (sx * 0.38, 1.025, 0), gold, rot=(0, 0, -sx * 40), bevel=0.003)]
            if kind == "vanguard":      # a standing ridge on each pauldron
                parts += [_tbox(b, (0.035, 0.15, 0.2), (sx * 0.33, 1.27, 0), dark, rot=(0, 0, -sx * 18), taper=(0.4, 0.5))]
            parts += [_tbox(b, (0.1, 0.24, 0.1), (x, 0.92, 0.0), plate, taper=(1.1, 1.1)),
                      _tbox(b, (0.09, 0.09, 0.09), (x, 0.78, -0.02), dark, rot=(45, 0, 0)),
                      _tbox(b, (0.085, 0.2, 0.09), (x, 0.67, 0.02), plate, taper=(1.25, 1.2)),
                      _tbox(b, (0.1, 0.1, 0.11), (x, 0.53, 0.04), dark, taper=(1.1, 1.0))]
        else:
            sleeve = plate if robed else mat("brig", "cloth", "#5a4630")
            parts += [_tbox(b, (0.16, 0.08, 0.17), (sx * 0.27, 1.14, 0), sleeve, rot=(0, 0, -sx * 25), taper=(0.6, 0.8)),
                      _tbox(b, (0.1, 0.26, 0.1), (x, 0.94, 0.0), sleeve, taper=(1.1, 1.1)),
                      _tbox(b, (0.12 if robed else 0.09, 0.22, 0.12 if robed else 0.09), (x, 0.7, 0.02), sleeve if robed else leather,
                            taper=(0.8 if robed else 1.2, 0.8 if robed else 1.2)),
                      _tbox(b, (0.085, 0.09, 0.09), (x, 0.55, 0.04), skin, taper=(1.1, 1.0))]
        for ob in parts:
            _rg(ob, b, code, sh)
    # ---- head
    def face():
        _tbox(b, (0.15, 0.17, 0.16), (0, 1.33, 0.02), skin, taper=(0.9, 0.85))
        for ex in (-0.04, 0.04):
            _tbox(b, (0.025, 0.015, 0.01), (ex, 1.36, 0.1), mat("eyes", "plain", "#1a1410"), bevel=0)
        _tbox(b, (0.03, 0.05, 0.03), (0, 1.32, 0.105), skin, taper=(0.6, 0.5), bevel=0)
    if kind == "warden":
        _tbox(b, (0.21, 0.24, 0.23), (0, 1.36, -0.01), plate, taper=(0.8, 0.85))
        _tbox(b, (0.15, 0.2, 0.15), (0, 1.33, 0.07), plate, rot=(0, 45, 0), taper=(0.7, 0.7))
        _tbox(b, (0.2, 0.025, 0.03), (0, 1.38, 0.12), ember, bevel=0)
        _tbox(b, (0.22, 0.03, 0.24), (0, 1.25, -0.01), gold, bevel=0.004)
        for k in range(5):
            hgt = 0.14 + 0.05 * (2 - abs(k - 2))
            _tbox(b, (0.03, hgt, 0.06), (0, 1.48 + hgt / 2, -0.12 + k * 0.055), ember if k % 2 == 0 else gold,
                  rot=(-25 + k * 12, 0, 0), taper=(0.4, 0.2), bevel=0)
    elif kind == "swordsman":   # sallet with a dark eye slit and a brim swept back
        _tbox(b, (0.2, 0.2, 0.24), (0, 1.38, -0.01), plate, taper=(0.75, 0.75))
        _tbox(b, (0.22, 0.04, 0.3), (0, 1.29, -0.03), plate, taper=(1, 1))
        _tbox(b, (0.17, 0.02, 0.02), (0, 1.36, 0.12), mat("slit", "plain", "#111111"), bevel=0)
        _tbox(b, (0.025, 0.12, 0.2), (0, 1.5, -0.02), dark, taper=(1, 0.5))     # comb
    elif kind == "paladin":     # great helm with a cross-shaped visor and a red plume
        _tbox(b, (0.22, 0.26, 0.22), (0, 1.37, 0), plate, taper=(0.92, 0.92))
        _tbox(b, (0.18, 0.025, 0.02), (0, 1.39, 0.112), mat("slit", "plain", "#111111"), bevel=0)
        _tbox(b, (0.025, 0.12, 0.02), (0, 1.36, 0.112), mat("slit", "plain", "#111111"), bevel=0)
        _tbox(b, (0.23, 0.03, 0.23), (0, 1.25, 0), gold, bevel=0.004)
        _tbox(b, (0.05, 0.2, 0.3), (0, 1.6, -0.04), mat("plume", "cloth", "#a8302a"), rot=(-15, 0, 0), taper=(0.6, 0.5))
    elif kind == "vanguard":    # visored helm with swept-back wings
        _tbox(b, (0.21, 0.25, 0.23), (0, 1.37, -0.01), plate, taper=(0.8, 0.8))
        _tbox(b, (0.15, 0.17, 0.15), (0, 1.32, 0.07), dark, rot=(0, 45, 0), taper=(0.75, 0.75))
        _tbox(b, (0.19, 0.02, 0.03), (0, 1.39, 0.115), mat("slit", "plain", "#111111"), bevel=0)
        _tbox(b, (0.22, 0.03, 0.24), (0, 1.25, -0.01), gold, bevel=0.004)
        _tbox(b, (0.03, 0.14, 0.24), (0, 1.52, -0.02), gold, taper=(0.5, 0.5), bevel=0.003)
        for sx in (-1, 1):
            for k in range(2):
                _tbox(b, (0.035, 0.27 - k * 0.09, 0.12), (sx * 0.12, 1.49 - k * 0.07, -0.05 - k * 0.07), gold,
                      rot=(-35 - k * 18, 0, -sx * 8), taper=(0.6, 0.3), bevel=0.003)
    elif kind == "arbalester":  # open-faced kettle hat over a mail coif
        _tbox(b, (0.2, 0.22, 0.2), (0, 1.3, -0.02), mail, taper=(0.9, 0.9))
        face()
        _tbox(b, (0.36, 0.035, 0.38), (0, 1.41, 0), plate, taper=(0.75, 0.75))
        _tbox(b, (0.22, 0.13, 0.24), (0, 1.48, 0), plate, taper=(0.6, 0.6))
        _tbox(b, (0.025, 0.05, 0.22), (0, 1.55, 0), dark, taper=(1, 0.5), bevel=0.003)
    elif kind == "archer":      # face under an angular hood with a long peak
        face()
        _tbox(b, (0.21, 0.22, 0.24), (0, 1.38, -0.03), cloth, taper=(0.55, 0.5))
        _tbox(b, (0.06, 0.2, 0.08), (0, 1.48, -0.14), cloth, rot=(-40, 0, 0), taper=(0.3, 0.3))
        _tbox(b, (0.3, 0.12, 0.28), (0, 1.17, -0.02), cloth, taper=(0.7, 0.7))   # mantle
    elif kind == "mage":        # long beard, tall pointed hat with a wide brim
        face()
        _tbox(b, (0.14, 0.24, 0.06), (0, 1.17, 0.1), mat("beard", "cloth", "#cfc8b8"), taper=(1.2, 1), bevel=0.004)
        _tbox(b, (0.42, 0.03, 0.42), (0, 1.43, 0), plate, rot=(0, 45, 0))
        _tbox(b, (0.22, 0.42, 0.22), (0, 1.65, -0.03), plate, rot=(-8, 45, 0), taper=(0.06, 0.06))
        _tbox(b, (0.23, 0.04, 0.23), (0, 1.47, 0), gold, rot=(0, 45, 0), bevel=0.003)
    else:                       # cleric: deep hood with a gold rim
        face()
        _tbox(b, (0.23, 0.24, 0.26), (0, 1.37, -0.04), cloth_d, taper=(0.6, 0.55))
        _tbox(b, (0.25, 0.03, 0.04), (0, 1.27, 0.08), gold, bevel=0.003)
    # ---- cape
    if kind != "mage":
        cape = cloth_d if kind != "cleric" else mat("hk_cape_cleric", "cloth", "#a89f88")
        _tbox(b, (0.58, 0.98 if kind != "archer" else 0.7, 0.03), (0, 0.6 if kind != "archer" else 0.75, -0.2), cape, rot=(-6, 0, 0), taper=(0.62, 1), bevel=0.004)
    # ---- weapons and shields
    def held(tilt, base, items, code=4):
        c, sn = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
        al = lambda d: tuple(Vector(base) + Vector((0, c * d, sn * d)))
        for size, d, m, taper, extra in items:
            _rg(_tbox(b, size, al(d), m, rot=(tilt + extra, 0, 0), taper=taper, bevel=0.006), b, code, sh)
    if kind == "warden":
        held(42, (0.3, 0.52, 0.14), [((0.075, 1.0, 0.02), 0.62, blade, (1, 1), 0), ((0.075, 0.14, 0.02), 1.19, blade, (0.05, 1), 0),
                                    ((0.02, 1.0, 0.024), 0.62, ember, (1, 1), 0), ((0.36, 0.05, 0.06), 0.1, gold, (1, 1), 0),
                                    ((0.045, 0.2, 0.045), -0.02, leather, (1, 1), 0), ((0.07, 0.07, 0.07), -0.15, gold, (1, 1), 45)])
    elif kind == "vanguard":    # a greatsword as long as he is tall
        held(46, (0.3, 0.52, 0.14), [((0.14, 1.02, 0.026), 0.7, blade, (0.85, 1), 0), ((0.12, 0.17, 0.026), 1.295, blade, (0.05, 1), 0),
                                    ((0.03, 0.85, 0.03), 0.62, dark, (1, 1), 0), ((0.42, 0.055, 0.07), 0.16, gold, (1, 1), 0),
                                    ((0.045, 0.34, 0.045), -0.02, leather, (1, 1), 0), ((0.08, 0.08, 0.08), -0.22, gold, (1, 1), 45)])
    elif kind == "arbalester":  # carried pointing down the arm, so raising the arm levels it
        stock = mat("bowwood", "beam", "#5a3a20", axes=("z", "x+y"))
        steel = mat("prod", "metal", "#4c525a")
        parts = [_tbox(b, (0.06, 0.74, 0.085), (0.27, 0.4, 0.1), stock),
                 _tbox(b, (0.075, 0.2, 0.11), (0.27, 0.72, 0.08), stock, taper=(1, 1.2)),
                 _tbox(b, (0.085, 0.09, 0.1), (0.27, 0.12, 0.1), steel),
                 _tbox(b, (0.02, 0.5, 0.02), (0.27, 0.3, 0.155), mat("arrowhead", "metal", "#9a9a9a"), bevel=0)]
        for sx in (-1, 1):
            parts += [_tbox(b, (0.27, 0.05, 0.04), (0.27 + sx * 0.14, 0.15, 0.13), steel, rot=(0, 0, sx * 18), bevel=0.004),
                      _box(b, (0.29, 0.01, 0.01), (0.27 + sx * 0.135, 0.25, 0.145), mat("string", "plain", "#d8d0c0"), rot=(0, 0, -sx * 20), bevel=0)]
        for ob in parts:
            _rg(ob, b, 4, sh)
        _tbox(b, (0.14, 0.24, 0.1), (-0.2, 0.62, -0.08), leather, rot=(0, 0, 8), taper=(1.15, 1.15))   # bolt case
        for k in range(3):
            _tbox(b, (0.02, 0.08, 0.03), (-0.24 + k * 0.035, 0.78, -0.08), mat("fletch", "plain", "#d8d0c0"), bevel=0)
    elif kind == "swordsman":
        held(50, (0.3, 0.52, 0.14), [((0.06, 0.66, 0.018), 0.43, blade, (1, 1), 0), ((0.06, 0.1, 0.018), 0.81, blade, (0.05, 1), 0),
                                    ((0.26, 0.04, 0.05), 0.08, gold, (1, 1), 0), ((0.04, 0.15, 0.04), -0.02, leather, (1, 1), 0)])
        team = cloth
        for size, at, m, tp in (((0.04, 0.56, 0.4), (-0.4, 0.78, 0.12), team, (1, 0.25)),
                                ((0.045, 0.58, 0.05), (-0.41, 0.78, 0.12), gold, (1, 0.3)),
                                ((0.045, 0.05, 0.42), (-0.41, 0.86, 0.12), gold, (1, 1))):
            _rg(_tbox(b, size, at, m, taper=tp, rot=(180, 0, 0)), b, 3, sh)   # kite shield, point down
    elif kind == "paladin":
        held(50, (0.3, 0.5, 0.12), [((0.05, 0.95, 0.05), 0.3, leather, (1, 1), 0), ((0.3, 0.17, 0.17), 0.76, gold, (1, 1), 0),
                                   ((0.12, 0.12, 0.12), 0.76, dark, (0.3, 0.3), 0)])
        for size, at, m, tp in (((0.06, 0.82, 0.52), (-0.42, 0.72, 0.14), cloth, (1, 0.85)),
                                ((0.065, 0.84, 0.05), (-0.43, 0.72, 0.14), gold, (1, 0.85)),
                                ((0.065, 0.05, 0.54), (-0.43, 0.82, 0.14), gold, (1, 1))):
            _rg(_tbox(b, size, at, m, taper=tp), b, 3, sh)
    elif kind == "archer":
        bark = mat("bowwood", "beam", "#5a3a20", axes=("z", "x+y"))
        for k in range(3):
            _rg(_tbox(b, (0.04, 0.42, 0.04), (-0.32, 0.9 + (k - 1) * 0.36, 0.18 - abs(k - 1) * 0.1), bark, rot=((k - 1) * -28, 0, 0), bevel=0.004), b, 3, sh)
        _rg(_box(b, (0.008, 1.05, 0.008), (-0.32, 0.9, 0.01), mat("string", "plain", "#d8d0c0"), bevel=0), b, 3, sh)
        shaft = mat("shaft", "beam", "#8a6a44", axes=("z", "x+y"))
        _rg(_tbox(b, (0.026, 0.62, 0.026), (-0.29, 0.68, 0.08), shaft, bevel=0), b, 3, sh)
        _rg(_tbox(b, (0.05, 0.09, 0.03), (-0.29, 0.34, 0.08), mat("arrowhead", "metal", "#9a9a9a"), rot=(180, 0, 0), taper=(0.05, 0.3), bevel=0), b, 3, sh)
        _tbox(b, (0.13, 0.5, 0.11), (0.12, 0.95, -0.22), leather, rot=(-15, 0, -20), taper=(1.2, 1.2))   # quiver
        for k in range(4):
            _tbox(b, (0.02, 0.16, 0.03), (0.17 + k * 0.03, 1.24, -0.29), mat("fletch", "plain", "#d8d0c0"), rot=(-15, 0, -20), bevel=0)
    elif kind == "mage":
        staff = mat("staff", "beam", "#3d2a1c", axes=("z", "x+y"))
        _rg(_tbox(b, (0.05, 1.55, 0.05), (0.3, 0.8, 0.06), staff, taper=(0.7, 0.7)), b, 4, sh)
        for k in range(3):
            _rg(_tbox(b, (0.03, 0.18, 0.03), (0.3 + (k - 1) * 0.05, 1.62, 0.06 + (k % 2) * 0.03), staff, rot=(0, 0, (k - 1) * -30), taper=(0.3, 0.3)), b, 4, sh)
        _rg(_sph(b, 0.09, (0.3, 1.68, 0.06), mat("orb", "glow", "#ff9a40", energy=2.4), sub=1), b, 4, sh)
    else:
        staff = mat("staff", "beam", "#3d2a1c", axes=("z", "x+y"))
        _rg(_tbox(b, (0.05, 1.6, 0.05), (0.3, 0.84, 0.06), staff, taper=(0.8, 0.8)), b, 4, sh)
        _rg(_cyl(b, 0.16, 0.16, 0.035, (0.3, 1.74, 0.06), gold, rot=(90, 0, 0), seg=8), b, 4, sh)
        for k in range(8):
            a = k * 45
            _rg(_tbox(b, (0.025, 0.09, 0.02), (0.3 + math.sin(math.radians(a)) * 0.2, 1.74 + math.cos(math.radians(a)) * 0.2, 0.06), gold, rot=(0, 0, -a), taper=(0.2, 1), bevel=0), b, 4, sh)
        _rg(_sph(b, 0.07, (0.3, 1.74, 0.09), mat("holy", "glow", "#ffe08a", energy=2.2), sub=1), b, 4, sh)


TROOPS = {k: (lambda k=k: hard_troop(k)) for k in ("swordsman", "archer", "paladin", "vanguard", "arbalester", "mage", "cleric", "warden")}
KINDS["warden_k"] = warden_knight
SIZES["warden_k"] = 512
for _v in ("a", "b", "c"):
    KINDS["warden_" + _v] = (lambda v=_v: troop("warden_" + v))
    SIZES["warden_" + _v] = 512
KINDS.update(TROOPS)
SIZES.update({k: 512 for k in TROOPS})



# ---------------------------------------------------------------- trees and the farm (final world size)

def _jag_cone(r, h, loc, m, seg=10, droop=0.06, jag=0.25, rot_z=0.0):
    import math
    import bmesh
    from kit import _obj
    bm = bmesh.new()
    tip = bm.verts.new((0, 0, h))
    ring, inner = [], []
    for i in range(seg):
        a = math.tau * i / seg + rot_z
        rr = r * (1.0 + (jag if i % 2 == 0 else -jag * 0.6)) * (0.9 + rng.random() * 0.2)
        ring.append(bm.verts.new((math.cos(a) * rr, math.sin(a) * rr, -droop * (1 if i % 2 == 0 else 0.3))))
        inner.append(bm.verts.new((math.cos(a) * rr * 0.35, math.sin(a) * rr * 0.35, h * 0.12)))
    for i in range(seg):
        j = (i + 1) % seg
        bm.faces.new((ring[i], ring[j], tip))
        bm.faces.new((ring[j], ring[i], inner[i], inner[j]))
    c = bm.verts.new((0, 0, h * 0.12))
    for i in range(seg):
        bm.faces.new((inner[(i + 1) % seg], inner[i], c))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return _obj("tier", bm, m, loc, (rng.uniform(-3, 3), rng.uniform(-3, 3), 0), 0, 1, 70)


def conifer(kind):
    g = ["#2c4a26", "#36552a", "#26402a"][kind]
    bark = mat("bark", "beam", "#3d2a1c", axes=("z", "x+y"))
    needles = mat("needles" + g, "leaf", g, scale=40.0)
    k = 0.42
    cyl(0.11 * k, 0.2 * k, 1.3 * k, (0, 0, 0.65 * k), bark, seg=7, bevel=0)
    for i in range(3):
        import math
        a = math.tau * i / 3 + rng.random()
        box((0.3 * k, 0.08 * k, 0.07 * k), (math.cos(a) * 0.14 * k, math.sin(a) * 0.14 * k, 0.03 * k), bark, rot=(0, 8, math.degrees(a)), bevel=0)
    tiers = 5
    for t in range(tiers):
        f = t / (tiers - 1)
        r = (1.25 - 0.9 * f) * k * rng.uniform(0.92, 1.06)
        h = (1.4 - 0.55 * f) * k
        _jag_cone(r, h, (rng.uniform(-0.02, 0.02), rng.uniform(-0.02, 0.02), (1.05 + t * 0.5) * k), needles, seg=10, droop=0.08 * k, rot_z=rng.random())


def broadleaf(kind):
    import math
    lc = ["#4a5a2a", "#3f522a"][kind]
    bark = mat("bark", "beam", "#3d2a1c", axes=("z", "x+y"))
    leaves = mat("leaves" + lc, "leaf", lc, scale=26.0)
    k = 0.42
    cyl(0.1 * k, 0.2 * k, 1.9 * k, (0, 0, 0.95 * k), bark, seg=7, bevel=0)
    for i in range(3):
        a = math.tau * i / 3 + rng.random()
        cyl(0.03 * k, 0.07 * k, 0.9 * k, (math.cos(a) * 0.22 * k, math.sin(a) * 0.22 * k, 1.75 * k), bark,
            rot=(math.sin(a) * -35, math.cos(a) * 35, 0), seg=5, bevel=0)
    for i in range(8):
        a = math.tau * i / 8 + rng.random() * 0.5
        rr = (0.35 + rng.random() * 0.4) * k if i < 6 else 0.1 * k
        hh = (2.05 + rng.random() * 0.45 + (0.6 if i >= 6 else 0.0)) * k
        sphere(rng.uniform(0.5, 0.75) * k, (math.cos(a) * rr, math.sin(a) * rr, hh), leaves, scale=(1, 1, 0.8), sub=2, rough=0.3)


def deadtree():
    import math
    dm = mat("deadwood", "beam", "#4a4038", axes=("z", "x+y"))
    k = 0.42
    cyl(0.08 * k, 0.2 * k, 2.6 * k, (0, 0, 1.3 * k), dm, seg=6, bevel=0)
    for i in range(4):
        a = i * 2.1 + rng.random()
        L = (0.8 + rng.random() * 0.5) * k
        z = (1.4 + i * 0.32) * k
        tilt = rng.uniform(35, 60)
        cyl(0.02 * k, 0.06 * k, L, (math.cos(a) * L * 0.35, math.sin(a) * L * 0.35, z + L * 0.35), dm,
            rot=(math.sin(a) * -tilt, math.cos(a) * tilt, 0), seg=5, bevel=0)


def farm():
    import math
    m = M()
    soil = mat("soil", "planks", "#4f3a26", axes=("x", "y"), plank_w=0.22, plank_len=40.0)
    wheat = [mat("wheat0", "thatch", "#9c8a4a", axes=("x", "y", "z"), course=0.05),
             mat("wheat1", "thatch", "#86853f", axes=("x", "y", "z"), course=0.05)]
    box((2.1, 1.84, 0.05), (0, 0, 0.025), soil, bevel=0.02)
    for i in range(6):
        y = -0.72 + i * 0.29
        import bmesh
        from kit import _obj
        bm = bmesh.new()
        n = 24
        top, bot = [], []
        for j in range(n + 1):
            x = -0.95 + 1.9 * j / n
            hgt = 0.2 + 0.05 * math.sin(j * 1.7 + i) + rng.uniform(-0.02, 0.03)
            for sy in (-1, 1):
                pass
            top.append((bm.verts.new((x, -0.09, 0.05)), bm.verts.new((x, -0.04, hgt)), bm.verts.new((x, 0.04, hgt)), bm.verts.new((x, 0.09, 0.05))))
        for j in range(n):
            a, b2 = top[j], top[j + 1]
            for q in range(3):
                bm.faces.new((a[q], b2[q], b2[q + 1], a[q + 1]))
        bm.faces.new((top[0][3], top[0][2], top[0][1], top[0][0]))
        bm.faces.new((top[n][0], top[n][1], top[n][2], top[n][3]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        _obj("crop", bm, wheat[i % 2], (0, y, 0), (0, 0, 0), 0, 1, 50)
    # wattle fence along the back and one side, a scarecrow and a hay bale
    for k in range(11):
        x = -1.0 + k * 0.2
        cyl(0.018, 0.022, 0.28, (x, 0.95, 0.14), m["log"], seg=5, bevel=0)
    for z in (0.1, 0.22):
        beam((-1.0, 0.95, z), (1.0, 0.95, z), 0.025, m)
    for k in range(9):
        y = -0.85 + k * 0.22
        cyl(0.018, 0.022, 0.28, (1.08, y, 0.14), m["log"], seg=5, bevel=0)
    for z in (0.1, 0.22):
        beam((1.08, -0.85, z), (1.08, 0.92, z), 0.025, m)
    sx, sy = 0.62, 0.15
    cyl(0.02, 0.022, 0.78, (sx, sy, 0.39), m["beam_z"], seg=6, bevel=0)
    beam((sx - 0.24, sy, 0.6), (sx + 0.24, sy, 0.6), 0.025, m)
    box((0.2, 0.1, 0.24), (sx, sy, 0.53), mat("rags", "cloth", "#3a3226"), bevel=0.01)
    sphere(0.075, (sx, sy, 0.72), mat("hay", "thatch", "#9a8448", axes=("z", "x", "y"), course=0.05), sub=1)
    cyl(0.0, 0.13, 0.11, (sx, sy, 0.8), m["thatch"], seg=8, bevel=0)
    cyl(0.12, 0.12, 0.2, (-0.85, -1.0, 0.12), mat("hay", "thatch", "#9a8448", axes=("z", "x", "y"), course=0.05), rot=(0, 90, 10), seg=12)


KINDS.update({"tree0": lambda: conifer(0), "tree1": lambda: conifer(1), "tree2": lambda: conifer(2),
              "tree3": lambda: broadleaf(0), "tree4": lambda: broadleaf(1), "tree5": deadtree, "farm": farm})
SIZES.update({"tree0": 256, "tree1": 256, "tree2": 256, "tree3": 256, "tree4": 256, "tree5": 256, "farm": 1024})



# ---------------------------------------------------------------- gate (one tile, wall along X)

def gate_frame():
    """A two-tile gatehouse: two stone towers with a timber lintel between them (opening 1.6 m)."""
    m = M()
    st = mat("wstone", "stone", "#8a8478", brick=(0.3, 0.16))
    st3 = mat("wstone3", "stone", "#6e695f", brick=(0.3, 0.3), axes=("x", "y"))
    gold = mat("gold", "metal", "#c9a868")
    for sx in (-1, 1):
        box((0.26, 0.6, 1.5), (sx * 0.9, 0, 0.75), st, bevel=0.015)
        box((0.32, 0.66, 0.1), (sx * 0.9, 0, 1.55), st3, bevel=0.01)
        box((0.32, 0.66, 0.12), (sx * 0.9, 0, 0.06), st3, bevel=0.01)
        for sy in (-1, 1):
            for dx in (-0.08, 0.08):
                box((0.1, 0.12, 0.14), (sx * 0.9 + dx, sy * 0.24, 1.67), st, bevel=0.01)   # merlons
        box((0.05, 0.04, 0.12), (sx * 0.74, -0.32, 1.0), m["iron"], bevel=0)          # lamp bracket
        box((0.07, 0.07, 0.09), (sx * 0.74, -0.35, 0.93), mat("lampglass", "glow", "#ffcf80", energy=1.6), bevel=0)
    # timber lintel with iron bands and a crest
    box((1.56, 0.5, 0.16), (0, 0, 1.3), m["beam_x"], bevel=0.01)
    for x in (-0.55, -0.2, 0.2, 0.55):
        box((0.04, 0.52, 0.17), (x, 0, 1.3), m["iron"], bevel=0)
    box((1.56, 0.56, 0.06), (0, 0, 1.41), st3, bevel=0.008)
    box((0.2, 0.03, 0.2), (0, -0.27, 1.3), gold, rot=(0, 45, 0), bevel=0.004)
    box((1.56, 0.4, 0.03), (0, 0, 0.015), mat("threshold", "stone", "#6e695f", brick=(0.2, 0.2), axes=("x", "y")), bevel=0.005)


def gate_door():
    """One door leaf, hinged at the origin, reaching along +X (0.78 m wide)."""
    m = M()
    leaf = mat("gatedoor", "planks", "#5a3c24", axes=("z", "x+y"), plank_w=0.07, plank_len=4.0)
    box((0.78, 0.05, 1.18), (0.39, 0, 0.6), leaf, bevel=0.006)
    for z in (0.24, 0.96):
        box((0.76, 0.065, 0.05), (0.38, 0, z), m["iron"], bevel=0.004)
    beam((0.03, -0.03, 0.24), (0.74, -0.03, 0.96), 0.035, m)
    sphere(0.022, (0.7, -0.04, 0.6), m["iron"], sub=1)


KINDS.update({"gate_frame": gate_frame, "gate_door": gate_door})
SIZES.update({"gate_frame": 512, "gate_door": 256})


# ---------------------------------------------------------------- building studies (role colours, silhouettes)

ROLE = {
    "mil_roof": ("shingle", "#7a2a22"), "mil_cloth": ("cloth", "#9c2a22"),
    "holy_roof": ("shingle", "#d8d0bc"), "holy_stone": ("stone", "#c8c0ae"),
    "mana_glow": ("glow", "#2ad6d0"), "lore_dome": ("metal", "#4f8a6e"),
}


def _alias(old, new, **kw):
    kind, col = ROLE[new]
    kit.MATS[old] = mat(new, kind, col, **kw)


def _drop(material_name):
    """Remove the parts made with one material (to swap a roof for something else)."""
    import bpy
    for lst in (kit.PARTS, kit.GLOW):
        keep = []
        for ob in lst:
            if ob.active_material is not None and ob.active_material.name == material_name:
                bpy.data.objects.remove(ob, do_unlink=True)
            else:
                keep.append(ob)
        lst[:] = keep


def barracks_a():
    _alias("blueroof", "mil_roof", axes=("x", "z"), tile=(0.14, 0.08))
    _alias("banner_#2f56a8", "mil_cloth")
    barracks()


def tower_a():
    _alias("blueroof", "mil_roof", axes=("x", "z"), tile=(0.12, 0.07))
    _alias("banner_#2f56a8", "mil_cloth")
    tower()


def sanctum_a():
    _alias("violetroof", "holy_roof", axes=("x+y", "z"), tile=(0.1, 0.07))
    kit.MATS["manawin"] = mat("holywin", "glow", "#ffd88a", energy=1.6)
    kit.MATS["crystal"] = mat("holycrystal", "glow", "#fff0b0", energy=2.2)
    sanctum()


def manawell_a():
    kit.MATS["manapool"] = mat("mana_glow", "glow", "#1fb8b4", energy=1.4)
    kit.MATS["rune"] = mat("manarune", "glow", "#4ff0e6", energy=1.8)
    kit.MATS["manaorb"] = mat("manaorb2", "glow", "#a0fff8", energy=2.2)
    manawell()


def lorehall_a():
    kit.MATS["dome"] = mat("lore_dome", "metal", "#4f8a6e")
    kit.MATS["slate"] = mat("loreslate", "shingle", "#3c5a4a", axes=("x", "z"), tile=(0.12, 0.07))
    lorehall()


def barracks_b():
    """Military: a fortified hall with two squat crenellated towers at the gate and war banners."""
    import math
    barracks_a()
    st = mat("bstone", "stone", "#6f6a60", brick=(0.24, 0.12))
    st3 = mat("tstone3", "stone", "#6e695f", brick=(0.3, 0.14))
    red = kit.MATS["banner_#2f56a8"]
    m = M()
    for sx in (-1, 1):
        x = sx * 0.86
        box((0.42, 0.42, 1.5), (x, -0.38, 0.75), st, bevel=0.012)
        box((0.5, 0.5, 0.08), (x, -0.38, 1.52), st3, bevel=0.01)
        for dx in (-0.17, 0.0, 0.17):
            for dy in (-0.17, 0.17):
                box((0.1, 0.1, 0.14), (x + dx, -0.38 + dy, 1.63), st3, bevel=0.008)
        box((0.06, 0.03, 0.22), (x, -0.6, 1.0), mat("slit", "plain", "#14100c"), bevel=0)
        cyl(0.02, 0.02, 1.2, (x, -0.38, 2.15), m["beam_z"], seg=6, bevel=0)
        box((0.5, 0.014, 0.3), (x + sx * 0.25, -0.38, 2.55), red, bevel=0.003)
    # crossed swords over the gate
    steel = mat("steel", "metal", "#a0a6ae")
    for a in (-35, 35):
        box((0.04, 0.02, 0.6), (-0.05, -0.47, 1.2), steel, rot=(0, a, 0), bevel=0)


def tower_b():
    """Defence: a square stone watch tower with an open, crenellated fighting top and a brazier."""
    m = M()
    st = mat("tstone", "stone", "#8a8478", brick=(0.2, 0.1))
    st3 = mat("tstone3", "stone", "#6e695f", brick=(0.3, 0.14))
    red = mat("mil_cloth", "cloth", "#9c2a22")
    box((0.9, 0.9, 0.3), (0, 0, 0.15), st3, bevel=0.02)
    box((0.7, 0.7, 2.1), (0, 0, 0.3 + 1.05), st, bevel=0.012, taper=(0.86, 0.86))
    box((0.86, 0.86, 0.12), (0, 0, 2.42), st3, bevel=0.01)
    for i in range(4):
        for j in range(4):
            if i in (0, 3) or j in (0, 3):
                if (i + j) % 2 == 0:
                    box((0.16, 0.16, 0.2), (-0.32 + i * 0.213, -0.32 + j * 0.213, 2.58), st3, bevel=0.01)
    for a in (0, 90, 180, 270):
        import math
        r = math.radians(a - 90)
        box((0.06, 0.05, 0.24), (math.cos(r) * 0.34, math.sin(r) * 0.34, 1.6), mat("slit", "plain", "#14100c"), rot=(0, 0, a), bevel=0)
    door(0, -0.36, 0.3, 0.2, 0.32)
    cyl(0.14, 0.1, 0.16, (0, 0, 2.56), m["iron"], seg=10)
    sphere(0.12, (0, 0, 2.72), mat("brazier", "glow", "#ff8a2a", energy=3.0), scale=(1, 1, 1.4), sub=1)
    mark("light", (0, 0, 2.8))
    for sx in (-1, 1):
        box((0.22, 0.014, 0.6), (sx * 0.2, -0.37, 2.0), red, bevel=0.003)
    scatter_stones(0, 0, 0.7, 0.7, 7)


def sanctum_b():
    """Holy: white stone chapel with a tall gilded spire and a ring of light."""
    import math
    sanctum_a()
    _drop("tstone")
    _drop("tstone3")
    _drop("holy_roof")
    white = mat("holy_stone", "stone", "#e2dac8", brick=(0.2, 0.1))
    white2 = mat("holy_stone2", "stone", "#cfc6b2", brick=(0.3, 0.14))
    roof = mat("holy_roof", "shingle", "#ece6d6", axes=("x+y", "z"), tile=(0.1, 0.07))
    gold = mat("gold", "metal", "#c9a868")
    cyl(0.84, 0.9, 0.18, (0, 0, 0.09), white2, seg=8, bevel=0.02)
    cyl(0.66, 0.72, 0.7, (0, 0, 0.53), white, seg=8, bevel=0.015)
    for x, y, a in _ring(8, 0.72, math.radians(22.5)):
        box((0.1, 0.16, 0.6), (x, y, 0.45), white2, rot=(0, 0, a), bevel=0.012, taper=(0.6, 1.0))
    cyl(0.0, 0.78, 0.62, (0, 0, 1.23), roof, seg=8, bevel=0)
    cyl(0.18, 0.22, 1.3, (0, 0, 1.9), white, seg=8)
    cyl(0.24, 0.24, 0.03, (0, 0, 2.55), gold, seg=8, bevel=0)
    cyl(0.0, 0.24, 1.0, (0, 0, 3.07), gold, seg=8, bevel=0)
    halo = mat("halo", "glow", "#ffe7a0", energy=2.4)
    cyl(0.5, 0.5, 0.025, (0, 0, 2.9), halo, seg=24, bevel=0, caps=False)
    for x, y, a in _ring(3, 0.98, 0.5):     # the rune stones turn to white way-stones
        box((0.1, 0.06, 0.36), (x, y, 0.18), white2, rot=(0, 3, a + 90), bevel=0.012, taper=(0.8, 0.8))


def manawell_b():
    """Mana: a big floating cyan crystal over the pool, cradled by three leaning stone horns."""
    import math
    manawell_a()
    _drop("monolith")
    _drop("manarune")
    mono = mat("monolith", "rock", "#5a5862")
    rune = mat("manarune", "glow", "#4ff0e6", energy=1.8)
    lean = 16.0
    for x, y, a in _ring(3, 0.86, math.radians(90)):
        ux, uy = x / 0.86, y / 0.86
        # tip the top toward the centre: rotate about the tangent
        rot = (lean * uy, -lean * ux, 0)
        box((0.2, 0.2, 1.7), (x - ux * 0.22, y - uy * 0.22, 0.85), mono, rot=rot, bevel=0.02, taper=(0.55, 0.55))
        box((0.05, 0.05, 0.9), (x * 0.9 - ux * 0.2, y * 0.9 - uy * 0.2, 0.95), rune, rot=rot, bevel=0)
    sphere(0.3, (0, 0, 1.5), mat("manacrystal", "glow", "#3ff2ea", energy=2.6), scale=(0.7, 0.7, 1.7), sub=1, rough=0.25)
    mark("light", (0, 0, 1.6))


def lorehall_b():
    """Research: the star tower grows a big green-copper observatory dome."""
    lorehall_a()
    _drop("lore_dome")
    import bmesh
    from kit import _obj
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=18, v_segments=10, radius=0.5)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < -0.01], context="VERTS")
    _obj("dome", bm, mat("lore_dome", "metal", "#4f8a6e"), (0.62, 0.28, 1.56), (0, 0, 0), 0, 1, 60)
    box((0.1, 0.5, 0.06), (0.62, 0.28, 2.0), mat("slit", "plain", "#14100c"), rot=(0, 30, 0), bevel=0)


# direction B is the game's look now (ke's pick): the base kinds build the reworked versions
def warehouse():
    """Storage: a long timber store on a stone plinth with wide barn doors, a hoist over the loft
    hatch and goods stacked outside."""
    m = M()
    wall = mat("storewall", "planks", "#7a5c3a", axes=("z", "x+y"), plank_w=0.08, plank_len=4.0)
    roof = mat("storeroof", "shingle", "#3a5a52", axes=("y", "z"), tile=(0.13, 0.08))
    st = mat("bstone", "stone", "#6f6a60", brick=(0.24, 0.12))
    dark = mat("belldark", "plain", "#1a1410")
    doorm = mat("storedoor", "planks", "#4e3820", axes=("z", "x"), plank_w=0.06, plank_len=4.0)
    sack = mat("sack", "cloth", "#a8936a")
    gold = mat("gold", "metal", "#c9a868")
    W, D, H = 1.3, 1.5, 0.78      # ridge runs front to back, so the gable faces the player
    y0, z0 = 0.12, 0.26
    box((W + 0.12, D + 0.12, z0), (0, y0, z0 / 2), st, bevel=0.015)
    box((W, D, H), (0, y0, z0 + H / 2), wall, bevel=0.008)
    zt = z0 + H
    front = y0 - D / 2
    for sx in (-1, 1):
        for y in (front, y0, y0 + D / 2):
            beam((sx * W / 2, y, z0), (sx * W / 2, y, zt), 0.09, m)
        for y in (front + D / 4, y0 + D / 4):          # buttress props along the sides
            beam((sx * (W / 2 + 0.16), y, 0.0), (sx * W / 2, y, zt - 0.15), 0.06, m)
    RH = 0.66
    for sy in (-1, 1):
        gable_wall(W, RH, (0, y0 + sy * D / 2, zt), wall)
        beam((-W / 2, y0 + sy * (D / 2 + 0.01), zt), (W / 2, y0 + sy * (D / 2 + 0.01), zt), 0.08, m)
    gable_roof(D + 0.3, W + 0.34, RH + 0.14, (0, y0, zt - 0.08), roof, thick=0.06, rot=(0, 0, 90), sag=0.02)
    # wide double doors, one standing open on the dark inside
    box((0.6, 0.03, 0.62), (0, front - 0.012, z0 + 0.31), dark, bevel=0)
    box((0.29, 0.04, 0.6), (-0.15, front - 0.035, z0 + 0.3), doorm, bevel=0.005)
    box((0.29, 0.04, 0.6), (0.38, front - 0.13, z0 + 0.3), doorm, rot=(0, 0, -50), bevel=0.005)
    beam((-0.28, front - 0.06, z0 + 0.04), (-0.02, front - 0.06, z0 + 0.56), 0.035, m)
    box((0.62, 0.3, 0.05), (0, front - 0.16, z0 - 0.06), m["beam_x"], rot=(12, 0, 0), bevel=0.006)   # loading ramp
    # loft hatch with a hoist and a sack on the rope
    box((0.26, 0.03, 0.26), (0, front - 0.015, zt + 0.2), dark, bevel=0)
    beam((0, front + 0.1, zt + 0.44), (0, front - 0.42, zt + 0.44), 0.07, m)
    cyl(0.008, 0.008, 0.42, (0, front - 0.36, zt + 0.22), sack, seg=5, bevel=0)
    sphere(0.1, (0, front - 0.36, zt - 0.03), sack, scale=(1, 1, 1.2), sub=1)
    # goods outside: crates, barrels, sacks, a log pile and a strongbox
    crate(-0.62, front - 0.12, 0.24, 12)
    crate(-0.85, front + 0.14, 0.2, -8)
    barrel(0.72, front - 0.08, 1.0)
    barrel(0.86, front + 0.2, 1.0)
    for x, y in ((0.86, 0.35), (0.84, 0.55), (0.9, 0.45)):
        sphere(0.1, (x, y, 0.09), sack, scale=(1.1, 0.9, 0.8), sub=1)
    log_pile(-0.86, 0.5, 3, 90)
    box((0.2, 0.13, 0.12), (-0.36, front - 0.2, 0.06), m["beam_x"], bevel=0.01)
    box((0.21, 0.14, 0.02), (-0.36, front - 0.2, 0.1), gold, bevel=0.003)


KINDS["warehouse"] = warehouse
KINDS.update({"barracks": barracks_b, "tower": tower_b, "sanctum": sanctum_b, "manawell": manawell_b, "lorehall": lorehall_b})
KINDS.update({k: globals()[k] for k in ["barracks_a", "tower_a", "sanctum_a", "manawell_a", "lorehall_a",
                                       "barracks_b", "tower_b", "sanctum_b", "manawell_b", "lorehall_b"]})


if __name__ == "__main__":
    want = [a for a in sys.argv[1:] if a in KINDS] or list(KINDS)
    os.makedirs(OUT, exist_ok=True)
    for k in want:
        kit.reset(sum(map(ord, k)))
        KINDS[k]()
        kit.finish(k, OUT, SIZES.get(k, 1024))
