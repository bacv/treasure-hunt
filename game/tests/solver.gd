extends RefCounted

const Catalog := preload("../scripts/gen/catalog.gd")
const Hints := preload("../scripts/gen/hints.gd")

const PLACE := "place"
const HALF := "half"
const WAY := "way"
const UNREAD := "unread"
const LEAKS := [PLACE, HALF, WAY, UNREAD]
const MOST_ALIKE := 30
const MOST_CLUES := 7
const FIRST_HALVES := {
	"Keep to the half of the room where the sun sets.": {"on": "east", "value": 0},
	"Keep to the half of the room where the sun rises.": {"on": "east", "value": 1},
	"Keep to the half of the room nearer the north star.": {"on": "south", "value": 0},
	"Keep to the half of the room farther from the north star.": {"on": "south", "value": 1}
}

static var _lines := {}

var world: Dictionary
var items := {}
var spots := {}
var _groups := {}
var _fitting := {}
var _expected := {}
var _astride := {}
var _room_spots := {}

func _init(for_world: Dictionary) -> void:
	world = for_world
	for item in world.items:
		items[item.id] = item
		var key := _key(item)
		if not _groups.has(key):
			_groups[key] = []
		_groups[key].append(item)
	for spot in world.spots:
		spots[spot.id] = spot
		_room_spots[spot.room] = _room_spots.get(spot.room, 0) + 1

static func lines() -> Dictionary:
	if not _lines.is_empty():
		return _lines
	var out := {}
	for type in Catalog.ROOMS.keys() + Hints.OPEN_ROOMS.keys():
		out[Hints.room_line(type)] = {"on": "room", "value": type}
	for colour in Hints.COLOUR_LINES:
		out[Hints.COLOUR_LINES[colour]] = {"on": "colour", "value": colour}
	for mark in Hints.MARK_LINES:
		out[Hints.MARK_LINES[mark]] = {"on": "mark", "value": mark}
	for line: String in out.keys():
		var bare := line.trim_prefix("Treasure: ")
		out[bare[0].to_upper() + bare.substr(1)] = out[line]
	for kind in Catalog.KINDS:
		out[Hints.kind_line(kind)] = {"on": "kind", "value": kind}
		out["What you want is %s." % Catalog.KINDS[kind].riddle] = {"on": "kind", "value": kind}
	for on in Hints.HALF_LINES:
		for value in 2:
			out[Hints.HALF_LINES[on][value]] = {"on": on, "value": value}
	out.merge(FIRST_HALVES)
	for way in Hints.COUNTS:
		for alike in range(2, MOST_ALIKE + 1):
			for take in range(1, alike + 1):
				out[Hints.COUNT_LINE % [alike, way.text, take]] = {"on": "count", "way": way, "alike": alike, "take": take}
	for line in Hints.FLAVOUR:
		out[line] = {"on": "idle"}
	_lines = out
	return out

static func read(text: String) -> Dictionary:
	return lines().get(text, {})

static func is_clue(text: String) -> bool:
	return read(text).get("on", "idle") != "idle"

func twins(item: Dictionary) -> Array:
	return _groups[_key(item)].filter(func(other): return other.id != item.id)

func can_be_told(item: Dictionary) -> bool:
	var others := twins(item)
	return others.is_empty() or not Hints.ordinal(item, others).is_empty()

func reader(texts: Array) -> Array:
	var sets := []
	for text: String in texts:
		if is_clue(text):
			sets.append(_fits(text))
	if sets.is_empty():
		return items.keys()
	sets.sort_custom(func(a, b): return a.size() < b.size())
	var left: Array = sets[0].keys()
	for i in range(1, sets.size()):
		left = left.filter(func(id): return sets[i].has(id))
	return left

func sharp(notes: Dictionary, leaks: Array = LEAKS) -> Array:
	return sharpen(reader(notes.values()), notes, leaks)

func sharpen(left: Array, notes: Dictionary, leaks: Array) -> Array:
	var seen := {}
	var barred := {}
	var been := {}
	var halves := []
	var count := ""
	for id in notes:
		var room: int = spots[id].room
		been[room] = been.get(room, 0) + 1
		if not is_clue(notes[id]):
			continue
		seen[notes[id]] = true
		barred[room] = true
		match read(notes[id]).on:
			"east": halves.append(0)
			"south": halves.append(1)
			"count": count = notes[id]
	var placed := PLACE in leaks
	var halved := HALF in leaks and not halves.is_empty()
	var counted := WAY in leaks and count != ""
	var tight: bool = UNREAD in leaks and spots.size() - notes.size() - _room_spots.values().max() < MOST_CLUES
	if not (placed and not barred.is_empty() or halved or counted or tight):
		return left
	var out := []
	for id in left:
		var item: Dictionary = items[id]
		if placed and barred.has(item.room):
			continue
		if halved and _is_astride(item, halves):
			continue
		if counted and not count in expected(id):
			continue
		if tight:
			var unread := spots.size() - notes.size()
			if placed:
				unread -= _room_spots.get(item.room, 0) - been.get(item.room, 0)
			if unread < expected(id).size():
				var missing := 0
				for text in expected(id):
					missing += int(not seen.has(text))
				if missing > unread:
					continue
		out.append(id)
	return out

func odds(notes: Dictionary, left: Array) -> Dictionary:
	var been := {}
	var seen := 0
	for id in notes:
		been[spots[id].room] = been.get(spots[id].room, 0) + 1
		seen += int(is_clue(notes[id]))
	var out := {}
	var known := {}
	var total := 0.0
	for id in left:
		var room: int = items[id].room
		var clues: int = expected(id).size()
		var key := room * 10 + clues
		if not known.has(key):
			var elsewhere: int = spots.size() - _room_spots.get(room, 0)
			var unread: int = elsewhere - (notes.size() - been.get(room, 0))
			known[key] = _ways(unread, clues - seen) / _ways(elsewhere, clues)
		out[id] = known[key]
		total += out[id]
	for id in out:
		out[id] /= total
	return out

func expected(id: String) -> Array:
	if _expected.has(id):
		return _expected[id]
	var item: Dictionary = items[id]
	var out := [Hints.room_line(world.rooms[item.room].type), Hints.kind_line(item.kind), Hints.COLOUR_LINES[item.colour], Hints.MARK_LINES[item.mark]]
	for axis in 2:
		if not Hints.unsure(world, item, axis):
			out.append(Hints.HALF_LINES[["east", "south"][axis]][Hints.half(world, item, axis)])
	var others := twins(item)
	if not others.is_empty():
		var last := Hints.ordinal(item, others)
		if not last.is_empty():
			out.append(last.text)
	_expected[id] = out
	return out

func _fits(text: String) -> Dictionary:
	if not _fitting.has(text):
		var clue := read(text)
		var out := {}
		for id in items:
			if _counted(items[id], clue) if clue.on == "count" else Hints.matches(world, items[id], clue):
				out[id] = true
		_fitting[text] = out
	return _fitting[text]

func _is_astride(item: Dictionary, axes: Array) -> bool:
	if not _astride.has(item.id):
		_astride[item.id] = [Hints.unsure(world, item, 0), Hints.unsure(world, item, 1)]
	for axis in axes:
		if _astride[item.id][axis]:
			return true
	return false

func _counted(item: Dictionary, clue: Dictionary) -> bool:
	var others := twins(item)
	if others.size() + 1 != clue.alike or Hints.margin(clue.way, item, others) <= 0:
		return false
	return 1 + others.filter(func(other): return Hints.comes_before(clue.way, other, item)).size() == clue.take

func _key(item: Dictionary) -> String:
	return "%d %s %s %s" % [item.room, item.kind, item.colour, item.mark]

func _ways(places: int, clues: int) -> float:
	var out := 1.0
	for i in clues:
		out *= places - i
	return out
