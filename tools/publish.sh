#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CLI=${CLI:-$PWD/.work/target/release/glassworks-cli}
mem=${MEM_KIB:-32768}
steps=${STEPS:-400}
keys=${HUNT_KEYS:-$PWD/.work}
umask 077
mkdir -p .work "$keys"
random() { od -An -tx1 -N32 /dev/urandom | tr -d ' \n'; }
[[ -s $keys/organiser ]] || random > "$keys/organiser"
random > "$keys/secret.new"
HUNT_SECRET=$(< "$keys/secret.new") godot --headless --path game --script ../tools/publish.gd -- "$PWD/.work/answer"
mapfile -t lines < .work/answer
"$CLI" announce "$(< "$keys/organiser")" "${lines[0]}" "${lines[1]}" "${lines[2]}" "$mem" "$steps" "${lines[@]:3}" > .work/both
sed -n 1p .work/both > .work/announcement
sed -n 2p .work/both > "$keys/answer.json.new"
rm .work/both
size=$(stat -c %s .work/announcement 2>/dev/null || stat -f %z .work/announcement)
if ((size > 4097)); then
  echo "the announcement is $size bytes, the limit is 4096" >&2
  exit 1
fi
mv "$keys/answer.json.new" "$keys/answer.json"
mv "$keys/secret.new" "$keys/secret"
python3 - "$("$CLI" pubkey "$(< "$keys/organiser")")" <<'E'
import json
import sys
from pathlib import Path

hunt = {"organiser": sys.argv[1], "announcement": Path(".work/announcement").read_text().strip()}
Path("game/hunt.json").write_text(json.dumps(hunt) + "\n")
E
chmod 644 game/hunt.json
echo "published $size bytes"
