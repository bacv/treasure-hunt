#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
BIN=${BIN:-$PWD/.work/target/release}
store=$(mktemp -d "$PWD/.work/players.XXXXXX")
organiser=-
[[ -s .work/organiser ]] && organiser=$(< .work/organiser):$PWD/.work/answer.json
extra=()
[[ ${1:-} == test ]] && extra=(--run=meet --role={name} --out="$PWD/.work/meet")
[[ ${1:-} == test && $organiser != - ]] && extra+=(--board=1)
[[ ${1:-} == solve ]] && export PLAYERS=Ada HUNT_SECRET=$(< .work/secret) && extra=(--run=solve --out="$PWD/.work/solve")
"$BIN/glassworks-local" game/hunt.json "$store" "${PLAYERS:-Ada,Bruno}" "$organiser" \
  godot --path game --audio-driver Dummy --resolution "${SIZE:-960x540}" -- "${extra[@]}"
