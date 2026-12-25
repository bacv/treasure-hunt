class_name Stones
extends Node3D

const HOLD := 6
const REACH := 1.9
const SPEED := 15.0

var main: Node3D
var lying: Array[Dictionary] = []
var flying: Array[Dictionary] = []
var pocket := 3
var near := {}
var mesh: ArrayMesh
var material: ShaderMaterial
var news: Array = []


func _ready() -> void:
	mesh = pebble()
	material = ShaderMaterial.new()
	material.shader = load("res://shaders/actor.gdshader")
	material.set_shader_parameter("tint", Color(0.55, 0.53, 0.50))
	material.set_shader_parameter("cloth", 1.0)
	scatter.call_deferred()


func pebble() -> ArrayMesh:
	var ball := SphereMesh.new()
	ball.radius = 0.075
	ball.height = 0.11
	ball.radial_segments = 7
	ball.rings = 4
	var arrays := ball.get_mesh_arrays()
	var place: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colours := PackedColorArray()
	for i in place.size():
		var h := absi(hash(place[i].snappedf(0.001)))
		place[i] *= 0.82 + (h % 100) * 0.004
		colours.append(Color(0.5, 0.5, 0.5))
	arrays[Mesh.ARRAY_VERTEX] = place
	arrays[Mesh.ARRAY_COLOR] = colours
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


func scatter() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var random := RandomNumberGenerator.new()
	random.seed = 41
	for room: Dictionary in main.hunt.world.rooms:
		var r: Array = room.rect
		var count := clampi(int((r[2] - r[0]) * (r[3] - r[1]) / 2200.0), 6, 40)
		for i in count:
			var p := Vector3(random.randf_range(r[0] + 6, r[2] - 6) / 10.0, 1.0, random.randf_range(r[1] + 6, r[3] - 6) / 10.0)
			var hit: Dictionary = main.player.cast(p, p - Vector3(0, 3, 0))
			if not hit.is_empty() and hit.normal.y > 0.8 and hit.position.y < 0.6:
				lay(hit.position, random.randf() * TAU)


func lay(at: Vector3, angle: float) -> void:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = at + Vector3(0, 0.04, 0)
	node.rotation.y = angle
	add_child(node)
	lying.append({"node": node})


func closest(to: Vector3) -> Dictionary:
	var best := {}
	var least := REACH
	for one in lying:
		var d: float = one.node.position.distance_to(to + Vector3(0, 0.3, 0))
		if d < least:
			least = d
			best = one
	return best


func pick(to: Vector3) -> bool:
	var one := closest(to)
	if one.is_empty():
		return false
	one.node.queue_free()
	lying.erase(one)
	main.ears.at("pick", to, -4.0)
	return true


func pick_up() -> void:
	if pocket < HOLD and pick(main.player.global_position):
		pocket += 1


func aim() -> void:
	if pocket <= 0:
		main.hud.announce("No stones. Look on the floor for some.")
		return
	pocket -= 1
	var camera: Camera3D = main.player.camera
	var ahead := -camera.global_basis.z
	var from: Vector3 = main.player.global_position + Vector3(0, 1.5, 0) + ahead * 0.35
	var goal := camera.global_position + ahead * 30.0
	var query := PhysicsRayQueryParameters3D.create(camera.global_position + ahead * 3.4, goal, 1 | Glass.LAYER)
	query.exclude = [main.player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		goal = hit.position
	main.player.body.rotation.y = atan2(ahead.x, ahead.z)
	throw(from, goal, true)


func throw(from: Vector3, goal: Vector3, mine: bool) -> void:
	var way := goal - from
	var time := way.length() / SPEED
	launch(from, way.normalized() * SPEED + Vector3(0, 4.9 * minf(time, 1.2), 0), mine)


func launch(from: Vector3, speed: Vector3, mine: bool) -> void:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = from
	add_child(node)
	flying.append({"node": node, "at": from, "speed": speed, "mine": mine, "age": 0.0})
	main.ears.at("throw", from, -6.0)
	if mine:
		news.append({"k": "stone", "at": cut(from), "speed": cut(speed)})


func cut(v: Vector3) -> Array:
	return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]


func _physics_process(delta: float) -> void:
	near = closest(main.player.global_position) if pocket < HOLD else {}
	for one in flying.duplicate():
		one.age += delta
		one.speed.y -= 9.8 * delta
		var next: Vector3 = one.at + one.speed * delta
		var query := PhysicsRayQueryParameters3D.create(one.at, next, 1)
		query.exclude = [main.player.get_rid()]
		var wall := get_world_3d().direct_space_state.intersect_ray(query)
		var end: Vector3 = wall.position if not wall.is_empty() else next
		var pane: Dictionary = main.glass.strike(one.at, end)
		if not pane.is_empty() and one.speed.length() > 3.0:
			main.glass.shatter(pane.id, pane.at, one.speed)
			if one.mine:
				news.append({"k": "pane", "id": pane.id, "at": cut(pane.at), "speed": cut(one.speed)})
			one.at = pane.at + one.speed.normalized() * 0.03
			one.speed *= 0.72
			one.node.position = one.at
			continue
		if wall.is_empty():
			one.at = next
			one.node.position = next
			one.node.rotate_x(delta * 9.0)
			if one.age > 8.0:
				one.node.queue_free()
				flying.erase(one)
			continue
		if one.speed.length() > 1.5:
			main.ears.at("%s%d" % [kind(wall), randi_range(0, 3)], wall.position, clampf(one.speed.length() - 12.0, -14.0, 2.0))
		one.at = wall.position + wall.normal * 0.03
		one.speed = one.speed.bounce(wall.normal) * 0.42
		one.node.position = one.at
		if one.speed.length() < 0.9 and wall.normal.y > 0.6 or one.age > 8.0:
			lay(wall.position, randf() * TAU)
			one.node.queue_free()
			flying.erase(one)


func kind(hit: Dictionary) -> String:
	var part: String = hit.collider.get_parent().name
	if not main.look.slots.has(part):
		return "stone"
	return main.ears.family(main.look.surface_kind(part, hit.face_index))


func hear(raw: Variant) -> void:
	if not raw is Dictionary:
		return
	var at := vector(raw.get("at"))
	var speed := vector(raw.get("speed"))
	if not at.is_finite() or not speed.is_finite() or at.length() > 1000.0 or speed.length() > 40.0:
		return
	match raw.get("k"):
		"stone":
			if flying.size() < 40:
				launch(at, speed, false)
		"pane":
			var id := int(raw.get("id", -1))
			if id >= 0 and id < main.glass.panes.size() and main.glass.panes[id].middle.distance_to(at) < 4.0:
				main.glass.shatter(id, at, speed)


func vector(raw: Variant) -> Vector3:
	if not raw is Array or raw.size() != 3 or raw.any(func(v: Variant) -> bool: return not (v is float or v is int)):
		return Vector3.INF
	return Vector3(raw[0], raw[1], raw[2])
