# Progress

Updated 2026-12-25 00:40 EST. Deadline 2026-12-25 05:58 EST.

Work is on `master`. `world` is the same commit.

## Done
- Milestones 1 and 2: `reports/milestone-1.md`, `reports/milestone-2.md`.
- Milestone 3 in part: two players over the released `delivery_module` 0.4.2 (`tools/net.sh`), and the app in the portable
  Basecamp build (`tools/basecamp.sh test`).
- After report 2: a palette for every room, an eye that adapts to the light, a hand lamp, settings that are kept, quality
  levels, notes moved to clear wall, stuck games are closed, a test with real key presses and mouse moves.
- One module for work, claims, chat and presence: `module/rust-lib/core`, with the relay rules.
- Organiser relay from the claims topic to the channel and back as signed verdicts: `chain/`, `docs/logos.md`.
- Requests from the user during the evening: `reports/playtest.md`. Stones and breaking windows, an AI agent as a player and
  guide over MCP, an old forest with a creek and two camps. The user wants features first and polish later.

## Doing
- Rule from the user: the player chooses what to claim, because claims cost gas. The answer comes only after the claim. Done
  in the game and the Rust core.
- Decision of the user: every player posts and pays through `blockchain_module`. A claim was
  posted that way on a local chain from a script. The game does it
  too, tested on a local chain with `tools/pay.sh`. The organiser reading claims from the chain is not tested with it yet. Design in `docs/design.md`.
  The relay of k-op2 is no longer needed for posting; its reading and judging side is.
- k-fb1: frame times with the forest on an Intel HD 4600.

## Next
- Post claims from `treasure_hunt` through `blockchain_module`, first on a local chain with test funds. Then the hunt from
  claim to verdict through the chain, and report 3.
- Report 4 with the final packages.

## Blockers and limits
- No GPU on this machine: all pictures are drawn by the CPU, a few frames per second. k-fb1 measures on an Intel HD 4600.
- About 5 GB of disk are free here. `tools/net.sh` needs 1 GB while it runs, and cleans up.
- No macOS machine: nothing is tested there.

## How to rebuild
- `. ~/.local/opt/th-tools/env.sh` puts Blender and Godot on the path on this machine.
- `tools/build.sh all` makes textures, geometry and light. `SIZE` and `SPP` set the quality.
- `tools/publish.sh` chooses the treasure and signs the hunt. Its secrets are in `.work/`, which is not in git: keep
  `.work/secret` and `.work/organiser` (or set `HUNT_KEYS` to a directory outside the repo), or nobody can prove who runs the hunt.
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
- Extra things that travel between players (stones, panes, the agent) ride in the `extra` field of the move message.
- After changing geometry: `tools/build.sh all`, then `--run=spots` (notes) and `--run=nav` (paths of the agent).
