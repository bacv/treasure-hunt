#!/usr/bin/env bash
set -euo pipefail
out=$1
shift
inputs=()
chain=
joined=
i=0
for image in "$@"; do
  inputs+=(-i "$image")
  chain+="[$i:v]scale=800:450:force_original_aspect_ratio=increase,crop=800:450,setsar=1[v$i];"
  joined+="[v$i]"
  i=$((i + 1))
done
ffmpeg -v error -y "${inputs[@]}" -filter_complex "$chain${joined}concat=n=$i:v=1:a=0,tile=2x$(((i + 1) / 2))" -frames:v 1 "$out"
