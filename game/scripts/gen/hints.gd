extends RefCounted

const Rng := preload("rng.gd")
const Catalog := preload("catalog.gd")
const WorldGen := preload("world_gen.gd")
const Chain := preload("../pow/chain.gd")

const COLOUR_LINES := {
	"red": "Treasure: it wears the colour of the gather fresh from the pot.",
	"blue": "Treasure: it wears cobalt, dearest of the powders.",
	"green": "Treasure: it wears the green of a cheap bottle held to the sun.",
	"yellow": "Treasure: it wears the yellow of sulphur and warning.",
	"black": "Treasure: it wears soot, and does not apologise.",
	"white": "Treasure: it wears the white of opal glass and old lime.",
	"rust": "Treasure: it wears what rain gives to iron."
}
const MARK_LINES := {
	"circle": "Treasure: someone chalked a closed circle on it.",
	"cross": "Treasure: someone crossed it out, and was wrong to.",
	"arrow": "Treasure: a chalk arrow rides on it, pointing nowhere useful.",
	"eye": "Treasure: a chalk eye on it watches you look.",
	"star": "Treasure: a chalk star was pinned on it like a medal.",
	"wave": "Treasure: a chalk wave runs across it."
}
const OPEN_ROOMS := {
	"furnace_hall": "where the great fire stood and the windows are tallest",
	"yard": "under the open sky, where the trucks once turned"
}
const HALF_LINES := {
	"east": ["Treasure: west half of its room, toward the sunset.", "Treasure: east half of its room, away from the sunset."],
	"south": ["Treasure: north half of its room, away from the sun.", "Treasure: south half of its room, toward the sun."]
}
const COUNT_LINE := "Treasure: %d alike there. %s, take number %d."
const CLEAR := 5
const LEVEL := 1
const COUNTS := [
	{"axis": 0, "then": -1, "text": "From the west"},
	{"axis": 2, "then": -1, "text": "From the north"},
	{"axis": 1, "then": -1, "text": "From the floor up"},
	{"axis": 0, "then": 1, "text": "From the west, low before high"},
	{"axis": 2, "then": 1, "text": "From the north, low before high"},
	{"axis": 0, "then": 2, "text": "From the west, ties north first"},
	{"axis": 2, "then": 0, "text": "From the north, ties west first"}
]
const FLAVOUR := [
	"Shift ends when the pot is empty.",
	"Do not trust the night foreman.",
	"I counted the windows twice. One more each time.",
	"THE FIRE KNOWS",
	"Sweep your own shards.",
	"We were never paid for November.",
	"Cold glass lies. Warm glass forgets.",
	"K. was here, then the roof was not.",
	"No smoking near the soda.",
	"Listen: the pipes still tick.",
	"The kettle in the canteen still smells of iron.",
	"Who left the yard gate to the foxes?",
	"Twelve on the roster, eleven coats.",
	"Sand in my boots, sand in my bread.",
	"The blue batch was never signed for.",
	"Do not sit under the skylights.",
	"Ask the gaffer about the second ledger.",
	"One pot cracked at midnight. We heard it sing.",
	"GONE FISHING, BACK NEVER",
	"The clock in the office runs on spite.",
	"Straw keeps secrets better than men.",
	"My lungs are full of Sunday.",
	"Somebody keeps moving the ladder.",
	"The fern came in before the owners left.",
	"PAY THE BLOWERS",
	"Seven bottles on the sill, none of them ours.",
	"If the whistle blows twice, keep walking.",
	"The night train took the last good crates.",
	"Mind the step that is not there.",
	"Glass remembers the breath that made it.",
	"The rats have formed a union."
]

static func room_line(type: String) -> String:
	return "Treasure: seek %s." % (OPEN_ROOMS[type] if OPEN_ROOMS.has(type) else Catalog.ROOMS[type].riddle)

static func kind_line(kind: String) -> String:
	return "Treasure: find %s." % Catalog.KINDS[kind].riddle

static func choose_treasure(world: Dictionary, secret: String) -> String:
	var rng := Rng.new(secret, "treasure/" + world.seed)
	return world.items[rng.below(world.items.size())].id

static func commitment(world_digest: String, pow_result: String) -> String:
	return Rng.sha_hex("th/commit/v1|%s|%s" % [world_digest, pow_result])

static func is_treasure(world_digest: String, published: String, pow_result: String) -> bool:
	return commitment(world_digest, pow_result) == published

static func publish(world: Dictionary, secret: String) -> Dictionary:
	assert(secret.length() >= 32)
	var treasure := choose_treasure(world, secret)
	var chain := Chain.new(WorldGen.item_by_id(world, treasure).hash, world.pow_iterations)
	chain.step(world.pow_iterations)
	var world_digest := WorldGen.digest(world)
	return {"world": world_digest, "commitment": commitment(world_digest, chain.result()), "hints": build(world, treasure, secret).pack}

static func half(world: Dictionary, item: Dictionary, axis: int) -> int:
	var rect: Array = world.rooms[item.room].rect
	var at: int = item.pos[0] if axis == 0 else item.pos[2]
	return 0 if 2 * at < rect[axis] + rect[axis + 2] else 1

static func span(item: Dictionary, axis: int) -> Array:
	if axis == 1:
		return [2 * item.pos[1], 2 * (item.pos[1] + item.size[1])]
	var across: int = item.size[2 - axis] if item.yaw % 2 == 1 else item.size[axis]
	return [2 * item.pos[axis] - across, 2 * item.pos[axis] + across]

static func unsure(world: Dictionary, item: Dictionary, axis: int) -> bool:
	var rect: Array = world.rooms[item.room].rect
	var middle: int = rect[axis] + rect[axis + 2]
	var body := span(item, 2 * axis)
	return body[0] < middle and body[1] > middle or absi(body[0] + body[1] - 2 * middle) < 4 * CLEAR

static func lead(a: Dictionary, b: Dictionary, axis: int) -> int:
	var p := span(a, axis)
	var q := span(b, axis)
	return mini(q[0] - p[0], q[1] - p[1])

static func apart(a: Dictionary, b: Dictionary, axis: int) -> int:
	return maxi(lead(a, b, axis), lead(b, a, axis))

static func count_axis(way: Dictionary, a: Dictionary, b: Dictionary) -> int:
	if apart(a, b, way.axis) >= 2 * CLEAR:
		return way.axis
	if way.then < 0 or lead(a, b, way.axis) < -2 * LEVEL or lead(b, a, way.axis) < -2 * LEVEL:
		return -1
	if apart(a, b, way.then) < 2 * CLEAR:
		return -1
	if way.then == 1 and a.on != b.id and b.on != a.id:
		return -1
	return way.then

static func comes_before(way: Dictionary, a: Dictionary, b: Dictionary) -> bool:
	return lead(a, b, count_axis(way, a, b)) > 0

static func margin(way: Dictionary, target: Dictionary, twins: Array) -> int:
	var least := -1
	for other in twins:
		var axis := count_axis(way, target, other)
		if axis < 0:
			return 0
		var space := apart(target, other, axis)
		least = space if least < 0 else mini(least, space)
	return least

static func ordinal(target: Dictionary, twins: Array) -> Dictionary:
	var best := {}
	var most := 0
	for way in COUNTS:
		var space := margin(way, target, twins)
		if space > most:
			best = way
			most = space
	if best.is_empty():
		return {}
	var rank := 1 + twins.filter(func(other): return comes_before(best, other, target)).size()
	return {"on": "order", "value": target.id, "text": COUNT_LINE % [twins.size() + 1, best.text, rank]}

static func matches(world: Dictionary, item: Dictionary, clue: Dictionary) -> bool:
	match clue.on:
		"room": return world.rooms[item.room].type == clue.value
		"kind": return item.kind == clue.value
		"colour": return item.colour == clue.value
		"mark": return item.mark == clue.value
		"east": return unsure(world, item, 0) or half(world, item, 0) == clue.value
		"south": return unsure(world, item, 1) or half(world, item, 1) == clue.value
		"order": return item.id == clue.value
	return false

static func candidates(world: Dictionary, clues: Array) -> Array:
	var out := []
	for item in world.items:
		var ok := true
		for clue in clues:
			if not matches(world, item, clue):
				ok = false
				break
		if ok:
			out.append(item.id)
	return out

static func build(world: Dictionary, treasure_id: String, secret: String) -> Dictionary:
	var rng := Rng.new(secret, "hints/" + world.seed)
	var target := {}
	for item in world.items:
		if item.id == treasure_id:
			target = item
	assert(not target.is_empty())
	var room: Dictionary = world.rooms[target.room]
	var clues := [
		{"on": "room", "value": room.type, "text": room_line(room.type)},
		{"on": "kind", "value": target.kind, "text": kind_line(target.kind)},
		{"on": "colour", "value": target.colour, "text": COLOUR_LINES[target.colour]},
		{"on": "mark", "value": target.mark, "text": MARK_LINES[target.mark]}
	]
	var alike := candidates(world, clues)
	if not unsure(world, target, 0):
		var east := half(world, target, 0)
		clues.append({"on": "east", "value": east, "text": HALF_LINES.east[east]})
	if not unsure(world, target, 1):
		var south := half(world, target, 1)
		clues.append({"on": "south", "value": south, "text": HALF_LINES.south[south]})
	if alike.size() > 1:
		var twins: Array = world.items.filter(func(item): return item.id in alike and item.id != treasure_id)
		var last := ordinal(target, twins)
		assert(not last.is_empty())
		clues.append(last)
	var near := []
	var far := []
	for spot in world.spots:
		(near if spot.room == target.room else far).append(spot)
	var order := rng.shuffled(far) + rng.shuffled(near)
	assert(order.size() >= clues.size())
	var texts := {}
	var shuffled := rng.shuffled(clues)
	var flavour := rng.shuffled(FLAVOUR)
	for i in order.size():
		texts[order[i].id] = shuffled[i].text if i < shuffled.size() else flavour[(i - shuffled.size()) % flavour.size()]
	var sorted := {}
	for spot in world.spots:
		sorted[spot.id] = texts[spot.id]
	return {"pack": {"version": 1, "texts": sorted}, "clues": clues}
