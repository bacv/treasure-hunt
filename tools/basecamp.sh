#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
BASECAMP=${BASECAMP:?path of a Basecamp standalone build}
mkdir -p .work
nix build --accept-flake-config .#install -o .work/app
nix build --accept-flake-config .#module -o .work/module
user=$(mktemp -d "$PWD/.work/user.XXXXXX")
trap 'rm -rf "$user"' EXIT
cat > .work/launch.sh <<E
#!/usr/bin/env bash
unset LD_LIBRARY_PATH LIBGL_DRIVERS_PATH __EGL_VENDOR_LIBRARY_DIRS PYTHONPATH
exec "$BASECAMP/bin/LogosBasecamp" --module "$PWD/.work/app" --modules-dir "$PWD/.work/module" --user-dir "$user" "\$@"
E
chmod +x .work/launch.sh
if [[ ${1:-} == test ]]; then
  export QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1
  node app/tests/play.mjs --ci "$PWD/.work/launch.sh" --verbose
else
  .work/launch.sh
fi
