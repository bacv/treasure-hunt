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

## Can the hunt be solved

Test: `timeout 600 godot --headless --path game --script res://tests/test_solve.gd` (about 30 s, exit code 1 on failure). It reads the note texts as a player would, without the clue data, and checks that they leave exactly the treasure: every item and 2200 secrets on the default world, 200 other seeds, and the published `game/hunt.json`. It never prints the published answer. It also checks that rooms connect, that the compass words agree with the sun in `look.gd`, and that the announcement stays under 4096 bytes (largest seen: 1874). `--run=walk` checks the real geometry.

What one note gives away on the default world (217 items, each taken once as the treasure):

| Note | Items left, average | Least to most | Ruled out |
|---|---|---|---|
| Room | 17.8 | 9 to 32 | 91.8 % |
| Kind | 19.1 | 2 to 38 | 91.2 % |
| Colour | 31.9 | 21 to 36 | 85.3 % |
| Mark | 37.8 | 26 to 48 | 82.6 % |
| East or west half | 112.5 | 112 to 113 | 48.2 % |
| North or south half | 114.6 | 112 to 117 | 47.2 % |

- 5.95 of the 30 notes are clues. The best 2.7 of them are enough on average; in random order it takes 4.1 clues, or 18.2 notes with the idle ones. This assumes a player who knows every item in the world.
- Room, kind, colour, mark and the counting clue always single out the treasure. The half clues only save looking: the test solves every hunt without them too, so nobody has to judge where the middle of a room is.
- A half clue is left out when the treasure lies across that middle line or has its middle within 0.5 m of it (30 of 217 items, 13.8 %).
- A counting clue is added when another item in the room has the same kind, colour and mark (20 of 217 items). It counts all of them in the room, whatever the half clues say, so the number in the note is the number the player sees.
- The count runs along the direction in which the treasure stands farthest clear of its nearest look-alike: from the west, from the north, or from the floor up, else with a rule for stacks or for two standing abreast. Clear means at least 0.5 m by the near edges and by the far edges, so counting by edges or by middles gives the same item. In 1000 seeds the gap is 3 m or more for 89 % of the counting clues.
- No rule fits 4 of 22016 treasures with a look-alike in 1000 other seeds. `Hints.build` then stops on its assert: publish with another secret. It fits every item of the default world.
- The notebook says that the sun stands in the south-west in the late afternoon. That is all a player needs for the west, east, north and south halves that the notes name.
- Every clue starts with "Treasure:" and no idle line does, so a reader can tell them apart. No clue says what the treasure is not. A clue is never taller on paper than the space `spots.gd` keeps for it.
- Seen on screen, not fixable in `hints.gd`: the post of a yard board (`hunt.gd` `add_spot`) stands in front of the third line of its text, and the notebook runs off a 1280x720 screen (`hud.gd`).
- **Reissue required.** `game/hunt.json` still carries the wording from before this mark. It stays solvable. New wording needs a reissue with `tools/publish.sh`, and until then `--run=solve`, which matches wall texts against `Hints.build`, finds no clues.

## What a cheater can still do

- The source and seed give every item hash, so all PoWs can be computed without playing. At 6,000,000 iterations one item takes about 3 s on an i7-4770 core, and about 220 items take about 11 minutes. Native code or several cores are faster.
- The hint texts come from tables in the source, so a script can map them back to the treasure item without solving riddles.
- A claim never contains the result, so it cannot be copied. The first valid claim in channel order wins.
- Changing this needs hand-written hints and far more iterations, or a secret held by a server.

## Choices to confirm

- `DEFAULT_SEED` is `glassworks-1`, `DEFAULT_ITERATIONS` is 6,000,000.
- The furnace hall only connects to other rooms through its east gate, and to the yard by climbing a south window, to match `world.glb`.
- `HALL_RESERVED` keeps generated items clear of the fixed props in `world.glb`. Rooms east of the hall overlap the outdoor scenery baked into that model.
