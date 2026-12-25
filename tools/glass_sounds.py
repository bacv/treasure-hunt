import subprocess
import sys
import wave
from pathlib import Path

import numpy as np
from scipy import signal

OUT = Path(sys.argv[1])
SR = 44100
rng = np.random.default_rng(77)
MODES = (1, 1.58, 2.24, 2.92, 3.9)


def seconds(n):
    return np.arange(int(n * SR)) / SR


def noise(n):
    return rng.standard_normal(int(n * SR))


def band(x, lo, hi, order=2):
    return signal.sosfilt(signal.butter(order, [lo, hi], "band", fs=SR, output="sos"), x)


def add(out, at, x):
    i = int(at * SR)
    if i < len(out):
        out[i:i + len(x)] += x[:len(out) - i]


def ping(f, decay, length=0.5):
    t = seconds(length)
    x = np.zeros(len(t))
    for k, m in enumerate(MODES, 1):
        if f * m < 17000:
            x += rng.uniform(0.3, 1) / k * np.sin(2 * np.pi * f * m * t + rng.uniform(0, 6)) * np.exp(-t * decay * (1 + 0.5 * k))
    x[:40] *= np.linspace(0, 1, 40)
    return x


def snap(sharp):
    return band(noise(0.03), 1500, 15000) * np.exp(-seconds(0.03) * sharp)


def room(x, tail, wet):
    t = seconds(tail)
    ir = band(rng.standard_normal(len(t)) * np.exp(-t * 6.5 / tail), 250, 7000)
    ir /= np.sqrt((ir ** 2).sum())
    out = np.concatenate([x, np.zeros(len(t) - 1)])
    return out + wet * signal.fftconvolve(x, ir)[:len(out)]


def save(name, x, drive, peak):
    x = np.tanh(x / np.abs(x).max() * drive)
    x *= peak / np.abs(x).max()
    n = int(0.05 * SR)
    x[-n:] *= np.linspace(1, 0, n)
    path = OUT / f"{name}.wav"
    with wave.open(str(path), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(SR)
        f.writeframes((x * 32767).astype("<i2").tobytes())
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-c:a", "libvorbis", "-q:a", "5", OUT / f"{name}.ogg"], check=True)
    path.unlink()


def pane(size):
    out = np.zeros(int((1.3 + 1.3 * size) * SR))
    add(out, 0, snap(140) * 3.2)
    t = seconds(0.35)
    thump = np.sin(2 * np.pi * np.cumsum(70 + 130 * np.exp(-t * 30)) / SR)
    add(out, 0.001, thump * np.exp(-t * (30 - 12 * size)) * (0.7 + 1.5 * size))
    crash = band(noise(0.5), 2200, 12000) * np.exp(-seconds(0.5) * (19 - 8 * size))
    add(out, 0.002, crash * (0.55 + 0.45 * size))
    for _ in range(int(40 + 110 * size)):
        at = rng.exponential(0.05 + 0.06 * size)
        add(out, at, snap(rng.uniform(200, 600)) * rng.uniform(0.2, 1.3) * np.exp(-at * 7))
    for _ in range(int(6 + 12 * size)):
        f = rng.uniform(750, 2100) * (1.25 - 0.35 * size)
        add(out, rng.exponential(0.03), ping(f, rng.uniform(9, 20), 0.6) * rng.uniform(0.12, 0.34))
    for _ in range(int(45 + 130 * size)):
        at = rng.exponential(0.12 + 0.13 * size)
        add(out, at, ping(rng.uniform(2200, 7800), rng.uniform(16, 50)) * rng.uniform(0.05, 0.3) * np.exp(-at * 2.2))
    fall = 0.38 + 0.12 * size
    for _ in range(int(16 + 60 * size)):
        at = fall + rng.gamma(2.0, 0.13 + 0.09 * size)
        loud = rng.uniform(0.05, 0.3) * np.exp(-(at - fall) * 1.7)
        add(out, at, ping(rng.uniform(2600, 9000), rng.uniform(14, 38)) * loud)
        add(out, at, snap(500) * loud * 0.8)
    return out


def shard():
    out = np.zeros(int(0.9 * SR))
    f = rng.uniform(2700, 6200)
    for k, at in enumerate((0, rng.uniform(0.07, 0.12), rng.uniform(0.15, 0.24))):
        add(out, at, ping(f * rng.uniform(0.95, 1.05), 20) * 0.55 ** k)
        add(out, at, snap(500) * 0.5 * 0.55 ** k)
    return out


def ring(partials, decay, length):
    t = seconds(length)
    x = np.zeros(len(t))
    for k, f in enumerate(partials):
        x += rng.uniform(0.5, 1) / (1 + 0.5 * k) * np.sin(2 * np.pi * f * t + rng.uniform(0, 6)) * np.exp(-t * decay * (1 + 0.35 * k))
    x[:30] *= np.linspace(0, 1, 30)
    return x


def rock(kind):
    out = np.zeros(int(1.4 * SR))
    f = rng.uniform(0.9, 1.12)
    if kind == "stone":
        add(out, 0, band(noise(0.04), 900, 9000) * np.exp(-seconds(0.04) * 190) * 1.6)
        add(out, 0, ring([f * m for m in (1150, 1890, 2740, 4100)], 75, 0.2))
        add(out, 0, ring([190 * f], 45, 0.2) * 1.1)
        for _ in range(7):
            add(out, rng.uniform(0.03, 0.22), snap(500) * rng.uniform(0.04, 0.16))
    elif kind == "metal":
        add(out, 0, snap(260) * 1.1)
        add(out, 0, ring([f * m for m in (310, 727, 1190, 1860, 2710, 3950)], 5.5, 1.3) * 0.9)
        add(out, 0, ring([120 * f], 25, 0.3) * 0.8)
    elif kind == "wood":
        add(out, 0, band(noise(0.03), 500, 4500) * np.exp(-seconds(0.03) * 200) * 1.2)
        add(out, 0, ring([f * m for m in (235, 480, 830, 1270)], 32, 0.35) * 1.3)
    else:
        add(out, 0, band(noise(0.16), 70, 420) * np.exp(-seconds(0.16) * 38) * 2.4)
        add(out, 0.004, band(noise(0.18), 1800, 7000) * np.exp(-seconds(0.18) * 30) * 0.25)
    return out


for i in range(4):
    save(f"pane_small{i}", room(pane(rng.uniform(0.15, 0.35)), 1.1, 0.22), 2.6, 0.76)
    save(f"pane_big{i}", room(pane(rng.uniform(0.85, 1.15)), 2.0, 0.34), 3.2, 0.78)
    save(f"shard{i}", room(shard(), 0.8, 0.2), 1.2, 0.6)
for kind in ("stone", "metal", "wood", "grass"):
    for i in range(4):
        save(f"rock_{kind}{i}", rock(kind), 1.5, 0.75)
