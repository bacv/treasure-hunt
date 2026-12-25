import argparse
import bisect
import json
import math
import os
import shlex
import subprocess
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PITCH = 0.6
PACE = 2.6


def spread(values):
    values = sorted(values)
    if not values:
        return {"n": 0}
    at = lambda q: values[min(len(values) - 1, int(q * len(values)))]
    return {"n": len(values), "median": round(at(0.5), 3), "p95": round(at(0.95), 3), "worst": round(values[-1], 3)}


def announce(cli, folder, world):
    old = json.loads(json.loads(json.loads((ROOT / "game/hunt.json").read_text())["announcement"])["b"])
    seed = os.urandom(32).hex()
    item = os.urandom(32).hex()
    text = subprocess.run([cli, "announce", seed, world, old["seed"], item, "64", "1", *old["hints"]], check=True, capture_output=True, text=True).stdout
    public = subprocess.run([cli, "pubkey", seed], check=True, capture_output=True, text=True).stdout.strip()
    (folder / "hunt.json").write_text(json.dumps({"organiser": public, "announcement": text.splitlines()[0]}) + "\n")


def delivery(net, mix, port, entry):
    if net == "private":
        return {"mode": "Core", "messagingOverrides": {
            "logLevel": "INFO", "clusterId": 198, "numShardsInCluster": 8, "tcp-port": port, "entryNodes": entry,
            "discv5Discovery": False, "nat": "none", "rln-relay": False, "mix": False}}
    config = {"mode": "Edge", "preset": "logos.dev"}
    if mix != "default":
        config["messagingOverrides"] = {"mix": mix == "on"}
    return config


class Clock:
    def __init__(self, peer, file):
        self.file = file
        self.stop = False
        self.seen = []
        code = "import sys,time\nfor _ in iter(sys.stdin.readline,''):print(repr(time.time()),flush=True)"
        self.child = subprocess.Popen(["ssh", peer, "python3 -u -c " + shlex.quote(code)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)
        for _ in range(8):
            self.ask()
        self.thread = threading.Thread(target=self.run, daemon=True)
        self.thread.start()

    def ask(self):
        a = time.time()
        self.child.stdin.write("\n")
        there = float(self.child.stdout.readline())
        b = time.time()
        self.seen.append((a, there, b))

    def run(self):
        with open(self.file, "w") as out:
            for one in self.seen:
                out.write("%.6f %.6f %.6f\n" % one)
            while not self.stop:
                self.ask()
                out.write("%.6f %.6f %.6f\n" % self.seen[-1])
                time.sleep(0.5)

    def close(self):
        self.stop = True
        self.thread.join(5)
        self.child.kill()


def offsets(file):
    if not file.exists():
        return lambda t: 0.0, 0.0
    rows = [tuple(map(float, line.split())) for line in file.read_text().splitlines()]
    best = []
    for i in range(0, len(rows), 20):
        a, there, b = min(rows[i:i + 20], key=lambda r: r[2] - r[0])
        best.append((there, there - (a + b) / 2, b - a))
    times = [b[0] for b in best]
    return lambda t: best[min(len(best) - 1, bisect.bisect_left(times, t))][1], max(b[2] for b in best) / 2


def read(file, offset):
    me, see, got, other = [], [], [], []
    for line in file.read_text().splitlines():
        at, what, *rest = line.split()
        at = float(at) - offset(float(at))
        if what == "me":
            me.append((at, *map(float, rest)))
        elif what == "see":
            see.append((at, *map(float, rest)))
        elif what == "got":
            got.append((at, *map(float, rest)))
        else:
            other.append((at, what, *rest))
    return me, see, got, other


class Track:
    def __init__(self, me):
        self.me = me
        self.times = [m[0] for m in me]
        self.cells = {}
        for i, m in enumerate(me):
            self.cells.setdefault((int(m[1] // 0.3), int(m[2] // 0.3)), []).append(i)

    def index(self, at):
        return min(len(self.me) - 1, bisect.bisect_right(self.times, at))

    def where(self, x, z, at):
        cx, cz = int(x // 0.3), int(z // 0.3)
        best, far = None, 0.29
        for i in (i for dx in (-1, 0, 1) for dz in (-1, 0, 1) for i in self.cells.get((cx + dx, cz + dz), ())):
            m = self.me[i]
            d = math.hypot(m[1] - x, m[2] - z)
            if d < far - 1e-6 or best is not None and d <= far + 1e-6 and abs(m[0] - at) < abs(self.me[best][0] - at):
                best, far = i, d
        if best is None:
            return None
        a = self.me[max(0, best - 1)]
        b = self.me[best]
        c = self.me[min(len(self.me) - 1, best + 1)]
        for p, q in ((a, b), (b, c)):
            lx, lz = q[1] - p[1], q[2] - p[2]
            size = lx * lx + lz * lz
            if size > 1e-9:
                f = ((x - p[1]) * lx + (z - p[2]) * lz) / size
                if 0.0 <= f <= 1.0:
                    return p[0] + f * (q[0] - p[0]), p[3] + f * (q[3] - p[3])
        return b[0], b[3]


def judge(mover, watcher):
    track = Track(mover[0])
    first, last = track.times[0], track.times[-1]
    screen, away, wire, gaps, freezes, lost = [], [], [], [], [], 0
    jumps, stuck, moving, still = 0, 0.0, 0.0, 0.0
    begun = next((m[0] for m in mover[0] if m[3] > 0.0), last)
    before = None
    for at, x, z in watcher[1]:
        if at < begun + 5.0 or at > last:
            before = (at, x, z)
            continue
        now = track.me[track.index(at)]
        found = track.where(x, z, at)
        away.append(math.hypot(now[1] - x, now[2] - z))
        behind = found is None or now[3] - found[1] > 0.02
        if found and (behind or now[3] - track.me[track.index(at - 0.1)][3] > 0.02):
            screen.append(at - found[0])
        lost += found is None
        if before:
            step = at - before[0]
            pace = math.hypot(x - before[1], z - before[2]) / max(step, 1e-4)
            resting = found and abs(found[1] % (PACE * 10.0)) < 0.06 or found and PACE * 10.0 - found[1] % (PACE * 10.0) < 0.06
            jumps += pace > 3.0 * PACE and step > 0.004
            moving += step
            if pace < 0.25 * PACE and behind and not resting:
                still += step
                stuck += step
            else:
                if still > 0.1:
                    freezes.append(still)
                still = 0.0
        before = (at, x, z)
    if still > 0.1:
        freezes.append(still)
    previous = None
    for at, x, z, _ in watcher[2]:
        found = track.where(x, z, at)
        if at < begun + 5.0 or at > last or not found:
            previous = at
            continue
        now = track.me[track.index(at)]
        if now[3] - track.me[track.index(at - 2.0)][3] > 1.0 and now[3] - found[1] > -0.02 and track.me[min(len(track.me) - 1, track.index(found[0]) + 12)][3] - found[1] > 0.05:
            wire.append(at - found[0])
        if previous is not None:
            gaps.append(at - previous)
        previous = at
    minutes = max(moving, 1.0) / 60.0
    return {"screen_delay_s": spread(screen), "message_delay_s": spread(wire), "message_gap_s": spread(gaps), "place_error_m": spread(away),
            "freezes_over_100ms_per_min": round(len(freezes) / minutes, 1), "longest_freeze_s": round(max(freezes, default=0.0), 2),
            "frozen_share_pct": round(100.0 * stuck / max(moving, 1.0), 1), "jumps_per_min": round(jumps / minutes, 1), "off_track_frames": lost, "seconds": round(moving)}


def report(folder):
    offset, doubt = offsets(folder / "clock")
    a = read(folder / "Ada/track", lambda t: 0.0)
    b = read(folder / "Bruno/track", offset)
    out = {"clock_doubt_s": round(doubt, 4), "Ada_seen_by_Bruno": judge(a, b), "Bruno_seen_by_Ada": judge(b, a)}
    for who in ("Ada", "Bruno"):
        log = folder / who / "daemon.log"
        text = log.read_text(errors="replace") if log.exists() else ""
        out[who + "_sends"] = {"mix": text.count("successfully sent over mix"), "plain": text.count("plain path"), "refused": text.count("treasure_hunt: send:")}
    (folder / "result.json").write_text(json.dumps(out, indent=1) + "\n")
    return out


def main():
    ask = argparse.ArgumentParser()
    ask.add_argument("out")
    ask.add_argument("--kit")
    ask.add_argument("--cli")
    ask.add_argument("--peer")
    ask.add_argument("--peer-kit")
    ask.add_argument("--peer-out")
    ask.add_argument("--address", default="127.0.0.1")
    ask.add_argument("--net", choices=["logos.dev", "private"], default="logos.dev")
    ask.add_argument("--mix", choices=["default", "on", "off"], default="default")
    ask.add_argument("--seconds", type=int, default=180)
    ask.add_argument("--port", type=int, default=61231)
    ask.add_argument("--game", default="game")
    ask.add_argument("--module", default="")
    ask.add_argument("--config")
    ask.add_argument("--report", action="store_true")
    args = ask.parse_args()
    folder = Path(args.out).resolve()
    if args.report:
        print(json.dumps(report(folder), indent=1))
        return
    mine, theirs = folder / "Ada", folder / "Bruno"
    for one in (mine, theirs):
        one.mkdir(parents=True)
    world = "delay-" + os.urandom(6).hex()
    announce(args.cli, mine, world)
    (theirs / "hunt.json").write_bytes((mine / "hunt.json").read_bytes())
    clock = Clock(args.peer, folder / "clock") if args.peer else None
    there = "%s/%s" % (args.peer_out, folder.name) if args.peer else str(theirs)

    def config(entry):
        return json.dumps(json.loads(Path(args.config).read_text()) if args.config else delivery(args.net, args.mix, args.port + (0 if args.peer or not entry else 1), entry))

    host = Path(__file__).with_name("delay_host.sh")
    env = {**os.environ, "GAME": args.game, "MODULE": args.module}
    (mine / "delivery.json").write_text(config([]))
    runs = [subprocess.Popen([host, args.kit, mine, "Ada", str(args.seconds)], env={**env, "ENTRY": "1" if args.net == "private" else ""})]
    entry = []
    if args.net == "private":
        for _ in range(120):
            name = mine / "peer"
            if name.exists() and name.read_text().strip():
                break
            time.sleep(0.5)
        entry = ["/ip4/%s/tcp/%d/p2p/%s" % (args.address, args.port, (mine / "peer").read_text().strip())]
    (theirs / "delivery.json").write_text(config(entry))
    if args.peer:
        a, now, b = min(clock.seen[:8], key=lambda r: r[2] - r[0])
        skew = round((a + b) / 2 - now)
        subprocess.run(["ssh", args.peer, "mkdir -p " + shlex.quote(there)], check=True)
        subprocess.run(["scp", "-q", str(theirs / "hunt.json"), str(theirs / "delivery.json"), str(host), "%s:%s/" % (args.peer, there)], check=True)
        shift = "CLOCK_SHIFT=%d " % skew if abs(skew) > 1 else ""
        line = "%sGAME=%s MODULE=%s bash %s/delay_host.sh %s %s Bruno %d" % (shift, shlex.quote(args.game), shlex.quote(args.module), shlex.quote(there), shlex.quote(args.peer_kit), shlex.quote(there), args.seconds)
        runs.append(subprocess.Popen(["ssh", args.peer, line]))
    else:
        runs.append(subprocess.Popen([host, args.kit, theirs, "Bruno", str(args.seconds)], env=env))
    codes = [run.wait() for run in runs]
    if args.peer:
        clock.close()
        subprocess.run(["scp", "-q"] + ["%s:%s/%s" % (args.peer, there, name) for name in ("track", "daemon.log", "start.log")] + [str(theirs)], check=False)
        subprocess.run(["ssh", args.peer, "rm -rf " + shlex.quote(there)], check=False)
    if any(codes):
        sys.exit("a host did not finish: %s, see %s" % (codes, folder))
    print(json.dumps(report(folder), indent=1))


if __name__ == "__main__":
    main()
