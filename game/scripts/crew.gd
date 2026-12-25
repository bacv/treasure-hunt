class_name Crew
extends Node3D

const TINTS := [Color(0.95, 0.60, 0.45), Color(0.50, 0.75, 0.95), Color(0.65, 0.90, 0.55), Color(0.95, 0.85, 0.45), Color(0.80, 0.62, 0.95), Color(0.95, 0.95, 0.95)]
const STATES := ["ground", "air", "climb", "inspect"]
const LIMIT := 32
const SILENCE := 16.0
const STEP := 0.2

signal joined(who: String)
signal departed(who: String)
signal acted(what: Variant)

var people := {}


func sample(raw: Variant) -> Dictionary:
	if not raw is Array or raw.size() != 6:
		return {}
	for v: Variant in raw:
		if not (v is float or v is int) or not is_finite(v) or absf(v) > 1000.0:
			return {}
	return {"at": Vector3(raw[0], raw[1], raw[2]), "yaw": float(raw[3]), "state": STATES[clampi(int(raw[4]), 0, 3)], "speed": clampf(raw[5], 0.0, 8.0)}


func hear(message: Dictionary) -> void:
	var id := String(message.get("id", "")).left(80)
	var raw: Variant = message.get("path")
	if id.is_empty() or not raw is Array or raw.size() > 16:
		return
	var path: Array[Dictionary] = []
	for one: Variant in raw:
		var s := sample(one)
		if s.is_empty():
			return
		path.append(s)
	if path.is_empty():
		return
	if not people.has(id):
		if people.size() >= LIMIT:
			return
		people[id] = welcome(id, String(message.get("name", "Stranger")).left(24))
		people[id].from = path[0]
		people[id].body.position = path[0].at
		joined.emit(people[id].name)
	var who: Dictionary = people[id]
	who.name = String(message.get("name", who.name)).left(24)
	who.tag.text = who.name
	who.queue.append_array(path)
	while who.queue.size() > 24:
		who.from = who.queue.pop_front()
	who.quiet = 0.0
	if not "+" in id:
		others(id, message.get("extra", []))


func others(id: String, extra: Variant) -> void:
	if not extra is Array:
		return
	for one: Variant in extra.slice(0, 40):
		if one is Dictionary and one.get("k") == "mate":
			hear({"id": id + "+", "name": String(one.get("name", "Agent")).trim_suffix(" (agent)").left(16) + " (agent)", "path": one.get("path")})
		else:
			acted.emit(one)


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
	return {"body": body, "tag": tag, "name": called, "from": {}, "queue": [] as Array[Dictionary], "along": 0.0, "quiet": 0.0}


func speaker(id: String, called: String) -> Dictionary:
	if people.has(id + "+") and (called.ends_with("(agent)") or not people.has(id)):
		return people[id + "+"]
	return people.get(id, {})


func leave(id: String) -> void:
	if people.has(id + "+"):
		leave(id + "+")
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
		walk(one, delta)


func walk(one: Dictionary, delta: float) -> void:
	var queue: Array[Dictionary] = one.queue
	if queue.is_empty():
		one.body.animate(one.from.state if one.from.state != "air" else "ground", 0.0, delta)
		return
	one.along += delta / STEP * (1.0 + 0.08 * maxf(0.0, queue.size() - 8.0))
	while one.along >= 1.0 and not queue.is_empty():
		one.along -= 1.0
		one.from = queue.pop_front()
	if queue.is_empty():
		one.along = 0.0
		one.body.position = one.from.at
		return
	var a: Dictionary = one.from
	var b: Dictionary = queue[0]
	one.body.position = b.at if a.at.distance_to(b.at) > 4.0 else a.at.lerp(b.at, one.along)
	one.body.rotation.y = lerp_angle(a.yaw, b.yaw, one.along)
	one.body.animate(b.state, b.speed, delta)
