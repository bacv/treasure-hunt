# Progress

Updated 2026-12-24 19:25 EST. Deadline 2026-12-25 05:58 EST.

Work is on branch `world`, in the worktree `~/code/logos/treasure-hunt-world`. It replaces `master` once its light is baked.

## Done
- Milestone 1: `reports/milestone-1.md`.
- Basecamp starts the game from the Rust module on Linux arm64. Rerun with
  `BASECAMP=<standalone build> LOGOS_QT_MCP=<logos-qt-mcp build> tools/basecamp.sh test`.
- The whole building: 13 rooms and the yard are built from k-op1's seeded plan by `tools/world.py`, `rooms.py`, `pieces.py`
  and `items.py`. 217 items can be inspected, 30 hints are on the walls.
- Game checks: `godot --headless --path game --fixed-fps 60 -- --run=drill`, all pass.
- One module for work (Argon2, one core), signed claims, chat and presence: `module/rust-lib/core`, 36 tests with the relay rules.
- Two real game clients meet, talk, work an item and post a claim: `tools/meet.sh test` (no Logos network yet).
- Organiser relay from the claims topic to the channel and back as signed verdicts: `chain/`, `docs/logos.md`.
- Sound, notebook, menu with the all-or-none posting switch and the PS1 look.

## Doing
- Draft light bake of the full building, then fix what looks wrong, then the high quality bake.
- Building `delivery_module` here from source, to test over the real Logos messaging module.

## Next
- Two Basecamp or logoscore instances with `delivery_module` talking to each other.
- Report 2 (gameplay) after the full building is lit and checked in screenshots.
- x86_64 packages (k-fb1), reachability of items (k-op1).
- Rebuild the module package and repeat the relay run with it, see "Not run" in `docs/logos.md`.

## Blockers and limits
- No GPU on this machine: all pictures are drawn by the CPU, a few frames per second.
- No macOS machine: nothing is tested there.

## How to rebuild
- `. ~/.local/opt/th-tools/env.sh` puts Blender and Godot on the path on this machine.
- `tools/build.sh all` makes textures, geometry and light. `SIZE` and `SPP` set the quality.
- `tools/publish.sh` chooses the treasure and signs the hunt. Its secrets are in `.work/`, which is not in git: keep
  `.work/secret` and `.work/organiser`, or nobody can prove who runs the hunt.
- `tools/meet.sh` starts two players locally. `tools/shoot.sh baked <views>` takes pictures.

## How the game runs in Basecamp
- An app's QML may import only QtQuick, QtQml, QtCore and two Qt.labs modules, and may not load native plugins.
  So neither QtQuick3D nor an embedded Godot can run in the view.
- `app/` (package `glassworks`) is a small QML launcher with a C++ backend. It depends on `module/` (package
  `treasure_hunt`), which starts Godot as its own window and talks to it over a local socket with a one-time token.

## Conventions
- Blender is Z up, Godot is Y up: Blender (x, y, z) is Godot (x, z, -y).
- Every texture kind is a file in `game/textures`; every mesh surface is named in `game/world/slots.json`.
- `game/world/plan.json` comes from `tools/plan.gd`. Change the seed in `world_gen.gd`, then rebuild everything.
- The world is baked. Notes and players at run time use `game/shaders/actor.gdshader`, which reads the light volumes.
