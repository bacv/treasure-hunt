extends SceneTree

const Rng := preload("../scripts/gen/rng.gd")
const WorldGen := preload("../scripts/gen/world_gen.gd")
const Hints := preload("../scripts/gen/hints.gd")
const Solver := preload("solver.gd")

const SECRET := "odds-secret-0123456789abcdef-0123456789"
const ROUNDS := 6
const SEEDS := 100
const SECRETS := 12
const NOTES := [0, 1, 2, 3, 4, 6, 8, 10, 12, 15, 18, 21, 24, 27, 30]
const READER := "reader"
const SHARP := "sharp reader"
const NO_PLACE := "sharp reader without the placement leak"
const ALONE := {
	"+place": [Solver.PLACE],
	"+half": [Solver.HALF],
	"+way": [Solver.WAY],
	"+unread": [Solver.UNREAD]
}

var failures := 0
var checks := 0
var finished := 0
var begun := 0
var ended := 0
var skipped := 0
var stats := {}

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures <= 30:
			printerr("FAIL ", what)

func _initialize() -> void:
	var tests := [test_lines, test_published, test_default, test_seeds, report]
	for test: Callable in tests:
		var start := Time.get_ticks_msec()
		test.call()
		print("%s: %.1f s" % [test.get_method(), (Time.get_ticks_msec() - start) / 1000.0])
	check(finished == tests.size(), "every test ran to its end")
	check(ended == begun and ended > 0, "every hunt and reading ran to its end: %d of %d" % [ended, begun])
	print("%d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func test_lines() -> void:
	var clues := {}
	for text in Solver.lines():
		var clue := Solver.read(text)
		if clue.on != "idle" and text.begins_with("Treasure: "):
			check(not clues.has(str(clue)), "two lines say the same: " + text)
			clues[str(clue)] = true
	var wanted: int = Hints.Catalog.ROOMS.size() + 2 + Hints.Catalog.KINDS.size() + Hints.COLOUR_LINES.size() + Hints.MARK_LINES.size() + 4
	wanted += Hints.COUNTS.size() * (Solver.MOST_ALIKE * (Solver.MOST_ALIKE + 1) / 2 - 1)
	check(clues.size() == wanted, "every clue has a line of its own")
	for line in Hints.FLAVOUR:
		check(not Solver.is_clue(line), "an idle line is no clue: " + line)
	check(Solver.read("nonsense").is_empty(), "an unknown line stays unknown")
	finished += 1

func test_published() -> void:
	var file: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://hunt.json"))
	var body: Dictionary = JSON.parse_string(JSON.parse_string(file.announcement).b)
	var world := WorldGen.generate(body.world)
	var solver := Solver.new(world)
	check(body.hints.size() == world.spots.size(), "published hunt: a text for every spot")
	var barred := {}
	for i in world.spots.size():
		check(not Solver.read(body.hints[i]).is_empty(), "published hunt: a text is not in the tables")
		if Solver.is_clue(body.hints[i]):
			barred[world.spots[i].room] = true
	var left := solver.reader(body.hints)
	check(left.size() == 1, "published hunt: not exactly one item left")
	if left.size() == 1:
		check(not barred.has(solver.items[left[0]].room), "published hunt: the placement leak does not hold")
	print("published hunt: checked")
	finished += 1

func test_default() -> void:
	var world := WorldGen.generate(WorldGen.DEFAULT_SEED)
	var solver := Solver.new(world)
	for n in ROUNDS:
		for item in world.items:
			hunt(solver, item.id, "%s-%d-%s" % [SECRET, n, item.id], "default")
	print("default world: %d items, each %d times the treasure" % [world.items.size(), ROUNDS])
	finished += 1

func test_seeds() -> void:
	var least := 1 << 30
	var most := 0
	for n in SEEDS:
		var world := WorldGen.generate("odds-%d" % n)
		var solver := Solver.new(world)
		least = mini(least, world.items.size())
		most = maxi(most, world.items.size())
		for m in SECRETS:
			var secret := "%s-%d-%d" % [SECRET, n, m]
			hunt(solver, Hints.choose_treasure(world, secret), secret, "seeds")
	print("%d other seeds, %d secrets each, %d to %d items, %d hunts skipped because no counting clue fits" % [SEEDS, SECRETS, least, most, skipped])
	finished += 1

func hunt(solver: Solver, treasure: String, secret: String, group: String) -> void:
	var target: Dictionary = solver.items[treasure]
	if not solver.can_be_told(target):
		skipped += 1
		return
	begun += 1
	var tag := "%s, %s, treasure %s: " % [group, solver.world.seed, treasure]
	var texts: Dictionary = Hints.build(solver.world, treasure, secret).pack.texts
	check(texts.size() == solver.spots.size(), tag + "a text for every spot")
	check_leaks(solver, target, texts, tag)
	var order := Rng.new(secret, "reading").shuffled(texts.keys())
	var notes := {}
	var clues := 0
	measure(solver, treasure, notes, group, "notes", 0, tag)
	measure(solver, treasure, notes, group, "clues", 0, tag)
	for id in order:
		notes[id] = texts[id]
		if notes.size() in NOTES:
			measure(solver, treasure, notes, group, "notes", notes.size(), tag)
		if Solver.is_clue(texts[id]):
			clues += 1
			measure(solver, treasure, notes, group, "clues", clues, tag)
	for left in [solver.reader(notes.values()), solver.sharp(notes), solver.sharp(notes, [])]:
		check(left == [treasure], tag + "all notes leave %d items" % left.size())
	ended += 1

func check_leaks(solver: Solver, target: Dictionary, texts: Dictionary, tag: String) -> void:
	begun += 1
	var said := []
	for id in texts:
		check(not Solver.read(texts[id]).is_empty(), tag + "a text is not in the tables")
		if Solver.is_clue(texts[id]):
			said.append(texts[id])
			check(solver.spots[id].room != target.room, tag + "a clue hangs in the room of the treasure")
	var counting := said.filter(func(text): return Solver.read(text).on == "count")
	check(counting.size() == int(not solver.twins(target).is_empty()), tag + "a counting clue without a look-alike, or none with one")
	for axis in 2:
		var on: String = ["east", "south"][axis]
		var halves := said.filter(func(text): return Solver.read(text).on == on)
		check(halves.size() == int(not Hints.unsure(solver.world, target, axis)), tag + "a half clue near the middle line, or none away from it")
	var foretold := solver.expected(target.id).duplicate()
	said.sort()
	foretold.sort()
	check(said == foretold, tag + "the item does not foretell its clues")
	ended += 1

func measure(solver: Solver, treasure: String, notes: Dictionary, group: String, by: String, at: int, tag: String) -> void:
	begun += 1
	var left := solver.reader(notes.values())
	check(treasure in left, tag + "the reader loses the treasure after %d notes" % notes.size())
	note(group, by, READER, at, left.size())
	var fewer := solver.sharpen(left, notes, Solver.LEAKS)
	check(treasure in fewer, tag + "the sharp reader loses the treasure after %d notes" % notes.size())
	note(group, by, SHARP, at, fewer.size())
	var chance := solver.odds(notes, fewer)
	var best: Array = chance.values()
	best.sort()
	best.reverse()
	var claims := 0.0
	for i in best.size():
		claims += (i + 1) * best[i]
	note(group, by, "best", at, best[0])
	note(group, by, "claims", at, claims)
	var first: String = chance.keys()[0]
	for id in chance:
		if chance[id] > chance[first]:
			first = id
	note(group, by, "hit", at, int(first == treasure))
	if by == "clues":
		ended += 1
		return
	var others := Solver.LEAKS.filter(func(leak): return leak != Solver.PLACE)
	var unplaced := solver.sharpen(left, notes, others)
	check(treasure in unplaced, tag + "the treasure is lost without the placement leak")
	note(group, by, NO_PLACE, at, unplaced.size())
	for leak in ALONE:
		var some := solver.sharpen(left, notes, ALONE[leak])
		check(treasure in some, tag + "%s loses the treasure" % leak)
		note(group, by, leak, at, some.size())
	ended += 1

func note(group: String, by: String, model: String, at: int, value: float) -> void:
	var key := [group, by, model]
	if not stats.has(key):
		stats[key] = {}
	if not stats[key].has(at):
		stats[key][at] = PackedFloat64Array()
	stats[key][at].append(value)

func mean(list: PackedFloat64Array, of: Callable = func(value): return value) -> float:
	var sum := 0.0
	for value in list:
		sum += of.call(value)
	return sum / list.size()

func median(list: PackedFloat64Array) -> float:
	var sorted := list.duplicate()
	sorted.sort()
	return (sorted[(sorted.size() - 1) / 2] + sorted[sorted.size() / 2]) / 2.0

func share(list: PackedFloat64Array, most: float) -> float:
	return 100.0 * mean(list, func(value): return float(value <= most))

func table(group: String, by: String, model: String) -> void:
	print("")
	print("%s, %s, by %s read" % [group, model, by])
	var sharp := model == SHARP
	print("%5s %6s %7s %7s %7s %7s %7s %7s" % [by, "hunts", "mean", "median", "1 left", "<=3", "win", "claims"] + ("  | %7s %7s" % ["win*", "claims*"] if sharp else ""))
	var rows: Dictionary = stats[[group, by, model]]
	for at in rows:
		var list: PackedFloat64Array = rows[at]
		var line := "%5d %6d %7.1f %7.1f %6.1f%% %6.1f%% %6.1f%% %7.2f" % [at, list.size(), mean(list), median(list), share(list, 1), share(list, 3),
			100.0 * mean(list, func(left): return 1.0 / left), mean(list, func(left): return (left + 1) / 2.0)]
		if sharp:
			line += "  | %6.1f%% %7.2f" % [100.0 * mean(stats[[group, by, "best"]][at]), mean(stats[[group, by, "claims"]][at])]
		print(line)

func leaks(group: String) -> void:
	print("")
	print("%s, mean items left with each leak alone, all leaks, and all but placement" % group)
	print("%5s %8s %8s %8s %8s %8s %8s %8s" % ["notes", "reader", "+place", "+half", "+way", "+unread", "all", "no place"])
	for at in NOTES:
		var line := "%5d" % at
		for model in [READER] + ALONE.keys() + [SHARP, NO_PLACE]:
			line += " %8.2f" % mean(stats[[group, "notes", model]][at])
		print(line)

func check_odds(group: String) -> void:
	var worst := 0.0
	for at in NOTES:
		var said: PackedFloat64Array = stats[[group, "notes", "best"]][at]
		var hit: float = mean(stats[[group, "notes", "hit"]][at])
		var spread := sqrt(mean(said, func(chance): return chance * (1.0 - chance)) / said.size())
		var off := absf(hit - mean(said))
		check(off <= 4.0 * spread + 0.000001, "%s: after %d notes the best guess wins %.3f, foretold %.3f" % [group, at, hit, mean(said)])
		if spread > 0.0:
			worst = maxf(worst, off / spread)
	print("")
	print("%s: win* agrees with how often the best guess was the treasure, worst gap %.1f standard errors" % [group, worst])

func report() -> void:
	print("")
	print("win: chance that one claim on a random item left is right, mean of 1/N")
	print("claims: claims until the win, mean of (N+1)/2, also the break-even prize in units of g")
	print("win*, claims*: the same when claiming the likeliest item first")
	for group in ["default", "seeds"]:
		for by in ["notes", "clues"]:
			for model in [READER, SHARP]:
				table(group, by, model)
		leaks(group)
		check_odds(group)
		var blind: PackedFloat64Array = stats[[group, "notes", READER]][0]
		var script: PackedFloat64Array = stats[[group, "notes", READER]][30]
		print("%s: blind claimer, no notes: one claim wins %.2f %%, %.1f g until the win" % [group, 100.0 * mean(blind, func(left): return 1.0 / left), mean(blind, func(left): return (left + 1) / 2.0)])
		print("%s: script with hunt.json, no play: one claim wins %.2f %%, %.1f g until the win" % [group, 100.0 * mean(script, func(left): return 1.0 / left), mean(script, func(left): return (left + 1) / 2.0)])
	finished += 1
