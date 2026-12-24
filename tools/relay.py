import json
import os
import socket
import subprocess
import sys
import threading
import time

LOCK = threading.Lock()
LINKS = {}
LOG = []


def send(link, message):
    link.sendall((json.dumps(message) + "\n").encode())


def serve(link, me):
    path = []
    try:
        for line in link.makefile():
            message = json.loads(line)
            kind = message["t"]
            LOG.append((me, kind))
            with LOCK:
                if kind == "hello":
                    LINKS[me] = link
                    send(link, {"t": "welcome", "me": me})
                    continue
                others = [q for n, q in LINKS.items() if n != me]
            if kind == "pos":
                path.append(message["at"])
                if len(path) < 7:
                    continue
                out = {"t": "peer", "id": me, "name": me, "path": path}
                path = []
            elif kind == "chat":
                out = {"t": "chat", "who": me, "text": message["text"]}
            else:
                continue
            for q in others:
                send(q, out)
    except (OSError, ValueError):
        pass
    with LOCK:
        LINKS.pop(me, None)
        for q in LINKS.values():
            try:
                send(q, {"t": "left", "id": me})
            except OSError:
                pass


def listen(me):
    server = socket.create_server(("127.0.0.1", 0))

    def accept():
        link, _ = server.accept()
        serve(link, me)

    threading.Thread(target=accept, daemon=True).start()
    return server.getsockname()[1]


def main():
    names = ["Ada", "Bruno"]
    games = []
    test = "--test" in sys.argv
    for name in names:
        command = ["godot", "--path", "game", "--audio-driver", "Dummy", "--resolution", "960x540", "--", f"--port={listen(name)}"]
        if test:
            command += [f"--run=meet", f"--role={name}", f"--out={os.path.abspath('.work/meet')}"]
        games.append(subprocess.Popen(command, env={**os.environ, "TREASURE_TOKEN": "relay"}))
    end = time.time() + 240
    while any(g.poll() is None for g in games) and (not test or time.time() < end):
        time.sleep(0.5)
    for g in games:
        if g.poll() is None:
            g.kill()
    if test:
        codes = [g.wait() for g in games]
        print("MEET", "OK" if codes == [0, 0] else f"FAILED {codes}")
        sys.exit(codes != [0, 0])


main()
