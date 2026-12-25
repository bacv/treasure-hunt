extends Node

const CELL := 0.25
const RADIUS := 0.28
const TALL := 1.72
const RISE := 2.0
const CLEAR := 0.34
const CAP := 400000
const SEEDS: Array[Vector3] = [Vector3(7.5, 0.0, 0.4), Vector3(-17.85, 3.47, 6.1)]
const PROUD := 0.075
const GRID := Vector2i(5, 3)
const FLUES := {"boiler": [0.3, 0.09, 0.15, 1.4]}
const LETTERING := {"note": [0.23, 0.0, 0.17], "tag": [0.6, 0.1, 0.2], "graffiti": [1.0, 0.35, 0.35]}

var main: Node3D
var space: PhysicsDirectSpaceState3D
var capsule := CapsuleShape3D.new()
var names: PackedStringArray = []
var faces := PackedVector3Array()
var index := {}
var fault := Fault.new()
var ended := false
var cut := false
var tally := {"unreachable": 0, "clipped": 0, "buried": 0, "unbacked": 0, "blocked": 0}
var bodies := {}
var rects := {}
var spots := {}
var gone := {}


class Fault extends Logger:
	var count := 0

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor: bool, type: int, _traces: Array[ScriptBacktrace]) -> void:
		if type == ERROR_TYPE_SCRIPT:
			count += 1


func _ready() -> void:
	OS.add_logger(fault)
	main.player.driven = true
	run.call_deferred()


func _process(_delta: float) -> void:
	if fault.count and not ended:
		finish("a script error stopped the check")


func _exit_tree() -> void:
	OS.remove_logger(fault)


func finish(broken := "") -> void:
	if ended:
		return
	ended = true
	if not broken and fault.count:
		broken = "%d script errors during the check" % fault.count
	if not broken and cut:
		broken = "a flood stopped at %d cells, before it had covered the world" % CAP
	var total: int = tally.values().reduce(func(a: int, b: int) -> int: return a + b)
	if broken:
		print("BROKEN  %s" % broken)
	print("WALK %s, of %d things %d unreachable, %d clipped, %d buried, %d unbacked, %d floor regions blocked" % ["BROKEN" if broken else ("FAILED" if total else "PASSED"),
		main.hunt.things.size() if main.hunt else 0, tally.unreachable, tally.clipped, tally.buried, tally.unbacked, tally.blocked])
	get_tree().quit(1 if broken or total else 0)


func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func down(x: float, z: float, from: float, to: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(Vector3(x, from, z), Vector3(x, to, z))
	query.exclude = [main.player.get_rid()]
	return space.intersect_ray(query)


func fits(p: Vector3) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.transform = Transform3D(Basis(), p + Vector3(0, CLEAR + capsule.height / 2.0, 0))
	query.exclude = [main.player.get_rid()]
	return space.intersect_shape(query, 1).is_empty()


func key(p: Vector3) -> Vector3i:
	return Vector3i(roundi(p.x / CELL), roundi(p.y / 0.5), roundi(p.z / CELL))


func flood(rise: float) -> Dictionary:
	var seen := {}
	var queue: Array[Vector3] = []
	for s in SEEDS:
		seen[key(s)] = s
		queue.append(s)
	var head := 0
	while head < queue.size() and head < CAP:
		var p := queue[head]
		head += 1
		for step: Vector3 in [Vector3(CELL, 0, 0), Vector3(-CELL, 0, 0), Vector3(0, 0, CELL), Vector3(0, 0, -CELL)]:
			var n := p + step
			var tops := [p.y + 0.4]
			if rise > 0.4:
				tops.append(p.y + rise)
			for top: float in tops:
				var hit := down(n.x, n.z, top, p.y - 12.0)
				if hit.is_empty() or hit.normal.y < 0.65:
					continue
				var q := Vector3(n.x, hit.position.y, n.z)
				var k := key(q)
				if seen.has(k) or not fits(q):
					continue
				if q.y > p.y + 0.4 and not fits(Vector3(p.x, q.y, p.z)):
					continue
				seen[k] = q
				queue.append(q)
			if rise > 0.4:
				for reach: float in [2.0, 3.0]:
					var far := p + step * reach
					var hit := down(far.x, far.z, p.y + rise, p.y + 0.4)
					if hit.is_empty() or hit.normal.y < 0.75:
						continue
					var q := Vector3(far.x, hit.position.y, far.z)
					var k := key(q)
					if seen.has(k) or not fits(q) or not fits(Vector3(p.x, q.y, p.z)):
						continue
					seen[k] = q
					queue.append(q)
	cut = cut or head < queue.size()
	return seen


func columns(cells: Dictionary) -> Dictionary:
	var out := {}
	for p: Vector3 in cells.values():
		var c := Vector2i(roundi(p.x / CELL), roundi(p.z / CELL))
		if not out.has(c):
			out[c] = []
		out[c].append(p)
	return out


func focusable(thing: Dictionary, grid: Dictionary, solid := false) -> String:
	var player: Player = main.player
	var near_any := false
	var low: Vector3 = thing.low
	var high: Vector3 = thing.high
	var r: Array = room_of(thing.id).rect
	for x in range(maxi(floori((low.x - 1.8) / CELL), ceili(r[0] / 10.0 / CELL)), mini(ceili((high.x + 1.8) / CELL), floori(r[2] / 10.0 / CELL)) + 1):
		for z in range(maxi(floori((low.z - 1.8) / CELL), ceili(r[1] / 10.0 / CELL)), mini(ceili((high.z + 1.8) / CELL), floori(r[3] / 10.0 / CELL)) + 1):
			for p: Vector3 in grid.get(Vector2i(x, z), []):
				if solid and p.y < high.y - 0.1 and p.x > low.x - RADIUS and p.x < high.x + RADIUS and p.z > low.z - RADIUS and p.z < high.z + RADIUS:
					continue
				var eye := p + Vector3(0, 1.2, 0)
				var d: Vector3 = eye.clamp(low, high) - eye
				if d.length() > Player.REACH:
					continue
				near_any = true
				if player.seen(eye, thing):
					return ""
	return "no line of sight from any reachable spot" if near_any else "no reachable spot within reach"


func solids() -> Array:
	return main.look.find_children("*", "MeshInstance3D", true, false).filter(func(node: Node) -> bool: return main.look.slots.get(String(node.name), {}).get("lit", false))


func collect() -> void:
	for node: MeshInstance3D in solids():
		var own := node.mesh.get_faces()
		for v in own:
			faces.append(node.global_transform * v)
		for i in own.size() / 3:
			names.append(String(node.name))
	for i in range(0, faces.size(), 3):
		var bounds := AABB(faces[i], Vector3.ZERO).expand(faces[i + 1]).expand(faces[i + 2])
		for x in range(floori(bounds.position.x), floori(bounds.end.x) + 1):
			for z in range(floori(bounds.position.z), floori(bounds.end.z) + 1):
				var c := Vector2i(x, z)
				if not index.has(c):
					index[c] = []
				index[c].append(i)


func nearby(box: AABB) -> Array:
	var out := {}
	for x in range(floori(box.position.x), floori(box.end.x) + 1):
		for z in range(floori(box.position.z), floori(box.end.z) + 1):
			for i: int in index.get(Vector2i(x, z), []):
				out[i] = true
	var list := out.keys()
	list.sort()
	return list


func holds(box: AABB, i: int) -> bool:
	return box.has_point(faces[i]) and box.has_point(faces[i + 1]) and box.has_point(faces[i + 2])


func shell(thing: Dictionary) -> AABB:
	return AABB(thing.low, thing.high - thing.low).grow(0.15)


func room_of(id: String) -> Dictionary:
	return main.hunt.world.rooms[id.substr(1, 2).to_int()]


func modelled_in(id: String) -> String:
	var room := room_of(id)
	return "outside" if room.outdoor else ("props" if room.id == 0 else "r%02d" % room.id)


func flue(item: Dictionary) -> Dictionary:
	var out := {}
	if not FLUES.has(item.kind):
		return out
	var spec: Array = FLUES[item.kind]
	var turn: float = item.yaw * PI / 2.0
	var foot: Vector3 = main.hunt.WorldGen.metres(item.pos) + Vector3(cos(turn), 0, -sin(turn)) * item.size[0] / 10.0 * spec[0]
	foot.y = (item.pos[1] + item.size[1]) / 10.0 - spec[2]
	var pipe := AABB(foot - Vector3(spec[1], 0, spec[1]), Vector3(spec[1] * 2.0, spec[2] + spec[3], spec[1] * 2.0)).grow(0.005)
	var part := modelled_in(item.id)
	for i: int in nearby(pipe):
		if names[i / 3] == part and holds(pipe, i) and [faces[i], faces[i + 1], faces[i + 2]].all(func(v: Vector3) -> bool: return Vector2(v.x - foot.x, v.z - foot.z).length() < spec[1] + 0.005):
			out[i] = true
	return out


func owned(thing: Dictionary) -> Dictionary:
	var out := flue(main.hunt.WorldGen.item_by_id(main.hunt.world, thing.id))
	var outer := shell(thing)
	var part := modelled_in(thing.id)
	for i: int in nearby(outer):
		if names[i / 3] == part and holds(outer, i):
			out[i] = true
	return out


func crossing(thing: Dictionary, skip: Dictionary, strict := false) -> Array[int]:
	var out: Array[int] = []
	var inner := AABB(thing.low, thing.high - thing.low).grow(-0.08)
	var own := {} if strict else owned(thing)
	for i: int in nearby(inner):
		if not skip.has(i) and not own.has(i) and crosses(faces[i], faces[i + 1], faces[i + 2], inner):
			out.append(i)
	return out


func intruders(things: Array, skip: Dictionary, moved := {}) -> Dictionary:
	var out := {}
	for thing: Dictionary in things:
		var low: Vector3 = thing.low
		var inner := AABB(low, thing.high - low).grow(-0.08)
		var found := crossing(thing, skip, moved.has(thing.id))
		if found.is_empty():
			continue
		var meshes := {}
		var span := AABB()
		for i in found:
			var part := AABB(faces[i], Vector3.ZERO).expand(faces[i + 1]).expand(faces[i + 2]).intersection(inner)
			span = part if meshes.is_empty() else span.merge(part)
			meshes[names[i / 3]] = true
		out[thing.id] = "%d triangles of %s cross it, inside the box from %.2f to %.2f m above its base, %.2f x %.2f m in plan" % [found.size(), meshes.keys(), span.position.y - low.y, span.end.y - low.y, span.size.x, span.size.z]
	return out


func crosses(a: Vector3, b: Vector3, c: Vector3, box: AABB) -> bool:
	var bounds := AABB(a, Vector3.ZERO).expand(b).expand(c)
	if not bounds.intersects(box):
		return false
	for edge: Array in [[a, b], [b, c], [c, a]]:
		if box.intersects_segment(edge[0], edge[1]) != null:
			return true
	for pair: Array in [[0, 1], [0, 2], [0, 4], [1, 3], [1, 5], [2, 3], [2, 6], [3, 7], [4, 5], [4, 6], [5, 7], [6, 7]]:
		if Geometry3D.segment_intersects_triangle(box.get_endpoint(pair[0]), box.get_endpoint(pair[1]), a, b, c) != null:
			return true
	return false


func describe(thing: Dictionary) -> String:
	var middle: Vector3 = (thing.low + thing.high) / 2.0
	return "%s  %s  %s  at (%.1f, %.1f, %.1f)" % [thing.id, thing.name, thing.room, middle.x, middle.y, middle.z]


func run() -> void:
	capsule.radius = RADIUS
	capsule.height = TALL + 0.12 - CLEAR
	await frames(5)
	space = main.player.get_world_3d().direct_space_state
	collect()
	var world: Dictionary = main.hunt.world
	var things: Array = main.hunt.things
	if faces.is_empty():
		return finish("the world has no triangles")
	if main.look.solids.size() != solids().size():
		return finish("only %d of %d solid meshes have collision" % [main.look.solids.size(), solids().size()])
	if things.is_empty() or things.size() != world.items.size() + world.spots.size():
		return finish("%d things for %d items and %d hint spots" % [things.size(), world.items.size(), world.spots.size()])
	if overflowing():
		return finish("lettering larger than the area checked for its kind: %s" % [overflowing()])
	var climbing := flood(RISE)
	var walking := flood(0.4)
	var grid := columns(climbing)
	print("cells climbing %d walking %d triangles %d" % [climbing.size(), walking.size(), faces.size() / 3])
	if cut:
		return finish()
	if walking.size() < 1000 or climbing.size() < 1000:
		return finish("the player can not walk anywhere from the start")
	var items := things.filter(func(t: Dictionary) -> bool: return t.type == "item")
	for thing: Dictionary in things:
		var why := focusable(thing, grid)
		if why:
			tally.unreachable += 1
			print("UNREACHABLE  %s  -  %s" % [describe(thing), why])
	for item: Dictionary in world.items:
		var pipe := flue(item)
		if pipe:
			print("FLUE  %s  -  %d triangles of its own flue count as part of it" % [describe(main.hunt.by_id[item.id]), pipe.size()])
	var inside := intruders(items, {})
	for thing: Dictionary in items:
		if inside.has(thing.id):
			tally.clipped += 1
			print("CLIPPED  %s  -  %s" % [describe(thing), inside[thing.id]])
	var hidden: Array[String] = []
	for spot: Dictionary in world.spots:
		if world.rooms[spot.room].outdoor:
			continue
		var back := bare(spot)
		if buried(spot):
			tally.buried += 1
			print("BURIED  %s  -  %d of %d points of its lettering are covered" % [describe(main.hunt.by_id[spot.id]), covered(spot), GRID.x * GRID.y])
		if back:
			tally.unbacked += 1
			print("UNBACKED  %s  -  no wall behind %d of %d points of its lettering" % [describe(main.hunt.by_id[spot.id]), back, GRID.x * GRID.y])
		if buried(spot) or back:
			hidden.append(spot.id)
	var own := {}
	for thing: Dictionary in items:
		own.merge(owned(thing))
	var kept := PackedVector3Array()
	for i in range(0, faces.size(), 3):
		if not own.has(i):
			kept.append_array([faces[i], faces[i + 1], faces[i + 2]])
	for node: MeshInstance3D in solids():
		for body in node.find_children("*", "StaticBody3D", true, false):
			body.free()
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = false
	shape.set_faces(kept)
	var holder := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	collider.shape = shape
	holder.add_child(collider)
	main.add_child(holder)
	await frames(5)
	var empty := flood(0.4)
	print("cells walking without items %d, triangles removed %d" % [empty.size(), (faces.size() - kept.size()) / 3])
	tally.blocked = pockets(empty, climbing, items)
	if inside or hidden:
		var moves := await propose(inside.keys(), hidden, columns(walking))
		await verify(moves, empty)
	finish()


func box_of(item: Dictionary) -> Dictionary:
	var a: Array = main.hunt.WorldGen.footprint(item)
	return {"id": item.id, "type": "item", "low": Vector3(a[0], item.pos[1], a[1]) / 10.0, "high": Vector3(a[2], item.pos[1] + item.size[1], a[3]) / 10.0}


func wall_rect(spot: Dictionary) -> Array:
	var x: int = spot.pos[0]
	var z: int = spot.pos[2]
	if main.hunt.world.rooms[spot.room].outdoor:
		return [x - 8, z - 8, x + 8, z + 8]
	match int(spot.yaw):
		0: return [x - 10, z, x + 10, z + 3]
		1: return [x, z - 10, x + 3, z + 10]
		2: return [x - 10, z - 3, x + 10, z]
	return [x - 3, z - 10, x, z + 10]


func reserved(room: Dictionary) -> Array:
	var out: Array = main.hunt.WorldGen.door_clearances(main.hunt.world, room.id)
	if room.type == "furnace_hall":
		out.append_array(main.hunt.WorldGen.HALL_RESERVED)
	var x := roundi(main.look.gate[0] * 10.0)
	var z := roundi(-main.look.gate[1] * 10.0)
	if room.outdoor or room.id == 1:
		out.append([x - 20, z - 26, x + 20, z + 26])
	return out


func solidify(thing: Dictionary) -> void:
	if bodies.has(thing.id):
		bodies[thing.id].free()
	var shape := BoxShape3D.new()
	shape.size = thing.high - thing.low
	var collider := CollisionShape3D.new()
	collider.shape = shape
	var body := StaticBody3D.new()
	body.position = (thing.low + thing.high) / 2.0
	body.add_child(collider)
	main.add_child(body)
	bodies[thing.id] = body


func propose(clipped: Array, hidden: Array[String], grid: Dictionary) -> Dictionary:
	var world: Dictionary = main.hunt.world
	var moves := {}
	var done := {}
	for item: Dictionary in world.items:
		rects[item.id] = {"room": item.room, "rect": main.hunt.WorldGen.footprint(item)}
		solidify(box_of(item))
	for spot: Dictionary in world.spots:
		spots[spot.id] = {"room": spot.room, "rect": wall_rect(spot)}
	for id: String in clipped:
		var item: Dictionary = main.hunt.WorldGen.item_by_id(world, id)
		var root: String = item.on if item.on else item.id
		if done.has(root):
			continue
		done[root] = true
		var group: Array = world.items.filter(func(one: Dictionary) -> bool: return one.id == root or one.on == root)
		for one: Dictionary in group:
			bodies[one.id].free()
			bodies.erase(one.id)
			rects.erase(one.id)
		await frames(3)
		var found := settle(group, grid)
		for one: Dictionary in group:
			var now := one.duplicate(true)
			if found.has("pos"):
				now.pos = [found.pos[0], one.pos[1], found.pos[1]]
				now.yaw = (one.yaw + found.turn) % 4
				moves[one.id] = now
				gone.merge(owned(box_of(one)))
				tell(one, now)
			else:
				print("NOMOVE %s %s" % [one.id, found.why])
			rects[one.id] = {"room": one.room, "rect": main.hunt.WorldGen.footprint(now)}
			solidify(box_of(now))
		await frames(3)
	for spot: Dictionary in world.spots:
		if not hidden.has(spot.id):
			continue
		spots.erase(spot.id)
		var now := rehang(spot, grid)
		if now.has("pos"):
			moves[spot.id] = now
			tell(spot, now)
		else:
			print("NOMOVE %s %s" % [spot.id, now.why])
		spots[spot.id] = {"room": spot.room, "rect": wall_rect(now if now.has("pos") else spot)}
	return moves


func tell(old: Dictionary, now: Dictionary) -> void:
	var a: Vector3 = main.hunt.WorldGen.metres(old.pos)
	var b: Vector3 = main.hunt.WorldGen.metres(now.pos)
	print("MOVE %s from %s to %s yaw %d->%d  metres (%.1f, %.1f, %.1f) to (%.1f, %.1f, %.1f), %.2f m away" % [old.id, old.pos, now.pos, old.yaw, now.yaw, a.x, a.y, a.z, b.x, b.y, b.z, a.distance_to(b)])


func settle(group: Array, grid: Dictionary) -> Dictionary:
	var gen: GDScript = main.hunt.WorldGen
	var base: Dictionary = group.filter(func(one: Dictionary) -> bool: return one.on == "")[0]
	var room: Dictionary = main.hunt.world.rooms[base.room]
	var r: Array = room.rect
	var from: Array = gen.footprint(base)
	var against: bool = [from[1] == r[1] + 1, from[0] == r[0] + 1, from[3] == r[3] - 1, from[2] == r[2] - 1][base.yaw]
	var margin: int = 1 if against else gen.GAP + 2
	var blocked := reserved(room)
	for id: String in spots:
		if spots[id].room == room.id:
			blocked.append(spots[id].rect)
	var others := []
	for id: String in rects:
		if rects[id].room == room.id:
			others.append(rects[id].rect)
	var skip := gone.duplicate()
	for one: Dictionary in group:
		skip.merge(owned(box_of(one)))
	var failed := {"crossed by geometry": 0, "without floor": 0, "out of reach": 0}
	for turn: int in [0, 1]:
		var last := -1
		for reach: int in [15, 60, 1000]:
			var free := []
			for x in range(maxi(r[0], base.pos[0] - reach), mini(r[2], base.pos[0] + reach) + 1):
				for z in range(maxi(r[1], base.pos[2] - reach), mini(r[3], base.pos[2] + reach) + 1):
					var away: int = (x - base.pos[0]) * (x - base.pos[0]) + (z - base.pos[2]) * (z - base.pos[2])
					if away <= last or away > reach * reach:
						continue
					var a: Array = gen.footprint({"pos": [x, 0, z], "size": base.size, "yaw": base.yaw + turn})
					if a[0] < r[0] + margin or a[1] < r[1] + margin or a[2] > r[2] - margin or a[3] > r[3] - margin:
						continue
					if blocked.any(func(b: Array) -> bool: return gen.overlaps(a, b)) or others.any(func(b: Array) -> bool: return gen.overlaps(a, b, gen.GAP)):
						continue
					free.append([away, x, z])
			free.sort()
			for spot: Array in free:
				var why := refused(group, spot, turn, skip, grid)
				if not why:
					return {"pos": [spot[1], spot[2]], "turn": turn}
				failed[why] += 1
			last = reach * reach
	return {"why": "no free spot in the room: %s" % failed}


func refused(group: Array, spot: Array, turn: int, skip: Dictionary, grid: Dictionary) -> String:
	for one: Dictionary in group:
		var now := one.duplicate()
		now.pos = [spot[1], one.pos[1], spot[2]]
		now.yaw = (one.yaw + turn) % 4
		var thing := box_of(now)
		var low: Vector3 = thing.low + Vector3(0.01, 0.08, 0.01)
		var tight := AABB(low, thing.high - Vector3.ONE * 0.01 - low)
		for i: int in nearby(tight):
			if not skip.has(i) and crosses(faces[i], faces[i + 1], faces[i + 2], tight):
				return "crossed by geometry"
		if one.on == "" and not supported(thing, skip):
			return "without floor"
		if focusable(thing, grid, true):
			return "out of reach"
	return ""


func supported(thing: Dictionary, skip: Dictionary) -> bool:
	var low: Vector3 = thing.low
	var high: Vector3 = thing.high
	var near := nearby(AABB(low, high - low))
	for u: float in [0.05, 0.5, 0.95]:
		for v: float in [0.05, 0.5, 0.95]:
			var top := Vector3(lerpf(low.x, high.x, u), low.y + 0.1, lerpf(low.z, high.z, v))
			var held := false
			for i: int in near:
				if skip.has(i):
					continue
				var hit: Variant = Geometry3D.ray_intersects_triangle(top, Vector3.DOWN, faces[i], faces[i + 1], faces[i + 2])
				if hit != null and hit.y > low.y - 0.1:
					held = true
					break
			if not held:
				return false
	return true


func rehang(spot: Dictionary, grid: Dictionary) -> Dictionary:
	var gen: GDScript = main.hunt.WorldGen
	var room: Dictionary = main.hunt.world.rooms[spot.room]
	var r: Array = room.rect
	var taken: Array = gen.door_clearances(main.hunt.world, room.id)
	for set: Dictionary in [rects, spots]:
		for id: String in set:
			if set[id].room == room.id:
				taken.append(set[id].rect)
	var failed := {"occupied": 0, "covered": 0, "without wall behind": 0, "out of reach": 0}
	var list := []
	for yaw in 4:
		if room.type == "furnace_hall" and yaw % 2 == 1:
			continue
		var along_x := yaw % 2 == 0
		for t in range((r[0] if along_x else r[1]) + 14, (r[2] if along_x else r[3]) - 13):
			var p: Array = [[t, r[1]], [r[0], t], [t, r[3]], [r[2], t]][yaw]
			list.append([0 if yaw == spot.yaw else 1, (p[0] - spot.pos[0]) * (p[0] - spot.pos[0]) + (p[1] - spot.pos[2]) * (p[1] - spot.pos[2]), yaw, p[0], p[1]])
	list.sort()
	for one: Array in list:
		var now := spot.duplicate(true)
		now.yaw = one[2]
		now.pos = [one[3], spot.pos[1], one[4]]
		var a := wall_rect(now)
		if taken.any(func(b: Array) -> bool: return gen.overlaps(a, b)):
			failed["occupied"] += 1
		elif covered(now) > 0:
			failed["covered"] += 1
		elif bare(now) > 0:
			failed["without wall behind"] += 1
		elif focusable(sign_of(now), grid):
			failed["out of reach"] += 1
		else:
			return now
	return {"why": "no free wall in the room: %s" % failed}


func sign_of(spot: Dictionary) -> Dictionary:
	var at: Vector3 = main.hunt.WorldGen.metres(spot.pos)
	return {"id": spot.id, "type": "hint", "low": at - Vector3(0.5, 0.4, 0.5), "high": at + Vector3(0.5, 0.4, 0.5)}


func facing(spot: Dictionary) -> Vector3:
	var turn: float = spot.yaw * PI / 2.0
	return Vector3(sin(turn), 0, cos(turn))


func lettering(spot: Dictionary, across: int, up: int) -> Array[Vector3]:
	var out := facing(spot)
	var at: Vector3 = main.hunt.WorldGen.metres(spot.pos)
	var size: Array = LETTERING[spot.kind]
	var points: Array[Vector3] = []
	for i in across:
		for j in up:
			points.append(at + Vector3(out.z, 0, -out.x) * size[0] * lerpf(-1.0, 1.0, i / (across - 1.0)) + Vector3(0, size[1] + size[2] * lerpf(-1.0, 1.0, j / (up - 1.0)), 0))
	return points


func overflowing() -> Array:
	var world: Dictionary = main.hunt.world
	var out := []
	for n in world.spots.size():
		var spot: Dictionary = world.spots[n]
		if world.rooms[spot.room].outdoor:
			continue
		var size: Array = LETTERING[spot.kind]
		var allowed := Rect2(-size[0], size[1] - size[2], size[0] * 2.0, size[2] * 2.0).grow(0.02)
		var frame := Transform3D(Basis(Vector3.UP, spot.yaw * PI / 2.0), main.hunt.WorldGen.metres(spot.pos)).affine_inverse()
		for node: MeshInstance3D in main.hunt.get_child(n).get_children():
			var box: AABB = frame * node.global_transform * node.mesh.get_aabb()
			if not allowed.encloses(Rect2(box.position.x, box.position.y, box.size.x, box.size.y)):
				out.append(spot.id)
	return out


func covered(spot: Dictionary) -> int:
	var near := facing(spot) * (PROUD + 0.02)
	var far := facing(spot) * 0.6
	return lettering(spot, GRID.x, GRID.y).filter(func(p: Vector3) -> bool: return not (main.player.cast(p + far, p + near).is_empty() and main.player.cast(p + near, p + far).is_empty())).size()


func buried(spot: Dictionary) -> bool:
	return covered(spot) * 3 >= GRID.x * GRID.y


func bare(spot: Dictionary) -> int:
	var out := facing(spot)
	return lettering(spot, GRID.x, GRID.y).filter(func(p: Vector3) -> bool: return main.player.cast(p + out * PROUD, p - out * 0.05).is_empty()).size()


func walled(spot: Dictionary, skip: Dictionary) -> bool:
	var out := facing(spot)
	var points := lettering(spot, 9, 5)
	var near := nearby(AABB(points[0], Vector3.ZERO).expand(points[-1]).grow(0.1))
	for p in points:
		var held := false
		for i: int in near:
			if skip.has(i):
				continue
			var hit: Variant = Geometry3D.ray_intersects_triangle(p + out * PROUD, -out, faces[i], faces[i + 1], faces[i + 2])
			if hit != null and (p - hit).dot(out) < 0.05:
				held = true
				break
		if not held:
			return false
	return true


func on_wall(spot: Dictionary) -> bool:
	var room: Dictionary = main.hunt.world.rooms[spot.room]
	var r: Array = room.rect
	var turned: bool = spot.yaw % 2 == 1
	var along: int = spot.pos[2 if turned else 0]
	if room.type == "furnace_hall" and turned:
		return false
	return spot.pos[0 if turned else 2] == r[[1, 0, 3, 2][spot.yaw]] and along >= r[1 if turned else 0] + 14 and along <= r[3 if turned else 2] - 14


func verify(moves: Dictionary, empty: Dictionary) -> void:
	var world: Dictionary = main.hunt.world
	var gen: GDScript = main.hunt.WorldGen
	var copies: Array = main.hunt.things.duplicate(true)
	var signs := {}
	for spot: Dictionary in world.spots:
		signs[spot.id] = moves.get(spot.id, spot)
	var skip := {}
	for thing: Dictionary in copies:
		if moves.has(thing.id):
			if thing.type == "item":
				skip.merge(owned(thing))
			var to := box_of(moves[thing.id]) if thing.type == "item" else sign_of(moves[thing.id])
			thing.low = to.low
			thing.high = to.high
	var items := copies.filter(func(t: Dictionary) -> bool: return t.type == "item")
	report("no box crossed by geometry", intruders(items, skip, moves).keys())
	var close := {}
	var astray := {}
	var hanging := {}
	for thing: Dictionary in items:
		if not moves.has(thing.id):
			continue
		var item: Dictionary = moves[thing.id]
		var a := Rect2(thing.low.x, thing.low.z, thing.high.x - thing.low.x, thing.high.z - thing.low.z)
		for corner: Vector2 in [Vector2(0.05, 0.05), Vector2(0.95, 0.05), Vector2(0.5, 0.5), Vector2(0.05, 0.95), Vector2(0.95, 0.95)]:
			if item.on == "" and down(a.position.x + a.size.x * corner.x, a.position.y + a.size.y * corner.y, thing.low.y + 0.1, thing.low.y - 0.1).is_empty():
				hanging[thing.id] = true
		for other: Dictionary in items:
			var b := Rect2(other.low.x, other.low.z, other.high.x - other.low.x, other.high.z - other.low.z)
			var peer: Dictionary = moves.get(other.id, gen.item_by_id(world, other.id))
			if other.id != thing.id and peer.room == item.room and peer.on != item.id and item.on != peer.id and a.grow(0.999).intersects(b):
				close["%s-%s" % [thing.id, other.id]] = true
		var r: Array = world.rooms[item.room].rect
		if not Rect2(r[0] / 10.0, r[1] / 10.0, (r[2] - r[0]) / 10.0, (r[3] - r[1]) / 10.0).grow(-0.099).encloses(a):
			astray[thing.id] = true
		for q: Array in reserved(world.rooms[item.room]) + signs.values().filter(func(s: Dictionary) -> bool: return s.room == item.room).map(wall_rect):
			if Rect2(q[0] / 10.0, q[1] / 10.0, (q[2] - q[0]) / 10.0, (q[3] - q[1]) / 10.0).grow(-0.001).intersects(a):
				astray[thing.id] = true
	report("1.0 m between moved items and all others", close.keys())
	report("moved items 0.1 m inside their room, off doors, reserved floor and hints", astray.keys())
	report("floor under moved items", hanging.keys())
	var misplaced := []
	for spot: Dictionary in signs.values():
		if not moves.has(spot.id):
			continue
		var taken: Array = gen.door_clearances(world, spot.room)
		for item: Dictionary in world.items:
			if item.room == spot.room:
				taken.append(gen.footprint(moves.get(item.id, item)))
		for other: Dictionary in signs.values():
			if other.room == spot.room and other.id != spot.id:
				taken.append(wall_rect(other))
		if not on_wall(spot) or taken.any(func(b: Array) -> bool: return gen.overlaps(wall_rect(spot), b)):
			misplaced.append(spot.id)
	report("moved hints on a wall of their room, off doors, items and other hints", misplaced)
	for thing: Dictionary in items:
		solidify(thing)
	await frames(5)
	var reach := flood(RISE)
	var grid := columns(reach)
	var indoor := signs.values().filter(func(s: Dictionary) -> bool: return not world.rooms[s.room].outdoor)
	report("all %d things reachable" % copies.size(), copies.filter(func(t: Dictionary) -> bool: return focusable(t, grid) != "").map(func(t: Dictionary) -> String: return t.id))
	report("no hint covered", indoor.filter(buried).map(func(s: Dictionary) -> String: return s.id))
	report("wall behind every hint", indoor.filter(func(s: Dictionary) -> bool: return not walled(s, skip)).map(func(s: Dictionary) -> String: return s.id))
	report("no floor cut off, %d cells climbing" % reach.size(), range(pockets(empty, reach, items)))


func report(what: String, wrong: Array) -> void:
	print("VERIFY  %s  %s%s" % ["FAIL" if wrong else "PASS", what, "  %s" % [wrong] if wrong else ""])


func pockets(empty: Dictionary, walking: Dictionary, items: Array) -> int:
	var known := columns(walking)
	var lost := {}
	var regions := 0
	for p: Vector3 in empty.values():
		if p.y > 0.2 or known.get(Vector2i(roundi(p.x / CELL), roundi(p.z / CELL)), []).any(func(q: Vector3) -> bool: return absf(q.y - p.y) < 0.4):
			continue
		var under := false
		for thing: Dictionary in items:
			if p.x > thing.low.x - 0.35 and p.x < thing.high.x + 0.35 and p.z > thing.low.z - 0.35 and p.z < thing.high.z + 0.35:
				under = true
				break
		if not under:
			lost[Vector2i(roundi(p.x / CELL), roundi(p.z / CELL))] = p
	while not lost.is_empty():
		var queue: Array = [lost.keys()[0]]
		var region: Array[Vector3] = [lost[queue[0]]]
		lost.erase(queue[0])
		var head := 0
		while head < queue.size():
			for step: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = queue[head] + step
				if lost.has(n):
					queue.append(n)
					region.append(lost[n])
					lost.erase(n)
			head += 1
		if region.size() < 16:
			continue
		regions += 1
		var near := {}
		for thing: Dictionary in items:
			var box := AABB(thing.low, thing.high - thing.low).grow(0.7)
			for p in region:
				if box.has_point(p + Vector3(0, 0.3, 0)):
					near[thing.id] = true
					break
		var middle := Vector3.ZERO
		for p in region:
			middle += p / region.size()
		print("BLOCKED  %.1f m2 of floor around (%.1f, %.1f) cut off by items %s" % [region.size() * CELL * CELL, middle.x, middle.z, near.keys()])
	return regions
