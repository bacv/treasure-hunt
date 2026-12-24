class_name Crew
extends Node3D

const TINTS := [Color(0.95, 0.60, 0.45), Color(0.50, 0.75, 0.95), Color(0.65, 0.90, 0.55), Color(0.95, 0.85, 0.45), Color(0.80, 0.62, 0.95), Color(0.95, 0.95, 0.95)]
const STATES := ["ground", "air", "climb", "inspect"]
const LIMIT := 32
const SILENCE := 12.0

signal joined(who: String)
signal departed(who: String)

var people := {}


func hear(message: Dictionary) -> void:
	var id := String(message.get("id", "")).left(80)
	var p: Variant = message.get("p")
	if id.is_empty() or not p is Array or p.size() != 3:
		return
	for v: Variant in p:
		if not (v is float or v is int) or not is_finite(v) or absf(v) > 1000.0:
			return
	if not people.has(id):
		if people.size() >= LIMIT:
			return
		people[id] = welcome(id, String(message.get("name", "Stranger")).left(24))
		joined.emit(people[id].name)
	var one: Dictionary = people[id]
	var goal := Vector3(p[0], p[1], p[2])
	if one.body.position.distance_to(goal) > 6.0:
		one.body.position = goal
	one.goal = goal
	one.yaw = float(message.get("yaw", 0.0))
	one.state = STATES[clampi(int(message.get("s", 0)), 0, 3)]
	one.speed = clampf(float(message.get("v", 0.0)), 0.0, 8.0)
	one.quiet = 0.0


func welcome(id: String, called: String) -> Dictionary:
	var body := Body.new(TINTS[absi(hash(id)) % TINTS.size()])
	add_child(body)
	var tag := Label3D.new()
	tag.text = called
	tag.position = Vector3(0, 2.02, 0)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.pixel_size = 0.0045
	tag.font_size = 36
	tag.outline_size = 10
	tag.modulate = Color(0.95, 0.93, 0.86)
	tag.visibility_range_end = 26.0
	body.add_child(tag)
	return {"body": body, "name": called, "goal": Vector3.ZERO, "yaw": 0.0, "state": "ground", "speed": 0.0, "quiet": 0.0}


func leave(id: String) -> void:
	if people.has(id):
		departed.emit(people[id].name)
		people[id].body.queue_free()
		people.erase(id)


func _process(delta: float) -> void:
	for id: String in people.keys():
		var one: Dictionary = people[id]
		one.quiet += delta
		if one.quiet > SILENCE:
			leave(id)
			continue
		var pull := 1.0 - exp(-delta * 9.0)
		one.body.position = one.body.position.lerp(one.goal, pull)
		one.body.rotation.y = lerp_angle(one.body.rotation.y, one.yaw, pull)
		one.body.animate(one.state, one.speed if one.quiet < 1.0 else 0.0, delta)
