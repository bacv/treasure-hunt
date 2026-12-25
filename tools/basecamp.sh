#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
BASECAMP=${BASECAMP:?path of a Basecamp app-standalone-portable build}
MODULES=${MODULES:?folder with the installed delivery_module and its RLN modules}
mkdir -p .work/modules/modules
nix build --accept-flake-config .#install-portable -o .work/app
nix build --accept-flake-config .#module-portable -o .work/module
for module in .work/module/modules/treasure_hunt "$MODULES"/*; do
  ln -sfn "$(readlink -f "$module")" ".work/modules/modules/$(basename "$module")"
done
if [[ ${1:-} == test && -z ${GLASSWORKS_DELIVERY_CONFIG:-} ]]; then
  export GLASSWORKS_DELIVERY_CONFIG=$PWD/tools/private-node.json
fi
user=$(mktemp -d "$PWD/.work/user.XXXXXX")
trap 'rm -rf "$user"' EXIT
cat > .work/launch.sh <<E
#!/usr/bin/env bash
unset LIBGL_DRIVERS_PATH __EGL_VENDOR_LIBRARY_DIRS PYTHONPATH
export LD_LIBRARY_PATH="${BASECAMP_LIBRARY_PATH:-}"
exec "$BASECAMP/bin/LogosBasecamp" --module "$PWD/.work/app" --modules-dir "$PWD/.work/modules" --user-dir "$user" "\$@"
E
chmod +x .work/launch.sh
if [[ ${1:-} == test ]]; then
  export QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1
  node app/tests/play.mjs --ci "$PWD/.work/launch.sh" --verbose
else
  .work/launch.sh
fi
