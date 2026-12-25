# Progress

Updated 2026-12-25 12:25 EST. The second run ends at 13:16 EST.

Work is on `master`. `world` is the same commit.

## Done
- Milestones 1, 2 and 3: `reports/milestone-1.md`, `reports/milestone-2.md`, `reports/milestone-3.md`.
- After report 2: a palette for every room, an eye that adapts to the light, a hand lamp, settings that are kept, quality
  levels, notes moved to clear wall, stuck games are closed, a test with real key presses and mouse moves.
- One module for work, claims, chat and presence: `module/rust-lib/core`, with the rules of the judge.
- Organiser judge: claims read from the chain, signed verdicts over messaging: `chain/`, `docs/logos.md`.
- Players on one local network send each other positions directly, 20 a second, signed; messaging stays for chat,
  claims, players elsewhere and as the fallback: `docs/logos.md`, "Direct path on a local network".
- Requests from the user during the evening: `reports/playtest.md`. Stones and breaking windows, an AI agent as a player and
  guide over MCP, an old forest with a creek and two camps. The user wants features first and polish later.

- No wall, rail or pipe cuts through an item any more: 12 items were moved by up to 0.85 m (`MOVED` in `world_gen.gd`), and
  `--run=walk` passes. The world changed with that, so the hunt was signed again and has a new treasure.
- Puddles indoors mirror bright windows, and walls have dirt runs, damp feet and stains. The reflection is a trick: it draws
  a row of panes where the room is bright, not the real windows.

## Doing
- Milestones 5 (great halls, rooftops) and 6 (polishing) are done, `reports/milestone-5.md` and `reports/milestone-6.md`.
- Missing: frame times on a graphics card since the new halls, the judge of this version on a real node, a person playing.
- For the user to decide: items and notes in the new halls (needs a new signed hunt), and whether claims should take two
  steps so nobody can copy them (probably a second fee).

## Next
- The game and the judge in one run with the newest claim format, on a local chain. The claim fixes were merged before
  this, so use test money only.
- A second review of how the judge counts sent verdicts (`8986e5b`).
- Open findings in `docs/claim-review.md`, and the user's decision about a prize.

## Blockers and limits
- No GPU on this machine: all pictures are drawn by the CPU, a few frames per second. Frame rates are measured on
  another machine with an Intel HD 4600.
- Disk space is short here. `tools/net.sh` needs 1 GB while it runs, and cleans up.
- No macOS machine: nothing is tested there.

## How to rebuild
- Blender 4.3 and Godot 4.8 must be on the path.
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
