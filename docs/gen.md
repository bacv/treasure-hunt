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

## What a good guess is worth

Test: `timeout 400 godot --headless --path game --script res://tests/test_odds.gd` (about 80 s on a busy machine, exit code 1 on failure). `game/tests/solver.gd` looks each note text up in the source tables and lists the items that still fit. With all 30 notes it finds exactly the treasure in all 2502 hunts tried: every default item six times, and 100 other seeds with 12 secrets each. At every step on the way the treasure is among the items left. For the published `game/hunt.json` it checks that one item is left and never says which.

Assumptions: the player knows every item and its place, every item is equally likely to be the treasure, notes are read in random order, nobody else claims. Costs are in g, the gas of one claim. No figure for g is known.

- **Reader** uses only the clue texts seen. **Sharp** also uses what the code gives away, listed below.
- With N items left, one claim on any of them wins with chance 1/N. Claiming until it wins takes (N+1)/2 claims on average. That is also the break-even prize in g for someone who keeps claiming.
- In brackets: the same when sharp claims the likeliest item first instead of a random one.

Default world, 1302 hunts, by notes read:

| Notes | Items left, mean / median | One left | Three or fewer | One claim wins | Claims to win | Sharp: items left | Sharp: one left | Sharp: three or fewer | Sharp: one claim wins | Sharp: claims to win |
|---|---|---|---|---|---|---|---|---|---|---|
| 0 | 217.0 / 217.0 | 0.0 % | 0.0 % | 0.5 % | 109.00 | 217.0 / 217.0 | 0.0 % | 0.0 % | 0.5 % (0.5 %) | 109.00 (109.00) |
| 1 | 183.7 / 217.0 | 0.0 % | 0.2 % | 1.2 % | 92.34 | 182.1 / 217.0 | 0.0 % | 0.4 % | 1.3 % (1.4 %) | 91.55 (89.28) |
| 2 | 154.7 / 217.0 | 0.3 % | 1.2 % | 2.5 % | 77.84 | 151.8 / 217.0 | 0.3 % | 1.4 % | 2.7 % (2.9 %) | 76.42 (72.96) |
| 3 | 131.3 / 119.0 | 0.3 % | 2.8 % | 3.8 % | 66.16 | 127.7 / 100.0 | 0.5 % | 3.2 % | 4.3 % (4.7 %) | 64.34 (60.31) |
| 4 | 110.5 / 114.0 | 1.0 % | 5.3 % | 5.9 % | 55.77 | 106.7 / 89.0 | 1.2 % | 5.8 % | 6.4 % (7.1 %) | 53.84 (49.63) |
| 6 | 77.2 / 32.0 | 3.2 % | 12.1 % | 11.2 % | 39.10 | 73.1 / 29.0 | 4.0 % | 14.0 % | 12.6 % (13.7 %) | 37.07 (33.18) |
| 8 | 54.6 / 19.0 | 6.8 % | 20.7 % | 17.4 % | 27.80 | 50.8 / 15.0 | 8.2 % | 22.7 % | 19.4 % (21.2 %) | 25.90 (22.46) |
| 10 | 36.6 / 10.0 | 13.4 % | 31.3 % | 26.2 % | 18.80 | 33.4 / 8.0 | 16.1 % | 34.3 % | 29.0 % (31.4 %) | 17.20 (14.48) |
| 12 | 23.7 / 5.0 | 20.8 % | 43.4 % | 35.7 % | 12.36 | 21.1 / 4.0 | 24.2 % | 47.0 % | 38.8 % (41.8 %) | 11.07 (9.09) |
| 15 | 10.7 / 2.0 | 34.5 % | 60.8 % | 50.4 % | 5.83 | 9.1 / 2.0 | 38.6 % | 64.8 % | 54.1 % (57.6 %) | 5.04 (4.09) |
| 18 | 5.1 / 1.0 | 51.5 % | 76.3 % | 65.7 % | 3.03 | 4.3 / 1.0 | 56.1 % | 79.0 % | 69.2 % (72.6 %) | 2.63 (2.18) |
| 21 | 2.4 / 1.0 | 67.1 % | 88.0 % | 78.3 % | 1.72 | 2.1 / 1.0 | 71.0 % | 90.2 % | 81.3 % (84.2 %) | 1.55 (1.39) |
| 24 | 1.4 / 1.0 | 82.2 % | 95.9 % | 89.2 % | 1.22 | 1.3 / 1.0 | 85.3 % | 97.2 % | 91.3 % (93.0 %) | 1.16 (1.12) |
| 27 | 1.1 / 1.0 | 93.3 % | 99.4 % | 96.3 % | 1.05 | 1.1 / 1.0 | 94.9 % | 99.5 % | 97.2 % (97.9 %) | 1.04 (1.03) |
| 30 | 1.0 / 1.0 | 100.0 % | 100.0 % | 100.0 % | 1.00 | 1.0 / 1.0 | 100.0 % | 100.0 % | 100.0 % (100.0 %) | 1.00 (1.00) |

The same by clue notes read, taken at the moment the clue is found. Hunts have four to seven clues, so the last rows cover fewer hunts (1296, 1122 and 120):

| Clues | Items left, mean / median | One left | Three or fewer | One claim wins | Claims to win | Sharp: items left | Sharp: one left | Sharp: three or fewer | Sharp: one claim wins | Sharp: claims to win |
|---|---|---|---|---|---|---|---|---|---|---|
| 0 | 217.0 / 217.0 | 0.0 % | 0.0 % | 0.5 % | 109.00 | 217.0 / 217.0 | 0.0 % | 0.0 % | 0.5 % (0.5 %) | 109.00 (109.00) |
| 1 | 53.9 / 35.0 | 0.0 % | 1.6 % | 4.2 % | 27.46 | 45.9 / 32.0 | 0.2 % | 2.1 % | 4.7 % (5.7 %) | 23.43 (22.02) |
| 2 | 12.5 / 8.0 | 3.9 % | 24.1 % | 20.3 % | 6.77 | 9.7 / 7.0 | 4.8 % | 26.9 % | 22.6 % (26.1 %) | 5.34 (4.93) |
| 3 | 3.4 / 2.0 | 31.6 % | 70.0 % | 53.4 % | 2.21 | 2.7 / 2.0 | 37.2 % | 77.2 % | 58.9 % (62.3 %) | 1.85 (1.76) |
| 4 | 1.5 / 1.0 | 69.3 % | 96.6 % | 82.6 % | 1.23 | 1.3 / 1.0 | 75.8 % | 97.9 % | 86.8 % (88.2 %) | 1.16 (1.14) |
| 5 | 1.1 / 1.0 | 91.7 % | 99.9 % | 95.8 % | 1.04 | 1.1 / 1.0 | 94.4 % | 100.0 % | 97.2 % (97.2 %) | 1.03 (1.03) |
| 6 | 1.0 / 1.0 | 99.8 % | 100.0 % | 99.9 % | 1.00 | 1.0 / 1.0 | 99.8 % | 100.0 % | 99.9 % (99.9 %) | 1.00 (1.00) |
| 7 | 1.0 / 1.0 | 100.0 % | 100.0 % | 100.0 % | 1.00 | 1.0 / 1.0 | 100.0 % | 100.0 % | 100.0 % (100.0 %) | 1.00 (1.00) |

The 100 other seeds (195 to 255 items) agree: 50.2 % and 54.2 % for one claim after 15 notes, against 50.4 % and 54.1 % here.

| Who | One claim wins | Claims to win |
|---|---|---|
| Blind claimer, no notes, 217 items | 0.46 % | 109 |
| Script that reads `hunt.json`, no play | 100 % | 1 |

### What the code gives away

Each is checked in every hunt. Mean items left on the default world:

| Notes read | Reader | Placement only | Half clue only | Way of counting only | Unread notes only | All four | All but placement |
|---|---|---|---|---|---|---|---|
| 4 | 110.55 | 108.85 | 108.23 | 110.53 | 110.55 | 106.68 | 108.21 |
| 8 | 54.60 | 52.84 | 52.40 | 54.59 | 54.60 | 50.80 | 52.38 |
| 12 | 23.71 | 22.49 | 22.23 | 23.70 | 23.71 | 21.14 | 22.22 |
| 15 | 10.66 | 9.89 | 9.75 | 10.66 | 10.66 | 9.07 | 9.75 |
| 18 | 5.06 | 4.65 | 4.62 | 5.05 | 5.06 | 4.26 | 4.61 |
| 24 | 1.45 | 1.38 | 1.37 | 1.45 | 1.45 | 1.31 | 1.37 |
| 27 | 1.10 | 1.09 | 1.08 | 1.10 | 1.10 | 1.07 | 1.08 |
| 30 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 |

- **Placement.** `Hints.build` hangs clues outside the room of the treasure. A room with a clue in it is ruled out.
- **Half clue.** It is only written when the treasure is clear of the middle line, so items near that line are ruled out. `Hints.matches` lets them pass.
- **Way of counting.** The counting clue uses the clearest direction for the treasure, which rarely rules out more.
- **Unread notes.** The item fixes which clues exist. An item is ruled out when more of its clues are missing than notes are unread. This includes "no counting clue, so no look-alike", but after all 30 notes that adds nothing: room, kind, colour and mark are then known and leave one item.
- **Idle notes** in a room make that room a little likelier, because clues never hang in the room of the treasure. This rules nothing out. Together with how many clues each item would have, it gives the better numbers in brackets.

### What it means for the prize

- Reading pays: one claim wins half the time after 15 notes and nearly nine times in ten after 24. A reader who waits until one item is left pays 1 g.
- Claiming everything blindly breaks even at a prize of 109 g. A prize well below that stops blind claiming only.
- The script pays 1 g and always wins, so any prize above 1 g rewards it. No prize fixes that.
- The means are pulled up by a few unlucky hunts. After 12 notes the reader has 23.7 items left on average, but half the hunts have 5 or fewer.

### Proposed, not done

- **Shuffle the clues over all spots** instead of the other rooms first. This removes the placement leak and the hint from idle notes. The gain is small: at 15 notes sharp keeps 9.75 items instead of 9.07. Worth doing with the next reissue, not on its own.
- Leave the half clue as it is. Writing it for items near the middle line would close that leak but be unfair to players.
- For a prize above a few g, the tables are the real problem. Handwritten notes stop the lookup, but a person or a language model can still solve them from `hunt.json` without playing. Only notes that are not in a public file would stop that.

Any change to the placement or the text of notes needs a new `game/hunt.json` from `tools/publish.sh`.

## What a cheater can still do

- The source and seed give every item hash, so all PoWs can be computed without playing. At 6,000,000 iterations one item takes about 3 s on an i7-4770 core, and about 220 items take about 11 minutes. Native code or several cores are faster.
- The hint texts come from tables in the source, so a script can map them back to the treasure item without solving riddles.
- A claim never contains the result, so it cannot be copied. The first valid claim in channel order wins.
- Changing this needs hand-written hints and far more iterations, or a secret held by a server.

## Choices to confirm

- `DEFAULT_SEED` is `glassworks-1`, `DEFAULT_ITERATIONS` is 6,000,000.
- The furnace hall only connects to other rooms through its east gate, and to the yard by climbing a south window, to match `world.glb`.
- `HALL_RESERVED` keeps generated items clear of the fixed props in `world.glb`. Rooms east of the hall overlap the outdoor scenery baked into that model.
