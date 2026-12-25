import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as nd

WORK, OUT = Path(sys.argv[1]), Path(sys.argv[2])
SKY = np.array([0.90, 1.0, 1.08]) * float(sys.argv[3])
SUN = np.array([1.0, 0.80, 0.55]) * float(sys.argv[4])
OUT.mkdir(exist_ok=True)


def denoise(c, pos, nrm, mask, rounds=5, sig=0.55):
    c = np.where(mask[..., None], c, 0).astype("f4")
    pos = np.where(mask[..., None], pos, 1e4).astype("f4")
    nrm = nrm.astype("f4") * 2 - 1
    ker = [(1, .5), (0, 1), (-1, .5)]
    for i in range(rounds):
        st = 2 ** i
        acc, w = np.zeros_like(c), np.zeros(mask.shape, "f4")
        lum = np.log1p(c.mean(-1) * 8)
        lum = nd.uniform_filter(lum, 3)
        for dy, a in ker:
            for dx, b in ker:
                sh = (dy * st, dx * st)
                roll = lambda x: np.roll(x, sh, (0, 1))
                d2 = ((roll(pos) - pos) ** 2).sum(-1)
                reach = 0.10 * st + 0.02
                k = a * b * np.exp(-d2 / (reach * reach * 2)) * np.clip((roll(nrm) * nrm).sum(-1), 0, 1) ** 16
                k *= np.exp(-np.abs(roll(lum) - lum) / (sig / (1 + 0.35 * i)))
                k *= roll(mask)
                acc += roll(c) * k[..., None]
                w += k
        c = np.where(w[..., None] > 1e-5, acc / np.maximum(w, 1e-5)[..., None], c)
    return c


def dilate(c, mask):
    idx = nd.distance_transform_edt(~mask, return_distances=False, return_indices=True)
    return c[tuple(idx)]


def write_hdr(path, a):
    a = np.maximum(a, 0)
    m = a.max(-1)
    e = np.ceil(np.log2(np.maximum(m, 1e-9)))
    s = np.where(m > 1e-9, 256 / 2 ** e, 0)
    px = np.dstack([np.clip(a * s[..., None], 0, 255), np.where(m > 1e-9, e + 128, 0)]).astype(np.uint8)
    with open(path, "wb") as f:
        f.write(b"#?RADIANCE\nFORMAT=32-bit_rle_rgbe\n\n-Y %d +X %d\n" % a.shape[:2])
        f.write(px.tobytes())


layout = json.loads((WORK / "layout.json").read_text())
for part in layout:
    name = part["group"]
    z = np.load(WORK / f"lm_{name}.npz")
    mask, pos, nrm = z["mask"], z["pos"], z["normal"]
    ind = denoise(z["sky"].astype("f4"), pos, nrm, mask) * SKY + denoise(z["bounce"].astype("f4"), pos, nrm, mask) * SUN
    write_hdr(OUT / f"{name}_ind.hdr", dilate(ind, mask)[::-1])
    sun, cover = z["sun"].astype("f4"), z["cover"]
    inner = nd.binary_erosion(cover, iterations=1)
    sun = dilate(sun, inner | (cover & ~nd.binary_dilation(inner, iterations=2)))[::-1]
    Image.fromarray((np.clip(sun, 0, 1) ** (1 / 2.2) * 255 + .5).astype(np.uint8)).save(OUT / f"{name}_sun.png")
    print(name, "indirect mean", ind[mask].mean(0).round(3), "sunlit", float((sun > .1).mean().round(3)), flush=True)

v = np.load(WORK / "volume.npz")
sun = v["sun"]
p = np.load(WORK / "probes.npz")
amb = p["sky"].astype("f4") * SKY + p["bounce"].astype("f4") * SUN
bad = v["solid"] | (amb.sum((-1, -2)) < 1e-5)
idx = nd.distance_transform_edt(bad, return_distances=False, return_indices=True)
amb = amb[tuple(idx)]
avg = amb.mean(3)
lum = amb @ np.array([.3, .59, .11])
d = np.stack([lum[..., 0] - lum[..., 1], lum[..., 2] - lum[..., 3], lum[..., 4] - lum[..., 5]], -1) / np.maximum(lum.mean(-1, keepdims=True), 1e-4) * .5
d = np.stack([d[..., 0], d[..., 2], -d[..., 1]], -1)
(OUT / "sun.bin").write_bytes((np.clip(sun, 0, 1) * 255 + .5).astype(np.uint8).tobytes())
lo, (nz, ny, nx) = v["lo"], avg.shape[:3]
gz, gy, gx = np.meshgrid(np.arange(nz) + .5, np.arange(ny) + .5 + lo[1], np.arange(nx) + .5 + lo[0], indexing="ij")
indoors = np.zeros(avg.shape[:3])
for x0, y0, x1, y1, h in {tuple(b) for q in layout for b in [q["room"], *q.get("more", [])] if b}:
    indoors[(gx > x0) & (gx < x1) & (gy > y0) & (gy < y1) & (gz < h + .6)] = 1
rgba = lambda a: np.concatenate([a, indoors[..., None]], -1).astype("<f2").tobytes()
(OUT / "amb.bin").write_bytes(rgba(avg))
(OUT / "dir.bin").write_bytes(rgba(np.clip(d, -1, 1)))
(OUT / "volume.json").write_text(json.dumps({"sun": sun.shape[::-1], "amb": avg.shape[:3][::-1], "origin": lo.tolist()}))
print("ambient inside mean", avg[indoors > 0].mean(0).round(3), "outside", avg[:4][indoors[:4] == 0].mean(0).round(3))
