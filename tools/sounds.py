import subprocess
import sys
import wave
from pathlib import Path

import numpy as np
from scipy import signal

OUT = Path(sys.argv[1])
OUT.mkdir(parents=True, exist_ok=True)
SR = 32000
rng = np.random.default_rng(21)


def seconds(n):
    return np.arange(int(n * SR)) / SR


def noise(n):
    return rng.standard_normal(int(n * SR))


def band(x, lo, hi, order=2):
    return signal.sosfilt(signal.butter(order, [lo, hi], "band", fs=SR, output="sos"), x)


def low(x, hi, order=2):
    return signal.sosfilt(signal.butter(order, hi, "low", fs=SR, output="sos"), x)


def slow(n, rate):
    k = max(4, int(n * rate))
    pts = rng.random(k)
    pts = np.concatenate([pts, pts[:1]])
    return np.interp(np.linspace(0, k, int(n * SR), endpoint=False), np.arange(k + 1), pts)


def room(x, tail=1.8, wet=0.35, tone=3500):
    t = seconds(tail)
    ir = low(rng.standard_normal(len(t)) * np.exp(-t * 6.0 / tail), tone)
    ir /= np.sqrt((ir ** 2).sum())
    out = np.concatenate([x, np.zeros(len(t) - 1)])
    return out + wet * signal.fftconvolve(x, ir)[:len(out)]


def loop(x, fade=1.0):
    n = int(fade * SR)
    r = np.sqrt(np.linspace(0, 1, n))
    body = x[:-n].copy()
    body[:n] = body[:n] * r + x[-n:] * r[::-1]
    return body


def save(name, x, peak=0.7, looped=False):
    x = x / np.abs(x).max() * peak
    if not looped:
        n = min(len(x), int(0.004 * SR))
        x[-n:] *= np.linspace(1, 0, n)
    path = OUT / f"{name}.wav"
    with wave.open(str(path), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(SR)
        f.writeframes((x * 32767).astype("<i2").tobytes())
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-c:a", "libvorbis", "-q:a", "3", OUT / f"{name}.ogg"], check=True)
    path.unlink()


n = 21
gust = slow(n, 0.35) ** 2
save("wind", loop(band(noise(n), 90, 700) * (0.25 + gust) + 0.35 * band(noise(n), 700, 2600) * gust ** 2), 0.5, True)
whistle = np.sin(2 * np.pi * np.cumsum(330 + 60 * slow(n, 0.5)) / SR) * slow(n, 0.4) ** 4
save("hall", loop(low(noise(n), 160) * (0.7 + 0.3 * slow(n, 0.3)) + 0.05 * whistle + 0.05 * band(noise(n), 300, 900) * slow(n, 0.5) ** 2), 0.5, True)


def chirp(f0, f1, length, wobble=0.0):
    t = seconds(length)
    f = np.linspace(f0, f1, len(t)) + wobble * np.sin(2 * np.pi * 38 * t)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.sin(np.pi * t / length) ** 0.7


n = 24
birds = 0.10 * band(noise(n), 200, 900) * (0.4 + 0.6 * slow(n, 0.4))
for _ in range(17):
    at = rng.uniform(0.3, n - 2.2)
    kind, base, far = rng.integers(3), rng.uniform(2600, 4600), rng.uniform(0.15, 1.0)
    for k in range(rng.integers(2, 7)):
        c = chirp(base, base * rng.uniform(0.75, 1.25), (0.09, 0.05, 0.16)[kind], (0, 0, 420)[kind]) * far
        i = int((at + k * (0.15, 0.09, 0.24)[kind]) * SR)
        birds[i:i + len(c)] += c[:len(birds) - i] * 0.6
for _ in range(2):
    at = rng.uniform(1, n - 3)
    for k in range(3):
        t = seconds(0.28)
        caw = signal.sawtooth(2 * np.pi * np.cumsum(520 - 120 * t / 0.28 + 25 * np.sin(2 * np.pi * 60 * t)) / SR) * np.sin(np.pi * t / 0.28)
        i = int((at + k * 0.5) * SR)
        birds[i:i + len(caw)] += band(caw, 500, 2500) * 0.25
save("outside", loop(birds), 0.45, True)

for i in range(4):
    t = seconds(0.5)
    f = rng.uniform(900, 1700)
    plink = np.sin(2 * np.pi * np.cumsum(f * (1 + 0.6 * np.exp(-t * 60))) / SR) * np.exp(-t * rng.uniform(22, 40))
    save(f"drip{i}", room(plink + 0.15 * band(noise(0.5), 2000, 7000) * np.exp(-t * 120), 2.4, 0.5), 0.45)

for i in range(4):
    t = seconds(0.22)
    heel = low(noise(0.22), 260) * np.exp(-t * 55)
    grit = band(noise(0.22), 1500, 6500) * (np.exp(-((t - 0.05) / 0.03) ** 2) + 0.4 * np.exp(-t * 90))
    save(f"stone{i}", room(heel * 2.6 + grit * rng.uniform(0.25, 0.45), 1.2, 0.16), 0.5)
    rustle = band(noise(0.26), 900, 7000) * np.exp(-((seconds(0.26) - 0.08) / 0.055) ** 2) * (0.5 + 0.5 * np.abs(low(noise(0.26), 60) * 6))
    save(f"grass{i}", rustle + 0.4 * low(noise(0.26), 200) * np.exp(-seconds(0.26) * 50), 0.35)
    t = seconds(0.6)
    ring = sum(np.sin(2 * np.pi * f * rng.uniform(0.97, 1.03) * t) * np.exp(-t * d) for f, d in ((210, 16), (545, 20), (1130, 28), (1870, 34)))
    save(f"metal{i}", room(ring * 0.5 + low(noise(0.6), 400) * np.exp(-t * 60) * 2, 1.6, 0.22), 0.45)
    t = seconds(0.3)
    knock = sum(np.sin(2 * np.pi * f * rng.uniform(0.95, 1.05) * t) * np.exp(-t * d) for f, d in ((120, 30), (260, 42), (410, 60)))
    save(f"wood{i}", room(knock + 0.4 * band(noise(0.3), 800, 3000) * np.exp(-t * 90), 1.0, 0.14), 0.5)

t = seconds(0.8)
save("paper", band(noise(0.8), 1800, 9000) * np.abs(low(noise(0.8), 45)) * np.exp(-((t - 0.25) / 0.2) ** 2), 0.3)

n = 6
t = seconds(n)
hum = sum(a * np.sin(2 * np.pi * f * t + p) for f, a, p in ((54, 1, 0), (108, 0.6, 1), (162, 0.25, 2), (216, 0.18, 0.5)))
grind = band(noise(n), 500, 1800) * (0.6 + 0.4 * np.sin(2 * np.pi * 6 * t)) * 0.16
save("work", loop(hum * (0.85 + 0.15 * np.sin(2 * np.pi * 3 * t)) + grind), 0.35, True)

t = seconds(1.2)
save("empty", room(sum(np.sin(2 * np.pi * f * t) * np.exp(-t * 7) for f in (196, 293.7)), 1.6, 0.4), 0.35)
found = np.zeros(int(4 * SR))
for k, f in enumerate((523.3, 659.3, 784, 1046.5, 1318.5, 1568)):
    t = seconds(2.6)
    bell = sum(np.sin(2 * np.pi * f * m * t) * np.exp(-t * (2.0 + 1.3 * m)) / m for m in (1, 2.76, 5.4))
    i = int(k * 0.16 * SR)
    found[i:i + len(bell)] += bell
save("found", room(found, 2.8, 0.5), 0.6)


def pane(size, k):
    length = 1.5 + size
    t = seconds(length)
    out = np.zeros(len(t))
    crack = band(noise(0.12), 1200, 11000) * np.exp(-seconds(0.12) * 70)
    out[:len(crack)] += crack * (1.6 + size)
    body = low(noise(0.2), 500) * np.exp(-seconds(0.2) * 35) * size * 2.2
    out[:len(body)] += body
    for _ in range(int(14 + 46 * size)):
        at = rng.exponential(0.16 + 0.22 * size)
        if at > length - 0.4:
            continue
        f = rng.uniform(2300, 8200) * (1.25 - 0.5 * size)
        d = rng.uniform(14, 60)
        tt = seconds(0.35)
        ring = sum(np.sin(2 * np.pi * f * m * tt + rng.uniform(0, 6)) * np.exp(-tt * d * m) / m for m in (1, 1.51, 2.32) if f * m < 16000)
        i = int(at * SR)
        out[i:i + len(ring)] += ring[:len(out) - i] * rng.uniform(0.08, 0.5) * np.exp(-at * 1.6)
    return out


for i in range(4):
    save(f"pane_small{i}", room(pane(rng.uniform(0.1, 0.35), i), 1.4, 0.25), 0.55)
    save(f"pane_big{i}", room(pane(rng.uniform(0.7, 1.2), i), 2.4, 0.4), 0.8)
    t = seconds(0.4)
    f = rng.uniform(2600, 6400)
    save(f"shard{i}", room(sum(np.sin(2 * np.pi * f * m * t) * np.exp(-t * 26 * m) / m for m in (1, 1.47, 2.1)), 1.0, 0.2), 0.3)
t = seconds(0.35)
save("throw", band(noise(0.35), 300, 1800) * np.exp(-((t - 0.12) / 0.07) ** 2), 0.3)
save("pick", band(noise(0.35), 1200, 5200) * (np.exp(-t * 40) + 0.5 * np.exp(-((t - 0.12) / 0.02) ** 2)), 0.35)

n = 9
crackle = np.zeros(n * SR)
for _ in range(150):
    i = int(rng.uniform(0, n - 0.1) * SR)
    c = band(noise(0.03), 900, 9000) * np.exp(-seconds(0.03) * rng.uniform(150, 500)) * rng.exponential(0.5)
    crackle[i:i + len(c)] += c
save("fire", loop(crackle + low(noise(n), 260) * 0.8 * (0.7 + 0.3 * slow(n, 0.8))), 0.6, True)
n = 11
stream = band(noise(n), 350, 2600) * (0.55 + 0.45 * slow(n, 1.2))
for _ in range(420):
    i = int(rng.uniform(0, n - 0.12) * SR)
    t = seconds(rng.uniform(0.03, 0.10))
    f = rng.uniform(380, 1500)
    stream[i:i + len(t)] += np.sin(2 * np.pi * np.cumsum(f * (1 + t * 6)) / SR) * np.sin(np.pi * t / t[-1]) * rng.uniform(0.1, 0.6) * 0.5
save("creek", loop(stream), 0.45, True)
