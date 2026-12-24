import json
import os
import socket
import subprocess
import sys
import time

server = socket.create_server(("127.0.0.1", 0))
server.settimeout(120)
port = server.getsockname()[1]
game = subprocess.Popen(
    ["godot", "--path", "game", "--audio-driver", "Dummy", "--resolution", "480x270", "--", f"--port={port}"],
    env={**os.environ, "TREASURE_TOKEN": "test"},
    stdout=subprocess.DEVNULL,
)
link, _ = server.accept()
hello = json.loads(link.makefile().readline())
assert hello["t"] == "hello" and hello["token"] == "test", hello
time.sleep(float(sys.argv[1]) if len(sys.argv) > 1 else 0)
link.close()
server.close()
closed = time.monotonic()
try:
    code = game.wait(60)
    print(f"PASS  the game closed {time.monotonic() - closed:.1f} s after the module went away (exit {code})")
except subprocess.TimeoutExpired:
    game.kill()
    print("FAIL  the game kept running for 60 s after the module went away")
    sys.exit(1)
