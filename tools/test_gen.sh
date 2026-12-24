#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/game"
ln -s "$root/game/scripts" "$work/game/scripts"
ln -s "$root/game/tests" "$work/game/tests"
printf 'config_version=5\n' > "$work/game/project.godot"
log=$work/log
status=0
"${GODOT:-godot}" --headless --path "$work/game" --script res://tests/test_gen_pow.gd -- "$@" 2>&1 | tee "$log" || status=$?
if grep -qE "SCRIPT ERROR|Parse Error" "$log"; then
	status=1
fi
exit $status
