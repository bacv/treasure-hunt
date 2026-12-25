class_name Glass
extends Node3D

const LAYER := 2
const SHARDS := 700
const REST := 25.0

signal broke(id: int)

var main: Node3D
var panes: Array[Dictionary] = []
var parts: Array[Dictionary] = []
var broken := {}
var many := MultiMesh.new()
var flying: Array[Dictionary] = []
var random := RandomNumberGenerator.new()


func _ready() -> void:
	var names: Array = main.look.slots.keys().filter(func(n: String) -> bool: return n.ends_with("_glass"))
	names.sort()
	for called: String in names:
		var node: MeshInstance3D = main.look.find_child(called, true, false)
		if node:
			learn(node)
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.mesh = splinter()
	many.instance_count = SHARDS
	many.visible_instance_count = 0
	var show := MultiMeshInstance3D.new()
	show.multimesh = many
	show.custom_aabb = AABB(Vector3.ONE * -500, Vector3.ONE * 1000)
	show.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/shard.gdshader")
	show.material_override = material
	add_child(show)


func splinter() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v: Vector3 in [Vector3(-0.5, -0.4, 0), Vector3(0.5, -0.25, 0), Vector3(0.05, 0.6, 0)]:
		tool.set_normal(Vector3.BACK)
		tool.add_vertex(v)
	return tool.commit()


func learn(node: MeshInstance3D) -> void:
	for surface in node.mesh.get_surface_count():
		if main.look.slots[String(node.name)].materials[surface] != "panes":
			continue
		var arrays: Array = node.mesh.surface_get_arrays(surface)
		var place: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var owner := PackedInt32Array()
		owner.resize(place.size())
		for i in owner.size():
			owner[i] = i
		var root := func(i: int) -> int:
			while owner[i] != i:
				i = owner[i]
			return i
		for t in range(0, index.size(), 3):
			var a: int = root.call(index[t])
			owner[root.call(index[t + 1])] = a
			owner[root.call(index[t + 2])] = a
		var groups := {}
		var order: Array[int] = []
		for t in range(0, index.size(), 3):
			var g: int = root.call(index[t])
			if not groups.has(g):
				groups[g] = PackedInt32Array()
				order.append(g)
			groups[g].append_array([index[t], index[t + 1], index[t + 2]])
		var part := {"node": node, "surface": surface, "arrays": arrays, "material": node.get_surface_override_material(surface), "first": panes.size(), "own": []}
		var faces := PackedVector3Array()
		var owners := PackedInt32Array()
		for g in order:
			var id := panes.size()
			var low := Vector3.INF
			var high := -Vector3.INF
			var corners := {}
			for i: int in groups[g]:
				var p: Vector3 = node.global_transform * place[i]
				faces.append(p)
				corners[i] = p
				low = low.min(p)
				high = high.max(p)
			for i in groups[g].size() / 3:
				owners.append(id)
			var tri: PackedInt32Array = groups[g]
			var solid_faces := PackedVector3Array()
			for i in tri:
				solid_faces.append(corners[i])
			var a: Vector3 = corners[tri[0]]
			var normal: Vector3 = (corners[tri[1]] - a).cross(corners[tri[2]] - a).normalized()
			panes.append({"part": parts.size(), "index": tri, "corners": corners.keys(), "middle": (low + high) / 2.0, "size": (high - low).length(), "normal": normal, "faces": solid_faces})
			part.own.append(id)
		part.owners = owners
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		var solid := StaticBody3D.new()
		solid.collision_layer = LAYER
		solid.collision_mask = 0
		solid.set_meta("part", parts.size())
		var holder := CollisionShape3D.new()
		holder.shape = shape
		part.shape = shape
		solid.add_child(holder)
		add_child(solid)
		parts.append(part)


func strike(from: Vector3, to: Vector3) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var start := from
	for tries in 6:
		var query := PhysicsRayQueryParameters3D.create(start, to, LAYER)
		query.hit_back_faces = true
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return {}
		var id: int = parts[hit.collider.get_meta("part")].owners[hit.face_index]
		if not broken.has(id):
			return {"id": id, "at": hit.position}
		start = hit.position + (to - from).normalized() * 0.01
	return {}


func smash(id: int, at: Vector3, push: Vector3, loud := true) -> void:
	if id < 0 or id >= panes.size() or broken.has(id):
		return
	broken[id] = true
	rebuild(panes[id].part)
	open_way(panes[id].part)
	if not loud:
		return
	var pane: Dictionary = panes[id]
	var big: bool = pane.size > 1.0
	main.ears.crash("%s%d" % ["pane_big" if big else "pane_small", random.randi_range(0, 3)], at, 6.0 if big else 3.0)
	var corners: Array = pane.corners.map(func(i: int) -> Vector3: return parts[pane.part].node.global_transform * parts[pane.part].arrays[Mesh.ARRAY_VERTEX][i])
	for i in int(clampf(14 + pane.size * 26, 16, 70)):
		var p: Vector3 = corners[random.randi() % corners.size()].lerp(corners[random.randi() % corners.size()], random.randf()).lerp(pane.middle, random.randf())
		var near := 1.0 / (1.0 + p.distance_to(at) * 3.0)
		if flying.size() >= SHARDS:
			flying.pop_front()
		flying.append({"at": p, "speed": push * near * random.randf_range(0.15, 0.6) + Vector3(random.randf_range(-1, 1), random.randf_range(-0.5, 1.4), random.randf_range(-1, 1)) * 0.9,
			"turn": Vector3(random.randf(), random.randf(), random.randf()).normalized(), "spin": random.randf_range(-14, 14), "angle": random.randf() * TAU,
			"size": random.randf_range(0.03, 0.15) * (0.6 + 0.5 * pane.size), "age": 0.0, "down": false})


func shatter(id: int, at: Vector3, push: Vector3) -> void:
	smash(id, at, push)
	var hit: Dictionary = panes[id]
	var wait := 0.0
	for other: int in parts[hit.part].own:
		var pane: Dictionary = panes[other]
		var far: float = pane.middle.distance_to(hit.middle)
		if other == id or broken.has(other) or far > 0.95 or absi(hash(id * 7919 + other)) % 100 > 85 - far * 70.0:
			continue
		wait += randf_range(0.03, 0.12)
		get_tree().create_timer(wait).timeout.connect(smash.bind(other, pane.middle, push * 0.35))


func open_way(which: int) -> void:
	var part: Dictionary = parts[which]
	var faces := PackedVector3Array()
	var owners := PackedInt32Array()
	for id: int in part.own:
		if broken.has(id):
			continue
		faces.append_array(panes[id].faces)
		for i in panes[id].faces.size() / 3:
			owners.append(id)
	part.shape.set_faces(faces)
	part.owners = owners


func rebuild(which: int) -> void:
	var part: Dictionary = parts[which]
	var arrays: Array = part.arrays.duplicate()
	var place: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX].duplicate()
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL].duplicate()
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV].duplicate()
	var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR].duplicate()
	var index := PackedInt32Array()
	for id: int in part.own:
		var pane: Dictionary = panes[id]
		if not broken.has(id):
			index.append_array(pane.index)
			continue
		var seeded := RandomNumberGenerator.new()
		seeded.seed = id
		var ring := around(pane.corners, place)
		var middle := Vector3.ZERO
		var centre := Vector2.ZERO
		for i in ring:
			middle += place[i] / ring.size()
			centre += uvs[i] / ring.size()
		for k in ring.size():
			var a := ring[k]
			var b := ring[(k + 1) % ring.size()]
			for step in 3:
				if seeded.randf() < 0.3:
					continue
				var depth := seeded.randf_range(0.10, 0.55)
				var base := place.size()
				var tip := (step + seeded.randf_range(0.1, 0.9)) / 3.0
				for pair: Array in [[step / 3.0, 0.0], [(step + 1) / 3.0, 0.0], [tip, depth]]:
					place.append(place[a].lerp(place[b], pair[0]).lerp(middle, pair[1]))
					uvs.append(uvs[a].lerp(uvs[b], pair[0]).lerp(centre, pair[1]))
					normals.append(normals[a])
					colours.append(colours[a])
				index.append_array([base, base + 1, base + 2])
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = place
	out[Mesh.ARRAY_NORMAL] = normals
	out[Mesh.ARRAY_TEX_UV] = uvs
	out[Mesh.ARRAY_COLOR] = colours
	out[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	var node: MeshInstance3D = part.node
	if not part.has("show"):
		part.show = MeshInstance3D.new()
		part.show.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		part.show.transform = node.global_transform
		add_child(part.show)
		node.visible = false
	part.show.mesh = mesh
	part.show.material_override = part.material


func around(corners: Array, place: PackedVector3Array) -> Array[int]:
	var middle := Vector3.ZERO
	for i: int in corners:
		middle += place[i] / corners.size()
	var u := (place[corners[0]] - middle).normalized()
	var n := Vector3.ZERO
	for i: int in corners:
		n = u.cross(place[i] - middle)
		if n.length() > 0.001:
			break
	var v := n.normalized().cross(u)
	var out: Array[int] = []
	out.assign(corners)
	out.sort_custom(func(a: int, b: int) -> bool:
		var p := place[a] - middle
		var q := place[b] - middle
		return atan2(p.dot(v), p.dot(u)) < atan2(q.dot(v), q.dot(u)))
	return out


func _physics_process(delta: float) -> void:
	var tinkles := 0
	for one in flying:
		one.age += delta
		if one.down:
			continue
		one.speed.y -= 9.8 * delta
		var next: Vector3 = one.at + one.speed * delta
		var query := PhysicsRayQueryParameters3D.create(one.at, next + one.speed.normalized() * 0.02, 1)
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			one.at = next
			one.angle += one.spin * delta
			one.down = one.age > 6.0
			continue
		one.at = hit.position + hit.normal * 0.008
		if one.speed.length() > 2.2 and tinkles < 2 and random.randf() < 0.3:
			tinkles += 1
			main.ears.at("shard%d" % random.randi_range(0, 3), one.at, -3.0)
		one.speed = one.speed.bounce(hit.normal) * 0.28
		one.spin *= 0.4
		if hit.normal.y > 0.6 and one.speed.length() < 0.7:
			one.down = true
			one.flat = hit.normal
	while not flying.is_empty() and flying[0].age > REST:
		flying.pop_front()
	many.visible_instance_count = flying.size()
	for i in flying.size():
		var one := flying[i]
		var turn: Basis = Basis(Vector3.UP, one.angle) * Basis(Vector3.RIGHT, -PI / 2.0 + 0.06) if one.has("flat") else Basis(one.turn, one.angle)
		many.set_instance_transform(i, Transform3D(turn.scaled(Vector3.ONE * one.size * clampf((REST - one.age) / 2.0, 0.0, 1.0)), one.at))
