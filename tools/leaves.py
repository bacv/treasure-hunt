import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as nd

OUT = Path(sys.argv[1])
rng = np.random.default_rng(41)


def noise(size, beta, lo, hi, tall=1.0):
    f = np.fft.fft2(rng.standard_normal((size, size)))
    ky = np.fft.fftfreq(size)[:, None] * size * tall
    kx = np.fft.fftfreq(size)[None, :] * size
    k = np.hypot(kx, ky)
    k[0, 0] = 1
    f *= np.where((k >= lo) & (k <= hi), k ** (-beta / 2), 0)
    f[0, 0] = 0
    n = np.fft.ifft2(f).real
    return n / n.std()


def ramp(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def tone(dark):
    t = rng.random()
    c = np.array([44, 66, 22]) * (1 - t) + np.array([112, 140, 54]) * t
    q = rng.random()
    if q < .10:
        c = c * .45 + np.array([150, 122, 44]) * .55
    elif q < .15:
        c = c * .35 + np.array([104, 66, 34]) * .65
    return c * dark


def leaf(d, x, y, a, ln, wd, dark):
    c, s = np.cos(a), np.sin(a)
    col = tone(dark)
    bend = rng.normal() * .12

    def at(t, w):
        side = w * wd + bend * ln * t * t
        return x + c * t * ln - s * side, y + s * t * ln + c * side

    up = [(0, 0), (.18, .55), (.42, 1), (.70, .66), (1, 0)]
    for sign, light in ((1, 1.12), (-1, .86)):
        pts = [at(t, w * sign) for t, w in up]
        d.polygon(pts + [at(.5, 0)], fill=tuple(int(min(v * light, 255)) for v in col) + (255,))
    d.line([at(0, 0), at(.5, 0), at(.95, 0)], fill=tuple(int(v * .62) for v in col) + (255,), width=3)
    if rng.random() < .3:
        q, z = at(rng.uniform(.3, .7), rng.uniform(-.5, .5)), wd * rng.uniform(.10, .24)
        d.ellipse([q[0] - z, q[1] - z, q[0] + z, q[1] + z], fill=(70, 50, 26, 255) if rng.random() < .7 else (0, 0, 0, 0))


def twig(d, x, y, a, ln, wide, size, dark, droop, out):
    step, n = 26, max(2, int(ln / 26))
    for i in range(n):
        t = i / n
        a += droop * np.cos(a) * .05 + rng.normal() * .07
        nx, ny = x + step * np.cos(a), y + step * np.sin(a)
        d.line([(x, y), (nx, ny)], fill=tuple(int(v * dark) for v in (74, 58, 40)) + (255,), width=max(3, int(wide * (1 - t))))
        x, y = nx, ny
        if i:
            for q in (-1, 1):
                if rng.random() < .82:
                    out.append((x, y, a + q * rng.uniform(.5, 1.25), size * rng.uniform(.7, 1.2) * (1 - .3 * t), dark))
    out.append((x, y, a, size, dark))
    return x, y


def spray(d, w, h):
    for dark, spread in ((.50, 1.0), (.74, .92), (1.0, .84)):
        leaves, x, y, a = [], w / 2, h * .995, -np.pi / 2
        for i in range(40):
            t = i / 40
            a += rng.normal() * .035 - (a + np.pi / 2) * .12
            nx, ny = x + h * .0225 * np.cos(a), y + h * .0225 * np.sin(a)
            d.line([(x, y), (nx, ny)], fill=tuple(int(v * dark) for v in (74, 58, 40)) + (255,), width=int(16 * (1 - t) + 4))
            x, y = nx, ny
            if i > 2 and i % 3 == 0:
                for q in (-1, 1):
                    ln = w * .46 * spread * np.sin(min(1, (t + .10) * 1.05) * np.pi) ** .7 * rng.uniform(.65, 1.05)
                    b = a + q * rng.uniform(.65, 1.15)
                    fx, fy = twig(d, x, y, b, ln, 7, 92, dark, .5, leaves)
                    if ln > w * .22:
                        for _ in range(2):
                            m = rng.uniform(.35, .75)
                            twig(d, x + (fx - x) * m, y + (fy - y) * m, b + q * rng.uniform(-1.0, .8), ln * .42, 5, 84, dark, .5, leaves)
        twig(d, x, y, a, h * .06, 5, 84, dark, 0, leaves)
        rng.shuffle(leaves)
        for lx, ly, la, ls, k in leaves:
            leaf(d, lx, ly, la, ls, ls * .25, k * rng.uniform(.82, 1.1))


def strands(d, w, h):
    for dark, many in ((.48, 9), (.72, 9), (1.0, 8)):
        leaves = []
        for i in range(many):
            x, y, a = w * (.10 + .80 * (i + rng.random()) / many), -10, np.pi / 2
            ln = h * rng.uniform(.38, .97)
            while y < ln:
                a = np.pi / 2 + (a - np.pi / 2) * .8 + rng.normal() * .09
                nx, ny = x + 30 * np.cos(a), y + 30 * np.sin(a)
                t = max(0, y / ln)
                d.line([(x, y), (nx, ny)], fill=tuple(int(v * dark) for v in (78, 62, 40)) + (255,), width=max(3, int(8 * (1 - t))))
                x, y = nx, ny
                for q in (-1, 1):
                    if rng.random() < .86 - .25 * t:
                        leaves.append((x, y, np.pi / 2 + q * rng.uniform(.35, 1.2), 84 * rng.uniform(.7, 1.15) * (1 - .45 * t), dark))
        for lx, ly, la, ls, k in leaves:
            leaf(d, lx, ly, la, ls, ls * .27, k * rng.uniform(.82, 1.1))


def cutout(name, draw):
    im = Image.new("RGBA", (2048, 2048), (0, 0, 0, 0))
    draw(ImageDraw.Draw(im), 2048, 2048)
    a = np.asarray(im.resize((1024, 1024), Image.LANCZOS)).astype(float)
    idx = nd.distance_transform_edt(a[..., 3] <= 100, return_distances=False, return_indices=True)
    out = a[tuple(idx)]
    out[..., :3] *= (1 + .10 * noise(1024, 1.2, 4, 200))[..., None]
    out[..., 3] = a[..., 3]
    Image.fromarray(np.clip(out, 0, 255).astype(np.uint8)).save(OUT / f"{name}.png")
    print(name, "cover", (a[..., 3] > 128).mean().round(2))


def bark():
    n = 1024
    wander = noise(n, 2.4, 1, 12) * 9
    yy, xx = np.mgrid[:n, :n]
    base = noise(n, 1.5, 7, 120, 5.5)
    warped = nd.map_coordinates(base, [yy, (xx + wander) % n], order=1, mode="wrap")
    ridge = 1 - np.abs(warped)
    breaks = ramp(np.abs(noise(n, 1.3, 9, 90, .45)), .10, .34)
    plate = ramp(ridge, -.35, .62) * (.45 + .55 * breaks)
    fine = noise(n, .5, 40, 400, 2.5)
    rough = noise(n, 1.8, 2, 40)
    col = np.array([26, 20, 15]) * (1 - plate[..., None]) + (np.array([112, 98, 80]) + rough[..., None] * np.array([16, 14, 12])) * plate[..., None]
    col *= (1 + .13 * fine)[..., None]
    lichen = ramp(noise(n, 1.5, 4, 90), .95, 1.5) * plate
    col = col * (1 - .75 * lichen[..., None]) + np.array([142, 148, 118]) * .75 * lichen[..., None]
    moss = ramp(noise(n, 2.0, 2, 60, .6) + .35 * (1 - plate), .55, 1.5)
    col = col * (1 - .8 * moss[..., None]) + np.array([62, 80, 28]) * (1 + .25 * fine[..., None]) * .8 * moss[..., None]
    stain = ramp(noise(n, 1.8, 2, 30, 7), .5, 1.7)
    col *= (1 - .45 * stain)[..., None]
    high = plate * 3 + fine * .15
    gx = np.roll(high, 1, 1) - np.roll(high, -1, 1)
    gy = np.roll(high, 1, 0) - np.roll(high, -1, 0)
    col *= np.clip(1 + .45 * (gx + gy * .6), .3, 1.7)[..., None]
    Image.fromarray(np.clip(col, 0, 255).astype(np.uint8)).save(OUT / "bark.png")


def dapple():
    n, layers = 1024, []
    for many in (1500, 1300):
        im = Image.new("L", (n, n), 255)
        d = ImageDraw.Draw(im)
        clump = noise(n, 2.6, 1, 8)
        done = 0
        while done < many:
            x, y = rng.random(2) * n
            if clump[int(y), int(x)] < rng.normal() * .7 - .25:
                continue
            done += 1
            a, ln = rng.random() * 6.28, rng.uniform(26, 46)
            wd = ln * rng.uniform(.18, .30)
            c, s = np.cos(a), np.sin(a)
            for ox in (-n, 0, n):
                for oy in (-n, 0, n):
                    if -60 < x + ox < n + 60 and -60 < y + oy < n + 60:
                        d.polygon([(x + ox + c * t * ln - s * w * wd, y + oy + s * t * ln + c * w * wd) for t, w in ((0, 0), (.2, .6), (.45, 1), (.75, .6), (1, 0), (.75, -.6), (.45, -1), (.2, -.6))], fill=0)
        layers.append(nd.gaussian_filter(np.asarray(im).astype(float), 1.6, mode="wrap"))
    print("dapple light", [round(float(q.mean() / 255), 2) for q in layers], "both", round(float((layers[0] * layers[1]).mean() / 65025), 2))
    Image.fromarray(np.dstack([layers[0], layers[1], np.zeros((n, n))]).astype(np.uint8)).save(OUT / "dapple.png")


cutout("spray", spray)
cutout("strands", strands)
bark()
dapple()
