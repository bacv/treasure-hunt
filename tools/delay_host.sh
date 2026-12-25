#!/usr/bin/env bash
set -euo pipefail
kit=$(realpath "$1") run=$2 role=$3 seconds=$4
mkdir -p "$run/home" "$run/ctl/modules"
run=$(realpath "$run")
ctl() { HOME="$run/home" "$kit/logosctl" --config-dir "$run/ctl" "$@"; }
finish() {
  ctl call treasure_hunt quit > /dev/null 2>&1 || true
  ctl daemon stop > /dev/null 2>&1 || true
  cp "$run/ctl/logs/daemon.log" "$run/daemon.log" 2> /dev/null || true
  rm -rf "$run/ctl" "$run/home"
}
trap finish EXIT
cp -al "$kit"/modules/. "$run/ctl/modules/"
rm -rf "$run/ctl/modules/treasure_hunt"
cp -r "$kit/${MODULE:-modules/treasure_hunt}" "$run/ctl/modules/treasure_hunt"
game="$run/ctl/modules/treasure_hunt/game"
mkdir -p "$game"
cp "$run/hunt.json" "$game/hunt.json"
cat > "$game/godot" <<S
#!/bin/sh
while [ "\$1" != -- ]; do shift; done
exec "$kit/godot" --headless --path "$kit/${GAME:-game}" "\$@"
S
chmod +x "$game/godot"
export XDG_DATA_HOME="$run/home/data" XDG_CONFIG_HOME="$run/home/config" XDG_CACHE_HOME="$run/home/cache"
export GLASSWORKS_GAME_ARGS="--run=delay --role=$role --out=$run/track --seconds=$seconds"
[[ -s $run/delivery.json ]] && export GLASSWORKS_DELIVERY_CONFIG="$run/delivery.json"
if [[ -n ${CLOCK_SHIFT:-} ]]; then
  export CLOCK_SHIFT LD_PRELOAD="$kit/shim/shift.so"
fi
ctl daemon start --detach > "$run/start.log" 2>&1
sleep 2
ctl module load treasure_hunt >> "$run/start.log" 2>&1 || true
ctl call treasure_hunt launch >> "$run/start.log" 2>&1
if [[ -n ${ENTRY:-} ]]; then
  for _ in $(seq 40); do
    ctl call delivery_module getNodeInfo PeerId > "$run/peer.new" 2>&1 && grep -q 16Uiu "$run/peer.new" && break
    sleep 0.5
  done
  grep -o '16Uiu[A-Za-z0-9]*' "$run/peer.new" | head -1 > "$run/peer"
fi
for _ in $(seq $((seconds + 300))); do
  grep -q ' end$' "$run/track" 2> /dev/null && break
  sleep 1
done
sleep 8
grep -q ' end$' "$run/track"
