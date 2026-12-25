extends Node

const CELL := 0.25
const RADIUS := 0.28
const TALL := 1.72
const RISE := 2.0
const CLEAR := 0.34

var main: Node3D
var space: PhysicsDirectSpaceState3D
var capsule := CapsuleShape3D.new()
var names: PackedStringArray = []


func _ready() -> void:
	main.player.driven = true
	run.call_deferred()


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


func flood(seeds: Array, rise: float) -> Dictionary:
	var seen := {}
	var queue: Array[Vector3] = []
	for s: Vector3 in seeds:
		seen[key(s)] = s
		queue.append(s)
	var head := 0
	while head < queue.size() and head < 400000:
		var p := queue[head]
		head += 1
		for step: Vector3 in [Vector3(CELL, 0, 0), Vector3(-CELL, 0, 0), Vector3(0, 0, CELL), Vector3(0, 0, -CELL)]:
			var n := p + step
			if main.look.deep(n) > 0.001:
				continue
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
	return seen


func columns(cells: Dictionary) -> Dictionary:
	var out := {}
	for p: Vector3 in cells.values():
		var c := Vector2i(roundi(p.x / CELL), roundi(p.z / CELL))
		if not out.has(c):
			out[c] = []
		out[c].append(p)
	return out


func focusable(thing: Dictionary, grid: Dictionary) -> String:
	var player: Player = main.player
	var near_any := false
	var low: Vector3 = thing.low
	var high: Vector3 = thing.high
	for x in range(floori((low.x - 1.8) / CELL), ceili((high.x + 1.8) / CELL) + 1):
		for z in range(floori((low.z - 1.8) / CELL), ceili((high.z + 1.8) / CELL) + 1):
			for p: Vector3 in grid.get(Vector2i(x, z), []):
				var eye := p + Vector3(0, 1.2, 0)
				var d: Vector3 = eye.clamp(low, high) - eye
				if d.length() > Player.REACH:
					continue
				near_any = true
				if not player.seen(eye, thing):
					continue
				var flat := Vector3(d.x, 0, d.z)
				var facing := 0.7 if flat.length() < 0.15 else 1.0
				if facing + 0.6 * (1.0 - d.length() / Player.REACH) > 0.45:
					return ""
	return "no line of sight from any reachable spot" if near_any else "no reachable spot within reach"


func intruders(faces: PackedVector3Array, things: Array) -> Dictionary:
	var out := {}
	for thing: Dictionary in things:
		var low: Vector3 = thing.low
		var high: Vector3 = thing.high
		var inner := AABB(low, high - low).grow(-0.08)
		var outer := AABB(low, high - low).grow(0.15)
		var count := 0
		var meshes := {}
		var span := AABB()
		for i in range(0, faces.size(), 3):
			var a := faces[i]
			var b := faces[i + 1]
			var c := faces[i + 2]
			if outer.has_point(a) and outer.has_point(b) and outer.has_point(c):
				continue
			if crosses(a, b, c, inner):
				var part := AABB(a, Vector3.ZERO).expand(b).expand(c).intersection(inner)
				span = part if count == 0 else span.merge(part)
				meshes[names[i / 3]] = true
				count += 1
		if count:
			out[thing.id] = "%d triangles of %s cross it, inside the box from %.2f to %.2f m above its base, %.2f x %.2f m in plan" % [count, meshes.keys(), span.position.y - low.y, span.end.y - low.y, span.size.x, span.size.z]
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
	var faces := PackedVector3Array()
	for node: MeshInstance3D in main.look.solids:
		var own := node.mesh.get_faces()
		for v in own:
			faces.append(node.global_transform * v)
		for i in own.size() / 3:
			names.append(String(node.name))
	var start := Vector3(7.5, 0.0, 0.4)
	var ladder := Vector3(-17.85, 3.47, 6.1)
	var climbing := flood([start, ladder], RISE)
	var walking := flood([start, ladder], 0.4)
	var grid := columns(climbing)
	print("cells climbing %d walking %d triangles %d" % [climbing.size(), walking.size(), faces.size() / 3])
	var things: Array = main.hunt.things
	var items := things.filter(func(t: Dictionary) -> bool: return t.type == "item")
	var bad := {}
	for thing: Dictionary in things:
		var why := focusable(thing, grid)
		if why:
			bad[thing.id] = true
			print("UNREACHABLE  %s  -  %s" % [describe(thing), why])
	var inside := intruders(faces, items)
	for thing: Dictionary in items:
		if inside.has(thing.id):
			print("CLIPPED  %s  -  %s" % [describe(thing), inside[thing.id]])
	for thing: Dictionary in things:
		if thing.type == "hint" and buried(thing):
			print("BURIED  %s" % describe(thing))
	var kept := PackedVector3Array()
	var boxes: Array[AABB] = []
	for thing: Dictionary in items:
		boxes.append(AABB(thing.low, thing.high - thing.low).grow(0.15))
	for i in range(0, faces.size(), 3):
		var own := false
		for box in boxes:
			if box.has_point(faces[i]) and box.has_point(faces[i + 1]) and box.has_point(faces[i + 2]):
				own = true
				break
		if not own:
			kept.append_array([faces[i], faces[i + 1], faces[i + 2]])
	for node: MeshInstance3D in main.look.solids:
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
	var empty := flood([start, ladder], 0.4)
	print("cells walking without items %d, triangles removed %d" % [empty.size(), (faces.size() - kept.size()) / 3])
	pockets(empty, climbing, items)
	print("WALK done, %d of %d things unreachable" % [bad.size(), things.size()])
	get_tree().quit()


func buried(thing: Dictionary) -> bool:
	var spot := {}
	for one: Dictionary in main.hunt.world.spots:
		if one.id == thing.id:
			spot = one
	if main.hunt.world.rooms[spot.room].outdoor:
		return false
	var home: Vector3 = main.hunt.WorldGen.metres(spot.pos)
	var kept: Array = main.hunt.spots.get(spot.id, [home.x, home.y, home.z, spot.yaw])
	var turn: float = kept[3] * PI / 2.0
	var out := Vector3(sin(turn), 0, cos(turn))
	var side := Vector3(out.z, 0, -out.x)
	var at := Vector3(kept[0], kept[1], kept[2]) + out * 0.03
	var covered := 0
	for x: float in [-0.2, 0.0, 0.2]:
		for y: float in [-0.12, 0.0, 0.12]:
			var p := at + side * x + Vector3(0, y, 0)
			if not main.player.cast(p + out * 0.6, p + out * 0.02).is_empty():
				covered += 1
	return covered >= 3


func pockets(empty: Dictionary, walking: Dictionary, items: Array) -> void:
	var covered := columns(walking)
	var lost := {}
	for p: Vector3 in empty.values():
		if p.y > 0.2 or covered.has(Vector2i(roundi(p.x / CELL), roundi(p.z / CELL))):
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
