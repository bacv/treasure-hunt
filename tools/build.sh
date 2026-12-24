#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=${WORK:-$PWD/.work}
SIZE=${SIZE:-2048}
SPP=${SPP:-256}
FONT=${FONT:-/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf}
PY=${PY:-python3}
BL="blender -b --factory-startup --python-use-system-env"
step=${1:-all}
[[ $step == all || $step == world ]] && {
  $PY tools/textures.py game/textures "$FONT"
  $BL -P tools/world.py -- "$WORK" | grep -E "UV2|TRIS|Error|Traceback|line" || true
  $BL -P tools/actor.py | grep -E "Error|Traceback|line" || true
}
[[ $step == all || $step == bake ]] && { $BL -P tools/bake.py -- "$WORK" "$SIZE" "$SPP" | grep -E "BAKE|VOLUME|TOTAL|Error|Traceback|line" || true; }
[[ $step == all || $step == compose || $step == bake ]] && $PY tools/compose.py "$WORK" game/light 1.0 5.0
exit 0
