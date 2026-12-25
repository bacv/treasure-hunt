#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
look=${1:-baked}
only=${2:-}
size=${3:-1280x720}
out=${4:-$PWD/reports/m1/$look}
if [ -z "${DISPLAY:-}" ]; then
  echo "needs a display (Xvfb works)" >&2
  exit 1
fi
godot --path game --import --headless > /dev/null 2>&1 || true
godot --path game --audio-driver Dummy --disable-vsync --resolution "$size" -- --look="$look" --shots="$out" --only="$only" ${QUALITY:+--quality=$QUALITY} ${LAMP:+--lamp=1} ${CLEAN:+--clean=1} ${WIND:+--wind=$WIND} 2>&1 | grep -vE "^(Godot|Vulkan|OpenGL|$)"
