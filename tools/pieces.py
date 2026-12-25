import math

from mathutils import Euler, Matrix, Vector

GLASS = [(.16, .42, .24), (.42, .26, .10), (.5, .62, .56), (.14, .30, .36), (.45, .12, .10), (.12, .16, .42)]
IRON, OAK, WHITE, OLIVE = (.17, .17, .18), (.30, .20, .13), (.85, .84, .78), (.26, .29, .16)


class Pieces:
    def __init__(self, room):
        self.room, self.k, self.r = room, room.k, room.r
        self.s, self.f, self.g = room.s, room.f, room.g

    def put(self, name, w, d, h, wall=True, n=1):
        for _ in range(n):
            spot = self.room.claim(w, d, wall)
            if not spot:
                return
            x, y, yaw = spot
            self.m = Matrix.Translation((x, y, 0)) @ Euler((0, 0, yaw)).to_matrix().to_4x4()
            self.w, self.d, self.h, self.yaw = w, d, h, yaw
            getattr(self, name)()

    def box(self, at, size, mat="paint", tint=1.0, rot=(0, 0, 0), skip="", faces=None):
        self.k.box(self.s, at, size, mat, rot=rot, tint=tint, parent=self.m, skip=skip, faces=faces)

    def lathe(self, at, prof, mat="paint", seg=14, tint=1.0, rot=(0, 0, 0), cap=(True, True)):
        self.k.lathe(self.s, at, prof, mat, seg, rot, tint, cap, parent=self.m)

    def tube(self, a, b, rad, mat="steel", seg=7, tint=.9):
        self.k.tube(self.s, self.m @ Vector(a), self.m @ Vector(b), rad, mat, seg, tint)

    def bottle(self, x, y, z, s=1.0, tint=None):
        self.lathe((x, y, z), [(.045 * s, 0), (.05 * s, .16 * s), (.02 * s, .23 * s), (.02 * s, .30 * s)], "glass", 9, tint or self.r.choice(GLASS))

    def pane(self, pts):
        c = self.r.randrange(16)
        u, v = c % 4 / 4, c // 4 / 4
        self.k.face(self.g, [self.m @ Vector(p) for p in pts], [(u, v), (u + .25, v), (u + .25, v + .25), (u, v + .25)], "panes", self.r.uniform(.9, 1.1))

    def glass_rack(self):
        w, d, h = self.w, self.d, self.h
        for sx in (-.42, 0, .42):
            for s in (-1, 1):
                self.k.bar(self.s, self.m @ Vector((sx * w, s * d * .48, .12)), self.m @ Vector((sx * w, s * .06, h)), .09, .09, "timber", OAK)
            self.box((sx * w, 0, .06), (.1, d, .12), "timber", OAK)
        for s in (-1, 1):
            self.box((0, s * d * .42, .15), (w, .12, .06), "timber", OAK)
            for q in range(self.r.randrange(3, 6)):
                a, b = -w / 2 + self.r.uniform(0, .5), w / 2 - self.r.uniform(0, .7)
                top = h * self.r.uniform(.72, .98)
                y0, off = s * (d * .42 - q * .035), s * (.10 + .30 * (1 - top / h))
                self.pane([(a, y0, .2), (b, y0, .2), (b, off + s * (.12 - q * .03), top), (a, off + s * (.12 - q * .03), top)])

    def pallet_rack(self):
        w, d, h = self.w, self.d, self.h
        for sx in (-1, 0, 1):
            for sy in (-1, 1):
                self.box((sx * (w / 2 - .05), sy * (d / 2 - .05), h / 2), (.09, .09, h), "blue", 1.1, skip="z-")
            for z in range(int(h / 1.2)):
                self.k.bar(self.s, self.m @ Vector((sx * (w / 2 - .05), -d / 2, z * 1.2 + .1)), self.m @ Vector((sx * (w / 2 - .05), d / 2, z * 1.2 + 1.1)), .03, .04, "blue", .9)
        for i in range(3):
            z = .25 + i * (h - .5) / 2.4
            for sy in (-1, 1):
                self.box((0, sy * (d / 2 - .05), z), (w, .06, .13), "yellow", 1.0)
            for q in range(int(w / .16)):
                if self.r.random() < .85:
                    self.box((-w / 2 + .1 + q * .16, 0, z + .08), (.12, d - .06, .025), "board", self.r.uniform(.8, 1.2))
            for q in range(4):
                if self.r.random() < .65:
                    s = self.r.uniform(.5, .85)
                    self.box((-w / 2 + (q + .5) * w / 4, self.r.uniform(-.08, .08), z + .1 + s / 2), (s * 1.1, s, s), self.r.choice(("crate", "burlap", "timber", "rust")), self.r.uniform(.7, 1.1), rot=(0, 0, self.r.uniform(-.15, .15)))

    def counter(self):
        w, d, h = self.w, self.d, self.h
        self.box((0, 0, h / 2), (w, d, h), "tiles", 1.0, skip="z-")
        self.box((0, -.05, h + .03), (w + .1, d + .14, .06), "steel", 1.3)
        for q in range(int(w / .9)):
            x = -w / 2 + .5 + q * .9
            if self.r.random() < .7:
                self.lathe((x, .05, h + .06), [(.2, 0), (.22, .02), (.22, .26), (.2, .28)], "steel", 14, 1.2)
        for sx in (-1, 1):
            self.tube((sx * (w / 2 - .2), .1, h), (sx * (w / 2 - .2), .1, h + 1.1), .025, "steel")
        self.box((0, .1, h + 1.1), (w, .5, .04), "steel", 1.2)
        for q in range(14):
            self.lathe((self.r.uniform(-w / 2 + .2, w / 2 - .2), self.r.uniform(-.05, .25), h + 1.12), [(.03, 0), (.1, .03), (.11, .05), (.09, .05), (.03, .015)], "tiles", 10, 1.2, cap=(True, False))

    def piano(self):
        w, d, h = self.w, self.d, self.h
        self.box((0, .1, h / 2), (w, d - .25, h), "wood", .45, skip="z-")
        self.box((0, -d / 2 + .16, .68), (w - .1, .34, .1), "wood", .5)
        self.box((0, -d / 2 + .13, .74), (w - .2, .2, .03), "paint", WHITE)
        for q in range(28):
            if q % 7 not in (2, 6):
                self.box((-w / 2 + .14 + q * (w - .28) / 28 + .02, -d / 2 + .17, .765), (.02, .11, .02), "dark", .2)
        for sx in (-1, 1):
            self.box((sx * (w / 2 - .06), -d / 2 + .12, .34), (.08, .1, .68), "wood", .45)
        self.box((.1, -.03, h - .2), (.5, .02, .32), "sand", 1.2, rot=(.2, 0, .05))

    def sofa(self):
        w, d, h = self.w, self.d, self.h
        c = (.40, .10, .08)
        self.box((0, 0, .24), (w, d, .3), "burlap", tuple(q * 1.7 for q in c), skip="z-")
        self.box((0, d / 2 - .12, .55), (w, .24, .7), "burlap", tuple(q * 1.8 for q in c), rot=(-.12, 0, 0))
        for sx in (-1, 1):
            self.box((sx * (w / 2 - .1), -.03, .42), (.22, d, .5), "burlap", tuple(q * 1.6 for q in c), skip="z-")
        for q in (-1, 1):
            self.box((q * w * .2, -.06, .44), (w * .36, d - .3, .14), "burlap", tuple(v * 2.0 for v in c), rot=(self.r.uniform(-.05, .05), self.r.uniform(-.08, .08), 0))

    def lathe_machine(self):
        w, d, h = self.w, self.d, self.h
        self.box((0, 0, .45), (w, d * .6, .9), "paint", (.22, .34, .28), skip="z-")
        self.box((0, 0, .95), (w, d * .45, .12), "steel", 1.1)
        self.box((-w * .38, 0, 1.25), (w * .22, d * .6, .55), "paint", (.24, .37, .30))
        self.lathe((-w * .27, 0, 1.28), [(.18, 0), (.18, .1), (.08, .14), (.08, w * .45)], "steel", 14, 1.2, rot=(0, math.pi / 2, 0))
        self.box((w * .4, 0, 1.18), (.22, .26, .36), "paint", (.24, .37, .30))
        self.lathe((w * .1, -d * .28, .98), [(.13, 0), (.13, .03)], "steel", 14, 1.1, rot=(math.pi / 2, 0, 0))
        for _ in range(12):
            self.box((self.r.uniform(-w / 2, w / 2), -d * .42 + self.r.uniform(-.1, .1), .02), (.1, .03, .03), "steel", 1.4, rot=(0, 0, self.r.random() * 3))

    def hood(self):
        w, d, h = self.w, self.d, self.h
        self.box((0, 0, .45), (w, d, .9), "tiles", 1.0, skip="z-")
        self.box((0, d / 2 - .03, 1.5), (w, .06, 1.2), "tiles", .95)
        for sx in (-1, 1):
            self.box((sx * (w / 2 - .03), 0, 1.5), (.06, d, 1.2), "paint", WHITE)
        self.box((0, 0, 2.15), (w, d, .1), "paint", WHITE)
        self.lathe((0, 0, 2.2), [(w * .42, 0), (.16, .5), (.16, 3.0)], "steel", 12, 1.1)
        self.pane([(-w / 2 + .05, -d / 2 + .04, 1.5), (w / 2 - .05, -d / 2 + .04, 1.5), (w / 2 - .05, -d / 2 + .04, 2.1), (-w / 2 + .05, -d / 2 + .04, 2.1)])
        for q in range(9):
            self.bottle(-w / 2 + .15 + (w - .3) * q / 8, self.r.uniform(-.1, .2), .9, self.r.uniform(.6, 1.3))

    def showers(self):
        w, d, h = self.w, self.d, self.h
        self.box((0, 0, .06), (w, d, .12), "tiles", .85, skip="z-")
        n = max(2, int(w / 1.1))
        for i in range(n + 1):
            self.box((-w / 2 + i * w / n, 0, 1.05), (.07, d, 1.9), "tiles", 1.0, skip="z-")
        self.tube((-w / 2, d / 2 - .1, 2.3), (w / 2, d / 2 - .1, 2.3), .03, "steel", 7, 1.1)
        for i in range(n):
            x = -w / 2 + (i + .5) * w / n
            self.tube((x, d / 2 - .1, 1.0), (x, d / 2 - .1, 2.3), .016)
            self.tube((x, d / 2 - .1, 2.3), (x, d / 2 - .38, 2.22), .016)
            self.lathe((x, d / 2 - .4, 2.12), [(.09, 0), (.03, .1)], "steel", 10, 1.1)

    def bench_row(self):
        for x in (-self.w / 4, self.w / 4):
            for sx in (-1, 1):
                self.box((x + sx * self.w * .18, 0, .21), (.06, self.d * .8, .42), "steel", .8, skip="z-")
        for q in range(3):
            self.box((0, (q - 1) * self.d / 3, .44), (self.w, self.d / 3 - .02, .035), "timber", self.r.uniform(.6, .8))

    def paper_heap(self):
        for q in range(46):
            a, rad = self.r.random() * math.tau, self.w / 2 * math.sqrt(self.r.random())
            z = max(.015, .45 * (1 - rad / (self.w / 2))) * self.r.random()
            if q % 5 == 0:
                self.box((rad * math.cos(a), rad * math.sin(a), z + .04), (.24, .32, .09), "paint", self.r.choice(((.4, .12, .1), OLIVE, (.15, .22, .34), OAK)), rot=(self.r.uniform(-.3, .3), self.r.uniform(-.3, .3), self.r.random() * 3))
            else:
                self.box((rad * math.cos(a), rad * math.sin(a), z), (.21, .297, .012), "sand", self.r.uniform(1.1, 1.5), rot=(self.r.uniform(-.4, .4), self.r.uniform(-.4, .4), self.r.random() * 3))

    def book_stack(self):
        w, d, h = self.w, self.d, self.h
        for sx in (-1, 1):
            self.box((sx * (w / 2 - .02), 0, h / 2), (.04, d, h), "wood", .6, skip="z-")
        self.box((0, d / 2 - .01, h / 2), (w, .02, h), "wood", .5)
        for i in range(int(h / .4)):
            z = .08 + i * .4
            self.box((0, 0, z), (w - .05, d, .03), "wood", .65)
            x = -w / 2 + .05
            while x < w / 2 - .12:
                t = self.r.uniform(.03, .08)
                if self.r.random() < .82:
                    tall = self.r.uniform(.22, .34)
                    self.box((x + t / 2, -.02, z + .015 + tall / 2), (t - .004, d * .75, tall), "paint", self.r.choice(((.34, .10, .08), OLIVE, (.12, .18, .30), OAK, (.5, .42, .28), IRON)), rot=(0, self.r.choice((0, 0, 0, .12)), 0), skip="z- y+")
                x += t

    def kiln(self):
        w, d, h = self.w, self.d, self.h
        self.box((0, .05, h * .45), (w, d - .1, h * .9), "brick", 1.05, skip="z-")
        self.lathe((0, .05, h * .88), [(w * .5, 0), (w * .42, .22), (w * .2, .36), (.14, .4), (.14, 2.6)], "brick", 16, 1.0)
        self.box((0, -d / 2 + .03, h * .42), (w * .5, .1, h * .5), "dark", .2)
        self.box((w * .42, -d / 2 - .18, h * .42), (.06, .5, h * .5), "rust", .9)
        for q in (-1, 1):
            self.box((0, -d / 2 - .01, h * (.42 + q * .27)), (w * .8, .06, .07), "rust", 1.0)
        for _ in range(8):
            self.box((self.r.uniform(-w * .4, w * .4), -d / 2 - self.r.uniform(.1, .4), .04), (.24, .11, .07), "brick", 1.0, rot=(self.r.uniform(-.3, .3), 0, self.r.random() * 3))

    def pedestal(self):
        self.box((0, 0, .5), (.42, .42, 1.0), "paint", WHITE, skip="z-")
        s, c = self.r.uniform(.8, 1.3), self.r.choice(GLASS)
        self.lathe((0, 0, 1.0), [(.10 * s, 0), (.16 * s, .12 * s), (.13 * s, .26 * s), (.05 * s, .38 * s), (.09 * s, .5 * s)], "glass", 18, tuple(q * 1.5 for q in c), cap=(True, False))

    def belt(self):
        w, d, h = self.w, self.d, self.h
        for sy in (-1, 1):
            self.box((0, sy * (d / 2 - .04), h - .08), (w, .07, .18), "yellow", .9)
        self.box((0, 0, h - .02), (w, d - .16, .025), "dark", .5)
        for i in range(int(w / 1.8) + 1):
            for sy in (-1, 1):
                self.box((-w / 2 + .1 + i * (w - .2) / int(w / 1.8), sy * (d / 2 - .04), (h - .15) / 2), (.08, .08, h - .15), "steel", .7, skip="z-")
        for _ in range(int(w * 2)):
            x, y = self.r.uniform(-w / 2 + .2, w / 2 - .2), self.r.uniform(-.2, .2)
            if self.r.random() < .6:
                self.bottle(x, y, h - .005)
            else:
                self.box((x, y, h + .09), (.28, .22, .2), "crate", 1.0, rot=(0, 0, self.r.uniform(-.3, .3)))

    def sand_heap(self):
        a = self.w / 2
        self.lathe((0, 0, 0), [(a, 0), (a * .72, self.h * .30), (a * .4, self.h * .72), (a * .12, self.h), (0, self.h * 1.02)], "sand", 18, self.r.uniform(.9, 1.1), cap=(False, False))
        self.tube((a * .3, -.2, self.h * .4), (a * .75, -.7, self.h * 1.5), .02, "wood", 6)

    def cullet(self):
        a, base = self.w / 2, self.r.sample(GLASS[:4], 2)
        for _ in range(130):
            t, rad = self.r.random() * math.tau, a * math.sqrt(self.r.random())
            s = self.r.uniform(.05, .15)
            z = max(.02, self.h * (1 - rad / a) * self.r.uniform(.6, 1.0))
            self.box((rad * math.cos(t), rad * math.sin(t), z), (s, s * .7, s * .4), "glass", self.r.choice(base), rot=(self.r.uniform(-.8, .8), self.r.uniform(-.8, .8), self.r.random() * 3))
        self.lathe((0, 0, 0), [(a * .9, 0), (a * .45, self.h * .45), (0, self.h * .75)], "sand", 12, .5, cap=(False, False))

    def ladder(self):
        w, d, h = self.w, self.d, self.h
        for s in (-1, 1):
            self.k.bar(self.s, self.m @ Vector((s * w / 2, -d / 2, 0)), self.m @ Vector((s * w / 2, d / 2 - .06, h)), .06, .04, "wood", .9)
        for i in range(1, int(h / .3)):
            t = i * .3 / h
            self.tube((-w / 2, -d / 2 + t * (d - .06), h * t), (w / 2, -d / 2 + t * (d - .06), h * t), .018, "wood", 6)

    def barrow(self):
        self.box((0, 0, .42), (.6, .9, .05), "rust", 1.0, rot=(.12, 0, 0))
        for s in (-1, 1):
            self.box((s * .31, 0, .55), (.04, .95, .28), "rust", 1.0, rot=(.12, s * .3, 0))
            self.k.bar(self.s, self.m @ Vector((s * .24, -.35, .34)), self.m @ Vector((s * .30, .95, .62)), .05, .05, "wood", .9)
        self.lathe((-.03, -.55, .2), [(.2, 0), (.2, .06)], "dark", 14, .7, rot=(0, math.pi / 2, 0))

    def blackboard(self):
        self.box((0, self.d / 2 - .06, 1.55), (self.w, .05, 1.25), "wood", .8)
        self.box((0, self.d / 2 - .09, 1.55), (self.w - .12, .03, 1.13), "paint", (.07, .11, .09))
        for q in range(6):
            i = self.r.randrange(6)
            u, v = i % 4 / 4, 1 - (i // 4 + 1) / 2
            self.k.card(self.f, self.m @ Vector((-self.w / 2 + .35 + q * (self.w - .7) / 5, self.d / 2 - .112, 1.5 + self.r.uniform(-.3, .3))), .3, .3, "marks", self.yaw, base=False, uv=(u, v, u + .25, v + .5), tint=.8)

    def chandelier(self, x, y, z, rad):
        k = self.k
        self.m = Matrix.Translation((x, y, z))
        self.tube((0, 0, 0), (0, 0, self.room.h - z + .2), .02, "dark", 5)
        for q, (rr, dz) in enumerate(((rad, 0), (rad * .62, .35))):
            n = 16 if q == 0 else 10
            ring = [self.m @ Vector((rr * math.cos(math.tau * i / n), rr * math.sin(math.tau * i / n), dz)) for i in range(n + 1)]
            k.path(self.s, ring, .025, "yellow", 5, 1.1)
            for i in range(n):
                a = math.tau * i / n
                if self.r.random() < .85:
                    self.lathe((rr * math.cos(a), rr * math.sin(a), dz - .34), [(.004, 0), (.05, .12), (.03, .28), (.006, .33)], "glass", 7, tuple(v * 1.7 for v in self.r.choice(GLASS)))
            for i in range(4):
                a = math.tau * i / 4
                self.tube((rr * math.cos(a), rr * math.sin(a), dz), (0, 0, dz + .6), .012, "yellow", 4)

    def hanging_glass(self, n):
        room = self.room
        for _ in range(n):
            x, y = self.r.uniform(room.x0 + 1, room.x1 - 1), self.r.uniform(room.y0 + 1, room.y1 - 1)
            z = self.r.uniform(2.6, room.h - 1.0)
            self.m = Matrix.Translation((x, y, z))
            self.tube((0, 0, .3), (0, 0, room.h - z), .004, "dark", 3)
            self.bottle(0, 0, 0, self.r.uniform(.9, 1.5), tuple(v * 1.6 for v in self.r.choice(GLASS)))


PLAN = {
    "batch_house": [("sand_heap", 2.8, 2.8, 1.2, False, 2), ("barrow", .8, 1.8, .8, False, 1), ("ladder", .5, 1.2, 3.4, True, 1), ("cullet", 1.5, 1.5, .5, False, 2)],
    "mould_store": [("pallet_rack", 3.6, 1.1, 3.8, True, 2), ("ladder", .5, 1.2, 3.2, True, 1)],
    "cutting_shop": [("glass_rack", 2.6, 1.1, 1.9, False, 2), ("belt", 5.0, .8, .85, False, 1), ("blackboard", 2.4, .3, 2.2, True, 1), ("cullet", 1.3, 1.3, .4, False, 1)],
    "engraving_studio": [("kiln", 1.5, 1.5, 1.7, True, 1), ("glass_rack", 2.0, 1.0, 1.6, False, 1), ("blackboard", 2.0, .3, 2.2, True, 1)],
    "packing_room": [("belt", 7.0, .8, .85, False, 1), ("glass_rack", 2.6, 1.1, 1.9, False, 1), ("pallet_rack", 3.6, 1.1, 3.8, True, 1), ("barrow", .8, 1.8, .8, False, 1), ("cullet", 1.2, 1.2, .35, False, 1)],
    "warehouse": [("pallet_rack", 4.2, 1.2, 5.2, True, 3), ("pallet_rack", 4.2, 1.2, 4.4, False, 2), ("glass_rack", 3.0, 1.2, 2.2, False, 2), ("ladder", .6, 1.5, 4.4, True, 1), ("cullet", 1.6, 1.6, .5, False, 2)],
    "boiler_room": [("kiln", 1.8, 1.7, 2.0, True, 1), ("sand_heap", 2.2, 2.2, .7, False, 1), ("barrow", .8, 1.8, .8, False, 1)],
    "workshop": [("lathe_machine", 2.4, 1.1, 1.6, False, 2), ("ladder", .5, 1.2, 3.0, True, 1), ("blackboard", 2.0, .3, 2.2, True, 1)],
    "laboratory": [("hood", 1.8, .9, 2.4, True, 2), ("blackboard", 2.6, .3, 2.2, True, 1)],
    "foreman_office": [("sofa", 1.9, .9, .9, True, 1), ("book_stack", 1.4, .32, 2.2, True, 1), ("paper_heap", 1.6, 1.6, .4, False, 1)],
    "canteen": [("counter", 4.6, .9, .95, True, 1), ("piano", 1.5, .75, 1.25, True, 1), ("blackboard", 1.6, .3, 2.2, True, 1)],
    "locker_room": [("showers", 4.4, 1.1, 2.2, True, 1), ("bench_row", 2.4, .42, .46, False, 2)],
    "archive": [("book_stack", 2.4, .34, 3.0, True, 3), ("paper_heap", 2.4, 2.4, .45, False, 2), ("ladder", .5, 1.1, 2.9, True, 1)],
    "annealing_gallery": [("belt", 8.0, .9, .9, False, 1), ("glass_rack", 2.6, 1.1, 1.9, False, 2), ("kiln", 1.6, 1.6, 1.9, True, 1), ("cullet", 1.4, 1.4, .45, False, 1)],
    "showroom": [("pedestal", .5, .5, 1.6, False, 6), ("sofa", 1.9, .9, .9, True, 1), ("counter", 2.6, .8, 1.0, True, 1)],
}


def furnish(room):
    pieces = Pieces(room)
    kind = room.q["type"]
    for name, w, d, h, wall, n in PLAN[kind]:
        if h < room.h - .4:
            pieces.put(name, w, d, h, wall, n)
    if kind == "showroom":
        pieces.chandelier((room.x0 + room.x1) / 2, (room.y0 + room.y1) / 2, room.h - 1.7, 1.3)
    if kind in ("engraving_studio", "showroom", "laboratory", "cutting_shop"):
        pieces.hanging_glass(int(room.w * room.l * .16))
