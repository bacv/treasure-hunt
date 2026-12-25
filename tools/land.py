import math
import random

from mathutils import Euler, Matrix, Vector

CHILL = (12.0, -22.0)
TENT = (-30.5, 84.0)


def smooth(a, b, v):
    t = min(1.0, max(0.0, (v - a) / (b - a)))
    return t * t * (3 - 2 * t)


def creek(x):
    away = max(0.0, -44 - x, x - 114)
    return -27.2 + 1.2 * math.sin(x * .12) + .6 * math.sin(x * .05 + 2) - .006 * away * away


def creek_distance(x, y):
    slope = (creek(x + .5) - creek(x - .5))
    return abs(y - creek(x)) / math.sqrt(1 + slope * slope)


def roll(x, y, site):
    out = max(0.0, site[0] - x, x - site[2], site[1] - y, y - site[3])
    far = max(0.0, out - 40)
    return smooth(0, 16, out) * (.8 * math.sin(x * .09 + 1) * math.cos(y * .075) + .4 * math.sin(x * .21 + y * .17)) + .006 * far * far


def carve(h, x, y):
    d = creek_distance(x, y)
    flat = smooth(3, 10, d)
    return h * flat - .05 * (1 - flat) - .95 * (1 - smooth(.7, 2.9, d))


class Camp:
    def __init__(self, kit, group, leaf, height):
        self.k, self.g, self.leaf, self.height, self.r = kit, group, leaf, height, random.Random(99)

    def at(self, x, y, yaw=0.0):
        self.m = Matrix.Translation((x, y, self.height(x, y))) @ Euler((0, 0, yaw)).to_matrix().to_4x4()

    def box(self, at, size, mat, tint=1.0, rot=(0, 0, 0)):
        self.k.box(self.g, at, size, mat, rot=rot, tint=tint, parent=self.m)

    def tube(self, a, b, rad, mat="wood", seg=6, tint=.9):
        self.k.tube(self.g, self.m @ Vector(a), self.m @ Vector(b), rad, mat, seg, tint)

    def lathe(self, at, profile, mat, seg=12, tint=1.0, cap=(True, True)):
        self.k.lathe(self.g, self.m @ Vector(at), profile, mat, seg, tint=tint, cap=cap)

    def bottle(self, x, y, z, tint=(.16, .42, .24)):
        self.lathe((x, y, z), [(.04, 0), (.042, .15), (.016, .22), (.016, .27)], "glass", 8, tint)

    def fire(self, lit):
        for i in range(11):
            a = i * math.tau / 11
            s = self.r.uniform(.14, .22)
            self.box((.52 * math.cos(a), .52 * math.sin(a), s * .3), (s, s * .8, s * .7), "concrete", self.r.uniform(.6, .9), (self.r.random(), self.r.random(), a))
        for i in range(5):
            a = i * 1.3
            self.tube((.36 * math.cos(a), .36 * math.sin(a), .05), (-.05 * math.cos(a), -.05 * math.sin(a), .34), .04, "bark", 5, .35)
        self.lathe((0, 0, .01), [(.42, 0), (.3, .04)], "dark", 10, .4)

    def workers(self):
        x, y = CHILL
        self.at(x, y, .12)
        self.box((0, 0, .74), (1.9, .8, .06), "timber", .85)
        for sx in (-.75, .75):
            self.box((sx, 0, .36), (.08, .7, .72), "timber", .7)
        for sy in (-.85, .85):
            self.box((0, sy, .44), (1.9, .28, .05), "timber", .8)
            for sx in (-.75, .75):
                self.box((sx, sy, .21), (.08, .24, .42), "timber", .65)
        for i in range(5):
            self.bottle(self.r.uniform(-.8, .8), self.r.uniform(-.3, .3), .77, self.r.choice(((.16, .42, .24), (.42, .26, .10))))
        for i in range(3):
            self.lathe((-.5 + i * .5, .2 - .15 * i, .77), [(.045, 0), (.05, .09)], "steel", 9, 1.3)
        self.box((.45, -.1, .79), (.30, .22, .02), "board", 1.2, (0, 0, .4))
        self.lathe((2.4, .9, 0), [(.29, 0), (.30, .28), (.285, .3), (.30, .58), (.29, .86)], "rust", 14, 1.0, (True, False))
        self.lathe((2.4, .9, .1), [(.26, 0), (.2, .55)], "dark", 10, .3)
        for i in range(3):
            self.lathe((-2.4, -1.1 + i * .02, i * .2), [(.36, 0), (.38, .05), (.38, .15), (.36, .2)], "dark", 14, .8, (False, True))
        self.at(x + 4.6, y + .6, -.5)
        for sx in (-.8, .8):
            self.box((sx, .16, .5), (.07, .07, 1.0), "teal", .9)
            self.box((sx, -.16, .22), (.07, .07, .44), "teal", .9)
        for i in range(3):
            self.box((0, -.14 + i * .14, .45), (1.9, .11, .035), "wood", self.r.uniform(.9, 1.15))
            self.box((0, .2, .62 + i * .14), (1.9, .03, .11), "wood", self.r.uniform(.9, 1.15))
        self.at(x - 4.2, y - .4, .9)
        self.box((0, 0, .25), (.55, .38, .5), "yellow", .9)
        self.box((.1, 0, .53), (.3, .2, .05), "steel", 1.2)
        self.at(x - 4.6, y + 1.2, 0)
        self.box((0, 0, .2), (.44, .32, .4), "crate", 1.0, (0, 0, .5))
        self.at(x, y, 0)
        a, b = Vector((-5.5, 2.4, 3.3)), Vector((6.2, 2.0, 3.4))
        for p in (a, b):
            self.tube((p.x, p.y, 0), (p.x, p.y, p.z), .06, "wood", 6, .8)
        last = a
        for i in range(1, 15):
            t = i / 14
            q = a.lerp(b, t) - Vector((0, 0, 1.5 * 4 * t * (1 - t) * .5))
            self.tube(last, q, .008, "dark", 3, .5)
            if i < 14:
                self.k.lathe(self.g, self.m @ (q - Vector((0, 0, .12))), [(.0, 0), (.035, .04), (.03, .09), (.012, .12)], "glass", 7, tint=(.62, .50, .26))
            last = q

    def hobo(self):
        x, y = TENT
        self.at(x, y, -.6)
        w, l, h = 1.25, 1.5, 1.45
        for s in (-1, 1):
            for i in range(4):
                a, b = -l + i * l / 2, -l + (i + 1) * l / 2
                sag = lambda t: .10 * math.sin(math.pi * (t + l) / (2 * l) * 3)
                quad = [Vector((s * w, a, .02)), Vector((s * w, b, .02)), Vector((s * .03, b, h - sag(b) * .6)), Vector((s * .03, a, h - sag(a) * .6))]
                uv = [(i / 4, 0), ((i + 1) / 4, 0), ((i + 1) / 4, 1), (i / 4, 1)]
                self.k.face(self.g, [self.m @ p for p in quad], uv, "burlap", (.50, .62, .42))
                inner = [p - Vector((s * .03, 0, .03)) for p in quad]
                self.k.face(self.g, [self.m @ p for p in inner[::-1]], uv[::-1], "burlap", (.32, .38, .28))
        back = [Vector((-w, l, .02)), Vector((w, l, .02)), Vector((0, l, h))]
        self.k.face(self.g, [self.m @ p for p in back], [(0, 0), (1, 0), (.5, 1)], "burlap", (.45, .55, .40))
        self.k.face(self.g, [self.m @ (p - Vector((0, .03, 0))) for p in back[::-1]], [(.5, 1), (1, 0), (0, 0)], "burlap", (.3, .36, .27))
        self.k.face(self.g, [self.m @ p for p in (Vector((w, -l, .02)), Vector((w + .5, -l - .5, .02)), Vector((.05, -l, h)))], [(0, 0), (1, 0), (.5, 1)], "burlap", (.48, .60, .42))
        for yy in (-l, l):
            self.tube((0, yy, 0), (0, yy, h + .1), .03, "bark", 5)
        self.tube((0, -l, h), (0, l, h), .02, "bark", 5)
        self.box((.1, .1, .07), (.8, 2.0, .14), "burlap", .9)
        self.box((.1, .85, .19), (.6, .32, .12), "burlap", 1.2, (.1, 0, .1))
        self.at(x - 1.6, y - 3.2, 0)
        self.fire(True)
        for sx in (-.75, .75):
            self.tube((sx, 0, 0), (sx, 0, .95), .025, "bark", 5)
        self.tube((-.85, 0, .93), (.85, 0, .93), .02, "bark", 5)
        self.lathe((0, 0, .42), [(.10, 0), (.14, .05), (.14, .17)], "dark", 10, .8, (True, False))
        self.tube((0, 0, .58), (0, 0, .93), .006, "dark", 3)
        self.at(x - 3.1, y - 3.6, .5)
        self.tube((-.8, 0, .22), (.8, 0, .22), .22, "bark", 9, .8)
        self.at(x + 1.4, y - 3.4, -.3)
        self.box((0, 0, .5), (.95, .55, .5), "steel", 1.1)
        self.box((0, -.05, .86), (.8, .5, .3), "burlap", .8, (.1, .05, .2))
        self.tube((-.45, .3, .8), (-.7, .3, 1.02), .015, "steel", 5)
        for sx in (-.38, .38):
            for sy in (-.2, .2):
                self.lathe((sx, sy, .0), [(.07, 0), (.07, .05)], "dark", 8, .5)
        self.at(x + 2.6, y - .8, 0)
        for i in range(9):
            self.bottle(self.r.uniform(-.5, .5), self.r.uniform(-.5, .5), 0, self.r.choice(((.16, .42, .24), (.42, .26, .10), (.5, .62, .56))))
        self.at(x, y, 0)
        a, b = (-4.6, -1.2, 1.7), (-1.2, 2.6, 1.8)
        for p in (a, b):
            self.tube((p[0], p[1], 0), p, .035, "bark", 5)
        self.tube(a, b, .006, "dark", 3)
        for i, tint in enumerate(((.62, .30, .24), (.30, .38, .52), (.75, .70, .58))):
            t = .22 + i * .27
            p = Vector(a).lerp(Vector(b), t)
            d = (Vector(b) - Vector(a)).normalized() * .27
            q = [p - d - Vector((0, 0, .75)), p + d - Vector((0, 0, .72)), p + d, p - d]
            self.k.face(self.g, [self.m @ v for v in q], [(0, 0), (1, 0), (1, 1), (0, 1)], "burlap", tint)
            self.k.face(self.g, [self.m @ (v + Vector((.01, 0, 0))) for v in q[::-1]], [(0, 1), (1, 1), (1, 0), (0, 0)], "burlap", tint)

    def banks(self, x0, x1, outer):
        r = self.r
        x = x0
        while x < x1:
            x += r.uniform(.25, .9)
            for side in (-1, 1):
                y = creek(x) + side * r.uniform(.9, 2.6)
                s = r.uniform(.12, .5)
                z = outer(x, y)
                self.k.box(self.g, (x, y, z + s * .1), (s, s * r.uniform(.6, 1), s * r.uniform(.4, .7)), r.choice(("concrete", "moss", "concrete")), rot=(r.uniform(-.5, .5), r.uniform(-.5, .5), r.random() * 3), tint=r.uniform(.45, .8))
            for side in (-1, 1):
                if r.random() < .75:
                    y = creek(x) + side * r.uniform(1.7, 3.4)
                    s = r.uniform(.6, 1.25)
                    self.k.card(self.leaf, (x, y, outer(x, y) - .05), s * 1.3, s, r.choice(("fern", "grass", "grass")), r.random() * 3, r.uniform(-.2, .2), tint=r.uniform(.6, 1.0))
