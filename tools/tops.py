import math
import random

T, L, G = "tops", "tops_leaf", "tops_glass"
CELL = .25


class Deck:
    def __init__(self, k, rect, z, keep=()):
        self.x0, self.y0, x1, y1 = rect
        self.z = z
        self.nx, self.ny = int((x1 - self.x0) / CELL), int((y1 - self.y0) / CELL)
        self.floor = [bytearray(self.nx) for _ in range(self.ny)]
        self.full = [bytearray(self.nx) for _ in range(self.ny)]
        for name, part in k.parts.items():
            if name.endswith("_leaf") or name.startswith(("crown", "ground")):
                continue
            for f in part.f:
                pts = [part.v[i] for i in f]
                lo = [min(p[a] for p in pts) for a in range(3)]
                hi = [max(p[a] for p in pts) for a in range(3)]
                if hi[2] - lo[2] < .02 and abs(lo[2] - z) < .03:
                    self.mark(self.floor, lo, hi, 0)
                elif hi[2] > z + .06 and lo[2] < z + 2.3:
                    self.mark(self.full, lo, hi, .1)
        for a in keep:
            self.mark(self.full, a[:2], a[2:], 0)

    def mark(self, grid, lo, hi, pad):
        for j in range(max(0, int((lo[1] - pad - self.y0) / CELL)), min(self.ny, math.ceil((hi[1] + pad - self.y0) / CELL))):
            for i in range(max(0, int((lo[0] - pad - self.x0) / CELL)), min(self.nx, math.ceil((hi[0] + pad - self.x0) / CELL))):
                grid[j][i] = 1

    def free(self, x, y, w, d, gap):
        i0, i1 = int((x - self.x0) / CELL), math.ceil((x + w - self.x0) / CELL)
        j0, j1 = int((y - self.y0) / CELL), math.ceil((y + d - self.y0) / CELL)
        if i0 < 0 or j0 < 0 or i1 > self.nx or j1 > self.ny or not all(all(self.floor[j][i0:i1]) for j in range(j0, j1)):
            return False
        g = math.ceil(gap / CELL)
        return not any(any(self.full[j][max(0, i0 - g):min(self.nx, i1 + g)]) for j in range(max(0, j0 - g), min(self.ny, j1 + g)))

    def take(self, r, w, d, gap=.85, tries=60):
        for _ in range(tries):
            x, y = self.x0 + r.uniform(0, max(0, self.nx * CELL - w)), self.y0 + r.uniform(0, max(0, self.ny * CELL - d))
            if self.free(x, y, w, d, gap):
                self.mark(self.full, (x, y), (x + w, y + d), 0)
                return x, y
        return None


def skylight(b, x, y, w, d, z):
    m = y + d / 2
    b.box(T, x, y, z, x + w, y + .14, z + .4, "concrete", .85)
    b.box(T, x, y + d - .14, z, x + w, y + d, z + .4, "concrete", .85)
    b.box(T, x, y + .14, z, x + .14, y + d - .14, z + .4, "concrete", .85)
    b.box(T, x + w - .14, y + .14, z, x + w, y + d - .14, z + .4, "concrete", .85)
    b.box(T, x + .14, y + .14, z, x + w - .14, y + d - .14, z + .08, "dark", .4)
    b.glazing(T, G, (x, y, z + .4), (x + w, y, z + .4), (x + w, m, z + 1.15), (x, m, z + 1.15), max(3, round(w / .6)), 2, .12)
    b.glazing(T, G, (x, y + d, z + .4), (x + w, y + d, z + .4), (x + w, m, z + 1.15), (x, m, z + 1.15), max(3, round(w / .6)), 2, .12)


def chimney(b, r, x, y, z):
    h = r.uniform(1.8, 4.2)
    b.box(T, x, y, z, x + 1.7, y + .95, z + h, "brick", r.uniform(.8, 1.0))
    b.box(T, x - .1, y - .1, z + h, x + 1.8, y + 1.05, z + h + .16, "concrete", .9)
    for i in range(3):
        t = r.uniform(.45, .9)
        b.k.lathe(T, (x + .32 + i * .53, y + .47, z + h + .16), [(.18, 0), (.15, t), (.2, t + .03), (.2, t + .12), (.1, t + .12)], "rust", 9, cap=(False, False))


def stack(b, r, x, y, z):
    h = r.uniform(4.0, 7.0)
    cx, cy = x + .7, y + .7
    b.box(T, x, y, z, x + 1.4, y + 1.4, z + .35, "concrete", .8)
    b.k.lathe(T, (cx, cy, z + .35), [(.42, 0), (.42, .25), (.3, .5), (.28, h), (.36, h + .04), (.36, h + .3), (.22, h + .3)], "rust", 12, tint=r.uniform(.85, 1.1), cap=(False, False))
    b.k.lathe(T, (cx, cy, z + h + .9), [(.5, 0), (.08, .32)], "rust", 10, cap=(False, True))
    for a in (.6, 2.7, 4.8):
        b.k.tube(T, (cx + .28 * math.cos(a), cy + .28 * math.sin(a), z + h * .8), (cx + .66 * math.cos(a), cy + .66 * math.sin(a), z + .35), .012, "dark", 3)


def fan(b, r, x, y, z):
    b.box(T, x, y, z + .18, x + 1.6, y + 1.6, z + 1.05, "steel", r.uniform(.8, 1.1))
    for a in (.1, 1.3):
        b.box(T, x + a, y, z, x + a + .2, y + 1.6, z + .18, "dark", .8)
    for i in range(6):
        b.box(T, x + .15, y - .03, z + .3 + i * .11, x + 1.45, y, z + .35 + i * .11, "dark", .7)
    b.k.lathe(T, (x + .8, y + .8, z + 1.05), [(.66, 0), (.62, .3), (.54, .3), (.54, .06), (0, .05)], "dark", 14, tint=.8, cap=(False, False))
    for i in range(5):
        a = math.tau * i / 5 + r.random()
        b.k.bar(T, (x + .8, y + .8, z + 1.24), (x + .8 + .5 * math.cos(a), y + .8 + .5 * math.sin(a), z + 1.2), .17, .02, "steel", .9)


def manifold(b, r, x, y, w, d, z):
    along = w > d
    n = 3
    for i in range(n):
        o, h, rr = .15 + i * .3, z + .45 + .16 * (i % 2), (.11, .07, .09)[i]
        at = (lambda t, q=o: (x + t, y + q)) if along else (lambda t, q=o: (x + q, y + t))
        size = max(w, d)
        t0, t1 = .1 + .22 * i, size - .1 - .22 * (n - 1 - i)
        mat = ("rust", "teal", "steel")[(i + r.randrange(3)) % 3]
        for a, c in (((*at(t0), z), (*at(t0), h)), ((*at(t0), h), (*at(t1), h)), ((*at(t1), h), (*at(t1), z))):
            b.k.tube(T, a, c, rr, mat, 8, 1.0)
        for t in (t0, t1):
            b.k.lathe(T, (*at(t), z), [(rr + .08, 0), (rr + .08, .06), (rr, .08)], "dark", 8, cap=(False, False))
        if i == 1:
            m = at(size * r.uniform(.35, .65))
            b.k.lathe(T, (*m, h), [(.05, 0), (.05, .22), (.2, .23), (.2, .27), (0, .28)], "yellow", 10, tint=.9, cap=(False, False))
    size = max(w, d)
    for j in range(int(size / 1.6)):
        t = 1.0 + j * 1.6
        if t < size - .8:
            if along:
                b.box(T, x + t - .05, y, z, x + t + .05, y + d, z + .32, "dark", .8)
            else:
                b.box(T, x, y + t - .05, z, x + w, y + t + .05, z + .32, "dark", .8)


def drum(b, r, x, y, z):
    b.k.lathe(T, (x + .15, y + .65, z + .85), [(.35, 0), (.58, .12), (.58, 2.1), (.35, 2.22)], r.choice(("teal", "rust", "steel")), 14, rot=(0, math.pi / 2, 0), tint=r.uniform(.8, 1.05))
    for a in (.55, 1.75):
        b.box(T, x + a, y + .15, z, x + a + .16, y + 1.15, z + .5, "concrete", .8)
    b.k.tube(T, (x + 1.3, y + .65, z + 1.4), (x + 1.3, y + .65, z + 2.1), .07, "rust", 8)
    b.k.tube(T, (x + 1.3, y + .65, z + 2.05), (x + 1.3, y + 1.25, z + 2.05), .07, "rust", 8)
    b.k.tube(T, (x + 1.3, y + 1.22, z + 2.05), (x + 1.3, y + 1.22, z), .07, "rust", 8)


def mast(b, r, x, y, z):
    h = r.uniform(3.5, 6.5)
    b.box(T, x + .1, y + .1, z, x + .7, y + .7, z + .2, "concrete", .8)
    b.k.tube(T, (x + .4, y + .4, z + .2), (x + .4, y + .4, z + h), .035, "steel", 6, 1.0)
    for i in range(4):
        s = .3 + .12 * i
        q = z + h - .25 - i * .3
        b.k.bar(T, (x + .4 - s, y + .4, q), (x + .4 + s, y + .4, q), .025, .025, "steel", 1.0)


def hatch(b, r, x, y, z):
    b.box(T, x, y, z, x + 1.1, y + 1.1, z + .45, "steel", .8)
    b.k.box(T, (x + .55, y + .62, z + .55), (1.2, 1.2, .07), "rust", rot=(r.uniform(.08, .2), 0, 0), tint=.95)


def bed(b, r, x, y, w, d, z):
    b.box(T, x, y, z, x + w, y + .18, z + .42, "brick", .85)
    b.box(T, x, y + d - .18, z, x + w, y + d, z + .42, "brick", .85)
    b.box(T, x, y + .18, z, x + .18, y + d - .18, z + .42, "brick", .85)
    b.box(T, x + w - .18, y + .18, z, x + w, y + d - .18, z + .42, "brick", .85)
    b.box(T, x + .18, y + .18, z, x + w - .18, y + d - .18, z + .33, "dirt", .8)
    b.weeds(L, x + .3, y + .3, x + w - .3, y + d - .3, z + .33, int(w * d * 6))


def patches(b, r, deck, z, n):
    for i in range(n):
        w, d = r.uniform(1.0, 3.2), r.uniform(.8, 2.4)
        x, y = deck.x0 + r.uniform(0, deck.nx * CELL - w), deck.y0 + r.uniform(0, deck.ny * CELL - d)
        if deck.free(x, y, w, d, 0):
            q = z + .008 + .003 * (i % 4)
            pts = [(x, y, q), (x + w, y + r.uniform(-.1, .1), q), (x + w, y + d, q), (x + r.uniform(-.1, .1), y + d, q)]
            b.k.face(T, pts, [(p[0] / 2, p[1] / 2) for p in pts], r.choice(("dark", "dark", "cement", "moss")), r.uniform(.55, .9))


def flush(at, size, low, high, gap=1.1):
    if at - low < gap:
        return low
    return high - size if high - at - size < gap else at


def furnish(b, rect, z, seed, keep=(), rich=1.0):
    r = random.Random(seed)
    deck = Deck(b.k, rect, z, keep)
    area = sum(sum(row) for row in deck.floor) * CELL * CELL
    n = area / 100 * rich
    patches(b, r, deck, z, int(4 * n) + 2)

    def put(times, w, d, make, turn=False):
        for _ in range(max(1, round(times * n)) if times * n > .4 else 0):
            q, e = (d, w) if turn and r.random() < .5 else (w, d)
            spot = deck.take(r, q, e)
            if spot:
                make(spot[0], spot[1], q, e)

    put(.35, 4.2, 2.4, lambda x, y, w, d: skylight(b, x, y, w, d, z))
    put(.9, 5.6, .8, lambda x, y, w, d: manifold(b, r, x, y, w, d, z), True)
    put(.45, 1.7, .95, lambda x, y, w, d: chimney(b, r, x, y, z))
    put(.45, 1.4, 1.4, lambda x, y, w, d: stack(b, r, x, y, z))
    put(.6, 1.6, 1.6, lambda x, y, w, d: fan(b, r, flush(x, w, rect[0], rect[2]), flush(y, d, rect[1], rect[3]), z))
    put(.35, 2.5, 1.35, lambda x, y, w, d: drum(b, r, x, y, z))
    put(.3, 2.8, 1.3, lambda x, y, w, d: bed(b, r, x, y, w, d, z), True)
    put(.35, 1.1, 1.1, lambda x, y, w, d: hatch(b, r, x, y, z))
    put(.35, .8, .8, lambda x, y, w, d: mast(b, r, x, y, z))
    put(.7, 1.1, 1.1, lambda x, y, w, d: b.vent(T, x + .55, y + .55, z, r.uniform(.7, 1.1)))


def pipe_bridge(b, pts, radius=.16, mat="rust"):
    for o, m, q in ((0, mat, radius), (.42, "steel", radius * .7)):
        line = [(p[0] + o, p[1] + o, p[2]) for p in pts]
        b.k.path(T, line, q, m, 9, 1.0)
        for p in line[1:-1]:
            b.k.lathe(T, (p[0], p[1], p[2] - q * 1.25), [(q * 1.25, 0), (q * 1.25, q * 2.5)], "dark", 9)
