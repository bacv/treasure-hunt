# World generation and PoW

Test: `tools/test_gen.sh` (needs Godot 4 on PATH or `GODOT`).

## Use

- `WorldGen.generate(WorldGen.DEFAULT_SEED)` returns rooms, doors, items, greenery and hint spots. Units are integer decimetres, Godot axes (x east, z south, y up). `WorldGen.metres(pos)` converts.
- Item `pos` is the bottom centre, `size` is `[w, h, d]` before `yaw` (quarter turns). `WorldGen.footprint(item)` gives the floor rectangle. `on` names the item underneath a stacked one.
- `Worker.new()`, `request(item.hash, world.pow_iterations)` on inspect, poll `progress` and `result`, `cancel` to pause, `stop()` before exit. All workers in a process share one lock, so hashing never uses more than one core.
- `Chain.snapshot` and `restore` keep partial work across restarts.
- `Hints.publish(world, secret)` is run by the organiser: it returns the world digest, the commitment and the hint texts per spot. The secret (32 characters or more) never ships with the game.
- A player checks a result with `Hints.is_treasure(digest, commitment, result)`.

`th/item/v1`: SHA-256 over version, iterations, seed, id, kind, colour, mark, position and yaw.
`th/pow/v1`: iterated SHA-256 of the 32 byte item hash, then one domain-separated SHA-256.

## Can the hunt be solved

Test: `timeout 600 godot --headless --path game --script res://tests/test_solve.gd` (about 50 s, exit code 1 on failure). It reads the note texts as a player would, without the clue data, and checks that they leave exactly the treasure: every item and 2200 secrets on the default world, 200 other seeds, and the published `game/hunt.json`. It never prints the published answer. It also checks that rooms connect, that the compass words agree with the sun in `look.gd`, and that the announcement stays under 4096 bytes (largest seen: 1815). `--run=walk` checks the real geometry.

What one note gives away on the default world (217 items, each taken once as the treasure):

| Note | Items left, average | Least to most | Ruled out |
|---|---|---|---|
| Room | 17.8 | 9 to 32 | 91.8 % |
| Kind | 19.1 | 2 to 38 | 91.2 % |
| Colour | 31.9 | 21 to 36 | 85.3 % |
| Mark | 37.8 | 26 to 48 | 82.6 % |
| Sunrise or sunset half | 112.5 | 112 to 113 | 48.2 % |
| North star half | 114.6 | 112 to 117 | 47.2 % |

- 5.9 of the 30 notes are clues. The best 2.7 of them are enough on average; in random order it takes 4.1 clues, or 18.3 notes with the idle ones. This assumes a player who knows every item in the world.
- A half clue is left out when the treasure is within 0.5 m of that middle line (19 of 217 items, 8.8 %). Other items that close to the line count as being in both halves.
- A counting clue is added when look-alikes remain (2 of 217 items). It counts along a direction in which the treasure is at least 0.5 m from each of them: from the sunset side, else from the north star, else from the floor up, else with a rule for stacks or for items level with each other.
- The sun stands 26 degrees west of south, so the sunset side is to the right of the sun, not straight under it.

## What a cheater can still do

- The source and seed give every item hash, so all PoWs can be computed without playing. At 6,000,000 iterations one item takes about 3 s on an i7-4770 core, and about 220 items take about 11 minutes. Native code or several cores are faster.
- The hint texts come from tables in the source, so a script can map them back to the treasure item without solving riddles.
- A result posted to the channel is public: others can copy the treasure result once it appears. Claim rules must handle first-poster order.
- Changing this needs hand-written hints and far more iterations, or a secret held by a server.

## Choices to confirm

- `DEFAULT_SEED` is `glassworks-1`, `DEFAULT_ITERATIONS` is 6,000,000.
- The furnace hall only connects to other rooms through its east gate, and to the yard by climbing a south window, to match `world.glb`.
- `HALL_RESERVED` keeps generated items clear of the fixed props in `world.glb`. Rooms east of the hall overlap the outdoor scenery baked into that model.
