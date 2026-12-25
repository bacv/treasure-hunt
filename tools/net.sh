#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${LOGOSCTL:?path of logosctl}" "${PACKAGES:?folder with the .lgx files}"
run=$(mktemp -d "$PWD/.work/net.XXXXXX")
port=${PORT:-61001}
players=(Ada Bruno)
ctl() {
  local who=$1
  shift
  HOME="$run/home-$who" "$LOGOSCTL" --config-dir "$run/$who" "$@"
}
finish() {
  for who in "${players[@]}"; do
    ctl "$who" call treasure_hunt quit > /dev/null 2>&1 || true
    ctl "$who" daemon stop > /dev/null 2>&1 || true
    find "$run/$who/modules" "$run/$who/plugins" "$run/$who/cache" "$run/home-$who" -delete 2> /dev/null || true
  done
}
trap finish EXIT
config() {
  python3 - "$@" <<'E'
import json
import sys

port, entry = int(sys.argv[1]), sys.argv[2:]
print(json.dumps({"mode": "Core", "messagingOverrides": {
    "logLevel": "INFO", "clusterId": 198, "numShardsInCluster": 8, "tcp-port": port,
    "entryNodes": entry, "discv5Discovery": False, "nat": "none", "rln-relay": False, "mix": False}}))
E
}
field() {
  python3 -c 'import json, sys; v = json.load(sys.stdin)["result"]; print(v["value"] if isinstance(v, dict) and "value" in v else v)'
}
entry=()
for i in 0 1; do
  who=${players[i]}
  mkdir -p "$run/home-$who"
  config $((port + i)) "${entry[@]}" > "$run/$who.json"
  export GLASSWORKS_DELIVERY_CONFIG="$run/$who.json"
  export GLASSWORKS_GAME_ARGS="--run=meet --role=$who --out=$run"
  ctl "$who" daemon start --detach
  ctl "$who" install --dir "$PACKAGES" -y > "$run/$who.install"
  ctl "$who" module load treasure_hunt
  ctl "$who" call treasure_hunt launch
  for _ in $(seq 60); do
    state=$(ctl "$who" call treasure_hunt status | field)
    [[ $state == *'"link":"online"'* || $state == *'"link":"waiting'* ]] && break
    sleep 1
  done
  echo "$who $state"
  if ((i == 0)); then
    id=$(ctl "$who" call delivery_module getNodeInfo PeerId | field)
    entry=("/ip4/127.0.0.1/tcp/$port/p2p/$id")
    echo "entry ${entry[0]}"
  fi
done
for _ in $(seq "${WAIT:-240}"); do
  a=$(ctl Ada call treasure_hunt status | field)
  b=$(ctl Bruno call treasure_hunt status | field)
  [[ $a == *'"game":"closed"'* && $b == *'"game":"closed"'* ]] && break
  sleep 1
done
echo "Ada $a"
echo "Bruno $b"
grep -hE "PASS|FAIL|DONE|treasure_hunt:" "$run"/*/logs/daemon.log || true
echo "logs in $run"
! grep -qhE "FAIL " "$run"/*/logs/daemon.log && [[ $(cat "$run"/*/logs/daemon.log | grep -cE "DONE ") -eq 2 ]]
