# Progress

Updated 2026-12-24 18:40 EST. Deadline 2026-12-25 05:58 EST.

## Done
- Godot 4.8 Forward+ runs here on llvmpipe (software), so screenshots are real but slow (about 0.35 s per frame at 960x540).
- Light pipeline: Blender Cycles (CPU) bakes sun, bounce and sky separately; `tools/compose.py` denoises and mixes them.
- Look-test hall and yard with a walking, jumping, climbing character: `game/`.
- Proven in Basecamp: the `glassworks` app opens in the real sandbox, Play starts Godot from the Rust module `treasure_hunt`,
  and the game reports back. Rerun with `BASECAMP=<standalone build> LOGOS_QT_MCP=<logos-qt-mcp build> tools/basecamp.sh test`.

## Doing
- Put the real game in place of `hello/` in the package.
- Look test: high quality bake, comparison with real-time light and PS1 shading.

## Next
- `reports/milestone-1.md`.

## How the game runs in Basecamp
- An app's QML may import only QtQuick, QtQml, QtCore and two Qt.labs modules, and may not load native plugins.
  So neither QtQuick3D nor an embedded Godot can run in the view.
- `app/` (package `glassworks`) is a small QML launcher with a C++ backend. It depends on `module/` (package
  `treasure_hunt`), which starts Godot as its own window and talks to it over a local socket with a one-time token.
- The `.lgx` format keeps executable bits. Godot is shipped as released, unmodified, so the macOS signature stays valid
  (not tested on macOS).

## Conventions for everyone who adds content
- Blender is Z up, Godot is Y up: Blender (x, y, z) is Godot (x, z, -y).
- Every texture kind is a file in `game/textures`; every mesh surface is named in `game/world/slots.json`.
- Static geometry is lit by light maps. Anything placed at run time (items, players) uses
  `game/shaders/actor.gdshader`, which reads the baked light volumes, and casts a real shadow into the sun patches.
- The world is baked, so room geometry is generated at build time from the world seed. Items, hints, hashes and the
  treasure are chosen at run time from the seed.
- Tools: `~/.local/opt/th-tools/env.sh` on this machine puts Blender and Godot on the path. `tools/build.sh` rebuilds the
  world and light, `tools/shoot.sh <look> [views] [size]` takes screenshots.
