import json
import math
import random
import os
import sys
from pathlib import Path

import bpy
from mathutils import Euler, Matrix, Vector

sys.path.insert(0, str(Path(__file__).parent))
import rooms
import factory
from items import Items
import land
from kit import Kit, make_materials

ROOT = Path(__file__).resolve().parent.parent
WORK = Path(sys.argv[-1])
OUT = Path(os.environ.get("WORLD_OUT", ROOT / "game/world"))
bpy.ops.wm.read_factory_settings(use_empty=True)
k = Kit(11)
r = k.r

X0, X1, Y0, Y1, H = -22.0, 22.0, -10.0, 10.0, 9.0
BAY = 5.5
HOLE = (11.0, 16.5, -2.5, 5.0)
S, P, O, F, G, B = "shell", "props", "outside", "shell_leaf", "shell_glass", "floor"
GROUND, WILD, CROWN = "ground", "outside_leaf", "crown_leaf"
CROWNS = []
grow = random.Random(77)
plan = rooms.load(ROOT / "game/world/plan.json")
HALL = plan["rooms"][0]
YARD = next(q for q in plan["rooms"] if q["outdoor"])
INDOOR = [q for q in plan["rooms"] if not q["outdoor"]]
FIRST = INDOOR[1]
SITE = (min(q["x0"] for q in INDOOR) - 16, min(YARD["y0"], min(q["y0"] for q in INDOOR)) - 12, max(q["x1"] for q in INDOOR) + 12, max(q["y1"] for q in INDOOR) + 12)
CLIMB = next(d for d in plan["doors"] if d["kind"] == "climb")
factory.setup(plan, OUT)
hall_items = [i for i in plan["items"] if i["room"] == HALL["id"]]


def clear(x, y, pad):
    for i in plan["items"]:
        a = rooms.footprint(i, pad)
        if a[0] < x < a[2] and a[1] < y < a[3]:
            return False
    return all(math.hypot(x - s["x"], y - s["y"]) > pad + .4 for s in plan["spots"])


def built(x, y, pad=0.0):
    return any(q["x0"] - pad < x < q["x1"] + pad and q["y0"] - pad < y < q["y1"] + pad for q in INDOOR)


def window(cx, y, z0, z1, w, cols, rows, axis="x", broken=0.12, mat="dark", sash=True):
    def at(u, d, z):
        return (cx + u, y + d, z) if axis == "x" else (y + d, cx + u, z)

    def size(u, d, z):
        return (u, d, z) if axis == "x" else (d, u, z)

    pw, ph = w / cols, (z1 - z0) / rows
    for i in range(cols + 1):
        t = 0.09 if i in (0, cols) or (sash and i % 3 == 0) else 0.045
        k.box(S, at(-w / 2 + i * pw, 0, (z0 + z1) / 2), size(t, 0.07, z1 - z0), mat, skip="z+ z-")
    for j in range(rows + 1):
        t = 0.09 if j in (0, rows) else 0.045
        k.box(S, at(0, 0, z0 + j * ph), size(w, 0.06, t), mat)
    for i in range(cols):
        for j in range(rows):
            if r.random() < broken:
                continue
            c = r.randrange(16)
            u, v = (c % 4) / 4, (c // 4) / 4
            x0, x1 = -w / 2 + i * pw, -w / 2 + (i + 1) * pw
            a, b = z0 + j * ph, z0 + (j + 1) * ph
            pts = [at(x0, 0, a), at(x1, 0, a), at(x1, 0, b), at(x0, 0, b)]
            uv = [(u, v), (u + 0.25, v), (u + 0.25, v + 0.25), (u, v + 0.25)]
            if r.random() < 0.10:
                drop = r.randrange(4)
                pts.pop(drop)
                uv.pop(drop)
            k.face(G, pts, uv, "panes", r.uniform(0.8, 1.05))


def tilted_sash(cx, y, z, w, h, ang):
    m = Matrix.Translation((cx, y, z)) @ Euler((ang, 0, 0)).to_matrix().to_4x4()
    for sx in (-1, 0, 1):
        k.box(S, (sx * w / 2, 0, -h / 2), (0.05, 0.05, h), "dark", parent=m)
    for sz in (0, 0.5, 1):
        k.box(S, (0, 0, -h * sz), (w, 0.05, 0.05), "dark", parent=m)
    for a in (-w / 2, 0):
        for b in (-h, -h / 2):
            pts = [m @ Vector(q) for q in ((a, 0, b), (a + w / 2, 0, b), (a + w / 2, 0, b + h / 2), (a, 0, b + h / 2))]
            c = r.randrange(16)
            u, v = (c % 4) / 4, (c // 4) / 4
            k.face(G, pts, [(u, v), (u + .25, v), (u + .25, v + .25), (u, v + .25)], "panes", 1.0)


def shell():
    n = 11
    for i in range(16):
        for j in range(8):
            w, d = (X1 - X0) / 16, (Y1 - Y0) / 8
            x, y = X0 + (i + .5) * w, Y0 + (j + .5) * d
            pts = [(x - w / 2, y - d / 2, 0), (x + w / 2, y - d / 2, 0), (x + w / 2, y + d / 2, 0), (x - w / 2, y + d / 2, 0)]
            k.face(B, pts, [(p[0] / 4, p[1] / 4) for p in pts], "floor", 1.0)
    bays = 8
    for b in range(bays):
        cx = X0 + (b + .5) * BAY
        lower = {"y+": "corrugated" if b % 3 else "plaster", "y-": "brick"}
        k.box(S, (cx, Y0 - .2, .55), (BAY, .4, 1.1), "concrete", faces=lower, tint=1.0, skip="z-")
        k.box(S, (cx, Y0 - .2, 8.55), (BAY, .4, 1.9), "concrete", faces={"y-": "brick", "y+": "plaster"}, tint=.95)
        k.box(S, (cx, Y0 - .15, 1.13), (BAY - .9, .6, .08), "concrete")
        k.box(S, (cx, Y0 - .1, 3.02), (BAY - .9, .22, .24), "concrete")
        if abs(cx - CLIMB["x"]) < BAY / 2:
            k.box(S, (cx - 1.9, Y0 - .5, 1.95), (.9, .06, 1.6), "steel", rot=(0, 0, .9), tint=.9)
        else:
            window(cx, Y0 - .12, 1.17, 2.9, 4.6, 11, 4, broken=.10, mat="steel", sash=False)
        window(cx, Y0 - .12, 3.14, 7.6, 4.6, 6, 5, broken=.16 if b not in (2, 5) else .42)
        if b in (1, 4, 6):
            tilted_sash(cx + r.choice((-.8, .8)), Y0 + .05, 7.5, 1.5, 1.7, r.uniform(.45, .8))
    for b in range(bays + 1):
        x = X0 + b * BAY
        x = min(max(x, X0 + .3), X1 - .3)
        for y, out in ((Y0, -1), (Y1, 1)):
            k.box(S, (x, y - out * .15, H / 2), (.9, 1.1, H), "concrete", tint=r.uniform(.85, 1), skip="z- z+", faces={"y-" if out < 0 else "y+": "brick"})
            k.box(S, (x, y - out * .45, .5), (1.0, .7, 1.0), "concrete", tint=.7, skip="z-")
        if not HOLE[0] - .5 < x < HOLE[1] + .5 or b == bays:
            k.box(S, (x, 0, H - .35), (.55, Y1 - Y0, .8), "ceiling", tint=1.05, skip="z+")
        else:
            k.box(S, (x, Y0 + 3.6, H - .35), (.55, 7.2, .8), "ceiling", tint=1.05, skip="z+")
            k.box(S, (x, 7.6, H - .35), (.55, 4.8, .8), "ceiling", tint=1.05, skip="z+")
            for q in range(4):
                k.tube(S, (x + r.uniform(-.2, .2), Y0 + 7.1, H - .5 + .12 * q), (x + r.uniform(-.5, .5), Y0 + 7.9 + r.random(), H - .9 + .1 * q), .015, "rust", 4)
    for i in range(16):
        for j in range(8):
            w, d = 2.75, 2.5
            x, y = X0 + (i + .5) * w, Y0 + (j + .5) * d
            if HOLE[0] < x < HOLE[1] and HOLE[2] < y < HOLE[3]:
                continue
            chim = abs(x + 11) < 1.5 and abs(y) < 2.4
            if chim:
                continue
            k.box(S, (x, y, H + .15), (w, d, .3), "ceiling", faces={"z+": "gravel"}, tint=r.uniform(.72, 1.08), tile=3.6)
            k.box(S, (x - w / 2, y, H - .07), (.12, d, .16), "ceiling", tint=.85, skip="z+")
    for j in range(1, 8):
        y = Y0 + j * 2.5
        if HOLE[2] < y < HOLE[3]:
            k.box(S, ((X0 + HOLE[0]) / 2, y, H - .06), (HOLE[0] - X0, .1, .14), "ceiling", tint=.85)
            k.box(S, ((X1 + HOLE[1]) / 2, y, H - .06), (X1 - HOLE[1], .1, .14), "ceiling", tint=.85)
        else:
            k.box(S, (0, y, H - .06), (X1 - X0, .1, .14), "ceiling", tint=.85)

    for b in range(bays):
        cx = X0 + (b + .5) * BAY
        k.box(S, (cx, Y1 + .2, 2.9), (BAY, .4, 5.8), "plaster", faces={"y+": "brick"}, tint=r.uniform(.9, 1), skip="z-")
        k.box(S, (cx, Y1 + .2, 8.65), (BAY, .4, 1.7), "plaster", faces={"y+": "brick"}, tint=.95)
        window(cx, Y1 + .12, 5.8, 7.8, 4.6, 6, 2, broken=.08)
    for x, side in ((X0 - .2, "x+"), (X1 - .2, "x-")):
        east = x > 0
        f = {"x+": "brick", "x-": "brick", side: "plaster" if east else "brick"}
        for y, w, z0, z1 in (((-8.6, 3.2, 0, 9.3), (-3.55, 1.1, 0, 9.3), (3.55, 1.1, 0, 9.3), (8.6, 3.2, 0, 9.3), (0, 6, 5, 9.3), (-5.55, 2.9, 0, 2.4), (5.55, 2.9, 0, 2.4), (-5.55, 2.9, 7, 9.3), (5.55, 2.9, 7, 9.3)) if east else
                             ((-8.6, 3.2, 0, 9.3), (-3.1, 1.8, 0, 9.3), (3.1, 1.8, 0, 9.3), (8.6, 3.2, 0, 9.3), (0, 4.4, 0, 4.4), (0, 4.4, 7.6, 9.3), (-5.5, 3, 0, 4.4), (5.5, 3, 0, 4.4), (-5.5, 3, 7.6, 9.3), (5.5, 3, 7.6, 9.3))):
            k.box(S, (x, y, (z0 + z1) / 2), (.4, w, z1 - z0), "brick", faces=f, tint=.95, skip="z-")
        for y, w, z0, z1 in ((-5.55, 2.9, 2.4, 7), (5.55, 2.9, 2.4, 7)) if east else ((0, 4.4, 4.4, 7.6), (-5.5, 3, 4.4, 7.6), (5.5, 3, 4.4, 7.6)):
            window(y, x, z0, z1, w, 4 if w < 4 else 6, 5 if east else 4, axis="y", broken=.15)
    k.box(S, (X1 - .2, 0, 5.05), (.6, 6.4, .3), "rust")
    k.box(P, (X1 - .5, 4.6, 2.45), (.12, 3.1, 4.8), "corrugated", tint=1.0)
    k.box(P, (X1 - 1.1, -4.3, 2.4), (.12, 3.0, 4.7), "corrugated", rot=(0, .06, .35), tint=.9)


def tank(x, y, s=1.0):
    k.lathe(P, (x, y, 0), [(.28, 2.1), (.32, 2.5), (2.1, 4.9), (2.15, 5.0), (2.15, 7.6), (1.9, 8.0), (.6, 8.25)], "teal", 18, tint=r.uniform(.8, 1.05))
    k.lathe(P, (x, y, 0), [(2.2, 4.86), (2.26, 4.92), (2.26, 5.06), (2.2, 5.1)], "rust", 18, cap=(False, False))
    k.tube(P, (x, y, 2.15), (x, y, 1.4), .16, "rust", 8)
    legs = [(x + a * 1.65, y + b * 1.65) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    for lx, ly in legs:
        k.box(P, (lx, ly, .22), (.8, .8, .44), "concrete", tint=.8, skip="z-")
        k.tube(P, (lx, ly, .44), (lx, ly, 5.0), .13, "teal", 10, tint=1.1)
    for (ax, ay), (bx, by) in zip(legs, legs[1:] + legs[:1]):
        k.bar(P, (ax, ay, .8), (bx, by, 3.1), .1, .05, "teal", 1.0)
        k.bar(P, (bx, by, .8), (ax, ay, 3.1), .1, .05, "teal", .9)
        k.bar(P, (ax, ay, 3.3), (bx, by, 3.3), .16, .12, "teal", .9)


def crate(x, y, z, yaw, s=(1.1, .7, .42), tilt=(0, 0), full=False, mat="crate"):
    m = Matrix.Translation((x, y, z)) @ Euler((tilt[0], tilt[1], yaw)).to_matrix().to_4x4()
    w, d, h = s
    t, c = .035, r.uniform(.6, 1.05)
    k.box(P, (0, 0, t / 2), (w, d, t), mat, parent=m, tint=c * .8)
    for q in (0, 1):
        z0 = h * (.27 + .48 * q)
        for sy in (-1, 1):
            k.box(P, (0, sy * (d / 2 - t / 2), z0), (w, t, h * .43), mat, parent=m, tint=c * r.uniform(.8, 1.1))
        for sx in (-1, 1):
            k.box(P, (sx * (w / 2 - t / 2), 0, z0), (t, d - 2 * t, h * .43), mat, parent=m, tint=c * r.uniform(.8, 1.1))
    if full:
        for _ in range(9):
            bottle((m @ Vector((r.uniform(-.4, .4) * w, r.uniform(-.35, .35) * d, t))), r.uniform(.8, 1.1))


GLASS_TINTS = [(.16, .42, .24), (.42, .26, .10), (.5, .62, .56), (.14, .30, .36)]


def bottle(at, s=1.0, rot=(0, 0, 0)):
    k.lathe(P, tuple(at), [(.045 * s, 0), (.048 * s, .17 * s), (.018 * s, .24 * s), (.018 * s, .30 * s)], "steel", 6, rot, r.choice(GLASS_TINTS), cap=(True, True))


def pallet(x, y, z, yaw, tilt=(0, 0)):
    m = Matrix.Translation((x, y, z)) @ Euler((tilt[0], tilt[1], yaw)).to_matrix().to_4x4()
    for i in range(7):
        k.box(P, (-.54 + .18 * i, 0, .13), (.12, .95, .022), "board", parent=m, tint=r.uniform(.9, 1.4))
    for sy in (-.42, 0, .42):
        k.box(P, (0, sy, .06), (1.2, .09, .1), "board", parent=m)


def barrel(x, y, mat, lying=False, yaw=0.0):
    prof = [(.29, 0), (.30, .02), (.29, .04), (.29, .28), (.305, .30), (.29, .32), (.29, .57), (.305, .59), (.29, .61), (.29, .86), (.30, .88)]
    k.lathe(P, (x, y, .3 if lying else 0), prof, mat, 14, (math.pi / 2, 0, yaw) if lying else (0, 0, yaw), cap=(True, lying or r.random() < .5))


def shelf(x, y, yaw, w=3.0):
    m = Matrix.Translation((x, y, 0)) @ Euler((0, 0, yaw)).to_matrix().to_4x4()
    for sx in (-w / 2, 0, w / 2):
        for sy in (-.25, .25):
            k.box(P, (sx, sy, 1.15), (.05, .05, 2.3), "blue", parent=m, tint=.6)
    for i in range(5):
        z = .15 + i * .5
        k.box(P, (0, 0, z), (w, .56, .035), "board", parent=m, tint=.8)
        n = 0
        while n < 12:
            q = m @ Vector((r.uniform(-w / 2 + .1, w / 2 - .1), r.uniform(-.18, .18), z + .02))
            if r.random() < .75:
                bottle(q, r.uniform(.8, 1.2))
            else:
                k.box(P, q + Vector((0, 0, .1)), (.26, .22, .2), r.choice(("crate", "rust", "steel")), rot=(0, 0, r.random() * 3))
            n += 1


def bench(x, y, yaw):
    m = Matrix.Translation((x, y, 0)) @ Euler((0, 0, yaw)).to_matrix().to_4x4()
    k.box(P, (0, 0, .86), (2.6, .85, .08), "wood", parent=m)
    k.box(P, (0, 0, .25), (2.4, .7, .04), "wood", parent=m, tint=.7)
    for sx in (-1.15, 1.15):
        for sy in (-.35, .35):
            k.box(P, (sx, sy, .42), (.09, .09, .84), "steel", parent=m, tint=.6)
    for _ in range(10):
        q = m @ Vector((r.uniform(-1.2, 1.2), r.uniform(-.35, .35), .9))
        if r.random() < .5:
            bottle(q)
        else:
            s = r.uniform(.08, .28)
            k.box(P, q + Vector((0, 0, s / 2)), (s * 1.4, s, s), r.choice(("steel", "rust", "yellow", "crate")), rot=(0, 0, r.random() * 3))


def furnace(x, y):
    k.lathe(P, (x, y, 0), [(4.6, 0), (4.6, .32), (4.45, .36), (0, .36)], "rust", 28, tint=.7, cap=(False, False))
    k.lathe(P, (x, y, .36), [(2.3, 0), (2.3, .5), (2.15, .55), (2.15, 1.5), (2.4, 1.6), (2.4, 1.85), (1.9, 2.1), (1.0, 2.5)], "plaster", 14, tint=1.0)
    for i in range(14):
        a = math.tau * (i + .5) / 14
        c = Vector((x + 2.16 * math.cos(a), y + 2.16 * math.sin(a), 1.35))
        k.box(P, c, (.12, .5, .62), "dark", rot=(0, 0, a), tint=.18)
        k.box(P, (x + 2.4 * math.cos(a), y + 2.4 * math.sin(a), .95), (.5, .7, .06), "rust", rot=(0, 0, a))
        e = math.tau * i / 14
        k.box(P, (x + 2.28 * math.cos(e), y + 2.28 * math.sin(e), 1.2), (.14, .16, 1.7), "steel", rot=(0, 0, e), tint=.8)
    for dy in (-.75, .75):
        k.lathe(P, (x, y + dy, 2.6), [(.55, 0), (.55, 3.3), (.6, 3.32), (.6, 3.44), (.55, 3.46), (.55, 11)], "rust", 14, tint=1.25)
    seg = 26
    ring = [(x + 5.0 * math.cos(math.tau * i / seg), y + 5.0 * math.sin(math.tau * i / seg), 4.3) for i in range(seg + 1)]
    k.path(P, ring[:20], .3, "steel", 10, 1.15)
    for i in range(0, 20, 3):
        px, py, pz = ring[i]
        k.tube(P, (px, py, pz + .3), (px, py, H), .015, "rust", 4)
        a = math.tau * i / seg
        k.tube(P, (px, py, pz - .2), (x + 3.6 * math.cos(a), y + 3.6 * math.sin(a), 2.9), .09, "rust", 6)
    k.tube(P, (x + 5, y, 4.3), (x + 1.2, y, 3.1), .24, "steel", 10)


def conveyor(x0, x1, y):
    for sy in (-.6, .6):
        k.box(P, ((x0 + x1) / 2, y + sy, .86), (x1 - x0, .08, .2), "yellow", tint=.75)
    n = int((x1 - x0) / .42)
    for i in range(n):
        if r.random() < .07:
            continue
        x = x0 + .2 + i * .42
        k.tube(P, (x, y - .56, .9), (x, y + .56, .9), .06, "steel", 8, tint=r.uniform(.8, 1.2))
    for i in range(int((x1 - x0) / 2.2) + 1):
        x = x0 + .1 + i * 2.2
        for sy in (-.6, .6):
            k.box(P, (x, y + sy, .4), (.1, .1, .8), "dark", tint=.9, skip="z-")
        k.box(P, (x, y, .25), (.06, 1.2, .06), "dark")
    for _ in range(26):
        x, yaw = r.uniform(x0, x1), r.random() * 3
        k.box(P, (x, y + r.uniform(-.4, .4), .975), (r.uniform(.2, .5), r.uniform(.15, .4), .012), "steel", rot=(0, 0, yaw), tint=r.choice(GLASS_TINTS))


def mezzanine():
    z, x1 = 3.4, -17.4
    k.box(P, ((X0 + x1) / 2, 0, z), (x1 - X0, 19.6, .14), "steel", tint=.7)
    k.box(P, (x1, 0, z - .15), (.16, 19.6, .32), "yellow", tint=.7)
    for y in (-9, -4.5, 4.5, 9):
        k.box(P, (x1 - .1, y, z / 2), (.2, .2, z), "yellow", tint=.7, skip="z-")
    for y0, y1 in ((-9.7, -6.6), (-5.6, 9.7)):
        for h in (.55, 1.05):
            k.tube(P, (x1, y0, z + h), (x1, y1, z + h), .025, "yellow", 6, tint=.9)
        n = int((y1 - y0) / 1.5)
        for i in range(n + 1):
            y = y0 + (y1 - y0) * i / n
            k.tube(P, (x1, y, z), (x1, y, z + 1.05), .025, "yellow", 6, tint=.9)
    for sy in (-6.4, -5.8):
        k.tube(P, (x1 + .12, sy, 0), (x1 + .12, sy, z + 1.1), .03, "yellow", 6, tint=1.0)
    for i in range(12):
        k.tube(P, (x1 + .12, -6.4, .3 + i * .28), (x1 + .12, -5.8, .3 + i * .28), .018, "yellow", 6, tint=1.0)
    for i, (y, w) in enumerate(((-7.6, 1.2), (2.4, 1.2), (3.8, 1.0))):
        k.box(P, (X0 + .7, y, z + 1.05), (.6, w, 1.95), "blue" if i % 2 else "steel", tint=.8)
    k.box(P, (-19.4, 6.6, z + .45), (1.5, .8, .75), "wood")
    k.box(P, (-20.6, 0, 1.5), (2.0, 5.0, 3.0), "blue", tint=.75, skip="z-")
    k.box(P, (-19.58, .8, 1.15), (.05, 1.3, 2.3), "dark", tint=.8)


def overhead():
    for y, z, rr, mat in ((-8.4, 7.9, .22, "rust"), (-7.7, 7.6, .13, "steel"), (3.9, 7.7, .26, "steel"), (4.7, 7.95, .12, "teal"), (8.7, 7.9, .2, "rust")):
        x0, x1 = -16.8, 10.4 if -2.5 < y < 5 else X1 - .5
        k.tube(P, (x0, y, z), (x1, y, z), rr, mat, 10, tint=r.uniform(.95, 1.2))
        for i in range(int((x1 - x0) / 2.75)):
            x = x0 + 1 + i * 2.75
            k.tube(P, (x, y, z + rr), (x, y, H), .014, "dark", 4)
            k.box(P, (x + 1.2, y, z), (.08, rr * 2 + .08, rr * 2 + .08), mat, tint=.85)
    for x, y0, y1, z, rr in ((-5.6, -8.4, 3.9, 7.35, .15), (4.4, -8.4, 8.7, 7.3, .18), (-14.6, -7.7, 8.7, 7.2, .16)):
        k.tube(P, (x, y0, z), (x, y1, z), rr, "rust", 9, tint=1.15)
        k.tube(P, (x, y0, z), (x, y0, z + .5), rr, "rust", 9)
        k.tube(P, (x, y1, z), (x, y1, z + .6), rr, "rust", 9)
    for x, y in ((-5.6, -3.2), (4.4, 1.0), (-14.6, 5.4)):
        k.tube(P, (x, y, 7.3), (x, y, 5.1), .1, "steel", 8, tint=1.1)
        k.lathe(P, (x, y, 4.9), [(.3, 0), (.26, .06), (.1, .24)], "rust", 12, tint=1.0)
    for s in (-1, 1):
        k.bar(P, (-16, s * 9.0, 6.9), (-6.5, s * 1.5, 8.5), .12, .16, "rust", 1.0)
    seg = 30
    ring = [(-11 + 6.6 * math.cos(math.tau * i / seg), 6.6 * math.sin(math.tau * i / seg), 6.1) for i in range(seg + 1)]
    k.path(P, ring[2:24], .11, "rust", 8, 1.15)
    for i in range(2, 24, 4):
        k.tube(P, ring[i], (ring[i][0], ring[i][1], H), .02, "dark", 4)


def clutter():
    base = [(-13.6, -7.5), (-3.0, -7.4), (5.6, -7.6)]
    for cx, cy in base:
        if not clear(cx, cy, 1.6):
            continue
        for _ in range(3):
            pallet(cx + r.uniform(-1.3, 1.3), cy + r.uniform(-.7, .5), 0, r.uniform(-.4, .4))
        for i in range(11):
            lvl = 0 if i < 5 else (1 if i < 9 else 2)
            crate(cx + r.uniform(-1.7, 1.7) * (1 - .25 * lvl), cy + r.uniform(-.9, .5), .15 + .43 * lvl, r.uniform(-.35, .35) + (r.random() < .2) * 1.2,
                  tilt=(r.uniform(-.12, .12) * lvl, r.uniform(-.2, .2) * lvl), full=lvl and r.random() < .5)
        crate(cx + 2.4, cy + .9, .3, r.random() * 3, tilt=(r.uniform(.8, 1.2), 0))
    for _ in range(46):
        x, y = r.uniform(-14, 9), r.uniform(-9, -4.2)
        if not clear(x, y, .1):
            continue
        k.box(P, (x, y, .03), (r.uniform(.2, .7), r.uniform(.15, .5), .02), r.choice(("concrete", "steel", "board")), rot=(r.uniform(-.1, .1), r.uniform(-.1, .1), r.random() * 3), tint=r.uniform(.6, 1.1))
    for _ in range(26):
        x, y = r.uniform(-15, 20), r.uniform(-9, 4)
        k.box(P, (x, y, .03), (r.uniform(.9, 2.4), .09, .03), "board", rot=(0, r.uniform(-.03, .03), r.random() * 3), tint=r.uniform(.6, 1.1))
    if clear(17.6, -8.4, 1.4):
        k.box(P, (17.6, -8.4, .65), (2.6, 1.3, 1.3), "yellow", tint=.95)
    for s in (-1, 1):
        k.bar(P, (3.2 + s * .05, 8.9, .1), (3.2 + s * .55, 8.9, 1.9), .08, .08, "wood")
        k.bar(P, (6.2 + s * .05, 8.9, .1), (6.2 + s * .55, 8.9, 1.9), .08, .08, "wood")
    for y in (8.6, 9.3):
        for z, rr in ((6.4 if y > 9 else 5.3, .14),):
            k.tube(P, (X0 + .4, y + .15, z), (10.6, y + .15, z), rr, r.choice(("rust", "steel")), 8, tint=1.1)
    for x in (-7.8, -1.0, 7.6):
        y = r.uniform(-4.5, 1)
        pts = [(x, y, H), (x + .02, y, 3.0)]
        n = 34
        for i in range(n):
            z = H - .4 - i * .16
            k.box(P, (x, y, z), (.075, .025, .17), "rust", rot=(0, 0, (i % 2) * math.pi / 2), tint=.8)
        k.lathe(P, (x, y, H - .4 - n * .16 - .22), [(.02, 0), (.12, .05), (.12, .16), (.03, .24)], "rust", 8)
    for x in (-5.5, 2.5):
        for y in (-3.4, 3.4):
            m = Matrix.Translation((x, y, 6.6)) @ Euler((0, r.uniform(-.05, .05), 0)).to_matrix().to_4x4()
            k.box(P, (0, 0, 0), (3.2, .28, .12), "steel", parent=m, tint=1.2)
            for s in (-1.3, 1.3):
                k.tube(P, m @ Vector((s, 0, 0)), (x + s, y, H), .01, "dark", 4)


def rubble():
    cx, cy = 13.7, 1.2
    for _ in range(46):
        a, d = r.random() * math.tau, 3.1 * math.sqrt(r.random())
        s = r.uniform(.25, 1.1) * (1.25 - d / 4)
        k.box(P, (cx + d * math.cos(a), cy + d * math.sin(a) * 1.1, max(.05, .75 * (1 - d / 3.2)) * r.random()), (s, s * r.uniform(.5, 1), .22), r.choice(("concrete", "ceiling", "concrete", "moss")), rot=(r.uniform(-.5, .5), r.uniform(-.5, .5), r.random() * 3), tint=r.uniform(.7, 1.1))
    k.lathe(P, (cx, cy, 0), [(3.6, 0), (2.6, .22), (1.3, .48), (0, .6)], "dirt", 16, cap=(False, False), tint=.9)
    k.box(P, (cx - 1.9, cy - 1.7, 1.7), (.5, .7, 4.2), "ceiling", rot=(.5, .75, .4))
    for _ in range(9):
        a = r.random() * math.tau
        k.tube(P, (cx + 2 * math.cos(a), cy + 2 * math.sin(a), .1), (cx + 2.6 * math.cos(a + .3), cy + 2.6 * math.sin(a + .3), r.uniform(.5, 1.6)), .014, "rust", 4)
    tree(cx + .3, cy + .2, 6.4, .10, 1.9, 13, P, None, F)
    for _ in range(80):
        a, d = r.random() * math.tau, 3.6 * math.sqrt(r.random())
        x, y, z = cx + d * math.cos(a), cy + d * math.sin(a), max(0, .5 * (1 - d / 3.4))
        plant(x, y, z, r.choice(("grass", "grass", "fern")), r.uniform(.5, 1.0))


def plant(x, y, z, mat, s, leaf=F):
    n = 2 if mat == "grass" else 3
    a = r.random() * 3
    t = r.uniform(.75, 1.15)
    for i in range(n):
        k.card(leaf, (x, y, z - .03), s * 1.25, s, mat, a + math.pi * i / n, r.uniform(-.15, .15), tint=t)


def tree(x, y, h, rad, crown, cards, group=O, lean=None, leaf=WILD):
    lean = lean or (r.uniform(-.06, .06), r.uniform(-.06, .06))
    pts, n = [], 6
    for i in range(n + 1):
        t = i / n
        pts.append(Vector((x + lean[0] * h * t * t + r.uniform(-.06, .06) * t, y + lean[1] * h * t * t + r.uniform(-.06, .06) * t, h * t - .1)))
    for i in range(n):
        d = pts[i + 1] - pts[i]
        q = d.to_track_quat("Z", "Y").to_euler()
        k.lathe(group, pts[i], [(rad * (1.25 if i == 0 else 1 - .8 * i / n), 0), (rad * (1 - .8 * (i + 1) / n), d.length)], "bark", 7, tuple(q), .9, (False, False))
    tips, boughs = [], []
    for i in range(10):
        t = .32 + .066 * i + r.uniform(-.03, .03)
        b = pts[0].lerp(pts[-1], t)
        a = i * 2.4 + r.uniform(-.4, .4)
        e = b + Vector((math.cos(a), math.sin(a), r.uniform(.2, .6))) * crown * (1.25 - .75 * t) * r.uniform(.75, 1.1)
        k.tube(group, b, e, rad * .28, "bark", 4, .8, (False, False))
        tips += [e, b.lerp(e, .6)]
        boughs.append((b, e, t))
    tips.append(pts[-1])
    for q in range(cards * 2):
        c = tips[q % len(tips)] + Vector((r.gauss(0, .3), r.gauss(0, .3), r.gauss(0, .3))) * crown * .55
        s = crown * r.uniform(.55, .95)
        turn = r.random() * math.tau, r.uniform(-1.3, 1.3), r.uniform(-.6, .6)
        shade = r.uniform(.6, .8)
        if leaf != WILD:
            k.card(leaf, c, s, s, "leaves", *turn, base=False, tint=shade + .4 * (c.z - pts[0].z) / h)
    if leaf == WILD and not k.mute:
        dress(pts, boughs, h, rad, crown)


def dress(pts, boughs, h, rad, crown):
    g = grow
    hanging = g.random() < .45
    for b, e, t in boughs:
        way = (e - b).normalized()
        for j in range(4):
            q = .30 + .23 * j
            out = (way + Vector((g.uniform(-.75, .75), g.uniform(-.75, .75), g.uniform(-.30, .55)))).normalized()
            size = crown * g.uniform(.50, .78) * (1.15 - .4 * t)
            spin = g.uniform(-.5, .5)
            light = .52 + .30 * q + .22 * t + g.uniform(-.06, .06)
            for turn in (0, 1.45):
                k.frond(CROWN, b.lerp(e, q), out, size, size, spin + turn, "spray", light)
        if hanging or g.random() < .18:
            for q in (.55, .95):
                at = b.lerp(e, q)
                drop = min(g.uniform(.45, .95) * crown, at.z - pts[0].z - .9)
                if drop > .5:
                    k.frond(CROWN, at, (g.uniform(-.06, .06), g.uniform(-.06, .06), -1), g.uniform(.5, .8) * crown, drop, g.random() * 3, "strands", .70 + .25 * q, True)
    for j in range(6):
        a = j * 1.05
        size = crown * g.uniform(.6, .8)
        k.frond(CROWN, pts[-2].lerp(pts[-1], g.random()), (math.cos(a), math.sin(a), g.uniform(.5, 1.6)), size, size, g.random(), "spray", g.uniform(.95, 1.1))
    if g.random() < .5:
        for j in range(5):
            z = g.uniform(.25, .5) * h * .8
            spot, a = pts[0].lerp(pts[-1], z / h), j * 1.26 + g.random()
            side = Vector((math.cos(a), math.sin(a), 0)) * rad * 1.02
            k.frond(CROWN, spot + side, (0, 0, -1), rad * g.uniform(3.2, 4.6), z * g.uniform(.6, .98), math.atan2(side.x, side.y), "ivy", g.uniform(.5, .75), True)
    middle = pts[0].lerp(pts[-1], .68)
    CROWNS.append([round(middle.x, 2), round(middle.y, 2), round(middle.z, 2), round(crown * 1.2, 2)])


def gate():
    x0, x1, y = FIRST["x0"], FIRST["x1"], FIRST["y0"]
    best = None
    for i in range(int((x1 - x0 - 6) / .25)):
        c = x0 + 3 + i * .25
        near = [abs(q["x"] - c) - (q["w"] + q["d"]) / 2 for q in plan["items"] if q["room"] == FIRST["id"] and q["y"] < y + 3.4]
        near += [abs(d["x"] - c) - 2 for d in plan["doors"] if FIRST["id"] in (d["a"], d["b"]) and d["along"] == "x" and abs(d["y"] - y) < .1]
        room = min(near + [3.0]) - abs(c - (x0 + 9)) * .02
        if best is None or room > best[0]:
            best = (room, c)
    d = dict(a=FIRST["id"], b=YARD["id"], kind="door", x=best[1], y=y, along="x", w=3.6)
    plan["doors"].append(d)
    return d


GATE = gate()


def height(x, y):
    near = min((max(q["x0"] - x, x - q["x1"], q["y0"] - y, y - q["y1"], 0) for q in INDOOR), default=9)
    bump = .10 * math.sin(x * .6) * math.cos(y * .45) + .02 * math.sin(x * 1.7 + y)
    on = YARD["x0"] < x < YARD["x1"] and YARD["y0"] < y < YARD["y1"]
    return land.carve(bump * min(1, near / 4) * (.25 if on else 1) + land.roll(x, y, SITE) - .05, x, y)


GAPS = ((SITE[0], -16.8, 3.2), (SITE[0], land.creek(SITE[0]), 4.5), (SITE[2], land.creek(SITE[2]), 4.5), (SITE[0], 80, 3.4), (30, SITE[1], 3.0), (60, SITE[3], 3.4), (SITE[2], 40, 3.4))


def camp(x, y, pad):
    return min(math.hypot(x - q[0], y - q[1]) for q in (land.CHILL, land.TENT)) < pad


def outside():
    c = 2.0
    pad = 26
    state = r.getstate()
    xs = range(int((SITE[0] - pad) // c), int((SITE[2] + pad) // c) + 1)
    ys = range(int((SITE[1] - pad) // c), int((SITE[3] + pad) // c) + 1)
    ty = YARD["y0"] + 3.2
    end = X1 + 5
    k.mute = True
    for i in xs:
        for j in ys:
            x, y = i * c, j * c
            if any(q["x0"] < x and x + c < q["x1"] and q["y0"] < y and y + c < q["y1"] for q in INDOOR):
                continue
            r.uniform(.94, 1.06)
    k.mute = False
    own = random.Random(5)
    for i in range(int((SITE[0] - 8) // c), int((SITE[2] + 8) // c) + 1):
        for j in range(int((SITE[1] - 8) // c), int((SITE[3] + 8) // c) + 1):
            x, y = i * c, j * c
            if any(q["x0"] < x and x + c < q["x1"] and q["y0"] < y and y + c < q["y1"] for q in INDOOR):
                continue
            n = 3 if abs(y + 1 - land.creek(x + 1)) < 5 else 1
            for u in range(n):
                for v in range(n):
                    e = c / n
                    px, py = x + u * e, y + v * e
                    pts = [(px + a, py + b, height(px + a, py + b)) for a, b in ((0, 0), (e, 0), (e, e), (0, e))]
                    wet = land.creek_distance(px + e / 2, py + e / 2) < 1.9
                    m = "gravel" if wet or abs(y + 1 - ty) < 3 and x < end else "ground"
                    k.face(GROUND, pts, [(p[0] / 3, p[1] / 3) for p in pts], m, own.uniform(.94, 1.06) * (.6 if wet else 1))
    for x in range(-4, 6):
        k.box(O, (x * 4.4, -12.0, -.13), (4.36, 3.0, .3), "cement", rot=(r.uniform(-.008, .008), r.uniform(-.008, .008), 0), tint=r.uniform(.85, 1.05))
    gx, gy = GATE["x"], FIRST["y0"]
    for i in range(-2, 4):
        for j in range(3):
            if (i, j) in ((3, 0), (-2, 2), (2, 2)) or gx + i * 4.1 < X1 + 2.4:
                continue
            k.box(O, (gx + i * 4.1, gy - 2.5 - j * 4.1, -.13), (4.05, 4.05, .3), "cement", rot=(r.uniform(-.008, .008), r.uniform(-.008, .008), 0), tint=r.uniform(.85, 1.05))
    x0 = SITE[0] - 18
    for y in (ty - .75, ty + .75):
        k.box(O, ((x0 + end) / 2, y, .10), (end - x0, .07, .14), "rust", tint=1.1)
        k.box(O, ((x0 + end) / 2, y, .18), (end - x0, .1, .035), "steel", tint=1.2)
    for i in range(int((end - x0) / .7)):
        if clear(x0 + i * .7, ty, .1):
            k.box(O, (x0 + i * .7, ty, -.02), (.24, 2.5, .14), "board", tint=r.uniform(.5, .8))
    bx, by = gx + 13, gy - 9
    k.box(O, (bx, by, 1.2), (6.1, 2.44, 2.5), "blue", tint=.95)
    k.box(O, (bx, by, 2.47), (6.2, 2.5, .1), "rust")
    k.box(O, (bx - 7.4, by - 4.5, 1.2), (6.1, 2.44, 2.5), "rust", rot=(0, 0, .4), tint=1.1)
    fence()
    forest()
    meadow(gx, gy)


def fence():
    x0, y0, x1, y1 = SITE
    ring = [((x0, y0), (x1, y0)), ((x1, y0), (x1, y1)), ((x1, y1), (x0, y1)), ((x0, y1), (x0, y0))]
    for a, b in ring:
        a, b = Vector(a), Vector(b)
        n = round((b - a).length / 2.5)
        for i in range(n):
            p, q = a.lerp(b, i / n), a.lerp(b, (i + 1) / n)
            m = (p + q) / 2
            yaw = math.atan2(q.y - p.y, q.x - p.x)
            k.mute = any(math.hypot(m.x - g[0], m.y - g[1]) < g[2] for g in GAPS)
            k.box(O, (m.x, m.y, height(m.x, m.y) + .85), (2.5, .05, 1.8), "board", rot=(r.uniform(-.05, .05), r.uniform(-.015, .015), yaw), tint=r.uniform(.45, .75))
            for _ in range(2):
                e = p.lerp(q, r.random())
                k.card(WILD, (e.x + r.uniform(-.7, .7), e.y + r.uniform(-.7, .7), height(e.x, e.y) + r.uniform(.3, 1.3)), 2.3, 2.1, "spray", r.random() * 6, r.uniform(-.5, .5), base=False, tint=r.uniform(.6, 1.0))
            k.box(O, (p.x, p.y, height(p.x, p.y) + .95), (.12, .12, 2.0), "wood", rot=(0, 0, yaw))
    k.mute = False


def forest():
    x0, y0, x1, y1 = SITE
    n = 0
    while n < 74:
        x, y = r.uniform(x0 - 20, x1 + 20), r.uniform(y0 - 20, y1 + 20)
        out = max(x0 - x, x - x1, y0 - y, y - y1)
        if 1.5 < out < 18:
            near = 1.5 + (out - 1.5) * .28
            x, y = (x0 - near if x < x0 else x1 + near if x > x1 else x), (y0 - near if y < y0 else y1 + near if y > y1 else y)
            k.mute = land.creek_distance(x, y) < 3 or any(math.hypot(x - g[0], y - g[1]) < g[2] + 1 for g in GAPS)
            tree(x, y, r.uniform(9, 14), r.uniform(.18, .28), r.uniform(2.4, 3.6), 13)
            k.mute = False
            n += 1
    n = 0
    for _ in range(4000):
        x, y = r.uniform(x0 + 2, x1 - 2), r.uniform(y0 + 2, y1 - 2)
        if n == 40 or built(x, y, 2.6) or (y0 + 8 < y < -9.5 and x < GATE["x"] + 20 and r.random() < .93) or math.hypot(x - GATE["x"], y - GATE["y"]) < 11 or not clear(x, y, 1.0):
            continue
        k.mute = land.creek_distance(x, y) < 3 or camp(x, y, 4.5) or factory.covers(x, y, 1.5)
        tree(x, y, r.uniform(7, 12), r.uniform(.15, .25), r.uniform(1.9, 2.9), 15)
        k.mute = False
        n += 1


def meadow(gx, gy):
    x0, y0, x1, y1 = SITE
    ty = YARD["y0"] + 3.2
    for _ in range(26000):
        x, y = r.uniform(x0 - 3, x1 + 3), r.uniform(y0 - 3, y1 + 3)
        walked = y < 6 and x < gx + 24
        if not walked and r.random() < .45:
            continue
        on_slab = (-20 < x < 24.2 and -13.5 < y < -10.4) or (gx - 6 < x < gx + 10 and gy - 13 < y < gy)
        rail = abs(y - ty) < 2.4 and x < X1 + 5
        if built(x, y, .45) or (on_slab and r.random() < .97) or (rail and r.random() < .9) or not clear(x, y, .05):
            continue
        s = r.uniform(.45, 1.2) * (.7 if y > y1 - 14 or walked else 1)
        k.mute = land.creek_distance(x, y) < 1.8 or camp(x, y, 2.6) or factory.covers(x, y)
        k.card(WILD, (x, y, height(x, y) - .04), s * 1.3, s, "grass" if r.random() < .88 else "fern", r.random() * 3, r.uniform(-.15, .15), tint=r.uniform(.75, 1.15))
        if walked:
            k.card(WILD, (x, y, height(x, y) - .04), s * 1.3, s, "grass" if r.random() < .88 else "fern", r.random() * 3 + 1.5, r.uniform(-.15, .15), tint=r.uniform(.75, 1.15))
    k.mute = False
    for _ in range(90):
        x, y = r.uniform(-22, 30), r.uniform(-14.4, -13.4)
        if clear(x, y, .8):
            for _ in range(4):
                k.card(WILD, (x + r.uniform(-.5, .5), y + r.uniform(-.3, .3), r.uniform(.2, .7)), 1.1, 1.1, "spray", r.random() * 6, r.uniform(-.6, .6), base=False)


def exterior():
    for y in (Y0 - .28, Y1 + .28):
        k.box(O, (0, y, 9.75), (X1 - X0 + 1, .36, 1.1), "brick", tint=.95)
        k.box(O, (0, y, 10.34), (X1 - X0 + 1.2, .56, .14), "concrete", tint=1.0)
        k.box(O, (0, y * 1.012, 8.05), (X1 - X0 + .9, .3, .22), "concrete", tint=.95)
    for x in (X0 - .28, X1 - .1):
        k.box(O, (x, 0, 9.75), (.36, 20.9, 1.1), "brick", tint=.95)
        k.box(O, (x, 0, 10.34), (.56, 21.2, .14), "concrete", tint=1.0)
    for x in (-19.2, -8.2, 2.8, 13.8):
        k.tube(O, (x, Y0 - .62, .1), (x, Y0 - .62, 9.2), .08, "rust", 7, tint=1.2)
        k.box(O, (x, Y0 - .62, 9.3), (.3, .3, .3), "rust", tint=1.2)
    k.lathe(O, (-26.5, 4, 0), [(1.9, 0), (1.85, 2.2), (1.7, 2.3), (1.15, 23), (1.3, 23.2), (1.3, 24.2), (1.1, 24.3)], "brick", 16, tint=1.0)
    for z in range(4, 23, 4):
        rr = 1.76 - .55 * z / 21
        k.lathe(O, (-26.5, 4, z), [(rr, 0), (rr + .05, .04), (rr + .05, .2), (rr, .24)], "rust", 16, cap=(False, False))
    for x0 in (-6.0, 4.6):
        k.box(O, (x0, 0, 9.8), (6.4, 3.2, 1.0), "steel", tint=.9)
        k.box(O, (x0, -.9, 10.75), (6.6, 2.1, .1), "dark", rot=(.62, 0, 0), tint=1.0)
        k.box(O, (x0, .9, 10.75), (6.6, 2.1, .1), "corrugated", rot=(-.62, 0, 0), tint=1.0)


def greenery():
    for b in range(8):
        cx = X0 + (b + .5) * BAY
        n = (2, 6, 1, 3, 7, 1, 5, 2)[b]
        for _ in range(n):
            u = r.uniform(-2.2, 2.2)
            k.card(F, (cx + u, Y0 + r.choice((-.32, .10, .16)), r.uniform(5.6, 7.7)), 1.5, r.uniform(1.6, 3.0), "ivy", r.uniform(-.25, .25), math.pi, base=True, uv=(0, 0, 1, 1))
        if n > 4:
            for q in range(4):
                k.card(F, (cx + r.uniform(-2, 2), Y0 + .35, 8.7), 1.6, 2.4, "ivy", r.uniform(-.3, .3), math.pi + r.uniform(-.1, .1))
    for _ in range(26):
        x = r.uniform(X0, X1)
        k.card(WILD, (x, Y0 - .46, r.uniform(8.6, 9.2)), 1.7, r.uniform(1.6, 3.6), "ivy", r.uniform(-.1, .1), math.pi)
    for _ in range(10):
        a = r.random() * math.tau
        k.card(F, (13.7 + 2.8 * math.cos(a), 1.2 + 3.8 * math.sin(a), H + .1), 1.6, r.uniform(1.5, 3.4), "ivy", a + math.pi / 2, math.pi)
    for _ in range(70):
        x, y = r.uniform(X0 + 1, X1 - 1), Y0 + 2.5 * r.randrange(1, 8)
        if HOLE[0] - 1 < x < HOLE[1] + 1 and HOLE[2] - 1 < y < HOLE[3] + 1:
            continue
        k.card(F, (x, y, H - .12), 1.3, r.uniform(.2, .55), "drips", 0 if r.random() < .8 else 1.57, math.pi, tint=.9)
    for _ in range(130):
        x, y = r.uniform(X0 + 1, X1 - .5), r.uniform(Y0 + .7, Y1 - .8)
        s = r.uniform(.9, 2.0)
        k.flat_card(F, (x, y, .012 + r.random() * .012), s, s, "litter", r.random() * 6.28, tint=r.uniform(.6, 1.0))
    for _ in range(60):
        k.flat_card(WILD, (r.uniform(-20, 24), r.uniform(-13.4, -10.6), .045 + .01 * r.random()), 1.3, 1.3, "litter", r.random() * 6.28, tint=.9)
    for _ in range(60):
        x = r.choice((r.uniform(X0 + .6, X1 - .6), r.uniform(9, 21)))
        plant(x, Y0 + r.uniform(.45, .9), 0, r.choice(("fern", "grass")), r.uniform(.3, .7))
    for _ in range(34):
        plant(r.uniform(18, 22.6), r.uniform(-3, 3), 0, "grass", r.uniform(.2, .45))


def decals():
    def tag(i):
        return (i % 2 * .5, 1 - .25 * (i // 2 + 1), i % 2 * .5 + .5, 1 - .25 * (i // 2))
    for n, (x, i) in enumerate(((-17.5, 0), (-12.2, 2), (-6.8, 5), (4.2, 1), (15.4, 3), (19.2, 4))):
        k.card(WILD, (x, Y0 - .43 - .004 * n, .02), 2.9, 1.25, "murals", uv=(i % 2 / 2, 1 - (i // 2 + 1) / 3, i % 2 / 2 + .5, 1 - (i // 2) / 3), tint=1.0)
    k.card(WILD, (X0 - .43, 0, .5), 6.4, 3.2, "murals", yaw=-math.pi / 2, uv=(0, 2 / 3, .5, 1), tint=1.0)
    k.card(WILD, (X0 - .435, -6.3, .4), 5.4, 2.7, "murals", yaw=-math.pi / 2, uv=(.5, 2 / 3, 1, 1), tint=1.0)
    k.card(WILD, (X0 - .435, 6.3, .4), 5.4, 2.7, "murals", yaw=-math.pi / 2, uv=(0, 1 / 3, .5, 2 / 3), tint=1.0)
    for n, (x, z, w, i) in enumerate(((-19.6, 1.3, 2.6, 3), (-14.6, .9, 3.4, 5), (-9.4, 1.2, 3.0, 0), (6.6, .8, 3.2, 4), (12.9, 1.1, 2.8, 2), (17.4, 1.5, 2.6, 1))):
        k.card(WILD, (x, Y0 - .47 - .004 * n, z), w, w / 2, "murals", uv=(i % 2 / 2, 1 - (i // 2 + 1) / 3, i % 2 / 2 + .5, 1 - (i // 2) / 3), tint=.9)
    k.card(F, (8.3, Y1 - .012, 1.1), 3.6, 1.7, "decals", uv=tag(1), tint=1.0)
    k.card(F, (-2.2, Y1 - .012, 1.6), 3.2, 1.3, "decals", uv=tag(2), tint=1.0)
    k.card(F, (X1 - .412, 8.4, 1.5), 2.4, 1.2, "decals", yaw=-math.pi / 2, uv=tag(3), tint=1.0)


shell()
furnace(-11, 0)
for i in range(3):
    tank(-2.6 + i * 5.1, 6.2)
conveyor(-5.6, 9.6, -2.2)
mezzanine()
overhead()
clutter()
rubble()
outside()
exterior()
greenery()
decals()

placed = Items(k, P, F)
for item in hall_items:
    placed.add(item)
placed = Items(k, O, WILD)
for item in plan["items"]:
    if item["room"] == YARD["id"]:
        placed.add(item)
hall_portals = [((0, -10.6, 4.4), 44, 6.8, "S"), ((0, 10.6, 6.8), 44, 2.4, "N"), ((13.75, 1.25, 9.7), 6, 8, "T"), ((-22.8, 0, 6), 15, 3.6, "W")]
hall_box = [X0, Y0, X1, Y1, H]
layout = [dict(group=n, room=hall_box, portals=hall_portals) for n in (B, S, P)]
for q in INDOOR[1:]:
    layout.append(rooms.Room(k, plan, q, plant, tree).build())
layout += [dict(group=GROUND, room=None, portals=[]), dict(group=O, room=None, portals=[])]

k.r = random.Random(1234)
site = land.Camp(k, O, WILD, height)
site.workers()
site.hobo()
site.banks(SITE[0] - 7, SITE[2] + 7, height)
old = r
r = k.r
tree(land.CHILL[0] - 3.4, land.CHILL[1] + 2.0, 9.5, .26, 3.4, 26)
tree(land.TENT[0] + 3.4, land.TENT[1] + 2.6, 11, .3, 3.2, 22)
r = old
layout += factory.build(k, OUT)
obs = k.build(make_materials(ROOT / "game/textures"))


def planar(name, x0, y0, x1, y1):
    me = obs[name].data
    uv = me.uv_layers.new(name="Lightmap")
    for loop in me.loops:
        c = me.vertices[loop.vertex_index].co
        uv.data[loop.index].uv = ((c.x - x0) / (x1 - x0), (c.y - y0) / (y1 - y0))


planar(B, X0, Y0, X1, Y1)
gv = [v.co for v in obs[GROUND].data.vertices]
planar(GROUND, min(v.x for v in gv), min(v.y for v in gv), max(v.x for v in gv), max(v.y for v in gv))
for name in [q["group"] for q in layout if q["group"] not in (B, GROUND)]:
    ob = obs[name]
    me = ob.data
    uv2 = me.uv_layers.new(name="Lightmap")
    me.uv_layers.active = uv2
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.0005)
    bpy.ops.uv.smart_project(angle_limit=math.radians(50), margin_method="FRACTION", island_margin=0.0009, area_weight=0.0, scale_to_bounds=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(34))
    area = sum(p.area for p in me.polygons)
    import numpy as np
    d = np.empty(len(me.loops) * 2, "f")
    me.uv_layers["Lightmap"].data.foreach_get("uv", d)
    d = d.reshape(-1, 2)
    used = 0
    for p in me.polygons:
        q = d[p.loop_start:p.loop_start + p.loop_total]
        x, y = q[:, 0], q[:, 1]
        used += abs(np.dot(x, np.roll(y, 1)) - np.dot(y, np.roll(x, 1))) / 2
    print(f"UV2 {name}: faces {len(me.polygons)} area {area:.0f} m2 fill {used:.2f} density@2048 {2048 * math.sqrt(used / area):.1f} px/m")
for n, ob in obs.items():
    ob.data.uv_layers.active = ob.data.uv_layers["UVMap"]
    ob.data.uv_layers["UVMap"].active_render = True
    ob.data.calc_loop_triangles()
    print("TRIS", n, len(ob.data.loop_triangles))
WORK.mkdir(parents=True, exist_ok=True)
info = {q["group"]: q for q in layout}
slots = {n: dict(materials=[m.name for m in ob.data.materials], lit=n in info, room=info.get(n, info.get(n.split("_")[0], {})).get("room")) for n, ob in obs.items()}
OUT.mkdir(parents=True, exist_ok=True)
(OUT / "slots.json").write_text(json.dumps(dict(parts=slots, gate=[GATE["x"], GATE["y"]], site=SITE, more=[m for q in layout for m in q.get("more", [])], crowns=CROWNS), indent=1))
(WORK / "layout.json").write_text(json.dumps(layout))
bpy.ops.wm.save_as_mainfile(filepath=str(WORK / "world.blend"))
bpy.ops.export_scene.gltf(filepath=str(OUT / "world.glb"), export_format="GLB", export_materials="PLACEHOLDER", export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_active_vertex_color_when_no_material=True, export_yup=True)
