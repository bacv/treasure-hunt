extends SceneTree

const Rng := preload("../scripts/gen/rng.gd")
const Catalog := preload("../scripts/gen/catalog.gd")
const WorldGen := preload("../scripts/gen/world_gen.gd")
const Hints := preload("../scripts/gen/hints.gd")

const SECRET := "solve-secret-0123456789abcdef-0123456789"
const SEEDS := 200
const FULL_SEEDS := 10
const SECRETS := 2200
const ORDERS := 20
const EYE := 0.5
const LIMIT := 4096
const OPEN_ROOMS := {
	"where the great fire stood and the windows are tallest": "furnace_hall",
	"under the open sky, where the trucks once turned": "yard"
}
const COLOUR_WORDS := {
	"gather fresh from the pot": "red",
	"cobalt": "blue",
	"cheap bottle": "green",
	"sulphur": "yellow",
	"soot": "black",
	"opal glass": "white",
	"rain gives to iron": "rust"
}
const MARK_WORDS := {
	"closed circle": "circle",
	"crossed it out": "cross",
	"chalk arrow": "arrow",
	"chalk eye": "eye",
	"chalk star": "star",
	"chalk wave": "wave"
}
const SIDE_WORDS := {
	"where the sun rises": ["x", 1],
	"where the sun sets": ["x", -1],
	"farther from the north star": ["z", 1],
	"nearer the north star": ["z", -1],
	"east half of its room, away from the sunset": ["x", 1],
	"west half of its room, toward the sunset": ["x", -1],
	"south half of its room, toward the sun": ["z", 1],
	"north half of its room, away from the sun": ["z", -1]
}
const COUNT_WORDS := {
	"from the west": ["x", ""],
	"from the north": ["z", ""],
	"from the floor up": ["y", ""],
	"from the west, low before high": ["x", "y"],
	"from the north, low before high": ["z", "y"],
	"from the west, ties north first": ["x", "z"],
	"from the north, ties west first": ["z", "x"]
}
const NAMES := ["room", "kind", "colour", "mark", "x", "z", "order"]
const TITLES := {"room": "room", "kind": "kind", "colour": "colour", "mark": "mark", "x": "sunrise/sunset half", "z": "north star half"}

var failures := 0
var checks := 0
var finished := 0
var counted := {}
var room_words := {}
var kind_words := {}
var ordinal_form := RegEx.create_from_string("^Treasure: (\\d+) alike there\\. (From .+), take number (\\d+)\\.$")

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures <= 30:
			printerr("FAIL ", what)

func _initialize() -> void:
	room_words = OPEN_ROOMS.duplicate()
	for type in Catalog.ROOMS:
		room_words[Catalog.ROOMS[type].riddle] = type
	for kind in Catalog.KINDS:
		kind_words[Catalog.KINDS[kind].riddle] = kind
	var tests := [test_lines, test_height, test_compass, test_default_items, test_default_secrets, test_seeds, test_published, test_size, report]
	for test: Callable in tests:
		var start := Time.get_ticks_msec()
		test.call()
		print("%s: %.1f s" % [test.get_method(), (Time.get_ticks_msec() - start) / 1000.0])
	check(finished == tests.size(), "every test ran to its end")
	print("%d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func parse(line: String) -> Array:
	var out := []
	for table in [["room", room_words], ["kind", kind_words], ["colour", COLOUR_WORDS], ["mark", MARK_WORDS]]:
		for words: String in table[1]:
			if line.contains(words):
				out.append({"on": table[0], "value": table[1][words]})
	for words: String in SIDE_WORDS:
		if line.contains(words):
			out.append({"on": SIDE_WORDS[words][0], "value": SIDE_WORDS[words][1]})
	var found := ordinal_form.search(line)
	if found:
		var way: Array = COUNT_WORDS.get(found.get_string(2).to_lower(), [])
		if not way.is_empty():
			out.append({"on": "order", "value": way[0], "then": way[1], "count": found.get_string(1).to_int(), "take": found.get_string(3).to_int()})
	return out

func reach(item: Dictionary, axis: String) -> Array:
	var at := WorldGen.metres(item.pos)
	if axis == "y":
		return [at.y, at.y + item.size[1] / 10.0]
	var turned: bool = item.yaw % 2 == 1
	var across: float = item.size[2 if (axis == "x") == turned else 0] / 10.0
	return [at[axis] - across / 2.0, at[axis] + across / 2.0]

func middle_line(world: Dictionary, item: Dictionary, axis: String) -> float:
	var rect: Array = world.rooms[item.room].rect
	return (rect[0] + rect[2]) / 20.0 if axis == "x" else (rect[1] + rect[3]) / 20.0

func off_middle(world: Dictionary, item: Dictionary, axis: String) -> float:
	var span := reach(item, axis)
	return (span[0] + span[1]) / 2.0 - middle_line(world, item, axis)

func astride(world: Dictionary, item: Dictionary, axis: String) -> bool:
	var span := reach(item, axis)
	var line := middle_line(world, item, axis)
	return span[0] < line - 0.001 and span[1] > line + 0.001

func fits(world: Dictionary, item: Dictionary, rule: Dictionary, blur: float) -> bool:
	match rule.on:
		"room": return world.rooms[item.room].type == rule.value
		"kind": return item.kind == rule.value
		"colour": return item.colour == rule.value
		"mark": return item.mark == rule.value
		"x", "z":
			var off := off_middle(world, item, rule.on)
			return absf(off) < blur - 0.001 or (off >= 0.0) == (rule.value > 0)
	return false

func side(a: Dictionary, b: Dictionary, axis: String) -> int:
	var p := reach(a, axis)
	var q := reach(b, axis)
	if q[0] - p[0] >= EYE - 0.001 and q[1] - p[1] >= EYE - 0.001:
		return 1
	if p[0] - q[0] >= EYE - 0.001 and p[1] - q[1] >= EYE - 0.001:
		return -1
	return 0

func told(a: Dictionary, b: Dictionary, order: Dictionary) -> int:
	var first := side(a, b, order.value)
	if first != 0 or order.then == "":
		return first
	var p := reach(a, order.value)
	var q := reach(b, order.value)
	if absf(p[0] - q[0]) > 0.11 or absf(p[1] - q[1]) > 0.11:
		return 0
	if order.then == "y" and a.on != b.id and b.on != a.id:
		return 0
	return side(a, b, order.then)

func count_off(alike: Array, order: Dictionary) -> Array:
	var out := []
	for item in alike:
		var sure := true
		var ahead := 0
		for other in alike:
			if other.id != item.id:
				var way := told(other, item, order)
				sure = sure and way != 0
				ahead += int(way > 0)
		if sure and ahead + 1 == order.take:
			out.append(item)
	return out

func seen_at(item: Dictionary, axis: String, edge: int) -> float:
	var span := reach(item, axis)
	return span[0] + (span[1] - span[0]) * edge / 2.0

func by_eye(alike: Array, order: Dictionary, edge: int) -> Array:
	var out := []
	for item in alike:
		var ahead := 0
		for other in alike:
			var axis: String = order.value
			if order.then != "" and absf(seen_at(other, axis, edge) - seen_at(item, axis, edge)) < 0.11:
				axis = order.then
			ahead += int(seen_at(other, axis, edge) < seen_at(item, axis, edge) - 0.001)
		if ahead + 1 == order.take:
			out.append(item)
	return out

func narrow(world: Dictionary, rules: Array, blur: float, halves: bool = true) -> Array:
	var left: Array = world.items
	var order := {}
	for rule in rules:
		if rule.on == "order":
			order = rule
		elif not rule.on in ["x", "z"]:
			left = left.filter(func(item): return fits(world, item, rule, blur))
	if not order.is_empty():
		if left.size() != order.count:
			return []
		left = count_off(left, order)
	if halves:
		for rule in rules:
			if rule.on in ["x", "z"]:
				left = left.filter(func(item): return fits(world, item, rule, blur))
	return left

func read_notes(lines: Array, tag: String) -> Array:
	var rules := []
	var seen := {}
	for line: String in lines:
		var found := parse(line)
		check(found.size() <= 1, tag + "a line says more than one thing")
		if found.is_empty():
			check(line in Hints.FLAVOUR, tag + "a line cannot be understood")
			continue
		check(not line in Hints.FLAVOUR, tag + "an idle line reads like a clue")
		check(not seen.has(found[0].on), tag + "two lines about the same thing")
		seen[found[0].on] = true
		if found[0].on == "order":
			var way := "%s%s" % [found[0].value, found[0].then]
			counted[way] = counted.get(way, 0) + 1
		rules.append(found[0])
	for on in ["room", "kind", "colour", "mark"]:
		check(seen.has(on), tag + "no line about " + on)
	return rules

func check_hunt(world: Dictionary, treasure: String, secret: String, tag: String) -> Array:
	var built := Hints.build(world, treasure, secret)
	check(built.has("pack"), tag + "no notes could be written")
	if not built.has("pack"):
		return []
	var texts: Dictionary = built.pack.texts
	var lines := []
	for spot in world.spots:
		check(texts.has(spot.id), tag + "a spot has no text")
		lines.append(texts.get(spot.id, ""))
	check(texts.size() == world.spots.size(), tag + "a text has no spot")
	var rules := read_notes(lines, tag)
	for rule in rules:
		if rule.on == "room":
			check(world.rooms.any(func(room): return room.type == rule.value), tag + "clue names a room that does not exist")
		if rule.on != "order":
			check(world.items.any(func(item): return fits(world, item, rule, 0.0)), tag + "clue matches nothing: " + rule.on)
	for blur in [0.0, EYE]:
		var left := narrow(world, rules, blur)
		check(left.size() == 1 and left[0].id == treasure, tag + "notes leave %d items" % left.size())
	var plain := narrow(world, rules, 0.0, false)
	check(plain.size() == 1 and plain[0].id == treasure, tag + "without the half clues the notes leave %d items" % plain.size())
	check_fair(world, WorldGen.item_by_id(world, treasure), rules, tag)
	return rules

func check_fair(world: Dictionary, target: Dictionary, rules: Array, tag: String) -> void:
	for rule in rules:
		if rule.on in ["x", "z"]:
			check(absf(off_middle(world, target, rule.on)) >= EYE - 0.001, tag + "half clue for an item on the middle line")
			check(not astride(world, target, rule.on), tag + "half clue for an item that lies across the middle line")
		if rule.on == "order":
			var alike := narrow(world, rules.filter(func(other): return other.on != "order"), 0.0, false)
			for edge in 3:
				var found := by_eye(alike, rule, edge)
				check(found.size() == 1 and found[0].id == target.id, tag + "counting by %s gives another item" % ["near edges", "middles", "far edges"][edge])

func reachable(world: Dictionary) -> Dictionary:
	var reached := {0: true}
	var queue := [0]
	while not queue.is_empty():
		var room: int = queue.pop_back()
		for door in world.doors:
			for pair in [[door.a, door.b], [door.b, door.a]]:
				if pair[0] == room and not reached.has(pair[1]):
					reached[pair[1]] = true
					queue.append(pair[1])
	return reached

func check_places(world: Dictionary, treasure: String, secret: String, reached: Dictionary, tag: String) -> void:
	var texts: Dictionary = Hints.build(world, treasure, secret).pack.texts
	check(reached.has(WorldGen.item_by_id(world, treasure).room), tag + "treasure room is cut off")
	for spot in world.spots:
		if not parse(texts[spot.id]).is_empty():
			check(reached.has(spot.room), tag + "room of a needed note is cut off")

func check_layout(world: Dictionary, tag: String) -> void:
	for spot in world.spots:
		var rect: Array = world.rooms[spot.room].rect
		check(spot.pos[0] >= rect[0] and spot.pos[0] <= rect[2] and spot.pos[2] >= rect[1] and spot.pos[2] <= rect[3], tag + "spot outside its room")
	for item in world.items:
		var rect: Array = world.rooms[item.room].rect
		var box := WorldGen.footprint(item)
		check(box[0] >= rect[0] and box[2] <= rect[2] and box[1] >= rect[1] and box[3] <= rect[3], tag + "item outside its room")

func test_lines() -> void:
	for type in Catalog.ROOMS.keys() + OPEN_ROOMS.values():
		check(room_words.values().count(type) == 1, "one riddle for room " + type)
	check(room_words.size() == Catalog.ROOMS.size() + 2, "room riddles differ")
	check(kind_words.size() == Catalog.KINDS.size(), "kind riddles differ")
	for riddle in room_words:
		check(parse("Treasure: seek %s." % riddle) == [{"on": "room", "value": room_words[riddle]}], "room riddle is clear: " + riddle)
	for riddle in kind_words:
		check(parse("Treasure: find %s." % riddle) == [{"on": "kind", "value": kind_words[riddle]}], "kind riddle is clear: " + riddle)
	for colour in Catalog.COLOURS:
		check(parse(Hints.COLOUR_LINES[colour]) == [{"on": "colour", "value": colour}], "colour line is clear: " + colour)
	for mark in Catalog.MARKS:
		check(parse(Hints.MARK_LINES[mark]) == [{"on": "mark", "value": mark}], "mark line is clear: " + mark)
	for line in Hints.FLAVOUR:
		check(parse(line).is_empty(), "idle line says nothing: " + line)
	finished += 1

func height(line: String, width: float, pixel: float) -> float:
	var mesh := TextMesh.new()
	mesh.text = line
	mesh.depth = 0.0
	mesh.font_size = 32
	mesh.pixel_size = pixel
	mesh.width = width / pixel
	mesh.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return mesh.get_aabb().size.y

func clue_lines() -> Array:
	var out: Array = Hints.COLOUR_LINES.values() + Hints.MARK_LINES.values()
	for riddle in room_words:
		out.append("Treasure: seek %s." % riddle)
	for riddle in kind_words:
		out.append("Treasure: find %s." % riddle)
	for side in ["east half of its room, away from the sunset", "west half of its room, toward the sunset", "south half of its room, toward the sun", "north half of its room, away from the sun"]:
		out.append("Treasure: %s." % side)
	for way in Hints.COUNTS:
		out.append("Treasure: 8 alike there. %s, take number 8." % way.text)
	return out

func test_height() -> void:
	for paper in [["note", 0.40, 0.0011, 0.18], ["graffiti", 1.95, 0.0048, 0.77], ["tag", 1.2, 0.0030, 0.49], ["yard board", 1.35, 0.0028, 0.80]]:
		var tallest := 0.0
		for line: String in clue_lines():
			var tall := height(line, paper[1], paper[2])
			tallest = maxf(tallest, tall)
			check(tall > 0.0 and tall <= paper[3], "%.3f m is too tall for a %s: %s" % [tall, paper[0], line])
		print("tallest clue on a %s: %.3f m of %.2f" % [paper[0], tallest, paper[3]])
	for line: String in clue_lines():
		check(line.begins_with("Treasure: "), "a clue is marked: " + line)
	for line: String in Hints.FLAVOUR:
		check(not line.to_lower().contains("treasure"), "an idle line does not: " + line)
	finished += 1

func test_compass() -> void:
	var source := FileAccess.get_file_as_string("res://scripts/look.gd")
	var found := RegEx.create_from_string("SUN_DIRECTION := Vector3\\(([-0-9.]+), ([-0-9.]+), ([-0-9.]+)\\)").search(source)
	check(found != null, "look.gd names the sun direction")
	if found:
		var sun := -Vector3(found.get_string(1).to_float(), found.get_string(2).to_float(), found.get_string(3).to_float())
		check(sun.y > 0.0, "the sun is up")
		check(sun.x * SIDE_WORDS["where the sun sets"][1] > 0.0, "the afternoon sun stands on the sunset side")
		check(sun.x * SIDE_WORDS["where the sun rises"][1] < 0.0, "the sunrise side is away from the sun")
		check(sun.z * SIDE_WORDS["nearer the north star"][1] < 0.0, "the north star is away from the sun")
		check(sun.z * SIDE_WORDS["farther from the north star"][1] > 0.0, "the sun stands in the south")
		print("sun stands %.0f degrees west of south, %.0f degrees up" % [rad_to_deg(atan2(-sun.x, sun.z)), rad_to_deg(asin(sun.normalized().y))])
	finished += 1

func test_default_items() -> void:
	var world := WorldGen.generate(WorldGen.DEFAULT_SEED)
	var reached := reachable(world)
	check(reached.size() == world.rooms.size(), "default world: a room is cut off")
	check_layout(world, "default world: ")
	for item in world.items:
		check_hunt(world, item.id, SECRET, "default world, treasure %s: " % item.id)
	var moved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://world/spots.json"))
	var astray := []
	for spot in world.spots:
		var room: Dictionary = world.rooms[spot.room]
		if room.outdoor:
			continue
		check(moved.has(spot.id), "no wall place for note " + spot.id)
		if moved.has(spot.id):
			var at: Array = moved[spot.id]
			if at[0] * 10.0 < room.rect[0] or at[0] * 10.0 > room.rect[2] or at[2] * 10.0 < room.rect[1] or at[2] * 10.0 > room.rect[3]:
				astray.append(spot.id)
	if not astray.is_empty():
		print("WARNING notes hung outside the room they belong to, see spots.json: ", astray)
	print("default world: %d items, each found from its notes as the treasure" % world.items.size())
	finished += 1

func test_default_secrets() -> void:
	var world := WorldGen.generate(WorldGen.DEFAULT_SEED)
	var reached := reachable(world)
	var chosen := {}
	var at_home := {}
	for n in SECRETS:
		var secret := "%s-%d" % [SECRET, n]
		var treasure := Hints.choose_treasure(world, secret)
		chosen[treasure] = true
		var tag := "default world, secret %d: " % n
		check_hunt(world, treasure, secret, tag)
		check_places(world, treasure, secret, reached, tag)
		var home: int = WorldGen.item_by_id(world, treasure).room
		var texts: Dictionary = Hints.build(world, treasure, secret).pack.texts
		if world.spots.any(func(spot): return spot.room == home and not parse(texts[spot.id]).is_empty()):
			at_home[home] = true
	for room in world.rooms.size():
		if world.spots.any(func(spot): return spot.room == room) and world.items.any(func(item): return item.room == room):
			check(at_home.has(room), "default world: a clue never hangs in the room of the treasure, room %d" % room)
	print("default world: %d secrets solved, %d different treasures" % [SECRETS, chosen.size()])
	finished += 1

func test_seeds() -> void:
	counted.clear()
	var hunts := 0
	var twins := 0
	for n in SEEDS:
		var world := WorldGen.generate("seed-%d" % n)
		var tag := "seed-%d: " % n
		var reached := reachable(world)
		check(reached.size() == world.rooms.size(), tag + "a room is cut off")
		check_layout(world, tag)
		var secret := "%s-%d" % [SECRET, n]
		var treasure := Hints.choose_treasure(world, secret)
		check_hunt(world, treasure, secret, tag)
		check_places(world, treasure, secret, reached, tag)
		hunts += 1
		var alike := {}
		for item in world.items:
			var key := "%d %s %s %s" % [item.room, item.kind, item.colour, item.mark]
			alike[key] = alike.get(key, 0) + 1
		for item in world.items:
			var twin: bool = alike["%d %s %s %s" % [item.room, item.kind, item.colour, item.mark]] > 1
			if twin or n < FULL_SEEDS:
				check_hunt(world, item.id, secret, tag + "treasure %s: " % item.id)
				hunts += 1
				twins += int(twin)
	print("%d seeds: %d hunts solved, %d of them with a look-alike in the room, counting clues by axis %s" % [SEEDS, hunts, twins, counted])
	finished += 1

func published() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://hunt.json"))

func test_published() -> void:
	var envelope: Dictionary = JSON.parse_string(published().announcement)
	var body: Dictionary = JSON.parse_string(envelope.b)
	var world := WorldGen.generate(body.world)
	check(WorldGen.digest(world) == body.seed, "published hunt belongs to this world")
	check(body.hints.size() == world.spots.size(), "published hunt has a text for every spot")
	var rules := read_notes(body.hints, "published hunt: ")
	check(narrow(world, rules, 0.0).size() == 1, "published notes do not leave exactly one item")
	check(narrow(world, rules, EYE).size() == 1, "published notes are unclear near a middle line")
	var plain := narrow(world, rules, 0.0, false)
	check(plain.size() == 1, "published notes need a half clue to leave one item")
	if plain.size() == 1:
		check_fair(world, plain[0], rules, "published hunt: ")
	print("published hunt: checked")
	finished += 1

func wire_size(hints: Array) -> int:
	return JSON.stringify(JSON.stringify(hints)).to_utf8_buffer().size()

func test_size() -> void:
	var announcement: String = published().announcement
	var body: Dictionary = JSON.parse_string(JSON.parse_string(announcement).b)
	var around := announcement.to_utf8_buffer().size() - wire_size(body.hints)
	check(around > 0, "the envelope has a size")
	var world := WorldGen.generate(WorldGen.DEFAULT_SEED)
	var most := 0
	for n in SECRETS:
		var secret := "%s-%d" % [SECRET, n]
		var texts: Dictionary = Hints.build(world, Hints.choose_treasure(world, secret), secret).pack.texts
		most = maxi(most, around + wire_size(texts.values()))
	for item in world.items:
		most = maxi(most, around + wire_size(Hints.build(world, item.id, SECRET).pack.texts.values()))
	check(most <= LIMIT, "announcement of %d bytes" % most)
	print("announcement: %d bytes around the notes, largest %d of %d" % [around, most, LIMIT])
	finished += 1

func report() -> void:
	var world := WorldGen.generate(WorldGen.DEFAULT_SEED)
	var total: int = world.items.size()
	var left := {}
	var clues := 0
	var ordered := 0
	var unsure := {"x": 0, "z": 0, "any": 0}
	var least := 0
	var random_clues := 0
	var random_notes := 0
	var rng := Rng.new(SECRET, "report")
	for item in world.items:
		var near_x := absf(off_middle(world, item, "x")) < EYE - 0.001 or astride(world, item, "x")
		var near_z := absf(off_middle(world, item, "z")) < EYE - 0.001 or astride(world, item, "z")
		unsure.x += int(near_x)
		unsure.z += int(near_z)
		unsure.any += int(near_x or near_z)
		var texts: Dictionary = Hints.build(world, item.id, SECRET).pack.texts
		var rules := []
		for line: String in texts.values():
			rules.append_array(parse(line))
		clues += rules.size()
		var sets := []
		var last := false
		for rule in rules:
			if rule.on == "order":
				last = true
				sets.append({})
				continue
			var some := {}
			for other in world.items:
				if fits(world, other, rule, EYE):
					some[other.id] = true
			sets.append(some)
			if not left.has(rule.on):
				left[rule.on] = []
			left[rule.on].append(some.size())
		ordered += int(last)
		least += fewest(sets.filter(func(some): return not some.is_empty()), last)
		for n in ORDERS:
			var seen := []
			var clue_count := 0
			var basics := 0
			var counting := false
			var order := rng.shuffled(range(world.spots.size()))
			for i in order.size():
				if order[i] >= rules.size():
					continue
				clue_count += 1
				if rules[order[i]].on == "order":
					counting = true
				else:
					seen.append(sets[order[i]])
					basics += int(not rules[order[i]].on in ["x", "z"])
				if common(seen) == 1 or counting and basics == 4 or clue_count == rules.size():
					random_clues += clue_count
					random_notes += i + 1
					break
	print("DIFFICULTY default world, %d items, every item once as the treasure" % total)
	print("one note alone        items left: average  least  most   ruled out")
	for on in NAMES:
		if not left.has(on):
			continue
		var sum := 0
		for n in left[on]:
			sum += n
		var mean: float = float(sum) / left[on].size()
		print("  %-20s %20.1f %6d %5d %10.1f %%" % [TITLES[on], mean, left[on].min(), left[on].max(), 100.0 * (1.0 - mean / total)])
	print("clue notes placed: %.2f of %d on average" % [float(clues) / total, world.spots.size()])
	print("clue notes needed: %.2f at best, %.2f in random order, which is %.1f notes read with the idle ones" % [float(least) / total, float(random_clues) / total / ORDERS, float(random_notes) / total / ORDERS])
	print("counting clue placed: %d of %d (%.1f %%)" % [ordered, total, 100.0 * ordered / total])
	print("across a middle line or within %.1f m of it: %d east-west, %d north-south, %d either (%.1f %%)" % [EYE, unsure.x, unsure.z, unsure.any, 100.0 * unsure.any / total])
	finished += 1

func common(sets: Array) -> int:
	if sets.is_empty():
		return -1
	var count := 0
	for id in sets[0]:
		count += int(sets.all(func(some): return some.has(id)))
	return count

func fewest(sets: Array, last: bool) -> int:
	var best := 5 if last else sets.size()
	for mask in range(1, 1 << sets.size()):
		var picked := []
		for i in sets.size():
			if mask & (1 << i):
				picked.append(sets[i])
		if picked.size() < best and common(picked) == 1:
			best = picked.size()
	return best
