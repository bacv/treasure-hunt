import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont
from scipy import ndimage as nd

OUT = Path(sys.argv[1])
FONT = sys.argv[2]
N = 512
rng = np.random.default_rng(7)


def noise(beta, lo=1, hi=N, size=N, stretch=(1, 1)):
    f = np.fft.fft2(rng.standard_normal((size, size)))
    ky = np.fft.fftfreq(size)[:, None] * size * stretch[0]
    kx = np.fft.fftfreq(size)[None, :] * size * stretch[1]
    k = np.hypot(kx, ky)
    k[0, 0] = 1
    f *= np.where((k >= lo) & (k <= hi), k ** (-beta / 2), 0)
    f[0, 0] = 0
    n = np.fft.ifft2(f).real
    return n / n.std()


def ramp(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def rgb(*c):
    return np.array(c, float) / 255


def mix(a, b, t):
    return a + (b - a) * t[..., None]


def flat(c):
    return np.broadcast_to(rgb(*c), (N, N, 3)).copy()


def shade(img, height, k=0.12):
    gy = np.roll(height, 1, 0) - np.roll(height, -1, 0)
    gx = np.roll(height, 1, 1) - np.roll(height, -1, 1)
    return img * np.clip(1 + k * (gx + gy), 0.35, 1.8)[..., None]


def save(name, img, alpha=None, rough=None):
    a = np.clip(img, 0, 1) ** 0.80
    extra = alpha if alpha is not None else rough
    if extra is not None:
        a = np.dstack([a, np.clip(extra, 0, 1)])
    Image.fromarray((a * 255 + 0.5).astype(np.uint8)).save(OUT / f"{name}.png")


def cracks(cells, width):
    pts = rng.random((cells, 2)) * N
    pts = np.concatenate([pts + [dy * N, dx * N] for dy in (-1, 0, 1) for dx in (-1, 0, 1)])
    from scipy.spatial import cKDTree
    yy, xx = np.mgrid[0:N, 0:N].astype(float)
    yy += 7 * noise(2.4, 2)
    xx += 7 * noise(2.4, 2)
    d, _ = cKDTree(pts).query(np.dstack([yy, xx]), k=2)
    return 1 - ramp(d[..., 1] - d[..., 0], 0, width)


def concrete(base, dark, crack=14, spots=0.5):
    big, mid, fine = noise(2.6), noise(1.6, 4), noise(0.4, 40)
    img = mix(flat(base), flat(dark), ramp(big, -0.6, 1.6))
    img = mix(img, flat([c * 1.18 for c in base]), ramp(mid, 0.6, 2.2) * 0.6)
    img *= (1 + 0.07 * fine + 0.06 * mid)[..., None]
    c = cracks(crack, 1.6) * ramp(noise(2.2), 0.0, 0.8)
    img = mix(img, flat([20, 18, 15]), c * 0.75)
    pits = ramp(noise(0.8, 30, 140), 2.0, 2.8) * spots
    return shade(mix(img, flat([30, 27, 22]), pits), mid * 0.5 + fine * 0.35 - c * 2)


def peel(top, under, amount, edge=0.16):
    h = noise(2.1, 2) + 0.25 * noise(1.0, 20)
    m = ramp(h, amount, amount + edge)
    rim = np.clip(np.roll(m, 2, 0) + np.roll(m, 2, 1) - 2 * m, 0, 1)
    lit = np.clip(np.roll(m, -2, 0) + np.roll(m, -2, 1) - 2 * m, 0, 1)
    img = mix(top, under, m)
    return img * (1 - 0.55 * rim)[..., None] + 0.10 * lit[..., None], m


def bricks(rows=16, cols=8, base=(118, 62, 44)):
    yy, xx = np.mgrid[0:N, 0:N].astype(float)
    yy += 1.2 * noise(1.8, 3)
    xx += 1.2 * noise(1.8, 3)
    bh, bw = N / rows, N / cols
    r = np.floor(yy / bh).astype(int) % rows
    sx = xx + (r % 2) * bw / 2
    c = np.floor(sx / bw).astype(int) % cols
    dy = np.minimum(yy % bh, bh - yy % bh)
    dx = np.minimum(sx % bw, bw - sx % bw)
    mortar = 1 - ramp(np.minimum(dx, dy), 1.2, 3.0)
    tint = rng.random((rows, cols))[r, c]
    hue = rng.random((rows, cols))[r, c]
    img = mix(flat(base), flat([70, 38, 32]), tint * 0.8)
    img = mix(img, flat([150, 92, 62]), ramp(hue, 0.7, 1) * 0.7)
    img *= (1 + 0.10 * noise(1.2, 8) + 0.05 * noise(0.2, 60))[..., None]
    soot = ramp(noise(2.6), 0, 2)
    img = mix(img, flat([92, 84, 74]) * (1 + 0.08 * noise(0.4, 40))[..., None], mortar)
    return shade(mix(img, flat([28, 24, 20]), soot * 0.55), -mortar * 1.6 + 0.3 * noise(1.0, 20))


def rusty(paint, amount, dark=(58, 28, 15)):
    r = mix(flat([112, 56, 26]), flat(dark), ramp(noise(1.7, 2), -1, 1.4))
    r = mix(r, flat([150, 84, 40]), ramp(noise(1.0, 12), 0.8, 2.4) * 0.8)
    r *= (1 + 0.12 * noise(0.5, 40))[..., None]
    if paint is None:
        return shade(r, noise(1.0, 16) * 0.8)
    top = flat(paint) * (1 + 0.10 * noise(2.4) + 0.05 * noise(0.8, 20))[..., None]
    img, m = peel(top, r, amount, 0.12)
    chips = ramp(noise(0.9, 16, 120), 1.5, 1.9)
    img = mix(img, r, chips)
    streak = ramp(noise(1.9, 2, stretch=(0.12, 1)), 0.7, 2.4)
    img = mix(img, flat([72, 38, 20]), streak * 0.5)
    return shade(img, noise(1.0, 16) * 0.35 - m * 0.4)


def planks(count, base, dark, along=True, gap=3):
    w = N / count
    yy, xx = np.mgrid[0:N, 0:N].astype(float)
    i = np.floor(yy / w).astype(int) % count
    tone = rng.random(count)[i]
    grain = noise(1.5, 3, stretch=(1, 14))
    fine = noise(0.8, 20, stretch=(1, 20))
    img = mix(flat(base), flat(dark), np.clip(tone * 0.7 + 0.22 * grain, 0, 1))
    img *= (1 + 0.10 * grain + 0.07 * fine)[..., None]
    edge = np.minimum(yy % w, w - yy % w)
    g = 1 - ramp(edge, 0.5, gap)
    img = mix(img, flat([14, 10, 7]), g * 0.92)
    img = mix(img, flat([38, 32, 24]), ramp(noise(2.4), 0.5, 2.2) * 0.6)
    img = shade(img, grain * 0.3 - g * 2)
    return img if along else img.transpose(1, 0, 2)


def solid():
    floor = concrete((118, 104, 86), (66, 56, 45), 10)
    dust = ramp(noise(2.4, 2), 0.2, 1.8)
    floor = mix(floor, flat([128, 88, 58]) * (1 + 0.08 * noise(0.6, 20))[..., None], dust * 0.55)
    grit = ramp(noise(0.5, 50, 220), 2.1, 2.7)
    save("floor", mix(floor, flat([40, 34, 28]), grit * 0.7))
    save("concrete", concrete((128, 124, 114), (78, 74, 66), 8))
    save("cement", concrete((150, 146, 134), (96, 96, 84), 16))

    b = bricks()
    save("brick", b)
    pl = concrete((156, 146, 122), (104, 96, 76), 12)
    pl = mix(pl, flat([120, 100, 62]), ramp(noise(2.4), 0.6, 2) * 0.5)
    img, _ = peel(pl, b * 0.85, 1.0, 0.1)
    save("plaster", img)

    green = concrete((92, 120, 92), (52, 74, 56), 9)
    under = concrete((140, 130, 106), (84, 72, 52), 9)
    img, _ = peel(green, under, 0.45)
    img = mix(img, flat([26, 30, 20]), ramp(noise(2.2, 2), 0.7, 2.0) * 0.8)
    save("ceiling", mix(img, flat([116, 62, 26]), ramp(noise(2.0, 3), 1.4, 2.2) * 0.7))

    save("rust", rusty(None, 0))
    save("teal", rusty((38, 104, 92), 1.0))
    save("yellow", rusty((186, 146, 28), 1.1))
    save("blue", rusty((36, 70, 108), 1.1))
    save("steel", rusty((92, 92, 86), 1.2))
    save("dark", rusty((40, 40, 38), 1.2))

    x = np.arange(N) / N * 2 * np.pi * 16
    wave = np.broadcast_to(np.sin(x), (N, N))
    c = rusty((122, 52, 34), 1.0) * (0.72 + 0.34 * wave)[..., None]
    save("corrugated", c)

    save("wood", planks(6, (128, 96, 62), (62, 42, 26)))
    save("crate", planks(4, (150, 112, 70), (84, 56, 32)))
    save("board", planks(8, (104, 88, 68), (54, 42, 30)))
    bark = planks(1, (72, 60, 46), (40, 32, 24), gap=0.6)
    ridge = noise(1.3, 4, stretch=(0.18, 1))
    save("bark", shade(mix(bark.transpose(1, 0, 2), flat([22, 18, 13]), ramp(ridge, 0.3, 1.4)), ridge, 0.3))

    g = mix(flat([84, 100, 42]), flat([112, 98, 58]), ramp(noise(2.0), 0, 1.6))
    g = mix(g, flat([92, 108, 40]), ramp(noise(0.9, 16), 0.6, 2) * 0.6)
    save("ground", shade(g * (1 + 0.16 * noise(0.4, 40))[..., None], noise(0.8, 20), 0.2))
    d, gravel = nd.distance_transform_edt(cracks(2600, 1.5) < 0.6), None
    st = noise(0.6, 24, 90)
    gravel = mix(flat([176, 168, 154]), flat([104, 96, 88]), ramp(st, -1, 1))
    save("gravel", shade(gravel * (0.5 + 0.5 * ramp(d, 0, 3))[..., None], np.minimum(d, 5) * 0.6, 0.2))
    save("dirt", concrete((96, 74, 50), (54, 40, 27), 6))
    m = mix(flat([58, 82, 26]), flat([30, 48, 16]), ramp(noise(1.4, 4), -1, 1.3))
    save("moss", shade(m, noise(0.6, 24), 0.25))


def leaf(d, x, y, ang, ln, wd, col, vein=None):
    c, s = np.cos(ang), np.sin(ang)
    prof = [(0, 0), (0.25, 0.8), (0.5, 1), (0.8, 0.55), (1, 0), (0.8, -0.55), (0.5, -1), (0.25, -0.8)]
    pts = [(x + c * t * ln - s * w * wd, y + s * t * ln + c * w * wd) for t, w in prof]
    d.polygon(pts, fill=col)
    d.line([(x, y), (x + c * ln, y + s * ln)], fill=vein or tuple(int(v * 0.7) for v in col[:3]) + (255,), width=2)


def green_tone(lo, hi, warm=0.15):
    t = rng.random()
    c = np.array(lo) * (1 - t) + np.array(hi) * t
    if rng.random() < warm:
        c = c * 0.6 + np.array([150, 120, 40]) * 0.4
    return tuple(int(v) for v in c) + (255,)


def bleed(im):
    a = np.asarray(im).astype(float)
    m = a[..., 3] > 100
    idx = nd.distance_transform_edt(~m, return_distances=False, return_indices=True)
    out = a[tuple(idx)]
    out[..., 3] = a[..., 3]
    return Image.fromarray(out.astype(np.uint8))


def cutout(name, draw, size=(512, 512)):
    im = Image.new("RGBA", (size[0] * 2, size[1] * 2), (0, 0, 0, 0))
    draw(ImageDraw.Draw(im), size[0] * 2, size[1] * 2)
    bleed(im.resize(size, Image.LANCZOS)).save(OUT / f"{name}.png")


def foliage():
    def canopy(d, w, h):
        for _ in range(26):
            a = rng.random() * 6.28
            r = w * 0.45 * rng.random() ** 0.6
            d.line([(w / 2, h / 2), (w / 2 + r * np.cos(a), h / 2 + r * np.sin(a))], fill=(58, 46, 32, 255), width=5)
        for _ in range(420):
            a, r = rng.random() * 6.28, w * 0.40 * np.sqrt(rng.random())
            leaf(d, w / 2 + r * np.cos(a), h / 2 + r * np.sin(a), rng.random() * 6.28, 70 + 34 * rng.random(), 17 + 8 * rng.random(), green_tone((62, 92, 28), (142, 170, 62)))

    def ivy(d, w, h):
        for _ in range(9):
            x, y = w * rng.random(), 0
            pts = [(x, y)]
            while y < h * (0.45 + 0.55 * rng.random()):
                x += rng.normal() * 22
                y += 34
                pts.append((x, y))
            d.line(pts, fill=(64, 48, 32, 255), width=6)
            for px, py in pts:
                for _ in range(3):
                    leaf(d, px, py, rng.random() * 6.28, 52 + 34 * rng.random(), 24 + 9 * rng.random(), green_tone((62, 98, 28), (146, 178, 60)))

    def grass(d, w, h):
        for _ in range(120):
            x = w * (0.12 + 0.76 * rng.random())
            ln, lean = h * (0.35 + 0.6 * rng.random()), rng.normal() * w * 0.13
            c = green_tone((84, 112, 36), (164, 178, 78), 0.25)
            d.polygon([(x - 6, h), (x + 6, h), (x + lean * 0.4 + 4, h - ln * 0.6), (x + lean, h - ln), (x + lean * 0.4 - 4, h - ln * 0.6)], fill=c)

    def fern(d, w, h):
        for k in range(9):
            a = -np.pi / 2 + (k - 4) * 0.30 + rng.normal() * 0.05
            x, y, ln = w / 2, h * 0.98, w * 0.05
            for i in range(17):
                nx, ny = x + ln * np.cos(a), y + ln * np.sin(a)
                d.line([(x, y), (nx, ny)], fill=(60, 74, 28, 255), width=5)
                s = np.sin((i + 1.5) / 18.5 * np.pi) * w * 0.115
                for q in (-1, 1):
                    leaf(d, nx, ny, a + q * 1.15, s, 11, green_tone((40, 78, 22), (104, 146, 46), 0.05))
                a += 0.055 * np.sign(k - 4 + 0.01)
                x, y = nx, ny

    def stalactite(d, w, h):
        for _ in range(90):
            x, ln = w * rng.random(), h * rng.random() ** 2.2
            g = 130 + int(60 * rng.random())
            d.polygon([(x - 5, 0), (x + 5, 0), (x + rng.normal() * 3, ln)], fill=(g, g - 8, g - 44, 255))

    def debris(d, w, h):
        for _ in range(170):
            a, r = rng.random() * 6.28, w * 0.46 * np.sqrt(rng.random())
            x, y = w / 2 + r * np.cos(a), h / 2 + r * np.sin(a)
            if rng.random() < 0.65:
                leaf(d, x, y, rng.random() * 6.28, 36 + 26 * rng.random(), 11, green_tone((84, 58, 30), (146, 104, 54), 0))
            else:
                s = 8 + 26 * rng.random()
                g = 70 + int(80 * rng.random())
                d.polygon([(x + s * np.cos(q + rng.random()), y + s * np.sin(q + rng.random())) for q in (0, 1.6, 3.1, 4.7)], fill=(g, int(g * 0.94), int(g * 0.84), 255))

    cutout("leaves", canopy)
    cutout("ivy", ivy)
    cutout("grass", grass)
    cutout("fern", fern)
    cutout("drips", stalactite)
    cutout("litter", debris)


def panes():
    size = 512
    out = np.zeros((size, size, 4))
    cell = size // 4
    for i in range(16):
        y, x = divmod(i, 4)
        t = rng.random()
        grime = ramp(noise(2.0, 2, size=cell) + 0.6 * noise(1.0, 8, size=cell), -1.2 + t, 1.8 + t)
        v = np.abs(np.linspace(-1, 1, cell))
        border = np.maximum(ramp(v, 0.7, 1)[None, :], ramp(v, 0.7, 1)[:, None])
        base = (0.05, 0.12, 0.3, 0.62)[(i * 7) % 4]
        dirt = np.clip(base + 0.38 * grime + 0.35 * border, 0, 0.95)
        col = np.array([196, 206, 190] if i < 10 else [150, 196, 160]) / 255
        streak = ramp(noise(1.6, 2, size=cell, stretch=(0.15, 1)), 0.4, 2)
        c = col * (1 - 0.35 * grime - 0.25 * streak)[..., None]
        out[y * cell:(y + 1) * cell, x * cell:(x + 1) * cell] = np.dstack([c, dirt])
    save("panes", out[..., :3], alpha=out[..., 3])


def spray(d, text, xy, size, fill, line, width):
    f = ImageFont.truetype(FONT, size)
    d.text(xy, text, font=f, fill=line, stroke_width=width, stroke_fill=line)
    d.text(xy, text, font=f, fill=fill, stroke_width=max(1, width // 3), stroke_fill=fill)


def graffiti():
    specs = [
        ("HOLE", (214, 74, 140, 255), (244, 238, 240, 255), 300),
        ("KILN 9", (92, 190, 196, 255), (24, 30, 46, 255), 230),
        ("LOOK UP", (232, 226, 214, 255), (24, 22, 22, 0), 190),
        ("R4K", (226, 172, 44, 255), (120, 28, 28, 255), 320),
    ]
    sheet = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    for i, (text, fill, line, size) in enumerate(specs):
        im = Image.new("RGBA", (1024, 512), (0, 0, 0, 0))
        spray(ImageDraw.Draw(im), text, (50, 60), size, fill, line, 22)
        im = im.rotate(rng.uniform(-5, 5), resample=Image.BICUBIC)
        a = np.asarray(im).astype(float)
        ny, nx = 9 * noise(2.6, 1)[:, :], 9 * noise(2.6, 1)
        yy, xx = np.mgrid[0:512, 0:1024].astype(float)
        nx, ny = np.tile(nx, 2), np.tile(ny, 2)
        a = np.dstack([nd.map_coordinates(a[..., k], [yy + ny, xx + nx], order=1) for k in range(4)])
        wear = np.tile(ramp(noise(1.2, 6) + 0.5 * noise(2.2), -2.0, -0.9), 2)
        a[..., 3] *= wear * 0.92
        drip = np.zeros((512, 1024))
        for x in rng.integers(90, 900, 16):
            col = np.nonzero(a[:, x, 3] > 150)[0]
            if len(col):
                drip[col[-1]:col[-1] + rng.integers(20, 90), x - 2:x + 2] = 1
        for k in range(3):
            a[..., k] = np.where((drip > 0) & (a[..., 3] < 100), fill[k], a[..., k])
        a[..., 3] = np.maximum(a[..., 3], drip * 200)
        tile = bleed(Image.fromarray(a.astype(np.uint8))).resize((512, 256), Image.LANCZOS)
        sheet.paste(tile, ((i % 2) * 512, (i // 2) * 256))
    lines = ["Nine lamps burned,", "the tenth went cold.", "Count the bellies", "of the green giants,", "look where the", "water looks back."]
    note = concrete((206, 194, 160), (150, 132, 96), 3, 0)[:, :]
    n = Image.fromarray((np.clip(note, 0, 1) * 255).astype(np.uint8)).convert("RGBA").filter(ImageFilter.GaussianBlur(1))
    d = ImageDraw.Draw(n)
    f = ImageFont.truetype(FONT, 42)
    for k, t in enumerate(lines):
        d.text((36, 60 + k * 66), t, font=f, fill=(48, 36, 30, 255))
    sheet.paste(n, (0, 512))
    sheet.save(OUT / "decals.png")


solid()
foliage()
panes()
graffiti()
bn = noise(0.0, 1, size=64)
for _ in range(12):
    bn = bn - nd.gaussian_filter(bn, 1.6, mode="wrap")
    bn = bn.ravel().argsort().argsort().reshape(64, 64) / 4095 * 2 - 1
Image.fromarray(((bn * 0.5 + 0.5) * 255).astype(np.uint8)).save(OUT / "bluenoise.png")


def tiled(rows, cols, colours, grout=(70, 64, 54), wear=1.6, gap=2.4):
    yy, xx = np.mgrid[0:N, 0:N].astype(float)
    bh, bw = N / rows, N / cols
    r, c = np.floor(yy / bh).astype(int) % rows, np.floor(xx / bw).astype(int) % cols
    edge = np.minimum(np.minimum(yy % bh, bh - yy % bh), np.minimum(xx % bw, bw - xx % bw))
    lines = 1 - ramp(edge, 0.8, gap)
    pick = np.array(colours, float)[(r + c) % len(colours)] / 255
    tone = rng.random((rows, cols))[r, c]
    img = pick * (0.86 + 0.2 * tone)[..., None] * (1 + 0.03 * noise(1.2, 8))[..., None]
    gone = (rng.random((rows, cols)) < 0.05)[r, c] * (1 - lines)
    img = mix(img, flat([116, 104, 86]) * (1 + 0.12 * noise(0.8, 12))[..., None], gone)
    img = mix(img, flat(grout), lines)
    grime = ramp(noise(2.3, 1) + 0.3 * noise(1.0, 14), 0.2, wear)
    img = mix(img, flat([64, 54, 38]), grime * 0.6)
    split = cracks(9, 1.4) * ramp(noise(2.0), 0.4, 1.0)
    return shade(mix(img, flat([24, 20, 16]), split * 0.7), -lines - gone * 0.8 - split, 0.10)


def interiors():
    save("tiles", tiled(12, 12, [(206, 208, 196)]))
    save("checker", tiled(4, 4, [(196, 188, 168), (52, 50, 48)], gap=1.8, wear=2.0))
    base = flat([214, 212, 204]) * (1 + 0.06 * noise(2.2) + 0.04 * noise(0.8, 20))[..., None]
    under = mix(flat([120, 84, 60]), flat([74, 48, 34]), ramp(noise(1.2, 8), -1, 1.4))
    img, m = peel(base, under, 1.25, 0.10)
    img = mix(img, under, ramp(noise(0.9, 16, 120), 1.7, 2.1))
    img = mix(img, flat([96, 72, 52]), ramp(noise(1.9, 2, stretch=(0.12, 1)), 1.0, 2.6) * 0.5)
    save("paint", shade(img, noise(1.0, 16) * 0.3 - m * 0.5))
    worn = planks(5, (196, 186, 166), (128, 112, 90))
    save("timber", worn)
    herring = planks(12, (142, 96, 58), (82, 52, 30), gap=1.6)
    cut = (np.mgrid[0:N, 0:N][1] // (N // 4) + np.mgrid[0:N, 0:N][0] // (N // 12)) % 4
    seam = 1 - ramp(np.minimum(np.mgrid[0:N, 0:N][1] % (N // 4), 4).astype(float), 0, 3)
    save("parquet", mix(herring * (0.86 + 0.09 * cut)[..., None], flat([18, 12, 8]), seam * 0.8))
    save("sand", concrete((190, 166, 120), (150, 124, 82), 1, 0.1))
    save("burlap", shade(flat([158, 132, 92]) * (1 + 0.10 * np.sin(np.arange(N) / N * 2 * np.pi * 90)[None, :] + 0.10 * np.sin(np.arange(N) / N * 2 * np.pi * 90)[:, None])[..., None] * (1 + 0.12 * noise(2.2))[..., None], noise(1.4, 6)))


def marks():
    sheet = Image.new("RGBA", (1024, 512), (0, 0, 0, 0))
    ink = (236, 232, 220, 255)
    for i, name in enumerate(("circle", "cross", "arrow", "eye", "star", "wave")):
        im = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        c, w = 256, 34
        if name == "circle":
            d.ellipse((96, 96, 416, 416), outline=ink, width=w)
        elif name == "cross":
            d.line((110, 110, 402, 402), fill=ink, width=w)
            d.line((402, 110, 110, 402), fill=ink, width=w)
        elif name == "arrow":
            d.line((c, 430, c, 100), fill=ink, width=w)
            d.line((c, 90, 140, 220), fill=ink, width=w)
            d.line((c, 90, 372, 220), fill=ink, width=w)
        elif name == "eye":
            d.arc((60, 130, 452, 480), 205, 335, fill=ink, width=w)
            d.arc((60, 32, 452, 382), 25, 155, fill=ink, width=w)
            d.ellipse((206, 206, 306, 306), fill=ink)
        elif name == "star":
            pts = [(c + 190 * np.sin(k * 4 * np.pi / 5), 270 - 190 * np.cos(k * 4 * np.pi / 5)) for k in range(6)]
            d.line(pts, fill=ink, width=w - 6)
        else:
            for off in (-80, 60):
                d.line([(70 + k * 6, c + off + 54 * np.sin(k / 62 * 4 * np.pi)) for k in range(63)], fill=ink, width=w)
        a = np.asarray(im).astype(float)
        yy, xx = np.mgrid[0:512, 0:512].astype(float)
        ny, nx = 7 * noise(2.4, 1), 7 * noise(2.4, 1)
        alpha = nd.map_coordinates(a[..., 3], [yy + ny, xx + nx], order=1) * ramp(noise(0.9, 10), -1.9, -0.7)
        tile = Image.fromarray(np.dstack([np.full((512, 512, 3), 232.0), alpha]).astype(np.uint8)).resize((256, 256), Image.LANCZOS)
        sheet.paste(tile, ((i % 4) * 256, (i // 4) * 256))
    sheet.save(OUT / "marks.png")


interiors()
marks()


def throwup(word, fill, dark, line, back):
    big = Image.new("RGBA", (2048, 1024), (0, 0, 0, 0))
    size = int(1500 / max(3.2, len(word)))
    x, glyphs = 150, []
    for ch in word:
        f = ImageFont.truetype(FONT, int(size * rng.uniform(1.0, 1.3)))
        im = Image.new("L", (900, 1000), 0)
        ImageDraw.Draw(im).text((450, 500), ch, font=f, fill=255, stroke_width=26, stroke_fill=255, anchor="mm")
        im = im.rotate(rng.uniform(-13, 13), resample=Image.BICUBIC)
        box = im.getbbox()
        glyphs.append((im.crop(box), int(x), int(512 - (box[3] - box[1]) / 2 + rng.uniform(-50, 50))))
        x += (box[2] - box[0]) * 0.80
    shift = int((2048 - x) / 2) - 40

    def layer(grow, colour, off=(0, 0)):
        mask = Image.new("L", big.size, 0)
        for g, gx, gy in glyphs:
            mask.paste(255, (gx + shift + off[0], gy + off[1]), g)
        if grow:
            mask = mask.filter(ImageFilter.GaussianBlur(grow / 2)).point(lambda v: 255 if v > 26 else 0)
        big.paste(Image.new("RGBA", big.size, colour), (0, 0), mask)

    layer(70, back)
    layer(26, line, (26, 30))
    for g, gx, gy in glyphs:
        at = (gx + shift, gy)
        ring = Image.new("L", big.size, 0)
        ring.paste(255, at, g)
        fat = ring.filter(ImageFilter.GaussianBlur(9)).point(lambda v: 255 if v > 26 else 0)
        big.paste(Image.new("RGBA", big.size, line), (0, 0), fat)
        shade_y = np.linspace(0, 1, big.size[1])[:, None]
        t = np.clip((shade_y - 0.28) / 0.45, 0, 1)
        grad = np.array(fill[:3]) * (1 - t[..., None]) + np.array(dark[:3]) * t[..., None]
        grad = np.dstack([np.broadcast_to(grad, (big.size[1], big.size[0], 3)), np.full((big.size[1], big.size[0]), 255.0)])
        big.paste(Image.fromarray(grad.astype(np.uint8)), (0, 0), ring)
        shine = Image.new("L", big.size, 0)
        shine.paste(255, (at[0] - 10, at[1] - 14), g)
        inner = ring.filter(ImageFilter.GaussianBlur(14)).point(lambda v: 255 if v > 236 else 0)
        edge = np.asarray(inner).astype(int) - np.asarray(shine.filter(ImageFilter.GaussianBlur(14)).point(lambda v: 255 if v > 244 else 0)).astype(int)
        big.paste(Image.new("RGBA", big.size, (255, 255, 255, 255)), (0, 0), Image.fromarray((np.clip(edge, 0, 255) * 0.75).astype(np.uint8)))
    a = np.asarray(big.resize((1024, 512), Image.LANCZOS)).astype(float)
    ny, nx = np.tile(5 * noise(2.6, 1), 2), np.tile(5 * noise(2.6, 1), 2)
    yy, xx = np.mgrid[0:512, 0:1024].astype(float)
    a = np.dstack([nd.map_coordinates(a[..., k], [yy + ny, xx + nx], order=1) for k in range(4)])
    for px in rng.integers(120, 900, 14):
        col = np.nonzero(a[:, px, 3] > 200)[0]
        if len(col):
            end = min(511, col[-1] + rng.integers(20, 110))
            a[col[-1] - 4:end, px - 2:px + 2] = (*line[:3], 235)
    wear = np.tile(ramp(noise(1.1, 6) + 0.5 * noise(2.2), -2.2, -1.0), 2)
    a[..., 3] *= wear
    return bleed(Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))).resize((1024, 512), Image.LANCZOS)


def faded(im, keep, seed):
    a = np.asarray(im).astype(float)
    grey = a[..., :3].mean(2, keepdims=True)
    a[..., :3] = a[..., :3] * .55 + grey * .25 + 20
    pick = np.random.default_rng(seed)
    grain = nd.zoom(pick.random((16, 32)), (a.shape[0] / 16, a.shape[1] / 32), order=1)
    a[..., 3] *= keep * np.clip((grain - .25) * 4, 0, 1)
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))


def layers(first, second, seed):
    wall = Image.new("RGBA", (1000, 488), (0, 0, 0, 0))
    pick = np.random.default_rng(90 + seed)
    draw = ImageDraw.Draw(wall)
    for _ in range(3):
        x, y, w, h = pick.integers(20, 700), pick.integers(60, 260), pick.integers(160, 320), pick.integers(90, 190)
        shade = int(pick.integers(105, 165))
        draw.rectangle((x, y, x + w, y + h), fill=(shade, shade - 6, shade - 18, 215))
    for spec, size, keep, at in ((first, (620, 300), .8, (int(pick.integers(0, 60)), int(pick.integers(0, 40)))), (second, (560, 270), .9, (int(pick.integers(380, 430)), int(pick.integers(170, 210))))):
        old = throwup(*spec)
        old = old.crop(old.getchannel("A").point(lambda v: 255 if v > 40 else 0).getbbox()).resize(size, Image.LANCZOS)
        wall.alpha_composite(faded(old, keep, seed), at)
    return wall


def scrawl(wall, seed):
    pick = np.random.default_rng(40 + seed)
    words = ["KRO", "VEX", "no gods", "JUNE", "R4K", "oi oi", "TILT", "SAD", "x MIRA x", "13", "RIP K.", "UFO"]
    inks = [(18, 18, 22, 235), (232, 230, 222, 235), (196, 32, 40, 235), (26, 84, 170, 235), (240, 200, 40, 235)]
    for n in range(7):
        im = Image.new("RGBA", (420, 180), (0, 0, 0, 0))
        f = ImageFont.truetype(FONT, int(pick.integers(34, 82)))
        ink = inks[int(pick.integers(len(inks)))]
        ImageDraw.Draw(im).text((210, 80), words[(seed * 5 + n) % len(words)], font=f, fill=ink, anchor="mm")
        shear = float(pick.uniform(.1, .5))
        im = im.transform(im.size, Image.AFFINE, (1, shear, -80 * shear, 0, 1, 0), Image.BICUBIC).rotate(float(pick.uniform(-14, 14)), resample=Image.BICUBIC)
        draw = ImageDraw.Draw(im)
        box = im.getbbox()
        if box:
            draw.line([(box[0], box[3] + 6), ((box[0] + box[2]) // 2, box[3] + 14), (box[2], box[3])], fill=ink, width=5)
        x, y = int(pick.integers(0, 580)), int(pick.integers(10, 300))
        wall.alpha_composite(im.crop((0, 0, min(420, 1000 - x), min(180, 488 - y))), (x, y))


def murals():
    specs = [
        ("HOME", (240, 110, 180, 255), (196, 34, 112, 255), (58, 12, 40, 255), (240, 236, 238, 255)),
        ("EMBER", (252, 196, 70, 255), (222, 70, 24, 255), (52, 18, 12, 255), (170, 214, 226, 255)),
        ("NOVA", (130, 226, 232, 255), (22, 108, 168, 255), (12, 24, 52, 255), (238, 238, 226, 255)),
        ("ASH9", (214, 214, 210, 255), (112, 116, 122, 255), (20, 20, 24, 255), (216, 70, 52, 255)),
        ("SODA", (166, 232, 122, 255), (30, 130, 70, 255), (12, 40, 26, 255), (246, 224, 120, 255)),
        ("GLOW", (206, 150, 246, 255), (96, 42, 168, 255), (28, 12, 54, 255), (250, 214, 130, 255)),
    ]
    sheet = Image.new("RGBA", (2048, 1536), (0, 0, 0, 0))
    for i, spec in enumerate(specs):
        art = throwup(*spec)
        art = art.crop(art.getchannel("A").point(lambda v: 255 if v > 40 else 0).getbbox()).resize((1000, 488), Image.LANCZOS)
        wall = layers(specs[(i + 2) % 6], specs[(i + 4) % 6], i)
        wall.alpha_composite(art.resize((800, 390), Image.LANCZOS), (100, 70))
        scrawl(wall, i)
        sheet.paste(wall, ((i % 2) * 1024 + 12, (i // 2) * 512 + 12))
    sheet.save(OUT / "murals.png")


murals()

streaks = noise(1.6, 1, 60, stretch=(1, 6))
streaks = (streaks - streaks.min()) / (streaks.max() - streaks.min())
Image.fromarray((np.dstack([0.72 + 0.28 * streaks] * 3) * 255).astype(np.uint8)).resize((256, 256), Image.LANCZOS).save(OUT / "glass.png")
