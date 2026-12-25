extends RefCounted

const Rng := preload("rng.gd")
const Catalog := preload("catalog.gd")
const WorldGen := preload("world_gen.gd")
const Chain := preload("../pow/chain.gd")

const COLOUR_LINES := {
	"red": "It wears the colour of the gather fresh from the pot.",
	"blue": "It wears cobalt, dearest of the powders.",
	"green": "It wears the green of a cheap bottle held to the sun.",
	"yellow": "It wears the yellow of sulphur and warning.",
	"black": "It wears soot, and does not apologise.",
	"white": "It wears the white of opal glass and old lime.",
	"rust": "It wears what rain gives to iron."
}
const MARK_LINES := {
	"circle": "Someone chalked a closed circle on it.",
	"cross": "Someone crossed it out, and was wrong to.",
	"arrow": "A chalk arrow rides on it, pointing nowhere useful.",
	"eye": "A chalk eye on it watches you look.",
	"star": "A chalk star was pinned on it like a medal.",
	"wave": "A chalk wave runs across it."
}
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

static func matches(world: Dictionary, item: Dictionary, clue: Dictionary) -> bool:
	match clue.on:
		"room": return world.rooms[item.room].type == clue.value
		"kind": return item.kind == clue.value
		"colour": return item.colour == clue.value
		"mark": return item.mark == clue.value
		"east": return half(world, item, 0) == clue.value
		"south": return half(world, item, 1) == clue.value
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
	var room_line: String
	match room.type:
		"furnace_hall": room_line = "where the great fire stood and the windows are tallest"
		"yard": room_line = "under the open sky, where the trucks once turned"
		_: room_line = Catalog.ROOMS[room.type].riddle
	var clues := [
		{"on": "room", "value": room.type, "text": "Seek %s." % room_line},
		{"on": "kind", "value": target.kind, "text": "What you want is %s." % Catalog.KINDS[target.kind].riddle},
		{"on": "colour", "value": target.colour, "text": COLOUR_LINES[target.colour]},
		{"on": "mark", "value": target.mark, "text": MARK_LINES[target.mark]},
		{"on": "east", "value": half(world, target, 0), "text": "Keep to the half of the room where the sun %s." % ("rises" if half(world, target, 0) == 1 else "sets")},
		{"on": "south", "value": half(world, target, 1), "text": "Keep to the half of the room %s the north star." % ("farther from" if half(world, target, 1) == 1 else "nearer")}
	]
	var rest := candidates(world, clues)
	if rest.size() > 1:
		var same := []
		for item in world.items:
			if item.id in rest:
				same.append(item)
		same.sort_custom(func(a, b):
			if a.pos[0] != b.pos[0]:
				return a.pos[0] < b.pos[0]
			if a.pos[2] != b.pos[2]:
				return a.pos[2] < b.pos[2]
			return a.pos[1] < b.pos[1])
		var rank := 1
		for i in same.size():
			if same[i].id == treasure_id:
				rank = i + 1
		clues.append({"on": "order", "value": treasure_id, "text": "Of its %d twins, count from the sunset side: take number %d." % [same.size(), rank]})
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
