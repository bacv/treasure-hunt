import math

from mathutils import Euler, Matrix, Vector

PAINT = {
    "red": (.66, .10, .07), "blue": (.07, .19, .52), "green": (.09, .36, .13), "yellow": (.86, .58, .06),
    "black": (.075, .075, .08), "white": (1.0, .98, .90), "rust": (.52, .22, .09),
}
MARKS = ("circle", "cross", "arrow", "eye", "star", "wave")
GLASS = [(.16, .42, .24), (.42, .26, .10), (.5, .62, .56), (.14, .30, .36)]


class Items:
    def __init__(self, kit, group, leaf):
        self.k, self.g, self.leaf, self.r = kit, group, leaf, kit.r

    def add(self, item):
        self.m = Matrix.Translation((item["x"], item["y"], item["z"])) @ Euler((0, 0, item["rot"])).to_matrix().to_4x4()
        self.w, self.d, self.h = item["w"], item["d"], item["h"]
        self.c = PAINT[item["colour"]]
        front = getattr(self, item["kind"])() or (0, -self.d / 2, self.h * .55, min(self.w, self.h) * .55)
        x, y, z, s = front
        i = MARKS.index(item["mark"])
        u, v = i % 4 / 4, 1 - (i // 4 + 1) / 2
        self.k.card(self.leaf, self.m @ Vector((x, y - .012, z)), min(s, .5), min(s, .5), "marks", item["rot"], base=False, uv=(u, v, u + .25, v + .5), tint=1.0)

    def shade(self, f=1.0):
        return tuple(q * f * self.r.uniform(.94, 1.06) for q in self.c)

    def box(self, at, size, mat="paint", tint=None, rot=(0, 0, 0), skip=""):
        self.k.box(self.g, at, size, mat, rot=rot, tint=self.shade() if tint is None else tint, parent=self.m, skip=skip)

    def lathe(self, at, prof, mat="paint", seg=12, tint=None, rot=(0, 0, 0), cap=(True, True)):
        self.k.lathe(self.g, at, prof, mat, seg, rot, self.shade() if tint is None else tint, cap, parent=self.m)

    def tube(self, a, b, rad, mat="steel", seg=7, tint=.9):
        self.k.tube(self.g, self.m @ Vector(a), self.m @ Vector(b), rad, mat, seg, tint)

    def bottle(self, x, y, z, s=1.0):
        self.lathe((x, y, z), [(.045 * s, 0), (.048 * s, .17 * s), (.018 * s, .24 * s), (.018 * s, .30 * s)], "steel", 6, self.r.choice(GLASS))

    def crate(self):
        w, d, h, t = self.w, self.d, self.h, .04
        self.box((0, 0, t / 2), (w, d, t), "timber", self.shade(.7))
        self.box((0, 0, h - t / 2), (w, d, t), "timber")
        for q in range(3):
            z, b = h * (.17 + .33 * q), h * .28
            for s in (-1, 1):
                self.box((0, s * (d / 2 - t / 2), z), (w - .02, t, b), "timber")
                self.box((s * (w / 2 - t / 2), 0, z), (t, d - .02, b), "timber")
        self.box((0, 0, h / 2), (w - .12, d - .12, h - .1), "dark", .3)
        for sx in (-1, 1):
            for sy in (-1, 1):
                self.box((sx * (w / 2 - .05), sy * (d / 2 - .005), h / 2), (.09, .03, h - .02), "timber", self.shade(.8))

    def barrel(self):
        rad, h = self.w / 2, self.h
        a = rad * .955
        prof = [(a, 0), (rad, .02), (a, .04)]
        for q in (.34, .67):
            prof += [(a, h * q - .025), (rad, h * q), (a, h * q + .025)]
        self.lathe((0, 0, 0), prof + [(a, h - .03), (rad, h - .01), (rad, h), (a, h), (a, h - .03)], seg=16, cap=(True, True))
        self.lathe((a * .5, 0, h - .03), [(.04, 0), (.04, .025)], "steel", 8, .8)
        return 0, -rad, h * .5, .3

    def sack_pile(self):
        w, d, h = self.w, self.d, self.h
        n = 0
        for layer, (cols, rows) in enumerate(((3, 2), (2, 2), (1, 2))):
            lh = h / 3
            for i in range(cols):
                for j in range(rows):
                    sw, sd = w / 3 * 1.02, d / 2 * .98
                    x, y = (i - (cols - 1) / 2) * w / 3.1, (j - .5) * d / 2 * .98
                    prof = [(sw * .38, 0), (sw * .5, lh * .25), (sw * .5, lh * .7), (sw * .34, lh)]
                    c = self.shade(.9) if n % 3 == 0 else self.r.uniform(.8, 1.15)
                    m = self.m
                    self.m = m @ Matrix.Translation((x, y, layer * lh)) @ Euler((0, 0, self.r.uniform(-.12, .12))).to_matrix().to_4x4() @ Matrix.Diagonal((1, sd / sw, 1, 1))
                    self.lathe((0, 0, 0), prof, "burlap", 10, c)
                    self.m = m
                    n += 1
        return 0, -d / 2 + .005, h * .22, .24

    def pallet_stack(self):
        w, d, h = self.w, self.d, self.h
        n = 5
        s = h / n
        for i in range(n):
            a = self.r.uniform(-.03, .03)
            for q in range(6):
                self.box((-w / 2 + w * (q + .5) / 6, 0, s * (i + 1) - .012), (w / 6 - .035, d - .02, .024), "timber", rot=(0, 0, a))
            for y in (-d / 2 + .06, 0, d / 2 - .06):
                self.box((0, y, s * i + (s - .024) / 2), (w - .02, .09, s - .024), "timber", self.shade(.8), rot=(0, 0, a))
        return 0, -d / 2, h * .5, .3

    def table_like(self, mat, frame, thick=.05, leg=.07):
        w, d, h = self.w, self.d, self.h
        self.box((0, 0, h - thick / 2), (w, d, thick), mat)
        for sx in (-1, 1):
            for sy in (-1, 1):
                self.box((sx * (w / 2 - leg), sy * (d / 2 - leg), (h - thick) / 2), (leg, leg, h - thick), frame, self.shade(.7), skip="z+ z-")
        self.box((0, -d / 2 + leg, h - thick - .06), (w - leg * 2, .025, .12), mat, self.shade(.85))
        self.box((0, d / 2 - leg, h - thick - .06), (w - leg * 2, .025, .12), mat, self.shade(.85))

    def workbench(self):
        w, d, h = self.w, self.d, self.h
        self.table_like("timber", "paint", .08, .09)
        self.box((0, 0, h * .28), (w - .15, d - .15, .035), "wood", .8)
        self.box((-w * .3, -.08, h * .62), (w * .3, d - .2, h * .42), "paint")
        for q in range(3):
            self.box((-w * .3, -d / 2 + .012, h * (.48 + .14 * q)), (w * .27, .02, h * .12), "paint", self.shade(1.15))
        for _ in range(7):
            x, y = self.r.uniform(-w / 2 + .15, w / 2 - .15), self.r.uniform(-d / 2 + .12, d / 2 - .12)
            if self.r.random() < .5:
                self.bottle(x, y, h)
            else:
                s = self.r.uniform(.05, .11)
                self.box((x, y, h + s / 2), (s * 1.8, s, s), self.r.choice(("steel", "rust", "wood")), 1.0, rot=(0, 0, self.r.random() * 3))
        return -w * .3, -d / 2, h * .62, .3

    def shelf(self):
        w, d, h = self.w, self.d, self.h
        for sx in (-1, 0, 1):
            for sy in (-1, 1):
                self.box((sx * (w / 2 - .025), sy * (d / 2 - .025), h / 2), (.05, .05, h), "paint")
        for i in range(5):
            z = .12 + i * (h - .16) / 4
            self.box((0, 0, z), (w - .02, d - .02, .035), "timber", self.shade(.9))
            if i == 4:
                break
            for q in range(7):
                x = -w / 2 + .16 + (w - .32) * q / 6 + self.r.uniform(-.05, .05)
                roll = self.r.random()
                if roll < .55:
                    self.bottle(x, self.r.uniform(-.12, .12), z + .018, self.r.uniform(.85, 1.2))
                elif roll < .85:
                    s = self.r.uniform(.12, .24)
                    self.box((x, 0, z + .018 + s / 2), (s, s * 1.3, s), self.r.choice(("crate", "rust", "steel", "burlap")), self.r.uniform(.7, 1.1), rot=(0, 0, self.r.uniform(-.3, .3)))
        self.box((0, -d / 2 + .006, h - .16), (w * .5, .012, .22), "paint", self.shade(1.1))
        return 0, -d / 2 - .002, h - .16, .21

    def locker(self):
        w, d, h = self.w, self.d, self.h
        self.box((0, .01, h / 2), (w, d - .02, h), "paint", self.shade(.85), skip="z-")
        for s in (-1, 1):
            self.box((s * w / 4, -d / 2 + .012, h / 2 + .03), (w / 2 - .025, .024, h - .14), "paint")
            for q in range(4):
                self.box((s * w / 4, -d / 2 - .001, h - .28 - q * .055), (w * .3, .01, .018), "dark", .25)
            self.box((s * .05, -d / 2 - .012, h * .52), (.025, .03, .12), "steel", 1.1)
        return -w / 4, -d / 2, h * .58, .28

    def desk(self):
        w, d, h = self.w, self.d, self.h
        self.box((0, 0, h - .025), (w, d, .05), "wood", .9)
        for s in (-1, 1):
            self.box((s * (w / 2 - .22), 0, (h - .05) / 2), (.4, d - .08, h - .05), "paint", skip="z-")
            for q in range(3):
                self.box((s * (w / 2 - .22), -d / 2 + .035, .13 + q * (h - .12) / 3), (.35, .02, (h - .2) / 3), "paint", self.shade(1.15))
                self.box((s * (w / 2 - .22), -d / 2 + .02, .13 + q * (h - .12) / 3), (.1, .02, .02), "steel", 1.1)
        self.box((0, d / 2 - .06, h * .6), (w - .8, .02, h * .6), "paint", self.shade(.8))
        for _ in range(6):
            self.box((self.r.uniform(-.5, .5), self.r.uniform(-.25, .25), h + .008), (.21, .297, .012), "sand", self.r.uniform(1.0, 1.4), rot=(0, 0, self.r.random() * 3))
        return -(w / 2 - .22), -d / 2 + .022, h * .5, .24

    def chair(self):
        w, d, h = self.w, self.d, self.h
        seat = h * .5
        self.box((0, 0, seat), (w - .02, d - .02, .035), "timber")
        for sx in (-1, 1):
            self.box((sx * (w / 2 - .03), -d / 2 + .03, seat / 2), (.035, .035, seat), "timber", self.shade(.8))
            self.box((sx * (w / 2 - .03), d / 2 - .03, h / 2), (.035, .035, h), "timber", self.shade(.8))
        self.box((0, d / 2 - .03, h - .11), (w - .06, .025, .2), "timber")
        return 0, d / 2 - .043, h - .11, .17

    def filing_cabinet(self):
        w, d, h = self.w, self.d, self.h
        self.box((0, .01, h / 2), (w, d - .02, h), "paint", self.shade(.85), skip="z-")
        ajar = self.r.randrange(4)
        for q in range(4):
            z, out = h * (.14 + .24 * q), .12 if q == ajar else 0
            self.box((0, -d / 2 + .06 - out * .4, z), (w - .05, .12 + out * .01, h * .22), "paint")
            self.box((0, -d / 2 - .012 - out * .4, z + .04), (.12, .02, .025), "steel", 1.1)
        return .14, -d / 2 - (.05 if ajar == 2 else .003), h * .62, .18

    def table(self):
        self.table_like("timber", "timber")
        for _ in range(4):
            self.bottle(self.r.uniform(-.7, .7), self.r.uniform(-.3, .3), self.h)
        self.lathe((self.r.uniform(-.5, .5), .1, self.h), [(.03, 0), (.10, .03), (.11, .05), (.09, .05), (.03, .015)], "tiles", 10, 1.1, cap=(True, False))
        return 0, -self.d / 2 + .058, self.h - .11, .11

    def stove(self):
        w, d, h = self.w, self.d, self.h
        self.box((0, 0, h / 2 + .06), (w, d, h - .12), "paint")
        for sx in (-1, 1):
            for sy in (-1, 1):
                self.box((sx * (w / 2 - .07), sy * (d / 2 - .07), .06), (.06, .06, .12), "dark")
            self.lathe((sx * .18, 0, h), [(.13, 0), (.13, .012), (.05, .014)], "dark", 12, .6)
        self.box((0, -d / 2 + .004, h * .42), (w * .7, .03, h * .38), "paint", self.shade(1.2))
        self.box((0, -d / 2 - .02, h * .64), (w * .6, .03, .03), "steel", 1.2)
        self.tube((w * .3, d * .3, h), (w * .3, d * .3, h + 1.6), .06, "dark", 8, .8)
        return 0, -d / 2 - .012, h * .42, .3

    def boiler(self):
        w, d, h = self.w, self.d, self.h
        rad = min(d, h - .4) / 2
        z = h - rad - .1
        prof = [(rad * .55, 0), (rad * .9, .1), (rad, .25), (rad, w - .25), (rad * .9, w - .1), (rad * .55, w)]
        self.lathe((-w / 2, 0, z), prof, "paint", 20, rot=(0, math.pi / 2, 0))
        for q in (-.3, 0, .3):
            self.lathe((w * q - .03, 0, z), [(rad + .015, 0), (rad + .015, .06)], "rust", 20, .8, rot=(0, math.pi / 2, 0), cap=(False, False))
        for q in (-.32, .32):
            self.box((w * q, 0, (z - rad * .7) / 2), (.35, d * .8, z - rad * .7), "brick", .9, skip="z-")
        self.lathe((0, 0, z + rad - .04), [(.22, 0), (.22, .1), (.12, .13)], "rust", 12, 1.0)
        self.tube((w * .3, 0, z + rad - .05), (w * .3, 0, h + 1.4), .09, "rust")
        self.lathe((-w * .18, -rad - .01, z + .1), [(.13, 0), (.13, .05), (.1, .06)], "steel", 14, 1.3, rot=(math.pi / 2, 0, 0))
        return .3, -rad, z, .45

    def hopper(self):
        w, d, h = self.w, self.d, self.h
        rad = w / 2 - .03
        self.lathe((0, 0, 0), [(.12, h * .22), (.15, h * .28), (rad, h * .55), (rad, h * .96), (rad + .02, h * .97), (rad + .02, h), (rad * .92, h), (rad * .9, h * .9)], "paint", 16, cap=(True, True))
        for sx in (-1, 1):
            for sy in (-1, 1):
                self.box((sx * (w / 2 - .09), sy * (d / 2 - .09), h * .3), (.08, .08, h * .6), "paint", self.shade(.75), skip="z-")
        for sy in (-1, 1):
            self.box((0, sy * (d / 2 - .09), h * .2), (w - .2, .05, .05), "steel", .8)
        self.lathe((0, 0, 0), [(.5, 0), (.25, .16), (0, .26)], "sand", 12, 1.0, cap=(False, False))
        return 0, -rad, h * .75, .45

    def mixer(self):
        w, d, h = self.w, self.d, self.h
        rad = min(d / 2 - .05, h * .48)
        self.lathe((-w * .36, 0, h - rad - .02), [(rad * .5, 0), (rad, w * .18), (rad, w * .5), (rad * .55, w * .7), (rad * .5, w * .7)], "paint", 18, rot=(0, math.pi / 2, 0), cap=(True, False))
        for q in (-.4, .4):
            self.box((w * q, 0, h * .28), (.14, d * .75, h * .56), "paint", self.shade(.75), skip="z-")
        self.box((0, 0, .06), (w, d, .12), "steel", .7, skip="z-")
        self.box((w * .4, -d * .2, .3), (.32, .36, .36), "rust", 1.0)
        return -.1, -rad, h - rad, .4

    def mould_rack(self):
        w, d, h = self.w, self.d, self.h
        for sx in (-1, 1):
            for sy in (-1, 1):
                self.box((sx * (w / 2 - .04), sy * (d / 2 - .04), h / 2), (.07, .07, h), "paint")
        for i in range(4):
            z = .15 + i * (h - .3) / 3
            self.box((0, 0, z), (w - .04, d - .04, .05), "paint", self.shade(.9))
            if i == 3:
                break
            for q in range(5):
                if self.r.random() < .2:
                    continue
                x, s = -w / 2 + .25 + (w - .5) * q / 4, self.r.uniform(.13, .17)
                self.lathe((x, 0, z + .025), [(s, 0), (s, .12), (s * .7, .2), (s * .7, .32), (s * .45, .32), (s * .4, .2)], "rust", 10, self.r.uniform(.6, 1.1))
        self.box((0, -d / 2 + .01, h - .1), (w * .4, .02, .2), "paint", self.shade(1.1))
        return 0, -d / 2, h - .1, .19

    def cutting_wheel(self):
        w, d, h = self.w, self.d, self.h
        self.box((0, 0, .32), (w * .8, d * .6, .64), "paint", skip="z-")
        self.box((0, 0, .7), (w, d, .1), "steel", .9)
        for s in (-1, 1):
            self.box((s * .2, 0, .92), (.08, .2, .4), "paint", self.shade(.8))
        self.lathe((-.06, 0, h - .36), [(.34, 0), (.36, .02), (.36, .1), (.34, .12)], "concrete", 20, 1.3, rot=(0, math.pi / 2, 0))
        self.tube((-.42, 0, h - .36), (.45, 0, h - .36), .025, "steel")
        self.lathe((.36, 0, h - .36), [(.12, 0), (.12, .07)], "rust", 12, 1.0, rot=(0, math.pi / 2, 0))
        return 0, -d * .3, .34, .36

    def lehr(self):
        w, d, h = self.w, self.d, self.h
        self.box((0, 0, h * .4), (w, d, h * .8), "brick", 1.0, skip="z-")
        self.box((0, 0, h * .9), (w - .1, d - .12, h * .2), "paint")
        for q in range(5):
            x = -w / 2 + w * (q + .5) / 5
            self.box((x, -d / 2 + .01, h * .45), (w * .14, .05, h * .42), "paint", self.shade(1.05))
            self.box((x, -d / 2 - .02, h * .45), (.2, .03, .03), "steel", 1.1)
            self.box((x + w * .1, 0, h * .42), (.09, d + .03, h * .84), "steel", .8, skip="z-")
        for s in (-1, 1):
            self.box((s * (w / 2 - .004), 0, h * .5), (.02, d * .6, h * .36), "dark", .2)
        self.tube((w * .25, 0, h), (w * .25, 0, h + 2.0), .14, "rust", 10)
        return 0, -d / 2 - .018, h * .45, .4

    def handcart(self):
        w, d, h = self.w, self.d, self.h
        self.box((-.05, 0, h * .42), (w * .72, d * .72, .06), "timber")
        for s in (-1, 1):
            self.box((-.05, s * d * .35, h * .6), (w * .72, .035, h * .34), "timber")
            self.lathe((-.05, s * (d * .44) - .025, .27), [(.05, 0), (.05, .05)], "steel", 8, .8, rot=(-math.pi / 2, 0, 0))
            self.lathe((-.05, s * (d * .44) - .02, .27), [(.27, 0), (.27, .04), (.23, .04), (.23, 0)], "rust", 16, .9, rot=(-math.pi / 2, 0, 0), cap=(False, False))
            for a in range(4):
                self.box((-.05, s * d * .44, .27), (.48, .02, .025), "rust", .9, rot=(0, a * math.pi / 4, 0))
            self.bar_handle(s)
        self.box((-w * .4, 0, h * .6), (.035, d * .7, h * .34), "timber")
        self.box((w * .3, 0, h * .2), (.05, d * .5, h * .4), "timber", self.shade(.8))
        return -.05, -d * .35 - .019, h * .6, .28

    def bar_handle(self, s):
        self.tube((self.w * .2, s * self.d * .3, self.h * .42), (self.w * .5, s * self.d * .3, self.h * .9), .022, "timber", 6, .9)

    def display_case(self):
        w, d, h = self.w, self.d, self.h
        self.box((0, 0, h * .28), (w, d, h * .56), "paint", skip="z-")
        self.box((0, 0, h * .57), (w + .0, d, .03), "burlap", .9)
        for sx in (-1, 1):
            for sy in (-1, 1):
                self.box((sx * (w / 2 - .02), sy * (d / 2 - .02), h * .785), (.035, .035, h * .43), "paint")
        self.box((0, 0, h - .015), (w, d, .03), "paint")
        self.box((0, 0, h * .78), (w - .1, d - .1, .012), "steel", (.5, .7, .62))
        for q in range(9):
            self.bottle(-w / 2 + .15 + (w - .3) * q / 8, self.r.uniform(-.12, .12), h * (.79 if q % 2 else .585), self.r.uniform(.6, .95))
        return 0, -d / 2, h * .3, .4

    def gas_cylinder(self):
        rad, h = self.w / 2, self.h
        self.lathe((0, 0, 0), [(rad * .9, 0), (rad * .98, .03), (rad * .98, h * .78), (rad * .8, h * .88), (rad * .3, h * .93), (rad * .3, h)], "paint", 14)
        self.box((0, 0, h - .03), (.14, .03, .03), "steel", 1.1)
        return 0, -rad, h * .55, .24
