import json
import os
import subprocess
import sys
import time
from pathlib import Path

G = Path(__file__).resolve().parent.parent
CLI = G / ".work/target/release/glassworks-cli"
WALLET = "39e16b432574571a6bcd8ee36e370589641bd9f35367f6f97a972453c46c3225"


def chain(method, *args):
    out = subprocess.run([G / "tools/chain.sh", "call", method, *args], capture_output=True, text=True)
    lines = [q for q in out.stdout.splitlines() if q.startswith("{")]
    if not lines:
        raise SystemExit(f"{method}: {out.stdout[-400:]} {out.stderr[-600:]}")
    r = json.loads(lines[-1]).get("result", {})
    if not r.get("success"):
        raise SystemExit(f"{method} failed: {json.dumps(r)[:900]} {lines[-1][:300]}")
    v = r["value"]
    return json.loads(v) if isinstance(v, str) and v[:1] in "{[" else v


def cli(*args, stdin=None):
    r = subprocess.run([CLI, *args], capture_output=True, text=True, input=stdin)
    if r.returncode:
        raise SystemExit(f"{args[0]}: {r.stderr}")
    if r.stderr.strip():
        print(r.stderr.strip())
    return r.stdout.strip()


run = G / ".work/chain"
hunt = json.loads(json.loads(json.loads((G / "game/hunt.json").read_text())["announcement"])["b"])
claim = run / "claim.json"
item = sys.argv[1] if len(sys.argv) > 1 else "ab" * 32
claim.write_text(cli("claim", os.urandom(32).hex(), hunt["world"], hunt["seed"], hunt["treasure"], item, "64", "4"))
print("claim", claim.stat().st_size, "bytes")
seed = os.urandom(32).hex()
before = int(chain("wallet_get_balance", WALLET))
request = cli("fund", seed, WALLET, str(claim), "1000000")
funded = chain("wallet_fund_tx", request)
print("paid by the wallet, ops", [q["opcode"] for q in funded["funded_tx"]["ops"]], "fork digest", funded["funded_tx"].get("fork_digest"))
tx = cli("sign", seed, WALLET, str(claim), stdin=json.dumps(funded))
sent = chain("submit_signed_transaction", tx)
print("submitted", sent)
start, seen = time.time(), False
channel = funded["funded_tx"]["ops"][0]["payload"]["channel_id"]
while time.time() - start < 420:
    out = subprocess.run([G / "tools/chain.sh", "call", "get_channel_state", channel], capture_output=True, text=True).stdout
    if '"success":true' in out and not seen:
        seen = True
        print(f"in a block after {time.time() - start:.0f} s")
        print("fee", before - int(chain("wallet_get_balance", WALLET)))
    info = chain("get_cryptarchia_info")
    if seen:
        blocks = json.dumps(chain("get_blocks", "0", str(info["lib_slot"])))
        if claim.read_text().encode().hex() in blocks:
            print(f"final after {time.time() - start:.0f} s, claim read back from the block")
            sys.exit()
    time.sleep(5)
print("NOT FINAL", "seen" if seen else "never in a block", info)
sys.exit(1)
