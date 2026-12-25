import json
import math
import random

from mathutils import Vector

import great
import rooms
import tops
from kit import TILE

SHEET = (-30.0, 14.0, 18.0, 44.0, 11.0)
KILN = (54.0, -10.0, 82.0, 12.0, 7.5)
SOUTH = 5.0
WALL = .4
DECK = .3
HALLWAYS = (
    (14.2, -5.5, -1, False, "sheet hall south"), (14.2, 10.4, -1, False, "sheet hall south door"), (43.8, -15.0, 1, False, "sheet hall north"),
    (43.8, 8.1, 1, False, "sheet hall breach"), (-29.8, 25.3, -1, True, "sheet hall west"), (17.8, 17.5, 1, True, "sheet hall east"),
    (17.8, 41.5, 1, True, "sheet hall north east"), (-14.8, 77.2, -1, False, "kiln south"), (6.8, 67.0, 1, False, "kiln north"),
    (54.2, 1.5, -1, True, "kiln west"), (81.8, -6.0, 1, True, "kiln east"),
) + great.HALLWAYS
CUT = 35.4
LOW = 4.2
PLAN = None
DOORS = []
APRONS = []
HINTS = []
LADDERS = []
NOOKS = []


def setup(plan, out):
    global PLAN
    PLAN = plan
    hints = out / "spots.json"
    HINTS.clear()
    if hints.exists():
        HINTS.extend((v[0], -v[2]) for v in json.loads(hints.read_text()).values())
    DOORS.clear()
    APRONS.clear()
    hall = plan["rooms"][0]
    for side, target, w, h in (("N", -13.0, 2.6, 3.4), ("W", 8.2, 1.8, 2.7), ("S", 8.25, 2.4, 2.9), ("S", -13.75, 1.6, 2.6)):
        door(hall, side, target, w, h, .4)
    for kind, side, at, w, h in (
        ("warehouse", "E", 1.5, 2.6, 3.2), ("warehouse", "W", 12.6, 2.0, 2.8), ("batch_house", "W", 43.0, 2.2, 2.8),
        ("annealing_gallery", "E", 57.0, 1.8, 2.7), ("cutting_shop", "N", 40.0, 2.0, 2.8), ("packing_room", "W", 72.0, 2.0, 2.8),
        ("showroom", "E", 34.0, 2.4, 3.0), ("boiler_room", "W", 34.0, 1.8, 2.7), ("engraving_studio", "N", 56.0, 1.8, 2.7),
    ):
        q = next((q for q in plan["rooms"] if q["type"] == kind), None)
        if q:
            door(q, side, at, w, h, .35)


def door(q, side, target, w, h, t):
    along_y = side in "WE"
    c = dict(W=q["x0"], E=q["x1"], S=q["y0"], N=q["y1"])[side]
    o = -1 if side in "WS" else 1
    lo, hi = (q["y0"], q["y1"]) if along_y else (q["x0"], q["x1"])
    avoid = []
    for i in PLAN["items"]:
        a = rooms.footprint(i)
        near = a[0] if side == "W" else -a[2] if side == "E" else a[1] if side == "S" else -a[3]
        edge = c if side in "WS" else -c
        if i["room"] == q["id"] and near - edge < 1.3:
            avoid.append((a[1], a[3]) if along_y else (a[0], a[2]))
    for s in PLAN["spots"]:
        if s["room"] == q["id"] and abs((s["x"] if along_y else s["y"]) - c) < 1.2:
            u = s["y"] if along_y else s["x"]
            avoid.append((u - .9, u + .9))
    for hx, hy in HINTS:
        if abs((hx if along_y else hy) - c) < .8:
            u = hy if along_y else hx
            avoid.append((u - 1.3, u + 1.3))
    for d in PLAN["doors"]:
        if q["id"] in (d["a"], d["b"]) and abs((d["x"] if along_y else d["y"]) - c) < .5:
            u = d["y"] if along_y else d["x"]
            avoid.append((u - d["w"] / 2 - .3, u + d["w"] / 2 + .3))
    for other in PLAN["rooms"]:
        if other["id"] == q["id"] or other["outdoor"]:
            continue
        gap = dict(W=c - other["x1"], E=other["x0"] - c, S=c - other["y1"], N=other["y0"] - c)[side]
        if -.1 < gap < 2.0:
            avoid.append((other["y0"] - .2, other["y1"] + .2) if along_y else (other["x0"] - .2, other["x1"] + .2))
    steps = int((hi - lo) / .25)
    free = [lo + i * .25 for i in range(steps)
            if lo + w / 2 + .4 < lo + i * .25 < hi - w / 2 - .4 and all(lo + i * .25 + w / 2 + .15 < a or lo + i * .25 - w / 2 - .15 > b for a, b in avoid)]
    if not free:
        print(f"FACTORY no room for a door in {q['type']} {side}")
        return
    free.sort(key=lambda v: abs(v - target))
    DOORS.append(dict(side=side, along_y=along_y, c=c, o=o, w=w, h=h, t=t, room=q["type"], free=free, target=target))
    for u in (free[0], target):
        x, y = (c + o * 1.8, u) if along_y else (u, c + o * 1.8)
        APRONS.append((x - 1.6, y - 1.6, x + 1.6, y + 1.6))


def blocked(k, d, u):
    spans = sorted((d["c"] - d["o"] * 1.4, d["c"] - d["o"] * .48)), sorted((d["c"] + d["o"] * (d["t"] + .38), d["c"] + d["o"] * (d["t"] + 1.2)))
    zones = []
    for p, q in spans:
        lo, hi = (p, u - d["w"] / 2 + .25, .25), (q, u + d["w"] / 2 - .25, 1.9)
        zones.append((lo, hi) if d["along_y"] else ((lo[1], lo[0], lo[2]), (hi[1], hi[0], hi[2])))
    for name, part in k.parts.items():
        if name.endswith(("_leaf", "_glass")):
            continue
        for f in part.f:
            pts = [part.v[i] for i in f]
            if any(all(max(p[a] for p in pts) > lo[a] and min(p[a] for p in pts) < hi[a] for a in range(3)) for lo, hi in zones):
                return True
    return False


def covers(x, y, pad=0.0):
    boxes = [SHEET[:4], (KILN[0], KILN[1] - SOUTH, KILN[2], KILN[3] - SOUTH), (48.5, -1.5, 54.5, 4.5), (56.0, -18.5, 74.0, -15.0)] + great.KEEP_CLEAR + APRONS
    return any(a - pad - .6 < x < c + pad + .6 and b - pad - .6 < y < d + pad + .6 for a, b, c, d in boxes)


def clip(poly, axis, value, keep_above):
    out, rest = [], []
    n = len(poly)
    for i in range(n):
        a, b = poly[i], poly[(i + 1) % n]
        da = (a[0][axis] - value) * (1 if keep_above else -1)
        db = (b[0][axis] - value) * (1 if keep_above else -1)
        (out if da >= 0 else rest).append(a)
        if (da > 0 > db) or (da < 0 < db):
            t = da / (da - db)
            m = (a[0].lerp(b[0], t), tuple(p + (q - p) * t for p, q in zip(a[1], b[1])))
            out.append(m)
            rest.append(m)
    return out, rest


def carve(k, lo, hi, groups=None):
    for name, p in k.parts.items():
        if groups and name not in groups:
            continue
        faces = []
        changed = False
        for n, f in enumerate(p.f):
            pts = [Vector(p.v[i]) for i in f]
            tint = p.c[f[0]]
            uvs = [p.uv[i] for i in f]
            mat = p.m[n]
            if any(max(q[a] for q in pts) <= lo[a] + 1e-4 or min(q[a] for q in pts) >= hi[a] - 1e-4 for a in range(3)):
                faces.append((pts, uvs, mat, tint))
                continue
            changed = True
            poly = list(zip(pts, uvs))
            for axis in range(3):
                for value, above in ((lo[axis], True), (hi[axis], False)):
                    if len(poly) < 3:
                        break
                    poly, out = clip(poly, axis, value, above)
                    if len(out) >= 3 and area(out) > 1e-5:
                        faces.append(([q[0] for q in out], [q[1] for q in out], mat, tint))
        if changed:
            p.v, p.f, p.uv, p.m, p.c = [], [], [], [], []
            for pts, uvs, mat, tint in faces:
                i = len(p.v)
                p.v.extend(tuple(q) for q in pts)
                p.f.append(tuple(range(i, i + len(pts))))
                p.uv.extend(uvs)
                p.m.append(mat)
                p.c.extend([tint] * len(pts))


def area(poly):
    a = poly[0][0]
    return sum((poly[i][0] - a).cross(poly[i + 1][0] - a).length for i in range(1, len(poly) - 1)) / 2


class Build:
    def __init__(self, kit):
        self.k = kit
        self.r = random.Random(4242)

    def box(self, g, x0, y0, z0, x1, y1, z1, mat, tint=None, skip="", faces=None):
        self.k.box(g, ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), (x1 - x0, y1 - y0, z1 - z0), mat,
                   tint=self.r.uniform(.85, 1.05) if tint is None else tint, skip=skip, faces=faces)

    def pane(self, g, pts):
        c = self.r.randrange(16)
        u, v = c % 4 / 4, c // 4 / 4
        self.k.face(g, pts, [(u, v), (u + .25, v), (u + .25, v + .25), (u, v + .25)], "panes", self.r.uniform(.8, 1.05))

    def glazing(self, g, glass, a, b, c, d, cols, rows, broken=.15):
        a, b, c, d = (Vector(q) for q in (a, b, c, d))
        p = lambda s, t: a.lerp(b, s).lerp(d.lerp(c, s), t)
        for i in range(cols + 1):
            self.k.bar(g, p(i / cols, 0), p(i / cols, 1), .06, .07, "dark", .9)
        for j in range(rows + 1):
            self.k.bar(g, p(0, j / rows), p(1, j / rows), .06, .06, "dark", .9)
        for i in range(cols):
            for j in range(rows):
                if self.r.random() > broken:
                    self.pane(glass, [p(i / cols, j / rows), p((i + 1) / cols, j / rows), p((i + 1) / cols, (j + 1) / rows), p(i / cols, (j + 1) / rows)])

    def wall(self, g, glass, along_y, c, a0, a1, z0, z1, mat, holes=(), windows=(), tint=1.0):
        holes = list(holes) + list(windows)
        us = sorted({a0, a1, *[h[0] for h in holes], *[h[1] for h in holes]})
        for u0, u1 in zip(us, us[1:]):
            m = (u0 + u1) / 2
            gaps = sorted((h[2], h[3]) for h in holes if h[0] < m < h[1])
            z = z0
            for lo, hi in gaps + [(z1, z1)]:
                if lo - z > .01:
                    if along_y:
                        self.box(g, c - WALL / 2, u0, z, c + WALL / 2, u1, lo, mat, tint)
                    else:
                        self.box(g, u0, c - WALL / 2, z, u1, c + WALL / 2, lo, mat, tint)
                z = max(z, hi)
        at = (lambda u, z: (c, u, z)) if along_y else (lambda u, z: (u, c, z))
        for u0, u1, v0, v1 in windows:
            self.glazing(g, glass, at(u0, v0), at(u1, v0), at(u1, v1), at(u0, v1), max(3, round((u1 - u0) / .6)), max(2, round((v1 - v0) / .7)))
            if along_y:
                self.box(g, c - WALL / 2 - .08, u0 - .05, v0 - .1, c + WALL / 2 + .08, u1 + .05, v0, "concrete", .9)
            else:
                self.box(g, u0 - .05, c - WALL / 2 - .08, v0 - .1, u1 + .05, c + WALL / 2 + .08, v0, "concrete", .9)

    def rail(self, g, a, b, z, mat="yellow", za=None):
        a, b = Vector((a[0], a[1], z)), Vector((b[0], b[1], z if za is None else za))
        n = max(1, round((b - a).length / 1.6))
        for h, r, seg in ((.55, .025, 6), (1.05, .035, 4)):
            self.k.tube(g, a + Vector((0, 0, h)), b + Vector((0, 0, h)), r, mat, seg, .9)
        for i in range(n + 1):
            p = a.lerp(b, i / n)
            self.k.tube(g, p, p + Vector((0, 0, 1.03)), .025, mat, 6, .9)

    def stair(self, g, start, way, z0, z1, width, tread, mat="steel", rails=True):
        n = max(1, math.ceil((z1 - z0) / .3))
        rise = (z1 - z0) / n
        x, y = start
        dx, dy = way
        across = Vector((-dy, dx, 0)) * width / 2
        at = lambda t, drop: Vector((x + dx * tread * t, y + dy * tread * t, z0 + rise * t - drop))
        for i in range(n):
            for t0, t1, m, tint in ((i, i + .7, mat, .8), (i + .7, i + 1, "dark", .9)):
                top = [at(t0, 0) - across, at(t1, 0) - across, at(t1, 0) + across, at(t0, 0) + across]
                self.k.face(g, top, [(p[1] / 2, p[0] / 2) for p in top], m, tint)
        under = [at(0, .06) + across, at(n, .06) + across, at(n, .06) - across, at(0, .06) - across]
        self.k.face(g, under, [(p[1] / 2, p[0] / 2) for p in under], mat, .7)
        end = (x + dx * tread * n, y + dy * tread * n)
        for s in (-1, 1):
            off = Vector((-dy, dx, 0)) * s * (width / 2 + .04)
            a, b = Vector((x, y, z0)) + off, Vector((end[0], end[1], z1)) + off
            self.k.bar(g, a, b, .06, .22, "yellow", .7)
            if rails:
                self.rail(g, a, b, a.z, za=b.z)
        return end

    def ladder(self, g, face, n, base, top, inland=1.2):
        fx, fy = face
        nx, ny = n
        tx, ty = -ny, nx
        for s in (-.3, .3):
            x, y = fx + nx * .1 + tx * s, fy + ny * .1 + ty * s
            self.k.tube(g, (x, y, base), (x, y, top + 1.0), .035, "yellow", 6, 1.0)
            self.k.tube(g, (x, y, top + 1.0), (x - nx * .45, y - ny * .45, top + 1.0), .03, "yellow", 6, 1.0)
        z = base + .3
        while z < top + .1:
            self.k.tube(g, (fx + nx * .1 - tx * .3, fy + ny * .1 - ty * .3, z), (fx + nx * .1 + tx * .3, fy + ny * .1 + ty * .3, z), .02, "yellow", 6, 1.0)
            z += .3
        stand = (fx + nx * .5, fy + ny * .5)
        out = (fx - nx * inland, fy - ny * inland)
        LADDERS.append(dict(x=round(stand[0], 3), z=round(-stand[1], 3), nx=nx, nz=-ny, base=round(base, 3), top=round(top + .05, 3), ex=round(out[0], 3), ez=round(-out[1], 3)))

    def nook(self, name, x, y, z):
        NOOKS.append(dict(name=name, pos=[round(x, 2), round(z, 2), round(-y, 2)]))

    def crate(self, g, x, y, z, w=1.0, d=1.0, h=1.0, yaw=0.0):
        self.k.box(g, (x, y, z + h / 2), (w, d, h), self.r.choice(("crate", "crate", "board", "rust")), rot=(0, 0, yaw), tint=self.r.uniform(.65, 1.05))
        for s in (-.42, .42):
            self.k.box(g, (x + s * w * math.cos(yaw), y + s * w * math.sin(yaw), z + h / 2), (.08, d + .03, h + .02), "wood", rot=(0, 0, yaw), tint=.7)

    def leaves(self, g, x, y, z, n, spread, kind="ivy", h=2.0, pitch=math.pi):
        for _ in range(n):
            self.k.card(g, (x + self.r.uniform(-spread, spread), y + self.r.uniform(-spread, spread), z), 1.4, self.r.uniform(.6, 1) * h, kind, self.r.random() * 3, pitch)

    def weeds(self, g, x0, y0, x1, y1, z, n):
        for _ in range(n):
            x, y, s = self.r.uniform(x0, x1), self.r.uniform(y0, y1), self.r.uniform(.3, .8)
            a = self.r.random() * 3
            for i in range(2):
                self.k.card(g, (x, y, z - .03), s * 1.25, s, self.r.choice(("grass", "grass", "fern")), a + 1.57 * i, self.r.uniform(-.15, .15), tint=self.r.uniform(.75, 1.1))

    def litter(self, g, x0, y0, x1, y1, z, n):
        for _ in range(n):
            s = self.r.uniform(.8, 1.8)
            self.k.flat_card(g, (self.r.uniform(x0, x1), self.r.uniform(y0, y1), z + .012 + self.r.random() * .012), s, s, "litter", self.r.random() * 6.28, tint=self.r.uniform(.6, 1.0))

    def vent(self, g, x, y, z, s=1.0):
        self.k.lathe(g, (x, y, z), [(.34 * s, 0), (.34 * s, .5 * s), (.52 * s, .56 * s), (.5 * s, .8 * s), (.2 * s, 1.0 * s), (0, 1.02 * s)], "steel", 12, tint=1.1, cap=(False, False))
        for i in range(12):
            a = math.tau * i / 12
            self.k.box(g, (x + .5 * s * math.cos(a), y + .5 * s * math.sin(a), z + .68 * s), (.03 * s, .14 * s, .26 * s), "dark", rot=(0, 0, a), tint=.8)

    def duct(self, g, x0, y0, x1, y1, z, h=.9):
        self.box(g, x0, y0, z + .15, x1, y1, z + h, "steel", 1.15)
        n = int(max(x1 - x0, y1 - y0) / 1.4)
        for i in range(n + 1):
            t = i / max(1, n)
            if x1 - x0 > y1 - y0:
                x = x0 + .1 + t * (x1 - x0 - .2)
                self.box(g, x - .05, y0 - .04, z + .12, x + .05, y1 + .04, z + h + .04, "dark", 1.0)
                self.box(g, x - .08, y0 + .1, z, x + .08, y1 - .1, z + .15, "dark", .8)
            else:
                y = y0 + .1 + t * (y1 - y0 - .2)
                self.box(g, x0 - .04, y - .05, z + .12, x1 + .04, y + .05, z + h + .04, "dark", 1.0)
                self.box(g, x0 + .1, y - .08, z, x1 - .1, y + .08, z + .15, "dark", .8)

    def hut(self, g, leaf, x0, y0, x1, y1, z, h=2.4, side="y-", mat="corrugated"):
        m = (x0 + x1) / 2
        for name, box in (("x-", (x0, y0, x0 + .15, y1)), ("x+", (x1 - .15, y0, x1, y1)), ("y-", (x0 + .15, y0, x1 - .15, y0 + .15)), ("y+", (x0 + .15, y1 - .15, x1 - .15, y1))):
            a, b, c, d = box
            if name != side:
                self.box(g, a, b, z, c, d, z + h, mat, .95)
            elif name[0] == "y":
                self.box(g, a, b, z, m - .6, d, z + h, mat, .95)
                self.box(g, m + .6, b, z, c, d, z + h, mat, .95)
                self.box(g, m - .6, b, z + 2.05, m + .6, d, z + h, mat, .95)
            else:
                n = (y0 + y1) / 2
                self.box(g, a, b, z, c, n - .6, z + h, mat, .95)
                self.box(g, a, n + .6, z, c, d, z + h, mat, .95)
                self.box(g, a, n - .6, z + 2.05, c, n + .6, z + h, mat, .95)
        self.box(g, x0 - .15, y0 - .15, z + h, x1 + .15, y1 + .15, z + h + .14, "rust", 1.0)
        self.leaves(leaf, x1, (y0 + y1) / 2, z + h + .1, 3, .3, h=1.6)

    def tank(self, g, x, y, z):
        for a in (-1.3, 1.3):
            for b in (-1.3, 1.3):
                self.k.tube(g, (x + a, y + b, z), (x + a, y + b, z + 2.4), .09, "rust", 8, 1.0)
        self.box(g, x - 1.6, y - 1.6, z + 2.3, x + 1.6, y + 1.6, z + 2.45, "wood", .8)
        self.k.lathe(g, (x, y, z + 2.45), [(1.5, 0), (1.5, 1.9), (1.56, 1.95), (.2, 2.5), (0, 2.52)], "teal", 16, tint=.95, cap=(False, False))
        for h in (.3, 1.6):
            self.k.lathe(g, (x, y, z + 2.45 + h), [(1.53, 0), (1.53, .08)], "rust", 16, cap=(False, False))


def jambs(b, d):
    u0, u1, h, c, o, t = d["u"] - d["w"] / 2, d["u"] + d["w"] / 2, d["h"], d["c"], d["o"], d["t"]
    p, q = sorted((c - o * .03, c + o * (t + .05)))
    for a0, a1, z0, z1 in ((u0 - .12, u0 + .04, 0, h), (u1 - .04, u1 + .12, 0, h), (u0 - .12, u1 + .12, h - .04, h + .18)):
        if d["along_y"]:
            b.box("roofs", p, a0, z0, q, a1, z1, "concrete", .8)
        else:
            b.box("roofs", a0, p, z0, a1, q, z1, "concrete", .8)


def sill(b, d):
    u0, u1, c, o, t = d["u"] - d["w"] / 2, d["u"] + d["w"] / 2, d["c"], d["o"], d["t"]
    inner, outer, foot = c - o * .02, c + o * (t + .65), c + o * (t + 1.1)
    at = (lambda v, u, z: (v, u, z)) if d["along_y"] else (lambda v, u, z: (u, v, z))
    for pts in ([at(inner, u0, .022), at(outer, u0, .022), at(outer, u1, .022), at(inner, u1, .022)],
                [at(outer, u0, .022), at(foot, u0, -.12), at(foot, u1, -.12), at(outer, u1, .022)]):
        a, q, r = (Vector(p) for p in pts[:3])
        if (q - a).cross(r - a).z < 0:
            pts.reverse()
        b.k.face("roofs", pts, [(p[0] / 3, p[1] / 3) for p in pts], "concrete", .75)


def openings(k, b):
    for d in list(DOORS):
        u = next((v for v in d["free"] if not blocked(k, d, v)), None)
        if u is None:
            DOORS.remove(d)
            print(f"FACTORY no clear way for a door in {d['room']} {d['side']}")
            continue
        d["u"] = u
        p, q = sorted((d["c"] - d["o"] * .45, d["c"] + d["o"] * (d["t"] + .35)))
        u0, u1 = d["u"] - d["w"] / 2, d["u"] + d["w"] / 2
        lo, hi = ((p, u0, .02), (q, u1, d["h"])) if d["along_y"] else ((u0, p, .02), (u1, q, d["h"]))
        carve(k, lo, hi)
        jambs(b, d)
        sill(b, d)


def sheet(b):
    x0, y0, x1, y1, H = SHEET
    S, R, P, G, L = "f1", "f1r", "f1p", "f1_glass", "f1_leaf"
    for i in range(12):
        for j in range(8):
            a, c = x0 + i * 4, y0 + j * 3.75
            pts = [(a, c, .09), (a + 4, c, .09), (a + 4, c + 3.75, .09), (a, c + 3.75, .09)]
            b.k.face(S, pts, [(p[0] / 4, p[1] / 4) for p in pts], "cement" if (i + j) % 5 else "floor", b.r.uniform(.85, 1.05))
    bays = [x0 + 6 * i for i in range(8)]
    b.wall(S, G, False, y0 + .2, x0, x1, 0, H, "brick", [(-8, -3, 0, 4.5), (9.6, 11.2, 0, 2.8)], [(a + 1, a + 5, 6.2, 9.6) for a in bays])
    b.wall(S, G, False, y1 - .2, x0, 0, 0, H + DECK, "brick", [(a + .9, a + 5.1, 0, 9.4) for a in (-24, -18, -12)] + [(-28, -26, 3.9, 6.5)], [(-4.8, -1.2, 5.0, 8.8)])
    b.wall(S, G, False, y1 - .2, 0, x1, 0, LOW, "brick", [(7, 9.2, 0, 3.2), (9.2, 10, .8, 2.4), (6.4, 7, 0, 1.4)], [(1.2, 4.8, 1.2, 3.4), (12.6, 16.2, 1.2, 3.4)])
    b.wall(S, G, False, CUT, 0, x1, LOW, H, "brick", [], [(a + 1.2, a + 4.8, 5.4, 9.4) for a in (0, 6, 12)])
    b.wall(S, G, True, -.2, CUT - .2, y1 - WALL, LOW, H, "brick", [], [(37.2, 41.6, 5.6, 9.2)])
    for a in (6, 12):
        b.box(S, a - .3, CUT - .3, .09, a + .3, CUT + .3, LOW, "concrete", .9)
    b.box(S, 0, CUT - .25, LOW - .5, x1, CUT + .25, LOW, "concrete", .85)
    b.box(S, -.45, CUT - .25, .09, .05, CUT + .25, H, "concrete", .9)
    under = [(0, CUT + .2, LOW), (0, y1, LOW), (x1, y1, LOW), (x1, CUT + .2, LOW)]
    b.k.face(S, under, [(p[0] / 3.6, p[1] / 3.6) for p in under], "ceiling", .95)
    terrace = [(-.0, CUT + .2, LOW + DECK), (x1, CUT + .2, LOW + DECK), (x1, y1, LOW + DECK), (-.0, y1, LOW + DECK)]
    b.k.face(R, terrace, [(p[0] / 2.4, p[1] / 2.4) for p in terrace], "tiles", .9)
    b.box(R, 0, y1 - .14, LOW, x1, y1, LOW + DECK, "concrete", .9)
    b.box(R, x1 - .14, CUT + .2, LOW, x1, y1 - .14, LOW + DECK, "concrete", .9)
    b.rail(R, (.1, y1 - .07), (13.2, y1 - .07), LOW + DECK)
    b.rail(R, (14.8, y1 - .07), (x1 - .07, y1 - .07), LOW + DECK)
    b.rail(R, (x1 - .07, CUT + .3), (x1 - .07, y1 - .07), LOW + DECK)
    b.ladder(R, (14.0, y1), (0, 1), 0, LOW + DECK, 1.2)
    end = b.stair(R, (1.4, CUT + 1.15), (1, 0), LOW + DECK, H + DECK, 1.4, .56)
    b.box(R, end[0], CUT - .1, H + DECK - .12, end[0] + 1.5, CUT + 1.9, H + DECK, "steel", .75)
    b.rail(R, (end[0], CUT + 1.86), (end[0] + 1.5, CUT + 1.86), H + DECK)
    b.rail(R, (end[0] + 1.46, CUT + .2), (end[0] + 1.46, CUT + 1.86), H + DECK)
    b.rail(R, (0, CUT + .1), (end[0] - .05, CUT + .1), H + DECK)
    b.rail(R, (end[0] + 1.5, CUT + .1), (17.0, CUT + .1), H + DECK)
    bridge(b)
    b.rail(R, (-.1, CUT + .1), (-.1, y1 - .4), H + DECK)
    for x in (3.0, 4.6, 6.2):
        b.box(R, x, 41.6, LOW + DECK, x + 1.2, 42.6, LOW + DECK + .5, "wood", .8)
        b.weeds(L, x + .1, 41.7, x + 1.1, 42.5, LOW + DECK + .5, 7)
    b.crate(R, 16.6, 38.6, LOW + DECK, 1.1, .9, .8, .3)
    b.nook("terrace under the stair", 11.0, CUT + .9, LOW + DECK + .05)
    b.wall(S, G, True, x0 + .2, y0 + WALL, y1 - WALL, 0, H, "brick", [(23, 27.6, 0, 4.6)], [(c, c + 3.4, 5.6, 9.4) for c in (15.5, 21.4, 33.6, 39.2)])
    b.wall(S, G, True, x1 - .2, y0 + WALL, CUT + .2, 0, H, "brick", [(16.6, 18.4, 0, 2.8)], [(c, c + 3.4, 6.0, 9.6) for c in (16, 22.5, 29)])
    b.wall(S, G, True, x1 - .2, CUT + .2, y1 - WALL, 0, LOW, "brick", [(40.6, 42.4, 0, 2.8)])
    for a in bays[1:]:
        b.box(S, a - .35, y0 - .25, 4.5 if a == -6 else 0, a + .35, y0 + .65, H, "concrete", .9)
        b.box(S, a - .35, y1 - .65, 0, a + .35, y1 + (.25 if a > -6 else 0), H if a <= 0 else LOW, "concrete", .9)
    for a in (-20, -10, 0, 10):
        for c in (22, 36) if a < 0 else (22,):
            b.box(S, a - .2, c - .2, 0, a + .2, c + .2, H, "teal", 1.0)
            b.box(S, a - .4, c - .4, 0, a + .4, c + .4, .35, "concrete", .8)
        b.box(S, a - .2, y0 + WALL, H - .7, a + .2, y1 - WALL if a < 0 else CUT - .2, H, "rust", .9)

    holes = [(-11.2, 28.2, -9.6, 29.8), (2.0, 18.5, 6.0, 23.0), (-25.0, 34.0, -19.0, 40.0), (-7.0, 34.0, -1.0, 40.0), (-24.0, 19.0, -18.0, 23.0)]
    xs = sorted({x0, x1, *[h[0] for h in holes], *[h[2] for h in holes], -15, 14, 0})
    ys = sorted({y0, y1, *[h[1] for h in holes], *[h[3] for h in holes], 26, 32, CUT + .2})
    for a0, a1 in zip(xs, xs[1:]):
        for c0, c1 in zip(ys, ys[1:]):
            mx, my = (a0 + a1) / 2, (c0 + c1) / 2
            if mx > 0 and my > CUT or any(h[0] < mx < h[2] and h[1] < my < h[3] for h in holes):
                continue
            under = [(a0, c0, H), (a0, c1, H), (a1, c1, H), (a1, c0, H)]
            top = [(a0, c0, H + DECK), (a1, c0, H + DECK), (a1, c1, H + DECK), (a0, c1, H + DECK)]
            b.k.face(S, under, [(p[0] / 3.6, p[1] / 3.6) for p in under], "ceiling", b.r.uniform(.8, 1.05))
            b.k.face(R, top, [(p[0] / 2.2, p[1] / 2.2) for p in top], "gravel", b.r.uniform(.8, 1.05))
    for a0, c0, a1, c1 in holes:
        for p, q, n in (((a0, c0), (a1, c0), 0), ((a1, c0), (a1, c1), 1), ((a1, c1), (a0, c1), 2), ((a0, c1), (a0, c0), 3)):
            b.k.face(S, [(p[0], p[1], H), (q[0], q[1], H), (q[0], q[1], H + DECK), (p[0], p[1], H + DECK)], [(0, 0), (1, 0), (1, .2), (0, .2)], "concrete", .85)
    for a0, c0, a1, c1 in holes[2:]:
        z, m = H + DECK + .25, (c0 + c1) / 2
        b.glazing(R, G, (a0, c0, z), (a1, c0, z), (a1, m, z + 1.2), (a0, m, z + 1.2), 6, 3, .12)
        b.glazing(R, G, (a0, c1, z), (a1, c1, z), (a1, m, z + 1.2), (a0, m, z + 1.2), 6, 3, .12)
        for c in (c0, c1):
            b.box(R, a0 - .12, c - .12, H + DECK, a1 + .12, c + .12, z, "concrete", .85)
        for a in (a0, a1):
            b.box(R, a - .12, c0 + .12, H + DECK, a + .12, c1 - .12, z, "concrete", .85)
            b.k.face(G, [(a, c0, z), (a, c1, z), (a, m, z + 1.2)], [(0, 0), (.25, 0), (.12, .25)], "panes", .9)
    a0, c0, a1, c1 = holes[1]
    for i in range(14):
        e = (b.r.choice((a0, a1)), b.r.uniform(c0, c1))
        b.k.tube(R, (e[0], e[1], H + .2), (e[0] + b.r.uniform(-.8, .8), e[1] + b.r.uniform(-.5, .5), H + b.r.uniform(-.8, .6)), .015, "rust", 4)
    b.leaves(L, (a0 + a1) / 2, (c0 + c1) / 2, H + .2, 14, 2.2)

    z = H + DECK
    b.box(R, x0, y0, z, 4.8, y0 + .3, z + .9, "brick", .9)
    b.box(R, 6.8, y0, z, x1, y0 + .3, z + .9, "brick", .9)
    b.box(R, -6, y1 - .3, z, 0, y1, z + .9, "brick", .9)
    b.box(R, x0, y0 + .3, z, x0 + .3, 17.3, z + .9, "brick", .9)
    b.box(R, x0, 18.7, z, x0 + .3, y1 - .3, z + .9, "brick", .9)
    b.box(R, x1 - .3, y0 + .3, z, x1, CUT + .2, z + .9, "brick", .9)
    b.ladder(R, (x0, 18.0), (-1, 0), 0, z)
    b.stair(R, (5.8, y0 + .1 - .64 * 7), (0, 1), 9.3, z, 1.6, .64)
    b.box(R, 4.95, 9.0, 9.2, 6.65, 9.65, 9.3, "steel", .7)
    b.tank(R, -25.5, 30.0, z)
    b.nook("under the water tank", -25.5, 30.0, z + .05)
    b.hut(R, L, 10.6, 21.8, 16.4, 27.2, z, 2.6, "y+")
    b.crate(R, 15.78, 22.42, z, .9, .9, .9)
    b.crate(R, 11.32, 22.37, z, 1.1, .8, .7)
    b.nook("rooftop hut", 13.4, 23.4, z + .05)
    b.duct(R, -16.0, 16.0, -14.8, 33.0, z, .95)
    b.duct(R, -14.8, 31.8, -4.0, 33.0, z, .95)
    b.duct(R, 8.0, 16.0, 9.2, 31.0, z, 1.3)
    b.duct(R, 9.2, 29.8, 16.5, 31.0, z, 1.3)
    b.nook("behind the roof duct", 15.5, 28.8, z + .05)
    b.crate(R, 7.4, 24.0, z, .8, .8, .6, .3)
    for x, y, s in ((-12, 18, 1.0), (-9, 17, .8), (-6, 18.5, 1.3), (12, 19.6, 1.0), (4, 32.5, 1.1), (-23.6, 41, 1.2), (-10, 41.5, .9), (-3, 42, 1.0)):
        b.vent(R, x, y, z, s)
    for x, y in ((12.2, 17.2), (13.6, 17.2), (15.0, 17.2), (15.0, 18.6), (15.0, 20.0)):
        b.k.lathe(R, (x, y, z), [(.55, 0), (.5, 2.6), (.62, 2.7), (.62, 2.9), (.48, 2.9)], "brick", 10, tint=.95, cap=(False, False))
    b.nook("chimney pocket", 13.2, 19.2, z + .05)
    for y in (26.8, 27.4):
        b.box(R, -29.5, y, z + .02, -17.0, y + .5, z + .1, "board", .9)
    b.hut(R, L, -28.8, 40.2, -26.0, 43.2, z, 2.3, "x+", "board")
    b.nook("pigeon loft", -27.8, 42.0, z + .05)
    cx, cy = -10.5, 23.0
    for i in range(8):
        a = math.tau * (i + .5) / 8
        if i != 5:
            b.k.box(R, (cx + 2.3 * math.cos(a), cy + 2.3 * math.sin(a), z + 1.25), (.16, 1.8, 2.5), "board", rot=(0, 0, a), tint=.9)
    b.k.lathe(R, (cx, cy, z + 2.5), [(2.7, 0), (2.5, .5), (1.7, 1.3), (.6, 1.8), (.12, 2.0), (.1, 2.9)], "teal", 8, tint=.9, cap=(False, True))
    b.k.lathe(R, (cx, cy, z + 2.49), [(0, .02), (2.69, 0)], "dark", 8, cap=(False, False))
    b.crate(R, cx + .9, cy + .8, z, .8, .8, .8, .5)
    b.nook("roof cupola", cx - .6, cy + .6, z + .05)
    for a0, c0, a1, c1 in ((-21.0, 24.5, -17.4, 25.3), (-21.0, 31.5, -17.4, 32.3), (-21.0, 25.3, -20.2, 31.5)):
        b.box(R, a0, c0, z, a1, c1, z + .55, "brick", .85)
        b.weeds(L, a0 + .2, c0 + .1, a1 - .2, c1 - .1, z + .55, int((a1 - a0) * (c1 - c0) * 5))
    for x, y, h in ((-19.0, 26.3, 3.4), (-17.6, 30.6, 2.6)):
        b.k.tube(R, (x, y, z), (x + .15, y - .1, z + h * .75), .09, "bark", 6, .9)
        for _ in range(14):
            b.k.card(L, (x + b.r.uniform(-.8, .8), y + b.r.uniform(-.8, .8), z + h * b.r.uniform(.6, 1.0)), 1.4, 1.3, "leaves", b.r.random() * 6, b.r.uniform(-1.2, 1.2), base=False, tint=b.r.uniform(.6, 1.0))
    b.nook("roof garden", -18.6, 28.4, z + .05)
    for x in (-9.0, -5.0, -1.0, 3.0):
        b.k.tube(R, (x, 15.2, z), (x, 15.2, z + 3.6), .06, "rust", 6, 1.0)
        b.k.bar(R, (x, 15.2, z + 2.4), (x, 16.6, z), .05, .05, "rust", .9)
    for h in (1.6, 3.4):
        b.box(R, -9.2, 15.15, z + h, 3.2, 15.25, z + h + .12, "rust", .9)
    for i, w in enumerate((1.1, .8, 1.3, 1.0, .7, 1.2, .9)):
        if i != 3:
            b.box(R, -8.6 + i * 1.65, 15.0, z + 1.75, -8.6 + i * 1.65 + w, 15.12, z + 3.35, "paint" if i % 2 else "yellow", .9)
    b.nook("behind the roof sign", -3.0, 14.8, z + .05)
    for x, y in ((-13.0, 36.0), (-13.0, 40.5)):
        b.k.tube(R, (x, y, z), (x, y, z + 3.2), .05, "wood", 6, .8)
    b.k.tube(R, (-13.0, 36.0, z + 3.15), (-13.0, 40.5, z + 3.15), .01, "dark", 3)
    for i in range(4):
        y = 36.3 + i * 1.05
        pts = [(-12.97, y, z + 2.0), (-12.97, y + .8, z + 2.05), (-12.97, y + .8, z + 3.1), (-12.97, y, z + 3.1)]
        b.k.face(R, pts, [(0, 0), (1, 0), (1, 1), (0, 1)], "burlap", (.8, .75, .65))
        b.k.face(R, [(p[0] - .06, p[1], p[2]) for p in pts[::-1]], [(0, 1), (1, 1), (1, 0), (0, 0)], "burlap", (.8, .75, .65))
    for i in range(5):
        for j in range(3 - i // 2):
            b.k.tube(R, (-4.0, 26.0 + j * .62 + i * .15, z + .3 + i * .5), (1.0, 26.0 + j * .62 + i * .15, z + .3 + i * .5), .3, "rust", 10, b.r.uniform(.8, 1.1))
    b.nook("behind the pipe stack", -1.5, 28.4, z + .05)
    b.weeds(L, x0 + 1, y0 + 1, -20, 26, z, 40)
    b.litter(L, x0 + 1, y0 + 1, x1 - 1, y0 + 3, z, 25)
    for x in range(-28, 18, 7):
        b.k.card(L, (x, y0 - .03, H + .9), 1.8, b.r.uniform(2.0, 5.0), "ivy", 0, math.pi)
        if x + 3 > 0:
            b.k.card(L, (x + 3, CUT + .23, H + .1), 1.8, b.r.uniform(2.0, 5.0), "ivy", 0, math.pi)

    b.box(P, -22.0, 28.2, 5.88, 12.0, 29.8, 6.0, "steel", .75)
    for x in range(-22, 13, 4):
        for y in (28.28, 29.72):
            b.k.tube(P, (x, y, 6.0), (x, y, H), .025, "rust", 5, .9)
    b.rail(P, (-22, 29.76), (12, 29.76), 6.0)
    for a0, a1 in ((-22, 2.9), (4.4, 12)):
        b.rail(P, (a0, 28.24), (a1, 28.24), 6.0)
    b.rail(P, (12, 28.24), (12, 29.76), 6.0)
    b.ladder(P, (-10.95, 28.65), (1, 0), 6.0, z, 1.1)

    b.box(P, -29.6, 28.2, 3.75, -22.0, 43.6, 3.9, "wood", .85)
    for y in (28.4, 33.0, 38.0, 43.0):
        b.box(P, -22.35, y - .15, 0, -22.05, y + .15, 3.75, "steel", .7)
    b.rail(P, (-29.55, 28.25), (-25.9, 28.25), 3.9)
    b.rail(P, (-22.05, 29.9), (-22.05, 40.3), 3.9)
    b.rail(P, (-22.05, 42.1), (-22.05, 43.5), 3.9)
    b.stair(P, (-14.85, 41.2), (-1, 0), .09, 3.9, 1.5, .55)
    b.stair(P, (-25.85, 29.0), (1, 0), 3.9, 6.0, 1.5, .55)
    for x, y, h in ((-28.8, 37.0, 1.2), (-28.6, 38.4, 1.9), (-27.5, 38.3, .9), (-28.8, 34.5, .8)):
        b.crate(P, x, y, 3.9, 1.1, 1.1, h, b.r.uniform(-.2, .2))
    b.nook("behind the loft crates", -29.0, 40.2, 3.95)
    b.crate(P, -27.0, 20.0, .09, 1.4, 1.4, 1.4, .1)
    b.hut(P, L, -29.4, 29.0, -24.0, 36.0, .09, 2.5, "x+", "board")
    b.crate(P, -28.72, 35.32, .09, 1.0, 1.0, 1.0)
    b.nook("room under the loft", -28.0, 30.5, .15)


    b.box(P, 1.2, 18.0, 7.85, 7.0, 23.6, 8.0, "board", .9)
    for x in (1.35, 6.85):
        for y in (18.15, 23.45):
            b.k.tube(P, (x, y, 8.0), (x, y, H), .03, "rust", 5, .9)
    b.rail(P, (1.25, 18.05), (6.95, 18.05), 8.0)
    b.rail(P, (1.25, 18.05), (1.25, 23.55), 8.0)
    b.rail(P, (6.95, 18.05), (6.95, 23.55), 8.0)
    b.rail(P, (1.25, 23.55), (2.9, 23.55), 8.0)
    b.rail(P, (4.4, 23.55), (6.95, 23.55), 8.0)
    b.stair(P, (3.65, 28.2), (0, -1), 6.0, 8.0, 1.3, .66)
    b.crate(P, 2.0, 19.0, 8.0, 1.0, 1.0, .9, .2)
    b.nook("hanging loft", 5.8, 19.2, 8.05)

    for c in (20.0, 25.0, 30.0, 35.0):
        b.box(P, 12.4, c - .1, 0, x1 - WALL, c + .1, 3.0, "brick", .9)
    b.box(P, 12.4, 20.1, 0, 12.6, 21.6, 3.0, "brick", .9)
    b.box(P, 12.4, 23.2, 0, 12.6, 26.6, 3.0, "brick", .9)
    b.box(P, 12.4, 28.2, 0, 12.6, 34.9, 3.0, "brick", .9)
    b.box(P, 12.4, 21.6, 2.3, 12.6, 23.2, 3.0, "brick", .9)
    b.box(P, 12.4, 26.6, 2.3, 12.6, 28.2, 3.0, "brick", .9)
    b.box(P, 12.4, 20.0, 3.0, x1 - WALL, 30.1, 3.15, "concrete", .85)
    b.box(P, 12.4, 30.1, 3.0, 14.4, 35.1, 3.15, "concrete", .85)
    b.box(P, 15.8, 30.1, 3.0, x1 - WALL, 35.1, 3.15, "concrete", .85)
    b.box(P, 14.4, 30.1, 3.0, 15.8, 31.4, 3.15, "concrete", .85)
    b.box(P, 14.4, 33.0, 3.0, 15.8, 35.1, 3.15, "concrete", .85)
    b.crate(P, 11.7, 26.3, .09, 1.1, 1.3, 1.9, .05)
    b.crate(P, 11.6, 28.75, .09, 1.0, 1.0, 1.0, -.2)
    b.nook("store behind the crates", 16.8, 26.0, .15)
    b.crate(P, 11.4, 33.6, .09, 1.6, 1.4, 1.5, .03)
    b.crate(P, 11.5, 35.6, .09, 1.5, 1.5, .75, -.04)
    b.crate(P, 16.6, 34.0, .09, 1.4, 1.4, 1.35, .1)
    b.crate(P, 16.8, 31.0, .09, .8, .8, .7, .3)
    b.nook("sealed room", 13.4, 32.0, .15)
    b.nook("open store", 16.5, 22.0, .15)

    ox, oy = -6.4, -.3
    for a0, a1, c0, c1, z0 in ((-2.0, -1.7, 32.0, 35.5, 0), (3.7, 4.0, 32.0, 35.5, 0), (-1.7, 3.7, 32.0, 32.3, 0), (-1.7, .2, 35.2, 35.5, 0), (1.8, 3.7, 35.2, 35.5, 0), (.2, 1.8, 35.2, 35.5, 2.3)):
        b.box(P, a0 + ox, c0 + oy, z0, a1 + ox, c1 + oy, 5.0, "rust", 1.1)
    b.box(P, -2.2 + ox, 31.8 + oy, 5.0, 4.2 + ox, 35.7 + oy, 5.2, "steel", .9)
    for i in range(6):
        b.k.tube(P, (-1.8 + i * 1.1 + ox, 31.8 + oy, 5.6), (-1.8 + i * 1.1 + ox, 35.8 + oy, 5.6), .25, "steel", 10, 1.1)
    b.k.tube(P, (1.0 + ox, 33.4 + oy, 5.2), (1.0 + ox, 33.4 + oy, H), .5, "rust", 12, 1.0)
    b.nook("inside the drawing tower", -.8 + ox, 33.0 + oy, .15)

    for row, y in enumerate((19.0, 21.4, 23.8)):
        for x in (-26.0 + row, -19.0 + row * .6, -13.0):
            if (row, x) == (1, -13.0):
                continue
            for s in (-1, 1):
                for i in range(3):
                    a = x + i * 1.7
                    b.k.bar(P, (a, y + s * .55, .09), (a, y, 2.3), .08, .08, "wood", .8)
                b.glazing(P, G, (x, y + s * .5, .25), (x + 3.4, y + s * .5, .25), (x + 3.4, y + s * .1, 2.15), (x, y + s * .1, 2.15), 3, 1, .35)
            b.k.bar(P, (x, y, 2.3), (x + 3.4, y, 2.3), .1, .1, "wood", .8)
    for x, y in ((-8, 40), (-4, 24), (5, 39), (7, 26), (-18, 32), (-12, 17), (14, 41)):
        for i in range(b.r.randrange(2, 5)):
            b.crate(P, x + b.r.uniform(-.9, .9), y + b.r.uniform(-.9, .9), .09, b.r.uniform(.6, 1.3), b.r.uniform(.6, 1.1), b.r.uniform(.4, 1.1), b.r.random() * 3)
    for y, zz, rr, mat in ((14.9, 4.4, .16, "rust"), (15.2, 4.9, .1, "teal"), (43.0, 4.2, .22, "steel")):
        b.k.tube(P, (x0 + .5, y, zz), (x1 - .5 if y < 40 else -.5, y, zz), rr, mat, 10, 1.1)
    for x in (-15, -5, 5):
        for y in (25, 33):
            b.k.tube(P, (x, y, 8.4), (x, y, H), .012, "dark", 4)
            b.k.lathe(P, (x, y, 8.2), [(.4, 0), (.34, .08), (.1, .3)], "rust", 12)
    b.weeds(L, -12, 16, 8, 24, .09, 45)
    b.weeds(L, 4, 38, 11, 43, .09, 30)
    b.litter(L, x0 + 1, y0 + 1, 11, y1 - 1, .09, 150)
    for x in (-24, -13, -1):
        b.leaves(L, x, y1 - .5, 9.4, 3, .2, h=3.5)

    portals = [((-6, y0 - .2, 5.5), 46, 8, "S"), ((-6, y1 + .2, 4.8), 46, 9.4, "N"), ((x0 - .2, 29, 5.5), 28, 8, "W"), ((x1 + .2, 25, 6), 20, 7, "E")]
    portals += [(((a0 + a1) / 2, (c0 + c1) / 2, H + 1.8), a1 - a0, c1 - c0, "T") for a0, c0, a1, c1 in holes]
    box = [x0, y0, x1, CUT + .2, H]
    more = [[x0, CUT + .2, 0, y1, H], [0, CUT + .2, x1, y1, LOW + DECK]]
    return [dict(group=S, room=box, portals=portals, more=more), dict(group=P, room=box, portals=portals), dict(group=R, room=None, portals=[])]


def bridge(b):
    S, R, L = "f1", "f1r", "f1_leaf"
    y, high = 36.0, SHEET[4] + DECK
    end = b.stair(R, (24.35, y), (-1, 0), 8.22, high, 1.3, .52)
    b.box(R, 17.0, CUT - .1, high - .12, end[0], y + .72, high, "steel", .75)
    b.rail(R, (17.04, CUT + .2), (17.04, y + .7), high)
    b.rail(R, (17.04, y + .7), (end[0], y + .7), high)
    b.rail(R, (SHEET[2] + .05, CUT + .1), (end[0], CUT + .1), high)
    for s in (-.6, .6):
        b.k.tube(R, (21.6, y + s, 0), (21.6, y + s, 9.5), .09, "rust", 8, .9)
    b.k.bar(R, (21.6, y - .6, 3), (21.6, y + .6, 6), .07, .07, "rust", .9)
    b.k.bar(R, (21.6, y + .6, 6), (21.6, y - .6, 9), .07, .07, "rust", .9)
    carve(b.k, (23.4, y - .72, 8.24), (25.2, y + .72, 10.0), ("r05",))


def kiln_oven(b, g, cx, cy, gap):
    n, rad = 14, 2.8
    for i in range(n):
        a = math.tau * i / n
        if abs(math.remainder(a - gap, math.tau)) < .35:
            continue
        b.k.box(g, (cx + rad * math.cos(a), cy + rad * math.sin(a), 1.25), (.45, math.tau * rad / n + .1, 2.5), "brick", rot=(0, 0, a), tint=b.r.uniform(.6, 1.0))
    b.k.lathe(g, (cx, cy, 2.45), [(3.05, 0), (2.9, .45), (2.3, 1.1), (1.3, 1.55), (.5, 1.7)], "brick", 14, tint=.85, cap=(False, False))
    b.k.lathe(g, (cx, cy, 2.44), [(0, .02), (3.04, 0)], "dark", 14, tint=.7, cap=(False, False))
    b.k.lathe(g, (cx, cy, 4.1), [(.5, 0), (.45, 1.6), (.55, 1.7), (.4, 1.7)], "rust", 12, cap=(False, False))
    b.k.box(g, (cx - .6 * math.cos(gap), cy - .6 * math.sin(gap), .45), (1.2, 1.6, .08), "rust", rot=(0, 0, gap), tint=.8)


def kiln(b):
    x0, y0, x1, y1, H = KILN
    S, R, G, L = "f2", "f2r", "f2_glass", "f2_leaf"
    first = len(NOOKS)
    for i in range(7):
        for j in range(6):
            a, c = x0 + i * 4, y0 + j * 11 / 3
            pts = [(a, c, .09), (a + 4, c, .09), (a + 4, c + 11 / 3, .09), (a, c + 11 / 3, .09)]
            b.k.face(S, pts, [(p[0] / 4, p[1] / 4) for p in pts], "floor" if (i + j) % 3 else "concrete", b.r.uniform(.8, 1.0))
    b.wall(S, G, False, y0 + .2, x0, x1, 0, H, "brick", [(76, 78.4, 0, 3.0)], [(a, a + 3.2, 2.2, 5.6) for a in (55.5, 61, 66.5, 71.8)])
    b.wall(S, G, False, y1 - .2, x0, x1, 0, H, "brick", [(66, 68, 0, 2.8)], [(a, a + 3.2, 2.2, 5.6) for a in (55.5, 61, 71.5, 76.5)])
    b.wall(S, G, True, x0 + .2, y0 + WALL, y1 - WALL, 0, H, "brick", [(4.5, 8.6, 0, 3.6)], [(c, c + 3, 3.0, 6.0) for c in (-8, -.5)])
    b.wall(S, G, True, x1 - .2, y0 + WALL, y1 - WALL, 0, H, "brick", [(-3, 1, 0, 3.8), (7, 8.4, .9, 2.6)], [(c, c + 3, 3.0, 6.0) for c in (-8.5, 3)])
    for a in (59.6, 65.2, 70.6, 75.6):
        b.box(S, a - .3, y0 - .2, 0, a + .3, y0 + .6, H, "concrete", .9)
        b.box(S, a - .2, y0 + WALL, H - .6, a + .2, y1 - WALL, H, "wood", .7)
    mon = (61.0, -3.0, 75.0, 3.0)
    cuts = [(mon[0], mon[1], mon[2], mon[3]), (77.0, 5.0, 79.0, 8.0)]
    xs = sorted({x0, x1, *[h[0] for h in cuts], *[h[2] for h in cuts]})
    ys = sorted({y0, y1, *[h[1] for h in cuts], *[h[3] for h in cuts]})
    for a0, a1 in zip(xs, xs[1:]):
        for c0, c1 in zip(ys, ys[1:]):
            mx, my = (a0 + a1) / 2, (c0 + c1) / 2
            if any(h[0] < mx < h[2] and h[1] < my < h[3] for h in cuts):
                continue
            under = [(a0, c0, H), (a0, c1, H), (a1, c1, H), (a1, c0, H)]
            top = [(a0, c0, H + DECK), (a1, c0, H + DECK), (a1, c1, H + DECK), (a0, c1, H + DECK)]
            b.k.face(S, under, [(p[0] / 2, p[1] / 2) for p in under], "board", b.r.uniform(.7, 1.0))
            b.k.face(R, top, [(p[0] / 2.2, p[1] / 2.2) for p in top], "gravel", b.r.uniform(.7, 1.0))
    a0, c0, a1, c1 = mon
    z = H + DECK
    for c in (c0, c1):
        b.glazing(R, G, (a0, c, z + .2), (a1, c, z + .2), (a1, c, z + 1.7), (a0, c, z + 1.7), 16, 2, .18)
        b.box(R, a0, c - .1, H, a1, c + .1, z + .2, "concrete", .85)
    for a in (a0, a1):
        b.box(R, a - .1, c0 + .1, H, a + .1, c1 - .1, z + 1.7, "corrugated", .9)
    for s, c in ((1, c0), (-1, c1)):
        b.k.face(R, [(a0 - .3, c - s * .3, z + 1.7), (a1 + .3, c - s * .3, z + 1.7), (a1 + .3, 0, z + 2.6), (a0 - .3, 0, z + 2.6)][::s], [(0, 0), (7, 0), (7, 1.7), (0, 1.7)][::s], "corrugated", .95)
        b.k.face(S, [(a0 - .3, c - s * .3, z + 1.66), (a1 + .3, c - s * .3, z + 1.66), (a1 + .3, 0, z + 2.56), (a0 - .3, 0, z + 2.56)][::-s], [(0, 0), (7, 0), (7, 1.7), (0, 1.7)][::-s], "board", .7)

    b.box(R, x0, y0, z, 70.6, y0 + .3, z + .8, "brick", .9)
    b.box(R, 72.4, y0, z, x1, y0 + .3, z + .8, "brick", .9)
    b.box(R, x0, y1 - .3, z, x1, y1, z + .8, "brick", .9)
    b.box(R, x0, y0 + .3, z, x0 + .3, y1 - .3, z + .8, "brick", .9)
    b.box(R, x1 - .3, y0 + .3, z, x1, y1 - .3, z + .8, "brick", .9)
    end = b.stair(R, (59.0, -11.3), (1, 0), 0, z, 1.4, .46)
    b.box(R, end[0], -12.0, z - .12, 72.4, -9.7, z, "steel", .75)
    b.rail(R, (end[0], -11.96), (72.4, -11.96), z)
    b.rail(R, (72.36, -11.96), (72.36, -10.1), z)
    for x in (end[0] + .1, 72.2):
        b.k.tube(R, (x, -11.9, 0), (x, -11.9, z), .08, "rust", 7)
    b.hut(R, L, 77.5, -8.8, 81.2, -4.0, z, 2.4, "x-")
    b.crate(R, 80.63, -4.57, z, .8, .8, .8)
    b.nook("kiln roof shed", 80.0, -7.8, z + .05)
    b.duct(R, 55.0, 5.5, 72.0, 6.7, z, 1.1)
    b.duct(R, 70.8, 6.7, 72.0, 11.0, z, 1.1)
    b.nook("behind the kiln duct", 70.0, 9.5, z + .05)
    for x, y, s in ((56.5, -6, 1.3), (59, -7.5, .9), (57, 2, 1.0), (79, 2, 1.1), (63, 9.5, .8)):
        b.vent(R, x, y, z, s)
    b.tank(R, 57.0, 9.0, z)
    b.weeds(L, 73, 7, 81, 11, z, 30)
    b.nook("monitor roof", 68.0, 0.0, z + 2.65)
    b.box(R, 73.6, -4.2, z, 74.8, -3.0, z + .9, "crate", .9)
    b.box(R, 75.2, -3.0, z, 76.2, -2.0, z + 1.7, "rust", .9)

    for cx, cy, gap in ((60.0, 6.0, -1.2), (68.0, -5.2, 2.0), (75.5, 5.6, 3.6)):
        kiln_oven(b, S, cx, cy, gap)
        b.nook("inside a kiln", cx - 1.2 * math.cos(gap), cy - 1.2 * math.sin(gap), .15)
    for y in (-1.2, 1.2):
        b.box(S, x0 + .5, y - .05, .09, x1 - .5, y + .05, .13, "steel", 1.2)
    b.box(S, 63.0, -1.4, .3, 66.0, 1.4, .5, "rust", .9)
    for i in range(4):
        b.box(S, 63.2 + i * .7, -1.2, .5, 63.7 + i * .7, 1.2, 1.5 - (i % 2) * .4, "brick", .9)
    for x, y in ((55.5, -8.2), (56.8, -8.6), (80.0, -8.0), (56.0, 10.0), (71.0, 10.3)):
        b.crate(S, x, y, .09, 1.2, 1.1, b.r.uniform(.6, 1.4), b.r.uniform(-.4, .4))
    b.box(S, 70.0, -9.6, .09, 70.2, -7.4, 2.7, "brick", .9)
    b.box(S, 74.0, -9.6, .09, 74.2, -7.4, 2.7, "brick", .9)
    b.box(S, 70.2, -7.6, .09, 72.6, -7.4, 2.7, "brick", .9)
    b.box(S, 70.0, -9.6, 2.7, 74.2, -7.4, 2.85, "board", .8)
    b.nook("coal hole", 71.0, -8.6, .15)
    b.litter(L, x0 + 1, y0 + 1, x1 - 1, y1 - 1, .09, 70)
    b.weeds(L, x1 - 5, y1 - 6, x1 - 1, y1 - 1, .09, 25)
    b.leaves(L, 78, 6.5, H - .02, 5, .8, h=2.5)

    for y in (-.6, 3.7):
        for x in (49.7, 51.8, 53.6):
            b.box("roofs", x - .08, y - .08, 0, x + .08, y + .08, 3.4, "wood", .8)
    b.box("roofs", 49.4, -1.0, 3.4, 54.0, 4.1, 3.55, "board", .85)
    b.ladder("roofs", (51.0, -1.0), (0, -1), 0, 3.55, .9)
    b.crate("roofs", 53.2, 3.2, 3.55, .9, .9, .8, .3)
    b.nook("passage roof", 52.8, 1.0, 3.6)
    for g in (S, R, G, L):
        part = b.k.parts[g]
        part.v = [(p[0], p[1] - SOUTH, p[2]) for p in part.v]
    for q in NOOKS[first:]:
        if q["name"] != "passage roof":
            q["pos"][2] = round(q["pos"][2] + SOUTH, 2)
    y0, y1 = y0 - SOUTH, y1 - SOUTH
    portals = [(((x0 + x1) / 2, y0 - .2, 4), 26, 5, "S"), (((x0 + x1) / 2, y1 + .2, 4), 26, 5, "N"), ((x0 - .2, -4, 3), 20, 6, "W"), ((x1 + .2, -4, 3), 20, 6, "E"), ((68, -SOUTH, H + 3), 14, 6, "T")]
    return [dict(group=S, room=[x0, y0, x1, y1, H], portals=portals), dict(group=R, room=None, portals=[])]


def room_of(kind):
    return next((q for q in PLAN["rooms"] if q["type"] == kind), None)


def slabs(k, q):
    z = q["h"] + .22
    out = []
    part = k.parts.get(f"r{q['id']:02d}")
    for f, mat in zip(part.f, part.m):
        pts = [part.v[i] for i in f]
        if mat == "gravel" and all(abs(p[2] - z) < .01 for p in pts):
            out.append((min(p[0] for p in pts), min(p[1] for p in pts), max(p[0] for p in pts), max(p[1] for p in pts)))
    return out


def dress_roof(b, k, q, seed, taken=None):
    r = random.Random(seed)
    flat = slabs(k, q)
    z = q["h"] + .22

    def solid(x0, y0, x1, y1):
        pts = [(x0 + (x1 - x0) * i / 4, y0 + (y1 - y0) * j / 4) for i in range(5) for j in range(5)]
        return all(any(a - .01 <= x <= c + .01 and b_ - .01 <= y <= d + .01 for a, b_, c, d in flat) for x, y in pts)

    if taken is None:
        taken = [(e["ex"] - 1.2, -e["ez"] - 1.2, e["ex"] + 1.2, -e["ez"] + 1.2) for e in LADDERS] + [(23.6, 34.8, 26.8, 37.4)]

    def place(w, d):
        for _ in range(80):
            x, y = r.uniform(q["x0"] + .8, q["x1"] - .8 - w), r.uniform(q["y0"] + .8, q["y1"] - .8 - d)
            if solid(x, y, x + w, y + d) and all(x + w + .8 < a or x - .8 > c or y + d + .8 < b_ or y - .8 > e for a, b_, c, e in taken):
                taken.append((x, y, x + w, y + d))
                return x, y
        return None

    spot = place(3.2, 3.0)
    if spot:
        x, y = spot
        b.hut("roofs", "roofs_leaf", x, y, x + 3.2, y + 3.0, z, 2.3, r.choice(("x-", "x+", "y-", "y+")), r.choice(("corrugated", "board")))
        b.nook(f"shed on the {q['type']} roof", x + .9, y + .9, z + .05)
    spot = place(4.0, .9)
    if spot:
        b.duct("roofs", spot[0], spot[1], spot[0] + 4.0, spot[1] + .9, z, .8)
    for _ in range(3):
        spot = place(1.1, 1.1)
        if spot:
            b.vent("roofs", spot[0] + .55, spot[1] + .55, z, r.uniform(.7, 1.1))
    for _ in range(2):
        spot = place(1.8, 1.2)
        if spot:
            x, y = spot
            b.crate("roofs", x + .5, y + .5, z, .9, .9, r.uniform(.5, 1.0), r.random())
            b.k.box("roofs", (x + 1.2, y + .7, z + .45), (1.3, 1.0, .06), "corrugated", rot=(0, .7, r.random()), tint=.9)
    spot = place(2.5, 2.5)
    if spot:
        b.weeds("roofs_leaf", spot[0], spot[1], spot[0] + 2.5, spot[1] + 2.5, z, 18)
    return taken


def old_roofs(b, k):
    z = 9.3
    carve(k, (15.7, -10.8, z + .02), (17.3, -9.9, 12.0), ("outside", "shell"))
    carve(k, (4.9, 9.9, z + .02), (6.7, 10.8, 12.0), ("outside", "shell"))
    carve(k, (21.4, 4.4, z + .02), (22.4, 6.0, 12.0), ("outside", "shell"))
    b.ladder("roofs", (16.5, -10.5), (0, -1), 0, z, 1.2)
    b.box("roofs", 16.0, -10.3, 9.1, 17.0, -9.6, 9.32, "steel", .7)
    b.box("roofs", 21.3, 4.6, 9.28, 22.7, 5.8, 9.42, "steel", .7)
    b.hut("roofs", "roofs_leaf", -20.8, 3.6, -16.8, 8.4, z, 2.4, "x+")
    b.crate("roofs", -20.0, 7.6, z, .9, .9, .8, .3)
    b.nook("shed on the furnace roof", -19.8, 4.6, z + .05)
    b.tank("roofs", -18.5, -5.5, z)
    b.duct("roofs", -15.5, -8.0, -1.0, -6.8, z, .9)
    b.duct("roofs", -2.2, -6.8, -1.0, -2.2, z, .9)
    b.duct("roofs", 1.0, 5.6, 10.0, 6.8, z, 1.2)
    b.nook("behind the furnace roof duct", 3.0, 8.4, z + .05)
    for x, y, s in ((-13, 6, 1.2), (-10.5, 7.5, .8), (7, -6, 1.1), (9.5, -7.5, .9), (19, -6, 1.0), (-4, 6.5, .8)):
        b.vent("roofs", x, y, z, s)
    for x in (-9.0, 1.6):
        b.box("roofs", x, -.8, 9.3, x + .9, .8, 10.0, "crate", .9)
    b.box("roofs", -2.7, -.5, 11.22, 1.4, .5, 11.3, "board", .9)
    b.nook("between the roof monitors", -.7, .0, z + .05)
    b.weeds("roofs_leaf", 17, 5, 21, 9, z, 30)
    b.litter("roofs_leaf", -20, -9, 20, 9, z, 60)

    for kind, face, n, height in (
        ("locker_room", lambda q: (70.0, q["y0"] - .35), (0, -1), .22),
        ("workshop", lambda q: (12.0, q["y0"] - .35), (0, -1), .55),
        ("engraving_studio", lambda q: (q["x1"] + .35, 72.0), (1, 0), .22),
        ("showroom", lambda q: (q["x1"] + .35, 31.6), (1, 0), .5),
    ):
        q = room_of(kind)
        if q:
            b.ladder("roofs", face(q), n, 0, q["h"] + height, 1.35)
    for i, kind in enumerate(("locker_room", "canteen", "boiler_room", "batch_house", "foreman_office", "mould_store", "laboratory", "engraving_studio", "warehouse", "annealing_gallery", "cutting_shop", "packing_room", "workshop", "showroom")):
        q = room_of(kind)
        if q:
            taken = dress_roof(b, k, q, 900 + i)
            if (q["x1"] - q["x0"]) * (q["y1"] - q["y0"]) > 280:
                dress_roof(b, k, q, 950 + i, taken)


def finish(b, k):
    feet = [(e["ex"] - .9, -e["ez"] - .9, e["ex"] + .9, -e["ez"] + .9) for e in LADDERS]
    feet += [(q["pos"][0] - .6, -q["pos"][2] - .6, q["pos"][0] + .6, -q["pos"][2] + .6) for q in NOOKS]
    feet += [(23.6, 34.8, 26.8, 37.4), (4.4, 14.0, 7.2, 17.0), (14.0, 33.6, 18.0, 35.6), (69.8, -15.0, 73.0, -12.6), (4.4, 7.4, 7.2, 10.0)]
    high = SHEET[4] + DECK
    tops.furnish(b, (SHEET[0] + .4, SHEET[1] + .4, SHEET[2] - .4, SHEET[3] - .4), high, 21, feet)
    tops.furnish(b, (-21.6, -9.6, 21.6, 9.6), 9.3, 22, feet)
    tops.furnish(b, (KILN[0] + .4, KILN[1] - SOUTH + .4, KILN[2] - .4, KILN[3] - SOUTH - .4), KILN[4] + DECK, 23, feet, 1.3)
    x0, y0, x1, y1 = great.HALL[:4]
    tops.furnish(b, (x0 + .4, y0, x1 - .4, y1 - .4), great.TOP, 24, feet, .7)
    for i, q in enumerate(q for q in PLAN["rooms"][1:] if not q["outdoor"]):
        tops.furnish(b, (q["x0"] + .3, q["y0"] + .3, q["x1"] - .3, q["y1"] - .3), q["h"] + .22, 30 + i, feet, 1.35)
    tops.pipe_bridge(b, [(-16.4, 9.45, 9.3), (-16.4, 9.45, 13.4), (-16.4, 17.6, 13.4), (-16.4, 17.6, 11.3)], .2)
    tops.pipe_bridge(b, [(-28, 42.6, 11.3), (-28, 42.6, 14.2), (-28, 43.7, 14.2)], .22, "teal")
    tops.pipe_bridge(b, [(18.6, 3.0, 9.3), (18.6, 3.0, 12.6), (27, 3.0, 12.6), (27, 3.0, 9.3)], .16)
    tops.pipe_bridge(b, [(34, 34.0, 0), (34, 34.0, 10.2), (34, 38.0, 10.2), (34, 38.0, 8.3)], .16, "teal")
    for cx, cy in ((60.0, 1.0), (68.0, -10.2), (75.5, .6)):
        k.lathe(tops.T, (cx, cy, KILN[4] - .4), [(.55, 0), (.55, .8), (.95, .85), (.95, 1.15), (.62, 1.3), (.5, 5.0), (.66, 5.1), (.66, 5.6), (.4, 5.6)], "brick", 14, tint=.95, cap=(False, False))


def way(c, u, o, along_y, name):
    x, y = (c, u) if along_y else (u, c)
    nx, ny = (o, 0) if along_y else (0, o)
    return dict(name=name, x=round(x, 2), z=round(-y, 2), nx=nx, nz=-ny)


def build(kit, out):
    LADDERS.clear()
    NOOKS.clear()
    keep = kit.r
    kit.r = random.Random(555)
    b = Build(kit)
    LADDERS.append(dict(x=-17.02, z=6.1, nx=1, nz=0, base=0.0, top=3.5, ex=-17.85, ez=6.1))
    openings(kit, b)
    old_roofs(b, kit)
    parts = sheet(b) + kiln(b) + great.build(b) + [dict(group="roofs", room=None, portals=[])]
    finish(b, kit)
    parts.append(dict(group=tops.T, room=None, portals=[]))
    kit.r = keep
    out.mkdir(parents=True, exist_ok=True)
    places = []
    for name, x0, y0, x1, y1, h in (("Sheet Hall", *SHEET[:3], CUT + .2, SHEET[4]), ("Sheet Hall", SHEET[0], CUT, 0, SHEET[3], SHEET[4]), ("Packing Annex", 0, CUT + .2, SHEET[2], SHEET[3], LOW),
                                    ("Kiln Shed", KILN[0], KILN[1] - SOUTH, KILN[2], KILN[3] - SOUTH, KILN[4]), ("Great Hall", *great.HALL)):
        places.append(dict(name=name, low=[x0, -.5, -y1], high=[x1, h, -y0]))
        places.append(dict(name="Roof of the " + name if name != "Packing Annex" else "Roof terrace", low=[x0 - .5, h, -y1 - .5], high=[x1 + .5, h + 16, -y0 + .5]))
    (out / "factory.json").write_text(json.dumps(dict(places=places, ladders=LADDERS, nooks=NOOKS, doors=[way(d["c"], d["u"], d["o"], d["along_y"], d["room"]) for d in DOORS] + [way(*w) for w in HALLWAYS]), indent=1))
    return parts
