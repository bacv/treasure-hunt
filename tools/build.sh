#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=${WORK:-$PWD/.work/bake}
SIZE=${SIZE:-2048}
SPP=${SPP:-96}
SUN=${SUN:-7.0}
FONT=${FONT:-/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf}
PY=${PY:-python3}
BL="blender -b --factory-startup --python-use-system-env --python-exit-code 1"
step=${1:-all}
mkdir -p "$WORK"
if [[ $step == all || $step == world ]]; then
  godot --headless --path game --script ../tools/plan.gd -- "$PWD/game/world/plan.json"
  $PY tools/textures.py game/textures "$FONT"
  $PY tools/leaves.py game/textures
  $BL -P tools/world.py -- "$WORK" | grep -E "UV2|TRIS"
  $BL -P tools/actor.py > /dev/null
  godot --headless --path game --import > /dev/null 2>&1
fi
if [[ $step == all || $step == bake ]]; then
  $BL -P tools/bake.py -- "$WORK" "$SIZE" "$SPP" | grep -E "BAKE|VOLUME|TOTAL"
fi
if [[ $step == all || $step == bake || $step == compose ]]; then
  $PY tools/compose.py "$WORK" game/light 1.0 "$SUN"
  $PY tools/imports.py
  godot --headless --path game --import > /dev/null 2>&1
fi
