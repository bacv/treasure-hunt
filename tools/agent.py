import base64
import json
import sys
import time
import urllib.request
from pathlib import Path

url, key, out = sys.argv[1], Path(sys.argv[2]).read_text().strip(), Path(sys.argv[3])
out.mkdir(parents=True, exist_ok=True)
count = 0
failures = 0


def rpc(method, params=None, token=key, note=False):
    global count
    count += 1
    body = {"jsonrpc": "2.0", "method": method, "params": params or {}}
    if not note:
        body["id"] = count
    request = urllib.request.Request(url, json.dumps(body).encode(), {
        "Content-Type": "application/json", "Accept": "application/json, text/event-stream", "Authorization": f"Bearer {token}"})
    with urllib.request.urlopen(request, timeout=150) as answer:
        raw = answer.read()
    return json.loads(raw)["result"] if raw else None


def call(tool, **arguments):
    result = rpc("tools/call", {"name": tool, "arguments": arguments})
    for part in result["content"]:
        if part["type"] == "image":
            (out / f"see{count}.jpg").write_bytes(base64.b64decode(part["data"]))
    text = "\n".join(part["text"] for part in result["content"] if part["type"] == "text")
    print(f"> {tool} {arguments}\n{text[:700]}\n", flush=True)
    return text, result["isError"], result["content"]


def check(what, ok):
    global failures
    failures += not ok
    print(f"{'PASS' if ok else 'FAIL'}  {what}", flush=True)


for _ in range(120):
    try:
        rpc("ping")
        break
    except OSError:
        time.sleep(1)
try:
    rpc("ping", token="wrong")
    check("refuses a wrong key", False)
except urllib.error.HTTPError as error:
    check("refuses a wrong key", error.code == 401)
hello = rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "test", "version": "1"}})
check("says hello", hello["serverInfo"]["name"] == "glassworks")
rpc("notifications/initialized", note=True)
check("lists its tools", len(rpc("tools/list")["tools"]) == 15)
call("set_name", name="Robin")
check("knows what the game is", all(w in hello["instructions"] for w in ("THE GOAL", "THE WORK", "LOGOS", "HOW TO GUIDE")))
check("knows what to teach", "NOT YET" in call("lessons")[0])
check("shows a note to the teammate", not call("show", id="r01.s0")[1])
check("looks around", "teammate" in call("look")[0])
check("knows the rooms", "Warehouse" in call("rooms")[0])
check("speaks", "said" in call("say", text="Hello! I am Robin. Shall we look for notes together?")[0])
content = call("see")[2]
check("sees a picture", content[0]["type"] == "image" and len(content[0]["data"]) > 20000)
for note in ("r01.s0", "r04.s1"):
    text, bad, _ = call("inspect", id=note)
    check(f"walks to {note} and reads it", not bad and "reads" in text)
check("finds things by words", "things match" in call("find", words="blue locker")[0])
check("remembers the notes", "Read 2" in call("notes")[0])
call("throw_stone", target="window")
text, bad, _ = call("inspect", id="r04.i01")
check("walks to a thing and works on it", not bad)
heard = ""
for _ in range(6):
    heard += call("listen", seconds=20)[0]
    if "is worked" in heard:
        break
check("hears that the work is done, without the answer", "is worked" in heard and "TREASURE" not in heard)
check("walks back to the teammate", not call("go_to", target="teammate")[1])
call("follow", on=True)
call("see", turn=0)
print("AGENT", "OK" if not failures else f"FAILED {failures}")
sys.exit(1 if failures else 0)
