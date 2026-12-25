import math
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

S = 1024
RINGS = ((0.0, -0.40), (0.15, -0.26), (0.27, -0.05), (0.20, 0.17), (0.0, 0.40))
SIDES = 7

back = Image.new("RGBA", (S, S))
mask = Image.new("L", (S, S))
ImageDraw.Draw(mask).rounded_rectangle((0, 0, S - 1, S - 1), 210, fill=255)
field = Image.new("RGB", (S, S), (16, 26, 21))
draw = ImageDraw.Draw(field)
for i in range(4):
    for j in range(4):
        x, y = 60 + i * 232, 60 + j * 232
        warm = max(0.0, 1 - math.hypot(i - 1.5, j - 1.5) / 2.6)
        draw.rectangle((x, y, x + 208, y + 208), fill=tuple(int(a + b * warm) for a, b in ((38, 96), (62, 74), (46, 22))))
glow = Image.new("RGB", (S, S))
ImageDraw.Draw(glow).ellipse((190, 190, S - 190, S - 190), fill=(250, 140, 40))
glow = glow.filter(ImageFilter.GaussianBlur(120))
field = Image.fromarray(np.minimum(255, np.asarray(field, int) + np.asarray(glow, int) * 3 // 4).astype("uint8"))
draw = ImageDraw.Draw(field)


def point(ring, k):
    a = k * math.tau / SIDES + 0.35
    return ring[0] * math.cos(a), ring[1], ring[0] * math.sin(a)


for a, b in zip(RINGS, RINGS[1:]):
    for k in range(SIDES):
        quad = [point(a, k), point(a, k + 1), point(b, k + 1), point(b, k)]
        u = [quad[2][i] - quad[0][i] for i in range(3)]
        v = [quad[3][i] - quad[1][i] for i in range(3)]
        n = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]]
        size = math.sqrt(sum(c * c for c in n))
        n = [c / size for c in n]
        middle = [sum(q[i] for q in quad) / 4 for i in range(3)]
        if n[0] * middle[0] + n[2] * middle[2] < 0:
            n = [-c for c in n]
        if n[2] <= 0:
            continue
        light = max(0.0, n[0] * -0.55 + n[1] * -0.60 + n[2] * 0.58)
        colour = tuple(min(255, int(c)) for c in (150 + 130 * light, 58 + 190 * light ** 1.4, 14 + 170 * light ** 2.6))
        draw.polygon([(S / 2 + q[0] * S, S / 2 + q[1] * S) for q in quad], fill=colour, outline=(255, 214, 140), width=5)
back.paste(field, (0, 0), mask)
back.resize((256, 256), Image.LANCZOS).save(sys.argv[1])
