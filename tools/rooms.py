import json
import math
import random

from mathutils import Euler, Matrix, Vector

from items import Items
from pieces import furnish

HALL = 0
DOOR_H = 2.7
OUT = .35
THIN = .06

GREEN, CREAM, RED, NAVY, OCHRE = (.20, .42, .30), (1.0, .92, .72), (.60, .16, .10), (.14, .26, .42), (.86, .62, .26)

STYLE = {
    "batch_house": dict(floor="floor", dado=None, wall=("plaster", .95), roof="collapse", ceil="ceiling", sill=3.6, bay=4.0, broken=.2, plants=1.0),
    "mould_store": dict(floor="cement", dado=None, wall=("brick", .8), roof="skylights", ceil="concrete", sill=3.4, bay=4.6, broken=.15, plants=.4),
    "cutting_shop": dict(floor="cement", dado=("paint", GREEN, 1.5), wall=("plaster", 1.0), roof="sawtooth", ceil="timber", sill=1.2, bay=4.0, broken=.12, plants=.6),
    "engraving_studio": dict(floor="parquet", dado=("tiles", .95, 1.3), wall=("paint", CREAM), roof="lantern", ceil="ceiling", sill=.95, bay=3.2, broken=.25, plants=1.6),
    "packing_room": dict(floor="board", dado=None, wall=("brick", 1.05), roof="gable", ceil="board", sill=1.4, bay=4.4, broken=.15, plants=.6),
    "warehouse": dict(floor="cement", dado=("concrete", .85, 1.1), wall=("brick", .95), roof="sawtooth", ceil="corrugated", sill=4.2, bay=5.0, broken=.18, plants=.8),
    "boiler_room": dict(floor="floor", dado=("concrete", .6, 1.4), wall=("brick", .7), roof="collapse", ceil="concrete", sill=3.4, bay=3.6, broken=.1, plants=.5),
    "workshop": dict(floor="concrete", dado=("paint", NAVY, 1.4), wall=("brick", .95), roof="gable", ceil="board", sill=1.2, bay=3.8, broken=.1, plants=.4),
    "laboratory": dict(floor="tiles", dado=("tiles", 1.0, 2.0), wall=("paint", (.72, .92, .84)), roof="skylights", ceil="plaster", sill=1.1, bay=3.0, broken=.15, plants=1.0),
    "foreman_office": dict(floor="parquet", dado=("wood", .8, 1.1), wall=("paint", OCHRE), roof="skylights", ceil="plaster", sill=.9, bay=2.8, broken=.2, plants=.9),
    "canteen": dict(floor="checker", dado=("tiles", .95, 1.6), wall=("paint", (.80, .92, .70)), roof="collapse", ceil="plaster", sill=1.1, bay=3.8, broken=.2, plants=1.6),
    "locker_room": dict(floor="tiles", dado=("tiles", .9, 2.2), wall=("paint", (.60, .80, .88)), roof="skylights", ceil="concrete", sill=2.4, bay=3.0, broken=.15, plants=.7),
    "archive": dict(floor="parquet", dado=("wood", .6, 1.2), wall=("paint", (.62, .50, .36)), roof="lantern", ceil="timber", sill=1.6, bay=3.4, broken=.1, plants=.5),
    "annealing_gallery": dict(floor="floor", dado=("brick", .9, 1.2), wall=("plaster", 1.0), roof="lantern", ceil="ceiling", sill=1.2, bay=4.2, broken=.25, plants=2.2),
    "showroom": dict(floor="checker", dado=("paint", RED, 1.0), wall=("paint", CREAM), roof="lantern", ceil="plaster", sill=.6, bay=3.6, broken=.12, plants=1.0),
}


def load(path):
    raw = json.loads(path.read_text())
    rooms, doors, items, spots = [], [], [], []
    for q in raw["rooms"]:
        x0, z0, x1, z1 = (v / 10 for v in q["rect"])
        rooms.append(dict(id=int(q["id"]), type=q["type"], name=q["name"], x0=x0, x1=x1, y0=-z1, y1=-z0, h=q["height"] / 10, outdoor=q["outdoor"]))
    for q in raw["doors"]:
        x, _, z = q["pos"]
        doors.append(dict(a=int(q["a"]), b=int(q["b"]), kind=q["kind"], x=x / 10, y=-z / 10, along="y" if q["axis"] == "z" else "x", w=q["width"] / 10))
    for q in raw["items"]:
        x, y, z = q["pos"]
        w, h, d = q["size"]
        items.append(dict(id=q["id"], room=int(q["room"]), kind=q["kind"], colour=q["colour"], mark=q["mark"], x=x / 10, y=-z / 10, z=y / 10, rot=q["yaw"] * math.pi / 2, w=w / 10, h=h / 10, d=d / 10, turned=q["yaw"] % 2 == 1))
    for q in raw["spots"]:
        x, y, z = q["pos"]
        spots.append(dict(room=int(q["room"]), kind=q["kind"], x=x / 10, y=-z / 10, z=y / 10))
    green = [dict(room=int(q["room"]), kind=q["kind"], x=q["pos"][0] / 10, y=-q["pos"][2] / 10, s=q["scale"] / 10) for q in raw["greenery"]]
    return dict(rooms=rooms, doors=doors, items=items, spots=spots, greenery=green)


def footprint(item, pad=0.0):
    w, d = (item["d"], item["w"]) if item["turned"] else (item["w"], item["d"])
    return item["x"] - w / 2 - pad, item["y"] - d / 2 - pad, item["x"] + w / 2 + pad, item["y"] + d / 2 + pad


class Room:
    def __init__(self, kit, plan, room, plant, tree):
        self.k, self.plan, self.q, self.r = kit, plan, room, kit.r
        self.plant, self.tree = plant, tree
        self.name = f"r{room['id']:02d}"
        self.s, self.f, self.g = self.name, self.name + "_leaf", self.name + "_glass"
        self.x0, self.x1, self.y0, self.y1, self.h = room["x0"], room["x1"], room["y0"], room["y1"], room["h"]
        self.w, self.l = self.x1 - self.x0, self.y1 - self.y0
        self.style = STYLE[room["type"]]
        self.doors = [d for d in plan["doors"] if d["kind"] == "door" and room["id"] in (d["a"], d["b"])]
        self.items = [i for i in plan["items"] if i["room"] == room["id"]]
        self.portals = []
        self.taken = []
        self.holes = []

    def free(self, x, y, pad=.3):
        if not (self.x0 + pad < x < self.x1 - pad and self.y0 + pad < y < self.y1 - pad):
            return False
        for i in self.items:
            a = footprint(i, pad)
            if a[0] < x < a[2] and a[1] < y < a[3]:
                return False
        for a in self.taken:
            if a[0] - pad < x < a[2] + pad and a[1] - pad < y < a[3] + pad:
                return False
        for d in self.doors:
            if abs(x - d["x"]) < d["w"] / 2 + pad and abs(y - d["y"]) < d["w"] / 2 + pad + .8:
                return False
        return all(math.hypot(x - s["x"], y - s["y"]) > pad + .5 for s in self.plan["spots"] if s["room"] == self.q["id"])

    def claim(self, w, d, wall):
        gap = .75
        boxes = [footprint(i) for i in self.items] + self.taken
        boxes += [(q["x"] - q["w"] / 2 - 1.0, q["y"] - q["w"] / 2 - 1.0, q["x"] + q["w"] / 2 + 1.0, q["y"] + q["w"] / 2 + 1.0) for q in self.doors]
        boxes += [(q["x"] - .6, q["y"] - .6, q["x"] + .6, q["y"] + .6) for q in self.plan["spots"] if q["room"] == self.q["id"]]
        for _ in range(400):
            side = self.r.randrange(4)
            a, b = (d, w) if side % 2 else (w, d)
            if self.w < a + .4 or self.l < b + .4:
                continue
            x, y = self.r.uniform(self.x0 + a / 2 + .15, self.x1 - a / 2 - .15), self.r.uniform(self.y0 + b / 2 + .15, self.y1 - b / 2 - .15)
            if wall:
                if side == 0:
                    y = self.y1 - b / 2 - .08
                elif side == 1:
                    x = self.x0 + a / 2 + .08
                elif side == 2:
                    y = self.y0 + b / 2 + .08
                else:
                    x = self.x1 - a / 2 - .08
            elif min(x - a / 2 - self.x0, self.x1 - x - a / 2, y - b / 2 - self.y0, self.y1 - y - b / 2) < 1.0:
                continue
            box = (x - a / 2, y - b / 2, x + a / 2, y + b / 2)
            if all(box[2] + gap < q[0] or q[2] + gap < box[0] or box[3] + gap < q[1] or q[3] + gap < box[1] for q in boxes):
                self.taken.append(box)
                return x, y, side * math.pi / 2
        return None

    def spot(self, pad=.6, tries=60):
        for _ in range(tries):
            x, y = self.r.uniform(self.x0 + pad, self.x1 - pad), self.r.uniform(self.y0 + pad, self.y1 - pad)
            if self.free(x, y, pad):
                return x, y
        return None

    def quad(self, group, pts, normal, mat, tint=1.0, tile=None, uv=None):
        from kit import TILE
        p = [Vector(q) for q in pts]
        n = Vector(normal)
        if (p[1] - p[0]).cross(p[2] - p[0]).dot(n) < 0:
            p.reverse()
            uv = uv[::-1] if uv else None
        if uv is None:
            t = tile or TILE.get(mat, 2.0)
            ax = max(range(3), key=lambda i: abs(n[i]))
            a, b = ((1, 2), (0, 2), (0, 1))[ax]
            uv = [(q[a] / t, q[b] / t) for q in p]
        self.k.face(group, p, uv, mat, tint)

    def touching(self, side):
        out = []
        c = dict(W=self.x0, E=self.x1, S=self.y0, N=self.y1)[side]
        for o in self.plan["rooms"]:
            if o["id"] == self.q["id"] or o["outdoor"]:
                continue
            if side in "WE":
                gap = c - o["x1"] if side == "W" else o["x0"] - c
                a, b = max(self.y0, o["y0"]), min(self.y1, o["y1"])
            else:
                gap = c - o["y1"] if side == "S" else o["y0"] - c
                a, b = max(self.x0, o["x0"]), min(self.x1, o["x1"])
            if -.05 < gap < 4 and b - a > .05:
                out.append((a, b, gap, o))
        return out

    def walls(self):
        st = self.style
        for side in "WESN":
            along_y = side in "WE"
            c = dict(W=self.x0, E=self.x1, S=self.y0, N=self.y1)[side]
            o = -1 if side in "WS" else 1
            a0, a1 = (self.y0, self.y1) if along_y else (self.x0, self.x1)
            near = self.touching(side)
            doors = [d for d in self.doors if (d["along"] == "y") == along_y and abs((d["x"] if along_y else d["y"]) - c) < .1]
            gaps = [(d["y"] if along_y else d["x"], d["w"]) for d in doors]
            cuts = {a0, a1}
            for a, b, gap, _ in near:
                if gap < .6:
                    cuts |= {a, b}
            for m, w in gaps:
                cuts |= {m - w / 2, m + w / 2}
            cuts = sorted(cuts)

            def at(u, d, z, along_y=along_y, c=c, o=o):
                return (c + o * d, u, z) if along_y else (u, c + o * d, z)

            for a, b in zip(cuts, cuts[1:]):
                if b - a < .02:
                    continue
                m = (a + b) / 2
                shared = [q for q in near if q[2] < .6 and q[0] - .01 <= m <= q[1] + .01]
                door = next((w for mid, w in gaps if abs(m - mid) < w / 2), None)
                t = THIN if shared else OUT
                if door:
                    self.piece(at, along_y, o, a, b, DOOR_H if door < 4 else 5.0, self.h, t)
                    self.frame(at, along_y, a, b, DOOR_H if door < 4 else 5.0)
                    continue
                blocked = [(q[0], q[1]) for q in near if q[2] < 4]
                n = 0 if shared else int((b - a) / st["bay"])
                if n == 0 or self.h - st["sill"] < 1.4:
                    self.piece(at, along_y, o, a, b, 0, self.h, t)
                    if shared and self.h - shared[0][3]["h"] > 2.6 and b - a > 3:
                        pass
                    continue
                bw = (b - a) / n
                for i in range(n):
                    u0, u1 = a + i * bw, a + (i + 1) * bw
                    mid = (u0 + u1) / 2
                    if any(p < mid < q for p, q in blocked):
                        self.piece(at, along_y, o, u0, u1, 0, self.h, t)
                        continue
                    ww = bw - .9
                    z0, z1 = st["sill"], min(self.h - .7, st["sill"] + 4.2)
                    self.piece(at, along_y, o, u0, u0 + .45, 0, self.h, t)
                    self.piece(at, along_y, o, u1 - .45, u1, 0, self.h, t)
                    self.piece(at, along_y, o, u0 + .45, u1 - .45, 0, z0, t)
                    self.piece(at, along_y, o, u0 + .45, u1 - .45, z1, self.h, t)
                    self.window(at, along_y, mid, ww, z0, z1)
                    self.k.box(self.s, at(mid, .12, z0 - .04), (.5, ww + .1, .08) if along_y else (ww + .1, .5, .08), "concrete", tint=.9)
                    self.portals.append((at(mid, .4, (z0 + z1) / 2), ww, z1 - z0, side))
                    if z0 > 3 and self.r.random() < .7 and not any(p - 1.5 < mid < q + 1.5 for p, q in [(g["x"] - g["w"], g["x"] + g["w"]) for g in self.doors if not along_y and abs(g["y"] - c) < .1]):
                        self.mural(at, along_y, o, mid, self.r.uniform(.3, .7), min(bw * 1.15, 5.4))

    def piece(self, at, along_y, o, a, b, z0, z1, t):
        st = self.style
        if t == THIN:
            place = at
            at = lambda u, d, z: place(u, d - THIN, z)
        layers = [(z0, z1, *st["wall"])]
        if st["dado"] and z0 < st["dado"][2] - .01:
            m, c, top = st["dado"]
            layers = [(z0, min(top, z1), m, c)] + ([(top, z1, *st["wall"])] if z1 > top else [])
        nin = (-o, 0, 0) if along_y else (0, -o, 0)
        for p, q, mat, tint in layers:
            self.quad(self.s, [at(a, 0, p), at(b, 0, p), at(b, 0, q), at(a, 0, q)], nin, mat, tint)
        ea, eb = (a - (OUT if self.edge(a, along_y) else 0), b + (OUT if self.edge(b, along_y) else 0)) if t > THIN else (a, b)
        nout = tuple(-v for v in nin)
        self.quad(self.s, [at(ea, t, z0), at(eb, t, z0), at(eb, t, z1), at(ea, t, z1)], nout, "brick", .95)
        for u, s in ((a, -1), (b, 1)):
            nu = (0, s, 0) if along_y else (s, 0, 0)
            self.quad(self.s, [at(u, 0, z0), at(u, t, z0), at(u, t, z1), at(u, 0, z1)], nu, "concrete", .85)
        for z, s in ((z0, -1), (z1, 1)):
            if .01 < z:
                self.quad(self.s, [at(ea, 0, z), at(eb, 0, z), at(eb, t, z), at(ea, t, z)], (0, 0, s), "concrete", .85)

    def mural(self, at, along_y, o, u, z, w):
        i = self.r.randrange(6)
        a, b = i % 2 / 2, 1 - (i // 2 + 1) / 3
        yaw = {("y", 1): math.pi / 2, ("y", -1): -math.pi / 2, ("x", 1): math.pi, ("x", -1): 0}["y" if along_y else "x", o]
        self.k.card(self.f, at(u, OUT + .015, z), w, w / 2, "murals", yaw, uv=(a, b, a + .5, b + 1 / 3), tint=1.0)

    def edge(self, u, along_y):
        return min(abs(u - v) for v in ((self.y0, self.y1) if along_y else (self.x0, self.x1))) < .01

    def frame(self, at, along_y, a, b, top):
        size = lambda u, d, z: (d, u, z) if along_y else (u, d, z)
        for u in (a + .05, b - .05):
            self.k.box(self.s, at(u, -.02, top / 2), size(.1, .22, top), "paint", tint=(.32, .30, .26), skip="z-")
        self.k.box(self.s, at((a + b) / 2, -.02, top - .05), size(b - a, .22, .1), "paint", tint=(.32, .30, .26))
        if b - a < 3 and self.r.random() < .5:
            self.k.box(self.s, at(a + .06, -.62, top / 2 - .04), size(.05, 1.1, top - .16), "paint", tint=self.r.choice((GREEN, RED, NAVY)))

    def window(self, at, along_y, mid, w, z0, z1):
        size = lambda u, d, z: (d, u, z) if along_y else (u, d, z)
        cols, rows = max(3, round(w / .62)), max(2, round((z1 - z0) / .7))
        pw, ph = w / cols, (z1 - z0) / rows
        for i in range(cols + 1):
            t = .09 if i in (0, cols) or i % 3 == 0 else .04
            self.k.box(self.s, at(mid - w / 2 + i * pw, .14, (z0 + z1) / 2), size(t, .07, z1 - z0), "dark", skip="z+ z-", tint=.9)
        for j in range(rows + 1):
            self.k.box(self.s, at(mid, .14, z0 + j * ph), size(w, .06, .09 if j in (0, rows) else .04), "dark", tint=.9)
        for i in range(cols):
            for j in range(rows):
                if self.r.random() < self.style["broken"]:
                    continue
                u, a = mid - w / 2 + i * pw, z0 + j * ph
                self.pane([at(u, .14, a), at(u + pw, .14, a), at(u + pw, .14, a + ph), at(u, .14, a + ph)])
        if self.style["plants"] > .9:
            for _ in range(self.r.randrange(3)):
                self.k.card(self.f, at(mid + self.r.uniform(-w / 2, w / 2), -.06, z1 + .1), 1.4, self.r.uniform(1.0, 2.2), "ivy", (math.pi / 2 if along_y else 0) + self.r.uniform(-.2, .2), math.pi)

    def pane(self, pts):
        c = self.r.randrange(16)
        u, v = c % 4 / 4, c // 4 / 4
        self.k.face(self.g, pts, [(u, v), (u + .25, v), (u + .25, v + .25), (u, v + .25)], "panes", self.r.uniform(.8, 1.05))

    def glazing(self, a, b, c, d, cols, rows):
        a, b, c, d = (Vector(q) for q in (a, b, c, d))
        p = lambda s, t: (a.lerp(b, s)).lerp(d.lerp(c, s), t)
        for i in range(cols + 1):
            self.k.bar(self.s, p(i / cols, 0), p(i / cols, 1), .05, .06, "dark", .9)
        for j in range(rows + 1):
            self.k.bar(self.s, p(0, j / rows), p(1, j / rows), .05, .05, "dark", .9)
        for i in range(cols):
            for j in range(rows):
                if self.r.random() > self.style["broken"] + .06:
                    self.pane([p(i / cols, j / rows), p((i + 1) / cols, j / rows), p((i + 1) / cols, (j + 1) / rows), p(i / cols, (j + 1) / rows)])

    def slab(self, a0, b0, a1, b1, z=None):
        z = self.h if z is None else z
        self.quad(self.s, [(a0, b0, z), (a1, b0, z), (a1, b1, z), (a0, b1, z)], (0, 0, -1), self.style["ceil"], self.r.uniform(.85, 1.05))
        self.quad(self.s, [(a0, b0, z + .22), (a1, b0, z + .22), (a1, b1, z + .22), (a0, b1, z + .22)], (0, 0, 1), "gravel", 1.0)

    def lip(self, a0, b0, a1, b1, t=.22):
        z = self.h
        for x, n in ((a0, 1), (a1, -1)):
            self.quad(self.s, [(x, b0, z), (x, b1, z), (x, b1, z + t), (x, b0, z + t)], (n, 0, 0), "concrete", .9)
        for y, n in ((b0, 1), (b1, -1)):
            self.quad(self.s, [(a0, y, z), (a1, y, z), (a1, y, z + t), (a0, y, z + t)], (0, n, 0), "concrete", .9)

    def tiles_with(self, holes):
        nx, ny = max(1, round(self.w / 2.4)), max(1, round(self.l / 2.4))
        dx, dy = self.w / nx, self.l / ny
        for i in range(nx):
            for j in range(ny):
                a0, b0 = self.x0 + i * dx, self.y0 + j * dy
                if (i, j) in holes:
                    self.lip(a0, b0, a0 + dx, b0 + dy)
                    self.portals.append(((a0 + dx / 2, b0 + dy / 2, self.h + .4), dx, dy, "T"))
                else:
                    self.slab(a0, b0, a0 + dx, b0 + dy)
        return nx, ny, dx, dy

    def beams(self, step, mat="concrete", z=None, depth=.5, width=.3, tint=.95, avoid=()):
        z = self.h if z is None else z
        across_y = self.w >= self.l
        n = max(2, round((self.w if across_y else self.l) / step))
        for i in range(1, n):
            if across_y:
                x = self.x0 + self.w * i / n
                if any(a - .1 < x < b + .1 for a, b in avoid):
                    continue
                self.k.box(self.s, (x, (self.y0 + self.y1) / 2, z - depth / 2), (width, self.l, depth), mat, tint=tint, skip="z+")
            else:
                y = self.y0 + self.l * i / n
                self.k.box(self.s, ((self.x0 + self.x1) / 2, y, z - depth / 2), (self.w, width, depth), mat, tint=tint, skip="z+")

    def roof_skylights(self):
        nx, ny = max(1, round(self.w / 2.4)), max(1, round(self.l / 2.4))
        holes = {(i, j) for i in range(1, nx - 1, 3) for j in range(1, ny - 1, 2)} or {(nx // 2, ny // 2)}
        nx, ny, dx, dy = self.tiles_with(holes)
        for i, j in holes:
            a0, b0, z = self.x0 + i * dx, self.y0 + j * dy, self.h + .24
            self.glazing((a0, b0, z), (a0 + dx, b0, z), (a0 + dx, b0 + dy, z + .3), (a0, b0 + dy, z + .3), 3, 3)
            self.holes.append((a0 + dx / 2, b0 + dy / 2, 1.0))
        self.beams(4.8, avoid=[(self.x0 + i * dx, self.x0 + (i + 1) * dx) for i, _ in holes])

    def roof_collapse(self):
        nx, ny = max(1, round(self.w / 2.4)), max(1, round(self.l / 2.4))
        best = max(((i, j) for i in range(1, nx - 2) for j in range(1, ny - 2)), key=lambda c: self.openness(self.x0 + (c[0] + 1) * self.w / nx, self.y0 + (c[1] + 1) * self.l / ny))
        i0, j0 = best
        holes = {(i0, j0), (i0 + 1, j0), (i0, j0 + 1), (i0 + 1, j0 + 1)}
        if nx > 6:
            holes |= {(i0 + 2, j0)} if i0 + 2 < nx else set()
            far = (i0 + nx // 2) % nx
            holes |= {(far, min(ny - 1, j0 + 1))}
        nx, ny, dx, dy = self.tiles_with(holes)
        cx, cy = self.x0 + (i0 + 1) * dx, self.y0 + (j0 + 1) * dy
        self.holes.append((cx, cy, 2.6))
        for i, j in holes:
            for _ in range(5):
                x, y = self.x0 + (i + self.r.random()) * dx, self.y0 + (j + self.r.random()) * dy
                e = min(((abs(x - self.x0 - q * dx), (self.x0 + q * dx, y)) for q in (i, i + 1)))[1]
                self.k.tube(self.s, (e[0], e[1], self.h + .1), (e[0] + self.r.uniform(-.7, .7), e[1] + self.r.uniform(-.4, .4), self.h - self.r.uniform(.2, 1.1)), .012, "rust", 4)
        for _ in range(12):
            a = self.r.random() * math.tau
            self.k.card(self.f, (cx + dx * math.cos(a), cy + dy * math.sin(a), self.h + .1), 1.5, self.r.uniform(1.2, 2.8), "ivy", a + math.pi / 2, math.pi)
        self.beams(4.8, avoid=[(self.x0 + i * dx, self.x0 + (i + 1) * dx) for i, _ in holes])

    def openness(self, x, y):
        return min([3.5] + [math.hypot(x - i["x"], y - i["y"]) for i in self.items]) + self.r.random() * .2

    def roof_sawtooth(self):
        n = max(2, round(self.l / 5))
        d, rise = self.l / n, 1.9
        for j in range(n):
            a, b = self.y0 + j * d, self.y0 + (j + 1) * d
            z = self.h
            cols = max(4, round(self.w / 1.1))
            self.glazing((self.x0, a + .1, z + .12), (self.x1, a + .1, z + .12), (self.x1, a + .35, z + rise), (self.x0, a + .35, z + rise), cols, 2)
            self.portals.append((((self.x0 + self.x1) / 2, a - .1, z + rise / 2), self.w, rise, "S"))
            for q, nz, mat in ((0, -1, self.style["ceil"]), (.12, 1, "corrugated")):
                self.quad(self.s, [(self.x0, a + .3, z + rise + q), (self.x1, a + .3, z + rise + q), (self.x1, b + .1, z + q), (self.x0, b + .1, z + q)], (0, 0, nz), mat, 1.0)
            for x, nx in ((self.x0, 1), (self.x1, -1)):
                for off, s in ((0, 1), (-.1 * nx, -1)):
                    p = [(x + off, a, z - .02), (x + off, a + .35, z + rise + .12), (x + off, b + .1, z)]
                    self.quad(self.s, p, (nx * s, 0, 0), "brick", .85)
            self.k.box(self.s, ((self.x0 + self.x1) / 2, a + .05, z - .12), (self.w, .26, .36), "steel", tint=.8)
            for q in range(1, max(2, round(self.w / 5.5))):
                x = self.x0 + self.w * q / max(2, round(self.w / 5.5))
                self.k.bar(self.s, (x, a + .2, z - .1), (x, b, z - .1), .1, .14, "steel", .75)
                self.k.bar(self.s, (x, a + .35, z + rise - .1), (x, b, z - .02), .08, .12, "steel", .75)
                self.k.bar(self.s, (x, (a + b) / 2, z - .1), (x, (a + b) / 2, z + rise * .5), .06, .06, "steel", .75)
            self.holes.append(((self.x0 + self.x1) / 2, a + d * .9, 0))

    def roof_lantern(self):
        along_x = self.w >= self.l
        half, rise = min(self.w, self.l) * .16, 1.15
        cx, cy, z = (self.x0 + self.x1) / 2, (self.y0 + self.y1) / 2, self.h
        if along_x:
            a, b = self.x0 + 1.4, self.x1 - 1.4
            self.slab(self.x0, self.y0, self.x1, cy - half)
            self.slab(self.x0, cy + half, self.x1, self.y1)
            self.slab(self.x0, cy - half, a, cy + half)
            self.slab(b, cy - half, self.x1, cy + half)
            self.lip(a, cy - half, b, cy + half, .4)
            for s in (-1, 1):
                self.glazing((a, cy + s * half, z + .4), (b, cy + s * half, z + .4), (b, cy, z + .4 + rise), (a, cy, z + .4 + rise), max(4, round((b - a) / .9)), 2)
            for x in (a, b):
                self.pane([(x, cy - half, z + .4), (x, cy + half, z + .4), (x, cy, z + .4 + rise)] + [(x, cy, z + .4 + rise)])
            self.portals.append(((cx, cy, z + rise + .6), b - a, half * 2, "T"))
            self.beams(4.4, z=z, depth=.42)
        else:
            a, b = self.y0 + 1.4, self.y1 - 1.4
            self.slab(self.x0, self.y0, cx - half, self.y1)
            self.slab(cx + half, self.y0, self.x1, self.y1)
            self.slab(cx - half, self.y0, cx + half, a)
            self.slab(cx - half, b, cx + half, self.y1)
            self.lip(cx - half, a, cx + half, b, .4)
            for s in (-1, 1):
                self.glazing((cx + s * half, a, z + .4), (cx + s * half, b, z + .4), (cx, b, z + .4 + rise), (cx, a, z + .4 + rise), max(4, round((b - a) / .9)), 2)
            for y in (a, b):
                self.pane([(cx - half, y, z + .4), (cx + half, y, z + .4), (cx, y, z + .4 + rise), (cx, y, z + .4 + rise)])
            self.portals.append(((cx, cy, z + rise + .6), half * 2, b - a, "T"))
            self.beams(4.4, z=z, depth=.42)
        for _ in range(int(10 * self.style["plants"])):
            t = self.r.uniform(a, b)
            s = self.r.choice((-1, 1)) * half
            at = (t, cy + s, z + .3) if along_x else (cx + s, t, z + .3)
            self.k.card(self.f, at, 1.5, self.r.uniform(1.0, 2.6), "ivy", 0 if along_x else math.pi / 2, math.pi)
        self.holes.append((cx, cy, half))

    def roof_gable(self):
        along_x = self.w >= self.l
        span, length = (self.l, self.w) if along_x else (self.w, self.l)
        rise, z = min(2.4, span * .22), self.h
        cx, cy = (self.x0 + self.x1) / 2, (self.y0 + self.y1) / 2
        m = Matrix.Translation((cx, cy, z)) @ Euler((0, 0, 0 if along_x else math.pi / 2)).to_matrix().to_4x4()
        n, slope = round(length / .42), math.hypot(span / 2 + .3, rise)
        ang = math.atan2(rise, span / 2 + .3)
        for s in (-1, 1):
            for i in range(n):
                u = -length / 2 + length * (i + .5) / n
                if self.r.random() < .085:
                    continue
                t0, t1 = 0, 1
                if self.r.random() < .06:
                    t0, t1 = self.r.choice(((0, self.r.uniform(.3, .8)), (self.r.uniform(.3, .7), 1)))
                v, zc = s * (span / 2 + .3) * (1 - (t0 + t1) / 2), rise * (t0 + t1) / 2
                self.k.box(self.s, (u, v, zc + .1), (length / n - .012, slope * (t1 - t0), .035), "board", rot=(-s * ang, 0, 0), parent=m, tint=self.r.uniform(.75, 1.25), faces={"z+": "corrugated"})
        for i in range(max(2, round(length / 3.4)) + 1):
            u = -length / 2 + .15 + (length - .3) * i / max(2, round(length / 3.4))
            p = lambda v, q: m @ Vector((u, v, q))
            self.k.bar(self.s, p(-span / 2, 0), p(span / 2, 0), .16, .22, "wood", .8)
            for s in (-1, 1):
                self.k.bar(self.s, p(s * span / 2, 0), p(0, rise), .14, .2, "wood", .8)
                self.k.bar(self.s, p(s * span * .22, .05), p(s * span * .25, rise * .5), .1, .1, "wood", .7)
            self.k.bar(self.s, p(0, 0), p(0, rise), .12, .12, "wood", .7)
        for u, s in ((-length / 2, 1), (length / 2, -1)):
            nrm = m.to_3x3() @ Vector((s, 0, 0))
            for off, f in ((0, 1), (-.3 * s, -1)):
                tri = [m @ Vector(q) for q in ((u + off, -span / 2, 0), (u + off, span / 2, 0), (u + off, 0, rise))]
                self.quad(self.s, tri, nrm * f, self.style["wall"][0] if f > 0 else "brick", self.style["wall"][1] if f > 0 else .95)
        self.portals.append(((cx, cy, z + rise + .5), self.w, self.l, "T"))
        self.holes.append((cx, cy, 0))

    def floor(self):
        x0, y0, x1, y1 = self.x0 - .2, self.y0 - .2, self.x1 + .2, self.y1 + .2
        self.quad(self.s, [(x0, y0, 0), (x1, y0, 0), (x1, y1, 0), (x0, y1, 0)], (0, 0, 1), self.style["floor"])

    def dressing(self):
        r, k = self.r, self.k
        for hx, hy, rad in self.holes:
            if rad < 2:
                continue
            for _ in range(40):
                a, d = r.random() * math.tau, rad * math.sqrt(r.random())
                x, y = hx + d * math.cos(a), hy + d * math.sin(a)
                if self.free(x, y, .1):
                    s = r.uniform(.12, .5)
                    k.box(self.s, (x, y, .04), (s, s * r.uniform(.5, 1), .1), r.choice(("concrete", self.style["ceil"], "moss")), rot=(r.uniform(-.3, .3), r.uniform(-.3, .3), r.random() * 3))
            for _ in range(int(50 * self.style["plants"])):
                a, d = r.random() * math.tau, rad * 1.2 * math.sqrt(r.random())
                x, y = hx + d * math.cos(a), hy + d * math.sin(a)
                if self.free(x, y, .05):
                    self.plant(x, y, 0, r.choice(("grass", "grass", "fern")), r.uniform(.35, .9), self.f)
            if self.openness(hx, hy) > 1.2:
                self.tree(hx, hy, min(self.h + 1.5, r.uniform(5, 7)), .09, 1.7, 12, self.s, None, self.f)
        for g in self.plan["greenery"]:
            if g["room"] == self.q["id"]:
                if g["kind"] == "moss":
                    k.flat_card(self.f, (g["x"], g["y"], .02), g["s"] * 1.6, g["s"] * 1.6, "litter", r.random() * 6, tint=(.5, .8, .3))
                else:
                    self.plant(g["x"], g["y"], 0, g["kind"], g["s"] * .8, self.f)
        for _ in range(int(self.w * self.l * .22)):
            x, y = r.uniform(self.x0 + .5, self.x1 - .5), r.uniform(self.y0 + .5, self.y1 - .5)
            s = r.uniform(.8, 1.8)
            k.flat_card(self.f, (x, y, .012 + r.random() * .012), s, s, "litter", r.random() * 6.28, tint=r.uniform(.6, 1.05))
        for _ in range(int(self.w * self.l * .10)):
            x, y = r.uniform(self.x0 + .3, self.x1 - .3), r.uniform(self.y0 + .3, self.y1 - .3)
            if self.free(x, y, .1):
                k.box(self.s, (x, y, .02), (r.uniform(.1, .6), r.uniform(.05, .2), .025), r.choice(("board", "steel", "concrete", "timber")), rot=(0, r.uniform(-.04, .04), r.random() * 3), tint=r.uniform(.6, 1.1))
        for _ in range(int(self.w * self.l * .05)):
            x, y = r.uniform(self.x0 + 1, self.x1 - 1), r.uniform(self.y0 + 1, self.y1 - 1)
            if self.style["roof"] in ("collapse", "skylights"):
                k.card(self.f, (x, y, self.h - .01), 1.1, r.uniform(.15, .45), "drips", r.random() * 3, math.pi, tint=.9)

    def rubble(self):
        r = random.Random(self.q["id"] * 77 + 5)
        for _ in range(int((self.w + self.l) * .22)):
            side, t = r.randrange(4), r.random()
            x, y = ((self.x0 + .5, self.y0 + t * self.l), (self.x1 - .5, self.y0 + t * self.l), (self.x0 + t * self.w, self.y0 + .5), (self.x0 + t * self.w, self.y1 - .5))[side]
            if not self.free(x, y, .9):
                continue
            mat = r.choice(("brick", "concrete", self.style["ceil"], "board"))
            for _ in range(r.randrange(12, 26)):
                a, d = r.random() * math.tau, .75 * r.random()
                s = r.uniform(.06, .24)
                size = (s * 3, s * .6, .03) if mat == "board" else (s, s * r.uniform(.5, .9), s * r.uniform(.3, .6))
                self.k.box(self.s, (x + d * math.cos(a), y + d * math.sin(a), max(.03, .2 * (1 - d / .75) * r.random())), size, mat, rot=(r.uniform(-.4, .4), r.uniform(-.4, .4), r.random() * 3), tint=r.uniform(.6, 1.0))
            self.k.flat_card(self.f, (x, y, .03), 1.9, 1.9, "litter", r.random() * 6, tint=r.uniform(.6, .9))

    def pipes(self, n, z, mats=("rust", "steel", "teal")):
        r = self.r
        for i in range(n):
            side = r.choice((-1, 1))
            rad, zz = r.uniform(.06, .16), z - i * .36
            y = (self.y0 + .35 + i * .12) if side < 0 else (self.y1 - .35 - i * .12)
            self.k.tube(self.s, (self.x0 + .02, y, zz), (self.x1 - .02, y, zz), rad, r.choice(mats), 9, tint=r.uniform(.8, 1.2))
            for q in range(1, int(self.w / 4)):
                self.k.box(self.s, (self.x0 + q * 4, y, zz), (.06, rad * 2 + .08, rad * 2 + .08), "steel", tint=.8)

    def lamps(self, z, step=4.5, mat="paint", tint=GREEN):
        k = self.k
        nx, ny = max(1, int(self.w / step)), max(1, int(self.l / step))
        for i in range(nx):
            for j in range(ny):
                if self.r.random() < .25:
                    continue
                x, y = self.x0 + self.w * (i + .5) / nx, self.y0 + self.l * (j + .5) / ny
                k.tube(self.s, (x, y, z), (x, y, self.h), .012, "dark", 4)
                k.lathe(self.s, (x, y, z), [(.26, 0), (.24, .04), (.08, .16), (.05, .22)], mat, 12, tint=tint, cap=(False, True))

    def columns(self, step, mat="steel", tint=.9, size=.24):
        nx, ny = max(1, round(self.w / step)), max(1, round(self.l / step))
        for i in range(1, nx):
            for j in range(1, ny):
                x, y = self.x0 + self.w * i / nx, self.y0 + self.l * j / ny
                if not self.free(x, y, .35):
                    continue
                self.k.box(self.s, (x, y, self.h / 2), (size, size, self.h), mat, tint=tint, skip="z+ z-")
                self.k.box(self.s, (x, y, .12), (size * 1.9, size * 1.9, .24), "concrete", tint=.85, skip="z-")

    def wheel_shaft(self):
        k, r = self.k, self.r
        z, y = self.h - .95, (self.y0 + self.y1) / 2
        k.tube(self.s, (self.x0 + .1, y, z), (self.x1 - .1, y, z), .04, "steel", 8, 1.1)
        for i in range(int(self.w / 2.6)):
            x, rad = self.x0 + 1.3 + i * 2.6, r.uniform(.22, .42)
            k.lathe(self.s, (x, y, z), [(rad, -.06), (rad, .06)], r.choice(("rust", "wood", "steel")), 16, rot=(0, math.pi / 2, 0))
            k.tube(self.s, (x + .7, y, z), (x + .7, y, self.h), .03, "steel", 5)
            if r.random() < .6:
                a = Vector((x, y + rad, z))
                k.bar(self.s, a, a + Vector((r.uniform(-.2, .2), r.uniform(.2, .9), -r.uniform(1.0, 2.2))), .08, .012, "dark", .7)

    def crane(self):
        k = self.k
        z = self.h - 1.3
        x = self.x0 + self.w * self.r.uniform(.35, .65)
        for s in (self.y0 + .35, self.y1 - .35):
            k.box(self.s, ((self.x0 + self.x1) / 2, s, z - .25), (self.w - .1, .22, .32), "steel", tint=.8)
        for d in (-.5, .5):
            k.box(self.s, (x + d, (self.y0 + self.y1) / 2, z), (.26, self.l - .5, .44), "yellow", tint=1.0)
        y = (self.y0 + self.y1) / 2 + self.r.uniform(-2, 2)
        k.box(self.s, (x, y, z + .32), (1.3, 1.0, .34), "yellow", tint=.85)
        for d in (-.07, .07):
            k.tube(self.s, (x + d, y, z), (x + d, y, z - 2.2), .012, "dark", 4)
        k.lathe(self.s, (x, y, z - 2.5), [(.03, 0), (.14, .06), (.14, .26), (.05, .32)], "rust", 10)

    def rails(self, y):
        for s in (-.45, .45):
            self.k.box(self.s, ((self.x0 + self.x1) / 2, y + s, .015), (self.w, .06, .03), "steel", tint=1.3)

    def silos(self):
        n = max(2, int(self.w / 5))
        for i in range(n):
            x, y = self.x0 + self.w * (i + .5) / n, self.y1 - 3.2
            self.k.lathe(self.s, (x, y, 0), [(.22, 3.3), (.26, 3.6), (1.5, 5.4), (1.5, self.h)], "teal", 18, tint=self.r.uniform(.85, 1.1), cap=(True, False))
            self.k.tube(self.s, (x, y, 3.35), (x + .3, y - .5, 2.9), .17, "rust", 8)
        self.k.box(self.s, ((self.x0 + self.x1) / 2, self.y1 - 4.9, 3.9), (self.w, .9, .08), "steel", tint=.75)
        for q in range(int(self.w / 1.6) + 1):
            x = self.x0 + .1 + q * 1.6
            self.k.tube(self.s, (x, self.y1 - 5.33, 3.94), (x, self.y1 - 5.33, 4.9), .02, "yellow", 5, .9)
        self.k.tube(self.s, (self.x0, self.y1 - 5.33, 4.9), (self.x1, self.y1 - 5.33, 4.9), .025, "yellow", 6, .9)

    def duct(self, z, mat="steel"):
        y = self.y0 + self.l * self.r.uniform(.3, .7)
        self.k.lathe(self.s, (self.x0, y, z), [(.32, 0), (.32, self.w)], mat, 14, rot=(0, math.pi / 2, 0), tint=1.2, cap=(False, False))
        for q in range(1, int(self.w / 2.5)):
            x = self.x0 + q * 2.5
            self.k.lathe(self.s, (x, y, z), [(.345, 0), (.345, .05)], mat, 14, rot=(0, math.pi / 2, 0), tint=.9, cap=(False, False))
            self.k.tube(self.s, (x, y, z + .3), (x, y, self.h), .012, "dark", 4)

    def equip(self):
        t = self.q["type"]
        if t == "warehouse":
            self.crane()
            self.columns(7.5, "teal", 1.0)
            self.rails((self.y0 + self.y1) / 2)
            self.lamps(self.h - 2.4, 7.0)
        elif t == "batch_house":
            self.silos()
            self.duct(self.h - .8)
            self.pipes(2, 3.0)
        elif t == "mould_store":
            self.columns(5.0, "concrete", .9, .45)
            self.lamps(self.h - 1.6, 5.0, tint=NAVY)
            self.pipes(2, self.h - .8)
        elif t == "cutting_shop":
            self.wheel_shaft()
            self.columns(6.0, "teal", .9)
            self.lamps(self.h - 2.0, 5.0)
        elif t in ("engraving_studio", "laboratory"):
            self.lamps(self.h - 1.5, 3.4, tint=CREAM)
            self.pipes(2, self.h - .5, ("teal", "steel"))
            if t == "laboratory":
                self.duct(self.h - .7)
        elif t == "packing_room":
            self.lamps(self.h - 1.2, 4.6, tint=RED)
            self.columns(5.0, "wood", .85, .26)
        elif t == "boiler_room":
            self.pipes(6, self.h - .7, ("rust", "steel", "rust", "dark"))
            self.duct(self.h - 1.3, "rust")
            self.lamps(self.h - 2.8, 5.0, tint=(.3, .3, .28))
        elif t == "workshop":
            self.wheel_shaft()
            self.lamps(self.h - 1.4, 4.0)
        elif t == "foreman_office":
            self.lamps(self.h - 1.0, 4.0, tint=GREEN)
        elif t == "canteen":
            self.lamps(self.h - 1.5, 3.6, tint=CREAM)
            self.columns(6.0, "tiles", 1.0, .42)
        elif t == "locker_room":
            self.pipes(3, self.h - .5, ("steel", "teal"))
            self.lamps(self.h - .7, 3.6, tint=(.8, .8, .76))
        elif t == "archive":
            self.lamps(self.h - 1.1, 3.6)
            self.columns(5.0, "wood", .7, .22)
        elif t == "annealing_gallery":
            self.rails((self.y0 + self.y1) / 2)
            self.pipes(3, self.h - .8, ("teal", "rust"))
            self.columns(6.5, "steel", .9)
        elif t == "showroom":
            self.columns(5.2, "paint", CREAM, .4)
            self.lamps(self.h - 1.3, 3.6, "steel", OCHRE)

    def build(self):
        self.floor()
        self.walls()
        getattr(self, "roof_" + self.style["roof"])()
        for hx, hy, rad in self.holes:
            if rad > 2:
                self.taken.append((hx - 1.2, hy - 1.2, hx + 1.2, hy + 1.2))
        furnish(self)
        self.equip()
        if self.holes and self.holes[0][2] > 2:
            hx, hy, _ = self.holes[0]
            self.taken.remove((hx - 1.2, hy - 1.2, hx + 1.2, hy + 1.2))
        self.dressing()
        self.rubble()
        made = Items(self.k, self.s, self.f)
        for i in self.items:
            made.add(i)
        return dict(group=self.name, room=[self.x0, self.y0, self.x1, self.y1, self.h], portals=self.portals)
