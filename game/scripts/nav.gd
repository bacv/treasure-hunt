extends Node

const Ladders := preload("res://scripts/ladders.gd")
const START := Vector3(7.5, 0.0, 0.4)
const GRASP := 1.0
const LEAP := 2.2
const RISE := 2.2
const ROOMY := 4.0
const CELL := 2.5

var main: Node3D
var space: PhysicsDirectSpaceState3D
var capsule := CapsuleShape3D.new()


func _ready() -> void:
	run.call_deferred()


func run() -> void:
	for i in 5:
		await get_tree().physics_frame
	space = main.player.get_world_3d().direct_space_state
	capsule.radius = 0.27
	capsule.height = 1.66
	var mesh := NavigationMesh.new()
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	mesh.geometry_collision_mask = 1
	mesh.cell_size = 0.15
	mesh.cell_height = 0.05
	mesh.agent_radius = 0.3
	mesh.agent_height = 1.7
	mesh.agent_max_climb = 0.3
	mesh.agent_max_slope = 45.0
	mesh.region_min_size = 6.0
	mesh.filter_baking_aabb = AABB(Vector3(-92, -3, -146), Vector3(256, 37, 232))
	var source := NavigationMeshSourceGeometryData3D.new()
	var begun := Time.get_ticks_msec()
	NavigationServer3D.parse_source_geometry_data(mesh, source, main.look)
	for pane: Dictionary in main.glass.panes:
		if absf(pane.normal.y) < 0.7:
			source.add_faces(pane.faces, Transform3D())
	NavigationServer3D.bake_from_source_geometry_data(mesh, source)
	print("NAV %d polygons in %.1f s" % [mesh.get_polygon_count(), (Time.get_ticks_msec() - begun) / 1000.0])
	keep_reachable(mesh)
	ResourceSaver.save(mesh, "res://world/nav.res", ResourceSaver.FLAG_COMPRESS)
	get_tree().quit(0 if mesh.get_polygon_count() > 100 else 1)


func keep_reachable(mesh: NavigationMesh) -> void:
	var points := mesh.get_vertices()
	var polygons: Array[PackedInt32Array] = []
	var sides := {}
	for i in mesh.get_polygon_count():
		var polygon := mesh.get_polygon(i)
		polygons.append(polygon)
		for k in polygon.size():
			var a := polygon[k]
			var b := polygon[(k + 1) % polygon.size()]
			var side := Vector2i(mini(a, b), maxi(a, b))
			if not sides.has(side):
				sides[side] = []
			sides[side].append(i)
	var part := parts(polygons, sides)
	var count: int = Array(part).max() + 1
	var area := PackedFloat32Array()
	area.resize(count)
	for i in polygons.size():
		for k in range(1, polygons[i].size() - 1):
			area[part[i]] += (points[polygons[i][k]] - points[polygons[i][0]]).cross(points[polygons[i][k + 1]] - points[polygons[i][0]]).length() / 2.0
	var beside: Array[Dictionary] = []
	for i in count:
		beside.append({})
	var wanted := {}
	for ladder: Dictionary in Ladders.all():
		var foot := nearest(points, polygons, Ladders.foot(ladder))
		var head := nearest(points, polygons, Ladders.head(ladder))
		if foot < 0 or head < 0:
			print("NAV ladder at %s, %s, %s has no floor at its %s" % [ladder.x, ladder.base, ladder.z, "foot" if foot < 0 else "head"])
			continue
		wanted[part[foot]] = true
		wanted[part[head]] = true
		beside[part[foot]][part[head]] = []
		beside[part[head]][part[foot]] = []
	for nook: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://world/factory.json")).nooks:
		var near := nearest(points, polygons, Vector3(nook.pos[0], nook.pos[1], nook.pos[2]))
		if near >= 0:
			wanted[part[near]] = true
	var begun := Time.get_ticks_msec()
	for hop: Dictionary in hops(points, sides, part):
		for way: Array in [[hop.one, hop.other], [hop.other, hop.one]]:
			if not beside[way[0]].has(way[1]):
				beside[way[0]][way[1]] = []
			beside[way[0]][way[1]].append(hop)
	print("NAV looked for hops for %.1f s" % ((Time.get_ticks_msec() - begun) / 1000.0))
	var start := part[nearest(points, polygons, START)]
	var kept := {start: true}
	var queue: Array[int] = [start]
	var at := 0
	while at < queue.size():
		for next: int in beside[queue[at]]:
			if not kept.has(next):
				kept[next] = true
				queue.append(next)
		at += 1
	var pruning := true
	while pruning:
		pruning = false
		for one: int in kept.keys():
			if one != start and not wanted.has(one) and area[one] < ROOMY and beside[one].keys().filter(func(o: int) -> bool: return kept.has(o)).size() < 2:
				kept.erase(one)
				pruning = true
	var saved := []
	for one: int in kept:
		for other: int in beside[one]:
			if kept.has(other) and one < other:
				for hop: Dictionary in beside[one][other]:
					saved.append([hop.from, hop.to, hop.over])
	mesh.set_meta("hops", saved)
	var used := {}
	var left := PackedVector3Array()
	var faces := 0
	mesh.clear_polygons()
	for i in polygons.size():
		if not kept.has(part[i]):
			continue
		var polygon := PackedInt32Array()
		for corner in polygons[i]:
			if not used.has(corner):
				used[corner] = left.size()
				left.append(points[corner])
			polygon.append(used[corner])
		mesh.add_polygon(polygon)
		faces += 1
	mesh.set_vertices(left)
	print("NAV kept %d polygons in %d of %d parts, joined by %d ladders and %d hops" % [faces, kept.size(), count, Ladders.all().size(), saved.size()])


func parts(polygons: Array[PackedInt32Array], sides: Dictionary) -> PackedInt32Array:
	var beside: Array[Array] = []
	for i in polygons.size():
		beside.append([])
	for owners: Array in sides.values():
		for i: int in owners:
			for k: int in owners:
				if i != k:
					beside[i].append(k)
	var part := PackedInt32Array()
	part.resize(polygons.size())
	part.fill(-1)
	var count := 0
	for i in polygons.size():
		if part[i] >= 0:
			continue
		part[i] = count
		var queue: Array[int] = [i]
		while not queue.is_empty():
			for next: int in beside[queue.pop_back()]:
				if part[next] < 0:
					part[next] = count
					queue.append(next)
		count += 1
	return part


func hops(points: PackedVector3Array, sides: Dictionary, part: PackedInt32Array) -> Array[Dictionary]:
	var cells := {}
	for side: Vector2i in sides:
		if sides[side].size() != 1:
			continue
		var a := points[side.x]
		var b := points[side.y]
		var n := maxi(1, ceili(a.distance_to(b) / 0.6))
		for i in n:
			var p := a.lerp(b, (i + 0.5) / n)
			var cell := Vector3i((p / CELL).floor())
			if not cells.has(cell):
				cells[cell] = []
			cells[cell].append([p, part[sides[side][0]]])
	var pairs := {}
	for cell: Vector3i in cells:
		for x in range(-1, 2):
			for y in range(-1, 2):
				for z in range(-1, 2):
					for q: Array in cells.get(cell + Vector3i(x, y, z), []):
						for p: Array in cells[cell]:
							if p[1] >= q[1]:
								continue
							var d: Vector3 = q[0] - p[0]
							var flat := Vector2(d.x, d.z).length()
							if flat > LEAP or absf(d.y) > RISE:
								continue
							var pair := Vector2i(p[1], q[1])
							if not pairs.has(pair):
								pairs[pair] = []
							pairs[pair].append([flat + absf(d.y), p[0], q[0]])
	var out: Array[Dictionary] = []
	for pair: Vector2i in pairs:
		var found: Array[Vector3] = []
		pairs[pair].sort()
		var tries := 0
		for one: Array in pairs[pair]:
			if found.any(func(p: Vector3) -> bool: return p.distance_to(one[1]) < 6.0):
				continue
			tries += 1
			if tries > 400 or found.size() > 5:
				break
			var over := clears(one[1], one[2])
			if over < INF:
				found.append(one[1])
				out.append({"one": pair.x, "other": pair.y, "from": one[1], "to": one[2], "over": over})
	return out


func clears(a: Vector3, b: Vector3) -> float:
	var high := maxf(a.y, b.y)
	for extra: float in [0.05, 0.3, 0.55, 0.8]:
		var over := high + extra
		if over - minf(a.y, b.y) > RISE + 0.1:
			break
		if open_way(Vector3(a.x, a.y + 0.36, a.z), Vector3(a.x, maxf(over, a.y + 0.36), a.z)) and open_way(Vector3(a.x, over, a.z), Vector3(b.x, over, b.z)) and open_way(Vector3(b.x, b.y + 0.36, b.z), Vector3(b.x, maxf(over, b.y + 0.36), b.z)):
			return over
	return INF


func open_way(from: Vector3, to: Vector3) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.exclude = [main.player.get_rid()]
	for way: Array in [[from, to], [to, from]]:
		query.motion = Vector3.ZERO
		query.transform = Transform3D(Basis(), way[0] + Vector3(0, 0.03 + capsule.height / 2.0, 0))
		if not space.intersect_shape(query, 1).is_empty():
			return false
		query.motion = way[1] - way[0]
		if query.motion.length() >= 0.01 and space.cast_motion(query)[0] < 1.0:
			return false
	return true


func nearest(points: PackedVector3Array, polygons: Array[PackedInt32Array], p: Vector3) -> int:
	var best := -1
	var least := GRASP
	for i in polygons.size():
		var polygon := polygons[i]
		if points[polygon[0]].distance_to(p) > 40.0:
			continue
		var flat := PackedVector2Array()
		for corner in polygon:
			flat.append(Vector2(points[corner].x, points[corner].z))
		var away := INF
		if Geometry2D.is_point_in_polygon(Vector2(p.x, p.z), flat):
			var level := Plane(points[polygon[0]], points[polygon[1]], points[polygon[2]])
			var hit: Variant = level.intersects_ray(p + Vector3(0, 50, 0), Vector3.DOWN)
			away = INF if hit == null else absf(hit.y - p.y)
		for k in polygon.size():
			away = minf(away, Geometry3D.get_closest_point_to_segment(p, points[polygon[k]], points[polygon[(k + 1) % polygon.size()]]).distance_to(p))
		if away < least:
			least = away
			best = i
	return best
