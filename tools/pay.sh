#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${LOGOSCTL:?path of logosctl}" "${PACKAGES:?folder with the .lgx files of the game}"
: "${NODE_SOURCE:?checkout of logos-blockchain}" "${BLOCKCHAIN_LGX:?folder with blockchain_module-0.4.4.lgx}"
mkdir -p .work
export CHAIN=$(mktemp -d "$PWD/.work/pay.XXXXXX")
ctl() {
  HOME="$CHAIN/home" "$LOGOSCTL" --config-dir "$CHAIN/host" "$@"
}
finish() {
  ctl call treasure_hunt quit > /dev/null 2>&1 || true
  tools/chain.sh stop > /dev/null 2>&1 || true
  find "$CHAIN/host/modules" "$CHAIN/host/plugins" "$CHAIN/host/cache" "$CHAIN/home" "$CHAIN/node" -delete 2> /dev/null || true
}
trap finish EXIT
export GLASSWORKS_GAME_ARGS="--run=pay --quality=low"
export GLASSWORKS_DELIVERY_CONFIG="$CHAIN/delivery.json"
echo '{"mode": "Core", "messagingOverrides": {"clusterId": 198, "numShardsInCluster": 8, "tcp-port": 61011, "entryNodes": [], "discv5Discovery": false, "nat": "none", "rln-relay": false, "mix": false}}' > "$GLASSWORKS_DELIVERY_CONFIG"
tools/chain.sh start
ctl install --dir "$PACKAGES" -y > "$CHAIN/install"
ctl module load treasure_hunt
ctl call treasure_hunt launch
for _ in $(seq "${WAIT:-240}"); do
  [[ $(ctl call treasure_hunt status) == *'closed'* ]] && break
  sleep 1
done
grep -hE "PASS|FAIL|DONE|SCRIPT ERROR|treasure_hunt:" "$CHAIN"/host/logs/daemon.log || true
echo "logs in $CHAIN"
grep -q "PAY DONE" "$CHAIN"/host/logs/daemon.log && ! grep -q "FAIL " "$CHAIN"/host/logs/daemon.log
