#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${LOGOSCTL:?path of logosctl}"
run=${CHAIN:-$PWD/.work/chain}
ctl() {
  HOME="$run/home" "$LOGOSCTL" --config-dir "$run/host" "$@"
}
case ${1:-} in
  start)
    : "${NODE_SOURCE:?checkout of logos-blockchain}" "${BLOCKCHAIN_LGX:?folder with blockchain_module-0.4.4.lgx}"
    mkdir -p "$run/home" "$run/node/era/schedule"
    for file in standalone-deployment-config.yaml standalone-node-config.yaml era/schedule/0.yaml; do
      git -C "$NODE_SOURCE" show "0.4.4:nodes/node/$file" > "$run/node/$file"
    done
    sed -i.bak -e 's/0\.0\.0\.0/127.0.0.1/g' -e "s#folder_name: ./db#folder_name: $run/node/db#" \
      -e "s#base_folder: ./state#base_folder: $run/node/state#" -e "s#directory: \.#directory: $run/node#" \
      -e "s/127\.0\.0\.1:8080/127.0.0.1:${API_PORT:-18080}/" "$run/node/standalone-node-config.yaml"
    ctl daemon start --detach
    ctl install --dir "$BLOCKCHAIN_LGX" -y
    ctl module load blockchain_module
    ctl call blockchain_module start "$run/node/standalone-node-config.yaml" "$run/node/standalone-deployment-config.yaml"
    ;;
  call)
    shift
    ctl call blockchain_module "$@"
    ;;
  stop)
    ctl call blockchain_module stop || true
    ctl daemon stop
    ;;
  *)
    echo "usage: tools/chain.sh start | call <method> [argument]... | stop" >&2
    exit 1
    ;;
esac
