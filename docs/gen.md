# World generation and PoW

Test: `tools/test_gen.sh` (needs Godot 4 on PATH or `GODOT`).

## Use

- `WorldGen.generate(WorldGen.DEFAULT_SEED)` returns rooms, doors, items, greenery and hint spots. Units are integer decimetres, Godot axes (x east, z south, y up). `WorldGen.metres(pos)` converts.
- Item `pos` is the bottom centre, `size` is `[w, h, d]` before `yaw` (quarter turns). `WorldGen.footprint(item)` gives the floor rectangle. `on` names the item underneath a stacked one.
- `Worker.new()`, `request(item.hash, world.pow_iterations)` on inspect, poll `progress` and `result`, `cancel` to pause, `stop()` before exit. All workers in a process share one lock, so hashing never uses more than one core.
- `Chain.snapshot` and `restore` keep partial work across restarts.
- `Hints.publish(world, secret)` is run by the organiser: it returns the world digest, the commitment and the hint texts per spot. The secret (32 characters or more) never ships with the game.
- `Hints.is_treasure(digest, commitment, result)` is only used by the generator's own tests. In the game a player cannot check a result: `tools/publish.sh` seals the answer with a salt, and only a claim gets a verdict.

`th/item/v1`: SHA-256 over version, iterations, seed, id, kind, colour, mark, position and yaw.
`th/pow/v1`: iterated SHA-256 of the 32 byte item hash, then one domain-separated SHA-256.

## What a cheater can still do

- The source and seed give every item hash, so all PoWs can be computed without playing. At 6,000,000 iterations one item takes about 3 s on an i7-4770 core, and about 220 items take about 11 minutes. Native code or several cores are faster.
- The hint texts come from tables in the source, so a script can map them back to the treasure item without solving riddles.
- A claim never contains the result, so it cannot be copied. The first valid claim in channel order wins.
- Changing this needs hand-written hints and far more iterations, or a secret held by a server.

## Choices to confirm

- `DEFAULT_SEED` is `glassworks-1`, `DEFAULT_ITERATIONS` is 6,000,000.
- The furnace hall only connects to other rooms through its east gate, and to the yard by climbing a south window, to match `world.glb`.
- `HALL_RESERVED` keeps generated items clear of the fixed props in `world.glb`. Rooms east of the hall overlap the outdoor scenery baked into that model.
