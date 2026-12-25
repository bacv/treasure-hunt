extends RefCounted

const Rng := preload("rng.gd")
const Catalog := preload("catalog.gd")

const VERSION := 1
const ROOM_COUNT := 14
const DEFAULT_SEED := "glassworks-1"
const DEFAULT_ITERATIONS := 40000000
const DOOR_WIDTH := 24
const DOOR_DEPTH := 26
const GAP := 10
const HALL := [-220, -100, 220, 100]
const HALL_DOOR_WIDTH := 56
const YARD := [-200, 106, 340, 200]
const HALL_RESERVED := [
	[-220, -100, -172, 100],
	[-162, -52, -58, 52],
	[-52, -88, 98, -36],
	[-58, 14, 98, 30],
	[104, -54, 172, 30]
]
const MOVED := {"glassworks-1": {
	"r00.i07": [212, 63], "r00.i12": [-52, 88], "r00.i13": [93, -96], "r00.i15": [57, 87], "r00.i18": [119, 95], "r00.i19": [211, -57],
	"r04.i08": [719, -325], "r07.i13": [486, -658], "r10.i07": [809, -383],
	"r13.i03": [-116, 172], "r13.i04": [-73, 172], "r13.i07": [212, 154]
}}

static func generate(seed_text: String, iterations: int = DEFAULT_ITERATIONS) -> Dictionary:
	var world := {"version": VERSION, "seed": seed_text, "pow_iterations": iterations,
		"rooms": [], "doors": [], "items": [], "greenery": [], "spots": []}
	_layout(world)
	for room in world.rooms:
		_furnish(world, room)
	for room in world.rooms:
		_spots(world, room)
		_greenery(world, room)
	var moved: Dictionary = MOVED.get(seed_text, {})
	for item in world.items:
		if moved.has(item.id):
			item.pos = [moved[item.id][0], item.pos[1], moved[item.id][1]]
			item.hash = item_hash(world, item)
	return world

static func digest(world: Dictionary) -> String:
	return Rng.sha_hex("th/world/v1|" + JSON.stringify(world, "", true))

static func item_by_id(world: Dictionary, id: String) -> Dictionary:
	for item in world.items:
		if item.id == id:
			return item
	return {}

static func metres(position: Array) -> Vector3:
	return Vector3(position[0], position[1], position[2]) / 10.0

static func overlaps(a: Array, b: Array, gap: int = 0) -> bool:
	return a[0] < b[2] + gap and b[0] < a[2] + gap and a[1] < b[3] + gap and b[1] < a[3] + gap

static func footprint(item: Dictionary) -> Array:
	var turned: bool = item.yaw % 2 == 1
	var w: int = item.size[2] if turned else item.size[0]
	var d: int = item.size[0] if turned else item.size[2]
	var x: int = item.pos[0] - w / 2
	var z: int = item.pos[2] - d / 2
	return [x, z, x + w, z + d]

static func _room(id: int, type: String, rect: Array, height: int, outdoor: bool) -> Dictionary:
	var title := type
	if type == "furnace_hall":
		title = "Furnace Hall"
	elif type == "yard":
		title = "Yard"
	else:
		title = Catalog.ROOMS[type].name
	return {"id": id, "type": type, "name": title, "rect": rect, "height": height, "outdoor": outdoor}

static func _layout(world: Dictionary) -> void:
	var rng := Rng.new(world.seed, "layout")
	world.rooms.append(_room(0, "furnace_hall", HALL.duplicate(), 90, false))
	var types := rng.shuffled(Catalog.ROOMS.keys())
	var next := 0
	while world.rooms.size() < ROOM_COUNT - 1 and next < types.size():
		var type: String = types[next]
		_attach(world, rng, type)
		next += 1
	var yard := _room(world.rooms.size(), "yard", YARD.duplicate(), 0, true)
	world.rooms.append(yard)
	world.doors.append({"a": 0, "b": yard.id, "kind": "climb", "pos": [-28, 0, 100], "axis": "x", "width": DOOR_WIDTH})

static func _attach(world: Dictionary, rng: Rng, type: String) -> bool:
	var spec: Dictionary = Catalog.ROOMS[type]
	for attempt in 400:
		var parent: Dictionary = world.rooms[0] if world.rooms.size() == 1 else world.rooms[rng.below(world.rooms.size())]
		var w := rng.between(spec.size[0][0] / 10, spec.size[0][1] / 10) * 10
		var d := rng.between(spec.size[1][0] / 10, spec.size[1][1] / 10) * 10
		var side: int = 0 if parent.id == 0 else rng.below(3)
		var p: Array = parent.rect
		var rect: Array
		var door: Dictionary
		if side == 0 or side == 1:
			var x0: int = p[2] if side == 0 else p[0] - w
			var z0: int
			if parent.id == 0:
				z0 = rng.between(-d + HALL_DOOR_WIDTH / 2 + 2, -HALL_DOOR_WIDTH / 2 - 2)
			else:
				z0 = rng.between(p[1] - d + DOOR_WIDTH + 8, p[3] - DOOR_WIDTH - 8)
			rect = [x0, z0, x0 + w, z0 + d]
			var low := maxi(p[1], z0)
			var high := mini(p[3], z0 + d)
			var centre := 0 if parent.id == 0 else (low + high) / 2
			var width := HALL_DOOR_WIDTH if parent.id == 0 else DOOR_WIDTH
			door = {"a": parent.id, "b": world.rooms.size(), "kind": "door", "pos": [p[2] if side == 0 else p[0], 0, centre], "axis": "z", "width": width}
		else:
			var x0 := rng.between(p[0] - w + DOOR_WIDTH + 8, p[2] - DOOR_WIDTH - 8)
			rect = [x0, p[1] - d, x0 + w, p[1]]
			var centre := (maxi(p[0], x0) + mini(p[2], x0 + w)) / 2
			door = {"a": parent.id, "b": world.rooms.size(), "kind": "door", "pos": [centre, 0, p[1]], "axis": "x", "width": DOOR_WIDTH}
		if rect[3] > HALL[3] or (rect[0] < HALL[2] and rect[1] < HALL[1] and rect[2] > HALL[0] and rect[3] > HALL[1]):
			continue
		var free := true
		for other in world.rooms:
			if overlaps(rect, other.rect):
				free = false
				break
		if not free:
			continue
		world.rooms.append(_room(world.rooms.size(), type, rect, spec.height, false))
		world.doors.append(door)
		return true
	return false

static func door_clearances(world: Dictionary, room_id: int) -> Array:
	var out := []
	for door in world.doors:
		if door.a != room_id and door.b != room_id:
			continue
		var half: int = door.width / 2 + 2
		var x: int = door.pos[0]
		var z: int = door.pos[2]
		if door.axis == "z":
			out.append([x - DOOR_DEPTH, z - half, x + DOOR_DEPTH, z + half])
		else:
			out.append([x - half, z - DOOR_DEPTH, x + half, z + DOOR_DEPTH])
	return out

static func _furnish(world: Dictionary, room: Dictionary) -> void:
	var rng := Rng.new(world.seed, "items/%d" % room.id)
	var wall: Array
	var floor_list: Array
	if room.type == "furnace_hall":
		wall = [["crate", 3, 6], ["shelf", 2, 3], ["workbench", 1, 2], ["barrel", 2, 4], ["locker", 1, 3]]
		floor_list = [["crate", 2, 5], ["barrel", 2, 4], ["handcart", 1, 2], ["mould_rack", 1, 2]]
	elif room.type == "yard":
		wall = []
		floor_list = [["crate", 3, 5], ["barrel", 3, 5], ["pallet_stack", 2, 3], ["handcart", 1, 2], ["gas_cylinder", 1, 2]]
	else:
		wall = Catalog.ROOMS[room.type].wall
		floor_list = Catalog.ROOMS[room.type].floor
	var blocked := door_clearances(world, room.id)
	if room.type == "furnace_hall":
		blocked.append_array(HALL_RESERVED)
	var placed := []
	var count := 0
	for group in [[floor_list, false], [wall, true]]:
		for entry in group[0]:
			for n in rng.between(entry[1], entry[2]):
				count = _place(world, room, rng, entry[0], group[1], blocked, placed, count)

static func _place(world: Dictionary, room: Dictionary, rng: Rng, kind: String, at_wall: bool, blocked: Array, placed: Array, count: int) -> int:
	var size: Array = Catalog.KINDS[kind].size
	var r: Array = room.rect
	for attempt in 60:
		var yaw := rng.below(4)
		var w: int = size[2] if yaw % 2 == 1 else size[0]
		var d: int = size[0] if yaw % 2 == 1 else size[2]
		var margin := 1 if at_wall else GAP + 2
		if r[2] - r[0] - w < 2 * margin or r[3] - r[1] - d < 2 * margin:
			continue
		var x := rng.between(r[0] + margin, r[2] - margin - w)
		var z := rng.between(r[1] + margin, r[3] - margin - d)
		if at_wall:
			match yaw:
				0: z = r[1] + 1
				1: x = r[0] + 1
				2: z = r[3] - 1 - d
				3: x = r[2] - 1 - w
		var rect := [x, z, x + w, z + d]
		var free := true
		for other in blocked:
			if overlaps(rect, other):
				free = false
				break
		if free:
			for other in placed:
				if overlaps(rect, other, GAP):
					free = false
					break
		if not free:
			continue
		placed.append(rect)
		_add_item(world, room, rng, kind, [x + w / 2, 0, z + d / 2], yaw, count, "")
		count += 1
		if kind == "crate" and rng.below(3) == 0:
			var below: Dictionary = world.items[-1]
			_add_item(world, room, rng, kind, [below.pos[0], size[1], below.pos[2]], yaw, count, below.id)
			count += 1
		return count
	return count

static func _add_item(world: Dictionary, room: Dictionary, rng: Rng, kind: String, position: Array, yaw: int, index: int, on: String) -> void:
	var spec: Dictionary = Catalog.KINDS[kind]
	var item := {"id": "r%02d.i%02d" % [room.id, index], "room": room.id, "kind": kind,
		"colour": rng.pick(Catalog.COLOURS), "mark": rng.pick(Catalog.MARKS), "pos": position, "yaw": yaw,
		"size": spec.size.duplicate(), "climbable": spec.climbable, "explorable": true, "on": on}
	item["hash"] = item_hash(world, item)
	world.items.append(item)

static func item_hash(world: Dictionary, item: Dictionary) -> String:
	return Rng.sha_hex("th/item/v1|%d|%d|%d|%s|%s|%s|%s|%s|%d,%d,%d|%d" % [world.version, world.pow_iterations,
		world.seed.to_utf8_buffer().size(), world.seed, item.id, item.kind, item.colour, item.mark,
		item.pos[0], item.pos[1], item.pos[2], item.yaw])

static func _spots(world: Dictionary, room: Dictionary) -> void:
	var rng := Rng.new(world.seed, "spots/%d" % room.id)
	var r: Array = room.rect
	var wanted := 3 if room.type in ["furnace_hall", "yard"] else 2
	var taken := door_clearances(world, room.id)
	for item in world.items:
		if item.room == room.id:
			taken.append(footprint(item))
	var made := 0
	for attempt in 200:
		if made == wanted:
			break
		var rect: Array
		var position: Array
		var yaw := rng.below(4)
		var kind: String = rng.pick(["note", "graffiti", "tag"])
		if room.outdoor:
			kind = "tag" if rng.below(2) == 0 else "graffiti"
			var x := rng.between(r[0] + 10, r[2] - 10)
			var z := rng.between(r[1] + 10, r[3] - 10)
			rect = [x - 8, z - 8, x + 8, z + 8]
			position = [x, 0, z]
		else:
			var along_x := yaw % 2 == 0
			var t := rng.between((r[0] if along_x else r[1]) + 14, (r[2] if along_x else r[3]) - 14)
			match yaw:
				0:
					position = [t, 14, r[1]]
					rect = [t - 10, r[1], t + 10, r[1] + 3]
				1:
					position = [r[0], 14, t]
					rect = [r[0], t - 10, r[0] + 3, t + 10]
				2:
					position = [t, 14, r[3]]
					rect = [t - 10, r[3] - 3, t + 10, r[3]]
				3:
					position = [r[2], 14, t]
					rect = [r[2] - 3, t - 10, r[2], t + 10]
			if room.type == "furnace_hall" and yaw != 0 and yaw != 2:
				continue
		var free := true
		for other in taken:
			if overlaps(rect, other):
				free = false
				break
		if not free:
			continue
		taken.append(rect)
		world.spots.append({"id": "r%02d.s%d" % [room.id, made], "room": room.id, "kind": kind, "pos": position, "yaw": yaw})
		made += 1

static func _greenery(world: Dictionary, room: Dictionary) -> void:
	var rng := Rng.new(world.seed, "greenery/%d" % room.id)
	var r: Array = room.rect
	var count := 40 if room.outdoor else rng.between(3, 12)
	for n in count:
		var x := rng.between(r[0] + 3, r[2] - 3)
		var z := rng.between(r[1] + 3, r[3] - 3)
		if not room.outdoor:
			match rng.below(4):
				0: z = r[1] + 3
				1: x = r[0] + 3
				2: z = r[3] - 3
				3: x = r[2] - 3
		world.greenery.append({"room": room.id, "kind": rng.pick(["grass", "fern", "moss"] if not room.outdoor else ["grass", "fern"]),
			"pos": [x, 0, z], "scale": rng.between(5, 13)})
