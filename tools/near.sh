#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
BIN=${BIN:-$PWD/.work/target/release}
net=${NET:-10.9.0}
seconds=${SECONDS_RUN:-20}
rate=${RATE:-20}
feed=${FEED:-50}
run=$(mktemp -d "${TMPDIR:-/tmp}/near.XXXXXX")
export BIN net seconds rate feed run NETEM=${NETEM:-}
unshare -Urn bash -euo pipefail <<'E'
ip link set lo up
unshare -n sleep $((seconds + 30)) &
other=$!
sleep 0.3
ip link add v0 type veth peer name v1 netns $other
there() { nsenter -t $other -n --preserve-credentials "$@"; }
sysctl -qw net.ipv6.conf.all.disable_ipv6=1 || true
there sysctl -qw net.ipv6.conf.all.disable_ipv6=1 || true
ip addr add $net.1/24 dev v0
ip link set v0 up
there ip link set lo up
there ip addr add $net.2/24 dev v1
there ip link set v1 up
ip route add default via $net.2
there ip route add default via $net.1
[[ -n $NETEM ]] && tc qdisc add dev v0 root netem $NETEM && there tc qdisc add dev v1 root netem $NETEM
there "$BIN/glassworks-cli" near game/hunt.json "$run/b" Bruno "$seconds" "$rate" "$feed" > "$run/b.out" 2>&1 &
"$BIN/glassworks-cli" near game/hunt.json "$run/a" Ada "$seconds" "$rate" "$feed" || true
wait %2 || true
cat "$run/b.out"
echo "packets sent on the link: $(awk '/v0:/ {print $11}' /proc/net/dev) and $(there awk '/v1:/ {print $11}' /proc/net/dev)"
kill $other
E
rm -rf "$run"
