import math

from mathutils import Vector

HALL = (-34.0, 44.0, -6.0, 77.0, 21.0)
TOP = 21.3
WALL = .4
BAY = 5.5
TEETH = [49.0 + 6.25 * i for i in range(4)]
SPAN = (-31.6, -8.2)
RISE = 3.0
STACK = (-33.6, 36.0)
CONE = (-21.0, 61.0)
HATCH = (-31.2, 74.9, -29.6, 76.3)
GAP = (-27.0, -22.0)
KEEP_CLEAR = [HALL[:4], (-6.0, 49.0, -2.0, 60.0), (-6.0, 68.0, -3.0, 72.0), (-15.0, 77.0, -9.0, 80.0), (STACK[0] - 2.2, STACK[1] - 2.2, STACK[0] + 2.2, STACK[1] + 2.2)]
HALLWAYS = ((76.8, -12.0, 1, False, "great hall north"), (-6.2, 70.0, 1, True, "great hall east"))
S, P, R, G, L = "f3", "f3p", "f3r", "f3_glass", "f3_leaf"


def quad(b, g, pts, mat, tint, scale):
    a, q, r = (Vector(p) for p in pts[:3])
    n = (q - a).cross(r - a)
    u, v = ((0, 1) if abs(n.z) >= max(abs(n.x), abs(n.y)) else (1, 2) if abs(n.x) > abs(n.y) else (0, 2))
    b.k.face(g, pts, [(p[u] / scale, p[v] / scale) for p in pts], mat, tint)


def both(b, front, back, pts, mats, tint, scale, thick):
    quad(b, front, pts, mats[0], tint, scale)
    quad(b, back, [(p[0], p[1], p[2] - thick) for p in pts[::-1]], mats[1], tint * .9, scale)


def truss(b, y, z0, z1):
    x0, x1 = HALL[0] + WALL, HALL[2] - WALL
    n = 12
    at = lambda i, z: (x0 + (x1 - x0) * i / n, y, z)
    b.k.bar(P, at(0, z1), at(n, z1), .24, .24, "rust", .85)
    b.k.bar(P, at(1, z0), at(n - 1, z0), .22, .22, "rust", .85)
    for i in range(1, n):
        b.k.bar(P, at(i, z0), at(i, z1), .12, .12, "rust", .9)
    for i in range(n):
        lo, hi = (i + 1, i) if i < n / 2 else (i, i + 1)
        b.k.bar(P, at(lo, z0), at(hi, z1), .1, .1, "rust", 1.0)


def shell(b):
    x0, y0, x1, y1, H = HALL
    for i in range(7):
        for j in range(8):
            a, c, d = x0 + i * 4, y0 + j * 4.125, 4.125
            quad(b, S, [(a, c, .09), (a + 4, c, .09), (a + 4, c + d, .09), (a, c + d, .09)], "floor" if (i * 3 + j) % 4 else "cement", b.r.uniform(.85, 1.05), 4)
    bays = [y0 + BAY * j for j in range(6)]
    side = [(c + .95, c + 4.55, 9.6, 19.6) for c in bays]
    b.wall(S, G, True, x0 + .2, y0, y1, 0, H, "brick", [], side + [(c + .95, c + 4.55, 2.2, 7.0) for c in bays])
    b.wall(S, G, True, x1 - .2, y0, y1, 0, H, "brick", [(69, 71, 0, 3.0)], side + [(c + .95, c + 4.55, 3.4, 7.0) for c in bays[1:4]])
    ends = [(x0 + 5.6 * i + .8, x0 + 5.6 * i + 4.8) for i in range(5)]
    b.wall(S, G, False, y0 - .2, x0 + WALL, x1 - WALL, 11.3, H, "brick", [], [(u, v, 12.8, 19.8) for u, v in ends])
    b.wall(S, G, False, y0 - .2, x0, -30.0, 0, 11.3, "brick")
    b.wall(S, G, False, y1 - .2, x0 + WALL, x1 - WALL, 0, H, "brick", [(-14.4, -9.6, 0, 5.2)], [(u, v, 9.6, 19.6) for u, v in ends] + [(u, v, 2.0, 7.0) for u, v in ends[:3]])
    for c in bays + [y1 - .9]:
        for a, o in ((x0, 1), (x1, -1)):
            p, q = sorted((a + o * WALL, a + o * .9))
            b.box(S, p, c - .1, .09, q, c + .8, H, "concrete", b.r.uniform(.8, .95))
            p, q = sorted((a, a - o * .3))
            b.box(S, p, c - .05, 0, q, c + .75, H, "brick", .9)
            p, q = sorted((a + o * .9, a + o * 1.9))
            b.box(S, p, c + .1, 11.6, q, c + .6, 12.2, "concrete", .85)
    for i in range(1, 5):
        a = x0 + 5.6 * i
        b.box(S, a - .4, y1 - .9, .09, a + .4, y1 - WALL, H, "concrete", .9)
        b.box(S, a - .35, y1, 0, a + .35, y1 + .3, H, "brick", .9)
        b.box(S, a - .35, y0 - .65, 11.3, a + .35, y0 - .4, H, "brick", .9)
    for a in (x0 + 1.4, x1 - 1.4):
        b.box(S, a - .22, y0 + .1, 12.2, a + .22, y1 - WALL, 12.75, "rust", .85)
        b.box(S, a - .06, y0 + .1, 12.75, a + .06, y1 - WALL, 12.87, "steel", 1.1)
    for c, o in ((y0 - .4, -1), (y1, 1)):
        p, q = sorted((c, c + o * .18))
        b.box(S, x0 - .2, p, H - .5, x1 + .2, q, H - .2, "concrete", .95)
    for a, o in ((x0, -1), (x1, 1)):
        p, q = sorted((a, a + o * .35))
        b.box(S, p, y0, H - .5, q, y1, H - .2, "concrete", .95)
        b.box(S, p, y0, 8.3, q, y1, 8.55, "concrete", .9)


def roof(b):
    x0, y0, x1, y1, H = HALL
    s0, s1 = SPAN
    holes = [(s0, c + 1.5, s1, c + 6.25) for c in TEETH] + [HATCH]
    xs = sorted({x0, x1, s0, s1, HATCH[0], HATCH[2], -24.0, -18.0, -13.0})
    ys = sorted({y0 - .4, y1, HATCH[1], HATCH[3], *TEETH, *[c + 1.5 for c in TEETH], 74.0})
    for a0, a1 in zip(xs, xs[1:]):
        for c0, c1 in zip(ys, ys[1:]):
            mx, my = (a0 + a1) / 2, (c0 + c1) / 2
            if not any(h[0] < mx < h[2] and h[1] < my < h[3] for h in holes):
                both(b, R, S, [(a0, c0, TOP), (a1, c0, TOP), (a1, c1, TOP), (a0, c1, TOP)], ("gravel", "ceiling"), b.r.uniform(.8, 1.05), 2.4, .3)
    a0, c0, a1, c1 = HATCH
    for p, q in (((a0, c0), (a1, c0)), ((a1, c0), (a1, c1)), ((a1, c1), (a0, c1)), ((a0, c1), (a0, c0))):
        quad(b, S, [(p[0], p[1], H), (q[0], q[1], H), (q[0], q[1], TOP), (p[0], p[1], TOP)], "concrete", .85, 2)
    for i, c in enumerate(TEETH):
        lo, hi = c + 1.5, c + 6.25
        b.box(R, s0, lo - .12, H, s1, lo + .12, TOP + .35, "concrete", .85)
        b.box(R, s0, hi - .1, H, s1, hi + .02, TOP + .12, "concrete", .8)
        n = 5
        for j in range(n):
            a, e = s0 + (s1 - s0) * j / n, s0 + (s1 - s0) * (j + 1) / n
            b.glazing(R, G, (a, lo, TOP + .35), (e, lo, TOP + .35), (e, lo, TOP + RISE), (a, lo, TOP + RISE), 7, 3, .22)
            b.k.bar(R, (a, lo, TOP + .2), (a, lo, TOP + RISE), .16, .16, "rust", .9)
        cuts = sorted({s0, s1, -26.0, -20.0, -14.0} if i != 3 else {s0, s1, GAP[0], GAP[1], -15.0})
        for a, e in zip(cuts, cuts[1:]):
            if i == 3 and a == GAP[0]:
                continue
            both(b, R, S, [(a, lo - .25, TOP + RISE + .1), (e, lo - .25, TOP + RISE + .1), (e, hi, TOP + .15), (a, hi, TOP + .15)], ("corrugated", "board"), b.r.uniform(.85, 1.0), 2, .12)
        b.k.bar(R, (s0 - .1, lo - .25, TOP + RISE + .08), (s1 + .1, lo - .25, TOP + RISE + .08), .2, .22, "dark", .9)
        for a, o in ((s0, -1), (s1, 1)):
            tri = [(a, lo - .1, TOP), (a, hi, TOP), (a, hi, TOP + .1), (a, lo - .1, TOP + RISE)]
            quad(b, R, tri[::-1] if o < 0 else tri, "brick", .9, 2)
            quad(b, S, [(p[0] - o * .1, p[1], p[2]) for p in (tri if o < 0 else tri[::-1])], "plaster", .8, 3)
        for j in range(9):
            a = s0 + 1.4 + j * (s1 - s0 - 2.8) / 8
            if i == 3 and GAP[0] - .3 < a < GAP[1] + .3:
                continue
            b.k.bar(S, (a, lo, TOP + RISE - .12), (a, hi, TOP - .08), .12, .18, "rust", .8)
    for j in range(16):
        x = b.r.uniform(*GAP)
        y = b.r.choice((TEETH[3] + 2.2, 73.6))
        z = TOP + RISE - .6 if y < 73 else TOP + .3
        b.k.tube(R, (x, y, z), (x + b.r.uniform(-.7, .7), y + b.r.uniform(-.8, .8), z - b.r.uniform(-.3, 1.6)), .016, "rust", 4)
    lo, hi = TEETH[3] + 1.5, TEETH[3] + 6.25
    for x in (GAP[0] - .3, GAP[1] + .3):
        b.rail(R, (x, lo - .1), (x, hi), TOP + RISE + .1, "rust", TOP + .15)
    b.rail(R, (GAP[0] - .3, hi + .12), (GAP[1] + .3, hi + .12), TOP, "rust")
    b.rail(R, (GAP[0] - .3, lo - .1), (GAP[1] + .3, lo - .1), TOP + RISE + .1, "rust")
    for c in [t + .75 for t in TEETH] + [74.6]:
        truss(b, c, 18.7, 20.85)
    for a in (-27.0, -20.0, -13.0):
        b.k.bar(P, (a, y0 + .2, 18.7), (a, y1 - WALL, 18.7), .14, .14, "rust", .85)

    for u0, u1 in ((x0, -17.95), (-16.45, x1)):
        b.box(R, u0, y0 - .4, TOP, u1, y0 - .1, TOP + .95, "brick", .9)
        b.box(R, u0, y0 - .45, TOP + .95, u1, y0 - .05, TOP + 1.05, "concrete", .95)
    b.box(R, x0, y1 - .3, TOP, x1, y1, TOP + .95, "brick", .9)
    b.box(R, x0, y1 - .35, TOP + .95, x1, y1 + .05, TOP + 1.05, "concrete", .95)
    b.box(R, x0, y0 - .1, TOP, x0 + .3, y1 - .3, TOP + .95, "brick", .9)
    for v0, v1 in ((y0 - .1, 57.55), (59.05, y1 - .3)):
        b.box(R, x1 - .3, v0, TOP, x1, v1, TOP + .95, "brick", .9)


def fire_stair(b):
    lanes, x = (-4.9, -3.4), HALL[2]
    y0, tread, step = 51.0, .44, TOP / 5
    end = y0 + tread * math.ceil(step / .3)
    for i in range(5):
        z = step * i
        up = i % 2 == 0
        b.stair(R, (lanes[i % 2], y0 if up else end), (0, 1 if up else -1), z + (.02 if i == 0 else 0), z + step, 1.3, tread)
        top = z + step
        c0, c1 = (end, end + 1.45) if up else (y0 - 1.45, y0)
        left = x if i == 4 else x + .35
        b.box(R, left, c0, top - .12, -2.7, c1, top, "steel", .8)
        far = c1 if up else c0
        b.rail(R, (left, far), (-2.7, far), top)
        b.rail(R, (-2.72, c0), (-2.72, c1), top)
        if i == 4:
            b.rail(R, (-4.1, c0), (-2.7, c0), top)
        else:
            b.rail(R, (x + .37, c0), (x + .37, c1), top)
    for y in (y0 - 1.4, y0, end, end + 1.4):
        b.k.box(R, (-2.62, y, TOP / 2), (.16, .16, TOP), "rust", tint=.9)
        b.k.bar(R, (-2.62, y, TOP * .4), (x, y, TOP * .4 - .6), .08, .08, "rust", .9)
        b.k.bar(R, (-2.62, y, TOP * .8), (x, y, TOP * .8 - .6), .08, .08, "rust", .9)
    b.nook("top of the fire stair", -3.4, end + .7, TOP + .05)


def clock_tower(b):
    x0, y0, x1, y1 = -34.0, 43.6, -29.4, 48.2
    z, h = TOP, 6.0
    b.hut(R, L, x0, y0, x1, y1, z, h, "x+", "brick")
    top = z + h + .14
    b.ladder(R, (-31.7, y1), (0, 1), z, top, 1.3)
    for a in (x0 + .1, x1 - .6):
        for c in (y0 + .1, y1 - .6):
            b.box(R, a, c, top, a + .5, c + .5, top + 3.2, "brick", .95)
    b.rail(R, (x0 + .6, y0 + .1), (x1 - .6, y0 + .1), top)
    b.rail(R, (x0 + .1, y0 + .6), (x0 + .1, y1 - .6), top)
    b.rail(R, (x1 - .1, y0 + .6), (x1 - .1, y1 - .6), top)
    b.rail(R, (x0 + .6, y1 - .1), (-32.3, y1 - .1), top)
    b.rail(R, (-31.1, y1 - .1), (x1 - .6, y1 - .1), top)
    b.box(R, x0 - .2, y0 - .2, top + 3.2, x1 + .2, y1 + .2, top + 3.5, "concrete", .95)
    mx, my = (x0 + x1) / 2, (y0 + y1) / 2
    b.k.lathe(R, (mx, my, top + 3.5), [(3.4, 0), (1.9, 1.5), (.5, 3.6), (.08, 4.2), (.05, 6.0)], "teal", 4, rot=(0, 0, math.pi / 4), tint=.9, cap=(False, True))
    b.k.lathe(R, (mx, my, top + 1.7), [(.62, 0), (.5, .15), (.42, .7), (.2, .95), (.06, 1.5)], "yellow", 14, tint=.7)
    for y, turn in ((y0 - .02, math.pi / 2), (y1 + .02, -math.pi / 2)):
        x = mx if y < my else mx - .9
        b.k.lathe(R, (x, y, z + 4.2), [(1.15, 0), (1.15, .1), (1.0, .12), (0, .12)], "plaster", 24, rot=(turn, 0, 0), tint=1.1, cap=(False, False))
        o = -.16 if y < my else .16
        b.k.bar(R, (x, y + o, z + 4.2), (x + .1, y + o, z + 5.0), .05, .1, "dark", .8)
        b.k.bar(R, (x, y + o, z + 4.2), (x + .5, y + o, z + 4.0), .05, .1, "dark", .8)
    b.crate(R, -32.9, 44.8, z, .9, .9, .9, .3)
    b.nook("clock tower room", -31.6, 46.0, z + .05)
    b.nook("belfry", -31.0, 45.0, top + .05)


def roof_life(b):
    z = TOP
    b.tank(R, -11.6, 46.3, z)
    b.nook("under the high water tank", -11.6, 46.3, z + .05)
    for x, h, r in ((-24.6, 7.5, .75), (-22.6, 6.0, .6), (-20.8, 6.8, .6)):
        b.k.lathe(R, (x, 45.6, z), [(r + .2, 0), (r + .2, .6), (r, .7), (r * .85, h), (r + .1, h + .1), (r + .1, h + .5), (r * .7, h + .5)], "brick", 14, tint=.95, cap=(False, False))
        b.k.lathe(R, (x, 45.6, z + h * .5), [(r + .02, 0), (r + .02, .12)], "rust", 14, cap=(False, False))
    b.duct(R, -28.2, 47.4, -14.6, 48.3, z, .8)
    b.nook("behind the chimneys", -26.4, 45.0, z + .05)
    ridge = z + RISE + .19
    first, last = TEETH[0] + 1.2, TEETH[3] + 1.6
    b.box(R, -18.6, first, ridge, -17.4, last, ridge + .1, "board", .85)
    for x in (-18.56, -17.44):
        b.rail(R, (x, first + .8), (x, last - .4), ridge + .1, "rust")
        for i in range(3):
            y = TEETH[i] + 4.6
            b.k.tube(R, (x, y, z + .9), (x, y, ridge), .05, "rust", 6, .9)
            b.k.bar(R, (x, y - 1.2, ridge), (x, y, ridge - 1.1), .06, .06, "rust", .9)
    b.box(R, -18.8, last - .1, ridge - .02, -17.2, last + 1.3, ridge + .1, "board", .85)
    b.nook("end of the ridge walk", -18.0, last + .5, ridge + .15)
    for i, c in enumerate(TEETH):
        b.k.tube(R, (SPAN[0], c + .25, z + .35), (SPAN[1], c + .25, z + .35), .13, ("rust", "steel", "teal", "rust")[i], 8, 1.0)
        for j in range(7):
            x = SPAN[0] + 1 + j * 3.6
            b.box(R, x - .06, c + .1, z, x + .06, c + .4, z + .24, "dark", .8)
        for j in range(4):
            x = SPAN[0] + 3.2 + j * 5.6 + (i % 2) * 1.4
            if i == 3 and GAP[0] - 1 < x < GAP[1] + 1 or -19.4 < x < -16.6:
                continue
            t = .32
            b.vent(R, x, c + 1.5 + 4.75 * t, z + .12 + RISE * (1 - t) - .12, .8 + .15 * (j % 3))
        b.weeds(L, SPAN[0] + 1, c + .5, SPAN[1] - 1, c + 1.3, z, 16)
    b.hut(R, L, -13.0, 74.3, -9.6, 76.6, z, 2.3, "x-", "board")
    b.nook("pigeon shed", -11.0, 75.4, z + .05)
    b.crate(R, -26.0, 75.2, z, 1.0, 1.0, .9, .2)
    b.crate(R, -24.7, 75.3, z, .9, .8, .6, -.3)
    b.nook("behind the north crates", -25.4, 76.3, z + .05)
    b.k.tube(R, (-7.4, 75.6, z), (-7.4, 75.6, z + 7.5), .06, "steel", 6, 1.0)
    for h in (4.5, 5.6, 6.7):
        b.k.bar(R, (-8.3, 75.6, z + h), (-6.5, 75.6, z + h), .04, .04, "steel", 1.0)
    for y in (52.0, 64.5):
        b.duct(R, -33.6, y, -32.7, y + 5.0, z, .75)
    b.vent(R, -7.1, 53.5, z, .9)
    b.vent(R, -7.1, 66.0, z, 1.1)
    b.weeds(L, -33.4, 70, -31.8, 76, z, 24)
    b.weeds(L, -16.0, 44.2, -7, 48.6, z, 30)
    b.litter(L, -33, 44.5, -7, 48.5, z, 20)
    for x in range(-32, -7, 5):
        b.k.card(L, (x, 77.33, TOP + .9), 2.0, b.r.uniform(4, 9), "ivy", 0, math.pi)
        b.k.card(L, (x + 2, 43.3, TOP + .9), 1.8, b.r.uniform(2, 6), "ivy", 0, math.pi)
    for y in range(46, 76, 5):
        b.k.card(L, (-34.33, y, TOP + .9), 2.0, b.r.uniform(4, 10), "ivy", math.pi / 2, math.pi)
        b.k.card(L, (-5.67, y + 2, TOP + .9), 2.0, b.r.uniform(3, 7), "ivy", math.pi / 2, math.pi)


def galleries(b):
    b.box(P, -33.6, 44.0, 3.75, -25.2, 46.6, 3.9, "steel", .8)
    b.rail(P, (-31.4, 46.56), (-25.2, 46.56), 3.9)
    b.rail(P, (-25.24, 44.1), (-25.24, 46.56), 3.9)
    for x in (-33.2, -25.4):
        b.k.tube(P, (x, 46.4, 0), (x, 46.4, 3.75), .1, "rust", 8, .9)
    b.stair(P, (-32.2, 46.6), (0, 1), 3.9, 8.0, 1.4, .55)
    top = 46.6 + .55 * math.ceil(4.1 / .3)
    b.box(P, -33.6, top, 7.85, -31.0, 76.5, 8.0, "steel", .75)
    b.rail(P, (-31.05, top), (-31.05, 73.85), 8.0)
    b.rail(P, (-33.55, top + .05), (-32.95, top + .05), 8.0)
    b.box(P, -31.0, 73.8, 7.85, -6.5, 76.5, 8.0, "steel", .75)
    b.rail(P, (-31.05, 73.85), (-9.6, 73.85), 8.0)
    b.box(P, -9.6, 57.0, 7.85, -6.5, 73.8, 8.0, "steel", .75)
    b.rail(P, (-9.55, 57.05), (-9.55, 73.85), 8.0)
    b.rail(P, (-9.55, 57.05), (-6.5, 57.05), 8.0)
    for y in (57.3, 62.6, 68.0, 73.4):
        b.k.tube(P, (-9.45, y, 0), (-9.45, y, 7.85), .1, "rust", 8, .9)
        b.k.bar(P, (-31.1, y, 7.8), (-33.1, y, 5.6), .1, .12, "rust", .9)
    for x in (-27.0, -21.0, -15.5):
        b.k.bar(P, (x, 73.9, 7.8), (x, 76.1, 5.6), .1, .12, "rust", .9)
    b.stair(P, (-8.6, 72.4), (0, -1), 8.0, 13.6, 1.3, .55)
    land = 72.4 - .55 * math.ceil(5.6 / .3)
    b.box(P, -9.0, 45.0, 13.45, -6.5, land, 13.6, "steel", .75)
    b.box(P, -33.5, 45.0, 13.45, -31.2, 76.5, 13.6, "steel", .75)
    b.box(P, -31.2, 74.1, 13.45, -28.6, 76.5, 13.6, "steel", .75)
    b.rail(P, (-8.95, 45.05), (-8.95, 50.0), 13.6)
    b.box(P, -9.35, 52.35, 13.45, -9.0, land, 13.6, "steel", .75)
    b.rail(P, (-9.3, 52.4), (-9.3, land), 13.6)
    b.rail(P, (-9.3, 52.4), (-8.95, 52.4), 13.6)
    b.rail(P, (-7.88, land - .02), (-6.5, land - .02), 13.6)
    b.rail(P, (-8.95, 45.05), (-6.95, 45.05), 13.6)
    b.rail(P, (-31.25, 45.05), (-31.25, 50.0), 13.6)
    b.rail(P, (-31.25, 52.3), (-31.25, 74.15), 13.6)
    b.rail(P, (-33.0, 45.05), (-31.25, 45.05), 13.6)
    b.rail(P, (-31.25, 74.15), (-28.6, 74.15), 13.6)
    b.rail(P, (-28.64, 74.15), (-28.64, 76.4), 13.6)
    b.ladder(P, (-31.0, 75.6), (1, 0), 13.6, TOP, 1.2)
    b.crate(P, -33.08, 72.0, 8.0, 1.0, 1.0, 1.1)
    b.crate(P, -33.13, 72.0, 9.1, .9, .9, 1.0)
    b.nook("dark end of the west gallery", -32.6, 75.6, 8.05)
    b.nook("high platform under the hatch", -29.6, 75.2, 13.65)


def crane(b):
    y0, y1, z = 50.0, 52.3, 13.6
    for y in (y0 + .15, y1 - .15):
        b.box(P, -31.2, y - .22, z - 1.35, -9.0, y + .22, z - .12, "yellow", .75)
        for x in range(-30, -9, 3):
            b.box(P, x - .05, y - .27, z - 1.35, x + .05, y + .27, z - .12, "yellow", .6)
    b.box(P, -31.2, y0, z - .12, -9.0, y1, z, "steel", .8)
    b.rail(P, (-31.2, y0 + .04), (-9.0, y0 + .04), z)
    b.rail(P, (-31.2, y1 - .04), (-9.0, y1 - .04), z)
    for x in (-32.6, -7.4):
        b.box(P, x - .3, y0 - .6, 12.87, x + .3, y1 + .6, 13.42, "yellow", .7)
    b.box(P, -20.2, y0 - .25, z - 2.0, -17.6, y1 + .25, z - 1.35, "rust", .9)
    for s in (-.35, .35):
        b.k.tube(P, (-18.9 + s, 51.15, z - 2.0), (-18.9 + s, 51.15, 7.9), .035, "dark", 5, .9)
    b.box(P, -19.5, 50.85, 7.3, -18.3, 51.45, 7.9, "yellow", .8)
    b.k.lathe(P, (-18.9, 51.15, 4.6), [(.9, 0), (1.25, .3), (1.35, 1.7), (1.45, 1.75), (1.45, 1.95), (1.2, 1.95), (1.05, .5)], "rust", 18, tint=.9, cap=(True, False))
    for s in (-1, 1):
        b.k.bar(P, (-18.9 + s * 1.4, 51.15, 6.2), (-18.9 + s * .4, 51.15, 7.4), .08, .12, "steel", .8)
    b.box(P, -12.6, y1 + .1, z - 3.6, -10.4, y1 + 2.0, z - 3.45, "steel", .8)
    b.box(P, -12.6, y1 + .1, z - 1.45, -10.4, y1 + 2.0, z - 1.3, "steel", .8)
    for x in (-12.55, -10.45):
        for y in (y1 + .15, y1 + 1.95):
            b.k.tube(P, (x, y, z - 3.5), (x, y, z - 1.4), .05, "steel", 6, .8)
    b.nook("middle of the crane", -20.0, 51.15, z + .05)


def cone(b):
    cx, cy = CONE
    n, rad = 16, 5.0
    for i in range(n):
        a = math.tau * i / n
        if i % 4 == 0:
            continue
        b.k.box(P, (cx + rad * math.cos(a), cy + rad * math.sin(a), 1.7), (.7, math.tau * rad / n + .12, 3.4), "brick", rot=(0, 0, a), tint=b.r.uniform(.75, 1.0))
    outer = [(5.42, 0), (5.42, .5), (5.2, .7), (4.6, 3.4), (3.6, 6.6), (2.5, 9.6), (1.8, 11.6), (1.95, 11.8), (1.95, 12.3), (1.1, 12.4)]
    b.k.lathe(P, (cx, cy, 3.3), outer, "brick", 24, tint=.95, cap=(False, False))
    inner = [(1.3, 11.6), (2.1, 9.4), (3.2, 6.4), (4.2, 3.2), (4.6, 0)]
    b.k.lathe(P, (cx, cy, 3.3), inner, "brick", 24, tint=.6, cap=(True, False))
    b.k.lathe(P, (cx, cy, 3.3), [(4.6, 0), (5.42, 0)], "concrete", 24, tint=.7, cap=(False, False))
    for z, rr in ((4.4, 5.18), (7.2, 4.42), (10.0, 3.45), (12.6, 2.52)):
        b.k.lathe(P, (cx, cy, z), [(rr, 0), (rr + .1, .04), (rr + .1, .22), (rr - .05, .26)], "rust", 24, tint=.9, cap=(False, False))
    b.k.lathe(P, (cx, cy, 15.4), [(.85, 0), (.85, 17.0), (1.0, 17.1), (1.0, 17.5), (.7, 17.5)], "rust", 16, tint=1.0, cap=(False, False))
    b.k.lathe(R, (cx, cy, TOP + .2), [(1.5, 0), (1.1, 1.3), (.86, 1.4)], "dark", 16, cap=(False, False))
    for i in range(3):
        a = math.tau * i / 3 + .5
        b.k.tube(R, (cx + .85 * math.cos(a), cy + .85 * math.sin(a), TOP + 8), (cx + 6 * math.cos(a), cy + 6 * math.sin(a), TOP + .6), .015, "dark", 4)
    b.k.lathe(P, (cx, cy, .09), [(2.3, 0), (2.3, .9), (2.1, 1.0), (2.1, 1.5), (1.4, 2.3), (.5, 2.6)], "plaster", 16, tint=.8, cap=(False, True))
    for i in range(8):
        a = math.tau * (i + .5) / 8
        b.k.box(P, (cx + 2.15 * math.cos(a), cy + 2.15 * math.sin(a), 1.25), (.14, .55, .6), "dark", rot=(0, 0, a), tint=.2)
    b.nook("inside the glass cone", cx - 3.2, cy - 1.2, .15)


def silo(b, x, y, h):
    b.k.lathe(P, (x, y, 0), [(.35, 2.4), (.4, 2.8), (1.9, 4.6), (1.95, 4.7), (1.95, h), (1.6, h + .5), (.4, h + .9)], "teal", 20, tint=.9)
    for z in (5.4, 7.4, h - .4):
        b.k.lathe(P, (x, y, z), [(1.95, 0), (2.02, .03), (2.02, .15), (1.95, .18)], "rust", 20, cap=(False, False))
    for i in range(4):
        a = math.pi / 4 + i * math.pi / 2
        q = (x + 1.7 * math.cos(a), y + 1.7 * math.sin(a))
        b.k.tube(P, (*q, 0), (*q, 4.8), .13, "rust", 8, .9)
        b.box(P, q[0] - .35, q[1] - .35, 0, q[0] + .35, q[1] + .35, .4, "concrete", .8)
    b.k.tube(P, (x, y, h + .8), (x, y, 18.6), .28, "steel", 10, 1.0)


def machines(b):
    silo(b, -28.0, 51.4, 10.4)
    silo(b, -28.4, 66.6, 11.2)
    wx, wy, wz = -17.0, 70.8, 2.5
    ring = [(wx + 2.3 * math.cos(math.tau * i / 28), wy, wz + 2.3 * math.sin(math.tau * i / 28)) for i in range(29)]
    for off in (-.14, .14):
        b.k.path(P, [(p[0], p[1] + off, p[2]) for p in ring], .16, "rust", 8, .9)
    for i in range(8):
        a = math.tau * i / 8
        b.k.bar(P, (wx, wy, wz), (wx + 2.3 * math.cos(a), wy, wz + 2.3 * math.sin(a)), .1, .22, "rust", .95)
    b.k.tube(P, (wx, wy - .9, wz), (wx, wy + .9, wz), .22, "steel", 12, 1.0)
    for s in (-1, 1):
        b.box(P, wx - .5, wy + s * .75 - .25, .09, wx + .5, wy + s * .75 + .25, wz - .2, "concrete", .8)
    b.k.lathe(P, (wx + 3.6, wy, 1.1), [(.7, 0), (.7, 2.6), (.5, 2.8)], "teal", 14, rot=(0, math.pi / 2, 0), tint=.9)
    b.box(P, wx + 3.4, wy - .7, .09, wx + 6.4, wy + .7, .5, "concrete", .8)

    b.box(P, -9.3, 46.0, .09, -7.2, 56.4, 1.3, "brick", .85)
    b.k.lathe(P, (-8.25, 46.0, 1.3), [(1.05, 0), (1.05, 10.4)], "brick", 16, rot=(-math.pi / 2, 0, 0), tint=.9, arc=math.pi * 2)
    for y in range(47, 57, 2):
        b.box(P, -9.4, y - .08, .09, -9.25, y + .08, 1.9, "rust", .9)
    for y in (57.4, 58.6, 59.8):
        for x in (-9.0, -7.6):
            b.box(P, x - .06, y - .06, .09, x + .06, y + .06, .8, "dark", .8)
    for i in range(9):
        b.k.tube(P, (-9.1, 57.2 + i * .36, .88), (-7.5, 57.2 + i * .36, .88), .07, "steel", 8, 1.0)

    for x in (-12.7, -11.3):
        b.box(P, x - .04, 44.2, .09, x + .04, 76.6, .15, "steel", 1.2)
    b.box(P, -12.9, 53.6, .3, -11.1, 56.2, .5, "rust", .9)
    b.box(P, -12.8, 53.7, .5, -11.2, 56.1, 1.4, "crate", .8)
    for x in (-12.7, -11.3):
        for y in (54.2, 55.6):
            b.k.lathe(P, (x - .06, y, .36), [(.24, 0), (.24, .12)], "dark", 10, rot=(0, math.pi / 2, 0))

    for x, z, rr, m in ((-33.0, 10.7, .3, "steel"), (-33.1, 11.5, .16, "rust"), (-7.1, 10.4, .34, "rust"), (-7.0, 11.3, .14, "teal")):
        b.k.tube(P, (x, 44.6, z), (x, 76.3, z), rr, m, 12, 1.0)
    for y, z, rr in ((47.6, 15.8, .26), (60.0, 16.4, .32), (72.2, 16.0, .24)):
        b.k.tube(P, (-33.0, y, z), (-7.0, y, z), rr, "rust", 12, 1.0)
        for x in range(-30, -8, 4):
            b.k.tube(P, (x, y, z), (x, y, 20.8), .015, "dark", 4)
    for x in (-27.5, -14.0):
        for y in (48.5, 58.0, 70.0):
            b.k.tube(P, (x, y, 10.0), (x, y, 18.7), .014, "dark", 4)
            b.k.lathe(P, (x, y, 9.7), [(.6, 0), (.5, .12), (.14, .45)], "teal", 14, tint=.9)

    for x, y in ((-24.6, 47.6), (-15.4, 47.0), (-30.0, 58.6), (-13.8, 65.0), (-30.2, 72.0)):
        for i in range(b.r.randrange(3, 6)):
            b.crate(P, x + b.r.uniform(-1.1, 1.1), y + b.r.uniform(-1, 1), .09, b.r.uniform(.7, 1.4), b.r.uniform(.7, 1.2), b.r.uniform(.5, 1.3), b.r.random() * 3)
    x, y = (GAP[0] + GAP[1]) / 2, 71.4
    b.k.lathe(P, (x, y, .05), [(2.7, 0), (1.8, .25), (.8, .5), (0, .55)], "dirt", 14, tint=.9, cap=(False, False))
    for _ in range(26):
        a, d = b.r.random() * math.tau, 2.5 * math.sqrt(b.r.random())
        s = b.r.uniform(.25, .9)
        b.k.box(P, (x + d * math.cos(a), y + d * math.sin(a), .5 * (1 - d / 2.8)), (s, s * .7, .2), b.r.choice(("concrete", "corrugated", "board")), rot=(b.r.uniform(-.5, .5), b.r.uniform(-.5, .5), b.r.random() * 3), tint=b.r.uniform(.7, 1.0))
    last = Vector((x, y, .2))
    for i in range(6):
        tip = last + Vector((b.r.uniform(-.25, .25), b.r.uniform(-.25, .25), 1.35))
        b.k.tube(P, last, tip, .16 - .022 * i, "bark", 7, .9)
        last = tip
        for _ in range(3 if i < 2 else 9):
            if i > 1:
                b.k.card(L, (tip.x + b.r.uniform(-1.7, 1.7), tip.y + b.r.uniform(-1.6, 1.6), tip.z + b.r.uniform(-.5, .8)), 1.6, 1.5, "leaves", b.r.random() * 6, b.r.uniform(-1.2, 1.2), base=False, tint=b.r.uniform(.6, 1.0))
    b.weeds(L, x - 3.4, y - 3.2, x + 3.4, y + 3.0, .15, 70)
    b.weeds(L, -33, 60, -30, 74, .09, 45)
    b.weeds(L, -16, 72, -8, 76, .09, 40)
    b.litter(L, -33, 45, -7, 76, .09, 130)
    b.leaves(L, x, 73.8, TOP + .1, 12, 1.8, h=4.0)
    b.leaves(L, x, TEETH[3] + 1.7, TOP + RISE - .1, 8, 1.8, h=3.5)
    for y in (46, 52, 63, 74):
        b.k.card(L, (-33.5, y, 19.8), 2.0, b.r.uniform(3, 7), "ivy", math.pi / 2, math.pi)
    for x in (-30, -20, -9):
        b.k.card(L, (x, 76.5, 19.8), 2.0, b.r.uniform(4, 8), "ivy", 0, math.pi)
    b.nook("behind the flywheel", -19.4, 72.6, .15)
    b.nook("gap behind the kiln tunnel", -8.0, 60.8, .15)


def chimney(b):
    x, y = STACK
    b.box(R, x - 2.0, y - 2.0, -.2, x + 2.0, y + 2.0, 2.4, "brick", .9)
    b.box(R, x - 2.15, y - 2.15, 2.4, x + 2.15, y + 2.15, 2.65, "concrete", .9)
    b.k.lathe(R, (x, y, 2.65), [(1.75, 0), (1.65, 1.0), (1.05, 30), (1.3, 30.4), (1.35, 31.6), (1.1, 31.8), (.85, 31.8)], "brick", 20, tint=1.0, cap=(False, False))
    for z in range(5, 31, 4):
        rr = 1.68 - .6 * (z - 1) / 29
        b.k.lathe(R, (x, y, 2.65 + z), [(rr, 0), (rr + .06, .04), (rr + .06, .2), (rr, .24)], "rust", 20, cap=(False, False))
    b.box(R, -32.2, y - .35, 1.0, -30.0, y + .35, 2.2, "brick", .85)


def build(b):
    x0, y0, x1, y1, H = HALL
    shell(b)
    roof(b)
    fire_stair(b)
    clock_tower(b)
    roof_life(b)
    galleries(b)
    crane(b)
    cone(b)
    machines(b)
    chimney(b)
    b.ladder(R, (-17.2, y0 - .65), (0, -1), 11.3, TOP, 1.35)
    b.box(R, -17.95, y0 - .66, TOP - .1, -16.45, y0 - .3, TOP + .02, "steel", .8)
    portals = [((-20, y0 - .7, 16.3), 27, 8, "S"), ((-20, y1 + .4, 11), 27, 20, "N"), ((x0 - .4, 60.5, 11), 32, 19, "W"), ((x1 + .4, 60.5, 12), 32, 16, "E")]
    portals += [((-19.9, c + 4, TOP + RISE + .6), 23, 6, "T") for c in TEETH]
    box = [x0, y0, x1, y1, H + 2.5]
    return [dict(group=S, room=box, portals=portals), dict(group=P, room=box, portals=portals), dict(group=R, room=None, portals=[])]
