#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
BIN=${BIN:-$PWD/.work/target/release}
store=$(mktemp -d "$PWD/.work/players.XXXXXX")
port=${PORT:-7718}
data=${XDG_DATA_HOME:-$HOME/.local/share}/godot/app_userdata/Glassworks
[[ $(uname) == Darwin ]] && data=$HOME/Library/Application\ Support/Godot/app_userdata/Glassworks
"$BIN/glassworks-local" game/hunt.json "$store" Ada,Bruno - \
  godot --path game --audio-driver "${AUDIO:-Dummy}" --resolution "${SIZE:-960x540}" -- --run=witness --role={name} --agent="$port:Ada" --quality=low > .work/agent-game.log 2>&1 &
game=$!
trap 'kill $game 2>/dev/null || true' EXIT
for _ in $(seq 90); do
  [[ -s $data/agent.key ]] && break
  sleep 1
done
python3 tools/agent.py "http://127.0.0.1:$port/mcp" "$data/agent.key" .work/agent
for _ in $(seq 60); do
  grep -qE "^(PASS|FAIL) " .work/agent-game.log && break
  sleep 1
done
grep -E "WITNESS|PASS|FAIL" .work/agent-game.log
