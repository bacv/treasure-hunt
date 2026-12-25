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

Test: `timeout 600 godot --headless --path game --script res://tests/test_solve.gd` (about 30 s, exit code 1 on failure). It reads the note texts as a player would, without the clue data, and checks that they leave exactly the treasure: every item and 2200 secrets on the default world, 200 other seeds, and the published `game/hunt.json`. It never prints the published answer. It also checks that rooms connect, that the compass words agree with the sun in `look.gd`, and that the announcement stays under 4096 bytes (largest seen: 1863). `--run=walk` checks the real geometry.

What one note gives away on the default world (217 items, each taken once as the treasure):

| Note | Items left, average | Least to most | Ruled out |
|---|---|---|---|
| Room | 17.8 | 9 to 32 | 91.8 % |
| Kind | 19.1 | 2 to 38 | 91.2 % |
| Colour | 31.9 | 21 to 36 | 85.3 % |
| Mark | 37.8 | 26 to 48 | 82.6 % |
| East or west half | 112.5 | 112 to 113 | 48.2 % |
| North or south half | 114.6 | 112 to 117 | 47.2 % |

- 5.95 of the 30 notes are clues. The best 2.7 of them are enough on average; in random order it takes 4.1 clues, or 18.3 notes with the idle ones. This assumes a player who knows every item in the world.
- Room, kind, colour, mark and the counting clue always single out the treasure. The half clues only save looking: the test solves every hunt without them too, so nobody has to judge where the middle of a room is.
- A half clue is left out when the treasure lies across that middle line or has its middle within 0.5 m of it (30 of 217 items, 13.8 %).
- A counting clue is added when another item in the room has the same kind, colour and mark (20 of 217 items). It counts all of them in the room, whatever the half clues say, so the number in the note is the number the player sees.
- The count runs along the direction in which the treasure stands farthest clear of its nearest look-alike: from the west, from the north, or from the floor up, else with a rule for stacks or for two standing abreast. Clear means at least 0.5 m by the near edges and by the far edges, so counting by edges or by middles gives the same item. In 1000 seeds the gap is 3 m or more for 89 % of the counting clues.
- No rule fits 4 of 22016 treasures with a look-alike in 1000 other seeds. `Hints.build` then stops on its assert: publish with another secret. It fits every item of the default world.
- The notebook says that the sun stands in the south-west in the late afternoon. That is all a player needs for the west, east, north and south halves that the notes name.
- Every clue starts with "Treasure:" and no idle line does, so a reader can tell them apart. No clue says what the treasure is not. A clue is never taller on paper than the space `spots.gd` keeps for it.
- Seen on screen, not fixable in `hints.gd`: the post of a yard board (`hunt.gd` `add_spot`) stands in front of the third line of its text, and the notebook runs off a 1280x720 screen (`hud.gd`).
- **Reissue required.** `game/hunt.json` still carries the wording from before this mark and the old layout, with no clue in the room of the treasure. It stays solvable. New wording and the shuffled layout need a reissue with `tools/publish.sh`, and until then `--run=solve`, which matches wall texts against `Hints.build`, finds no clues.

## What a good guess is worth

Test: `timeout 400 godot --headless --path game --script res://tests/test_odds.gd` (about 80 s on a busy machine, exit code 1 on failure). `game/tests/solver.gd` looks each note text up in the source tables and lists the items that still fit. With all 30 notes it finds exactly the treasure in all 2502 hunts tried: every default item six times, and 100 other seeds with 12 secrets each. At every step on the way the treasure is among the items left. For the published `game/hunt.json` it checks that one item is left and never says which.

Assumptions: the player knows every item and its place, every item is equally likely to be the treasure, notes are read in random order, nobody else claims. Costs are in g, the gas of one claim. `docs/design.md` reports a fee of 1708 units for a claim on a local chain; no price on a public network is known.

- **Reader** uses only the clue texts seen (and, for a counting clue, the rule that a count is only written when the look-alikes can be told apart). **Sharp** also uses what the code gives away, listed below.
- With N items left, one claim on any of them wins with chance 1/N. Claiming until it wins takes (N+1)/2 claims on average. That is also the break-even prize in g for someone who keeps claiming.
- In brackets: the same when sharp claims the likeliest item first instead of a random one.

Default world, 1302 hunts, by notes read:

| Notes | Items left, mean / median | One left | Three or fewer | One claim wins | Claims to win | Sharp: items left | Sharp: one left | Sharp: three or fewer | Sharp: one claim wins | Sharp: claims to win |
|---|---|---|---|---|---|---|---|---|---|---|
| 0 | 217.0 / 217.0 | 0.0 % | 0.0 % | 0.5 % | 109.00 | 217.0 / 217.0 | 0.0 % | 0.0 % | 0.5 % (0.5 %) | 109.00 (109.00) |
| 1 | 182.9 / 217.0 | 0.0 % | 0.2 % | 1.2 % | 91.95 | 182.0 / 217.0 | 0.0 % | 0.3 % | 1.3 % (1.3 %) | 91.50 (90.76) |
| 2 | 155.5 / 217.0 | 0.2 % | 1.1 % | 2.4 % | 78.26 | 154.0 / 217.0 | 0.3 % | 1.3 % | 2.5 % (2.6 %) | 77.50 (76.22) |
| 3 | 130.8 / 119.0 | 0.6 % | 2.8 % | 4.0 % | 65.89 | 128.7 / 103.0 | 0.7 % | 3.1 % | 4.1 % (4.3 %) | 64.86 (63.25) |
| 4 | 106.7 / 114.0 | 1.3 % | 5.4 % | 6.2 % | 53.86 | 104.3 / 98.0 | 1.5 % | 5.7 % | 6.5 % (6.9 %) | 52.64 (50.90) |
| 6 | 76.6 / 32.0 | 3.5 % | 12.2 % | 11.2 % | 38.80 | 74.0 / 32.0 | 3.8 % | 12.7 % | 11.7 % (12.5 %) | 37.51 (35.61) |
| 8 | 52.5 / 17.0 | 7.0 % | 20.2 % | 17.5 % | 26.74 | 50.0 / 16.5 | 7.8 % | 21.0 % | 18.5 % (19.7 %) | 25.52 (23.77) |
| 10 | 36.0 / 11.0 | 14.2 % | 31.6 % | 26.5 % | 18.51 | 33.9 / 10.0 | 15.4 % | 32.6 % | 27.8 % (29.5 %) | 17.47 (15.96) |
| 12 | 23.2 / 6.0 | 22.9 % | 43.5 % | 36.3 % | 12.09 | 21.6 / 5.0 | 24.7 % | 44.8 % | 38.1 % (40.2 %) | 11.32 (10.15) |
| 15 | 11.1 / 2.0 | 35.2 % | 60.1 % | 50.2 % | 6.05 | 10.2 / 2.0 | 37.6 % | 61.8 % | 52.4 % (55.1 %) | 5.59 (4.92) |
| 18 | 5.1 / 1.0 | 50.7 % | 75.1 % | 64.8 % | 3.07 | 4.7 / 1.0 | 53.6 % | 77.0 % | 67.0 % (69.9 %) | 2.84 (2.50) |
| 21 | 2.7 / 1.0 | 66.3 % | 87.6 % | 77.9 % | 1.85 | 2.5 / 1.0 | 69.2 % | 88.9 % | 79.9 % (82.4 %) | 1.75 (1.56) |
| 24 | 1.5 / 1.0 | 81.3 % | 95.0 % | 88.5 % | 1.27 | 1.5 / 1.0 | 83.4 % | 95.5 % | 89.8 % (91.5 %) | 1.23 (1.17) |
| 27 | 1.1 / 1.0 | 92.2 % | 99.4 % | 95.8 % | 1.07 | 1.1 / 1.0 | 93.5 % | 99.6 % | 96.6 % (97.1 %) | 1.04 (1.03) |
| 30 | 1.0 / 1.0 | 100.0 % | 100.0 % | 100.0 % | 1.00 | 1.0 / 1.0 | 100.0 % | 100.0 % | 100.0 % (100.0 %) | 1.00 (1.00) |

The same by clue notes read, taken at the moment the clue is found. Hunts have four to seven clues, so the last rows cover fewer hunts (1296, 1122 and 120):

| Clues | Items left, mean / median | One left | Three or fewer | One claim wins | Claims to win | Sharp: items left | Sharp: one left | Sharp: three or fewer | Sharp: one claim wins | Sharp: claims to win |
|---|---|---|---|---|---|---|---|---|---|---|
| 0 | 217.0 / 217.0 | 0.0 % | 0.0 % | 0.5 % | 109.00 | 217.0 / 217.0 | 0.0 % | 0.0 % | 0.5 % (0.5 %) | 109.00 (109.00) |
| 1 | 52.5 / 34.0 | 0.0 % | 1.5 % | 4.3 % | 26.73 | 47.9 / 34.0 | 0.0 % | 1.9 % | 4.5 % (5.3 %) | 24.44 (23.75) |
| 2 | 12.8 / 8.0 | 4.3 % | 23.3 % | 20.4 % | 6.89 | 11.0 / 8.0 | 5.1 % | 24.5 % | 21.6 % (24.2 %) | 6.01 (5.75) |
| 3 | 3.3 / 2.0 | 31.6 % | 70.0 % | 53.4 % | 2.16 | 2.9 / 2.0 | 35.4 % | 74.1 % | 56.9 % (59.5 %) | 1.95 (1.88) |
| 4 | 1.4 / 1.0 | 70.1 % | 96.3 % | 83.3 % | 1.22 | 1.4 / 1.0 | 74.3 % | 97.2 % | 85.9 % (86.9 %) | 1.18 (1.16) |
| 5 | 1.1 / 1.0 | 91.9 % | 99.8 % | 95.9 % | 1.04 | 1.1 / 1.0 | 94.0 % | 100.0 % | 97.0 % (97.1 %) | 1.03 (1.03) |
| 6 | 1.0 / 1.0 | 99.7 % | 100.0 % | 99.9 % | 1.00 | 1.0 / 1.0 | 99.7 % | 100.0 % | 99.9 % (99.9 %) | 1.00 (1.00) |
| 7 | 1.0 / 1.0 | 100.0 % | 100.0 % | 100.0 % | 1.00 | 1.0 / 1.0 | 100.0 % | 100.0 % | 100.0 % (100.0 %) | 1.00 (1.00) |

The 100 other seeds (195 to 255 items) agree: 51.3 % and 53.1 % for one claim after 15 notes, against 50.2 % and 52.4 % here.

| Who | One claim wins | Claims to win |
|---|---|---|
| Blind claimer, no notes, 217 items | 0.46 % | 109 |
| Script that reads `hunt.json`, no play | 100 % | 1 |

### What the code gives away

Each is checked in every hunt. Mean items left on the default world:

| Notes read | Reader | Half clue only | Way of counting only | Unread notes only | All three |
|---|---|---|---|---|---|
| 4 | 106.71 | 104.31 | 106.69 | 106.71 | 104.29 |
| 8 | 52.47 | 50.07 | 52.44 | 52.47 | 50.04 |
| 12 | 23.19 | 21.67 | 23.17 | 23.19 | 21.65 |
| 15 | 11.11 | 10.20 | 11.10 | 11.11 | 10.19 |
| 18 | 5.14 | 4.69 | 5.14 | 5.14 | 4.69 |
| 24 | 1.54 | 1.46 | 1.54 | 1.54 | 1.46 |
| 27 | 1.13 | 1.11 | 1.13 | 1.10 | 1.08 |
| 30 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 |

- **Half clue.** It is only written when the treasure is clear of the middle line, so items near that line are ruled out. `Hints.matches` lets them pass. Writing it for them too would be unfair to players.
- **Way of counting.** The counting clue uses the clearest direction for the treasure, which rarely rules out more.
- **Unread notes.** The item fixes which clues exist. An item is ruled out when more of its clues are missing than notes are unread.
- **Placement, closed by the next reissue.** Clues are shuffled over all spots, the treasure's room included, so neither a clue nor an idle note says anything about the room. The published hunt still has the old layout, where clues went to other rooms first, which ruled rooms out. `test_solve.gd` checks that every room can get a clue when the treasure is in it and that the room of every clue can be reached through doors; `--run=walk` checks the real geometry at all 30 spots.

### What it means for the prize

- Reading pays: one claim wins 50.2 % of the time after 15 notes and 88.5 % after 24. A reader who waits until one item is left pays 1 g.
- Claiming everything blindly breaks even at a prize of 109 g. A prize well below that stops blind claiming only.
- The means are pulled up by a few unlucky hunts. After 12 notes the reader has 23.2 items left on average, but half the hunts have 6 or fewer.

### Public note texts

All 30 texts are in `game/hunt.json`, and the source says what each means. A script solves the hunt without playing, pays 1 g and always wins, so any prize above 1 g rewards it. No choice of hints changes that. Options for a real hunt, none built, the user decides:

| Option | Stops | Does not stop |
|---|---|---|
| Keep as is, with no prize worth more than one claim | the reason to cheat | the script itself |
| Handwritten notes, still in `hunt.json` | the table lookup | a person or a language model reading the file |
| Handwritten notes kept out of every public file, shown only in the game | reading the file | copying the notes from the game, or one player publishing them; something has to hand them out, such as a server |

A new layout or text needs a new `game/hunt.json` from `tools/publish.sh`. The published one predates both the wording and the shuffle.

## What a cheater can still do

- The source and seed give every item hash, so all PoWs can be computed without playing. At 6,000,000 iterations one item takes about 3 s on an i7-4770 core, and about 220 items take about 11 minutes. Native code or several cores are faster.
- The hint texts come from tables in the source, so a script can map them back to the treasure item without solving riddles.
- A claim never contains the result, so it cannot be copied. The first valid claim in channel order wins.
- Changing this needs hand-written hints and far more iterations, or a secret held by a server.

## Choices to confirm

- `DEFAULT_SEED` is `glassworks-1`, `DEFAULT_ITERATIONS` is 6,000,000.
- The furnace hall only connects to other rooms through its east gate, and to the yard by climbing a south window, to match `world.glb`.
- `HALL_RESERVED` keeps generated items clear of the fixed props in `world.glb`. Rooms east of the hall overlap the outdoor scenery baked into that model.
