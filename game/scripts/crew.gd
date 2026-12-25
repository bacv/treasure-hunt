class_name Crew
extends Node3D

const TINTS := [Color(0.95, 0.60, 0.45), Color(0.50, 0.75, 0.95), Color(0.65, 0.90, 0.55), Color(0.95, 0.85, 0.45), Color(0.80, 0.62, 0.95), Color(0.95, 0.95, 0.95)]
const STATES := ["ground", "air", "climb", "inspect"]
const LIMIT := 32
const SILENCE := 16.0
const STEP := 0.2
const FRESH := 0.08
const SWIFT := 0.05
const PATIENCE := 1.5
const AHEAD := 0.25
const KEPT := 96
const RECENT := 96
const HURRY := 2.0
const EASE := 0.7

signal joined(who: String)
signal departed(who: String)
signal acted(what: Variant)

var people := {}
var clock := 0.0
var feed := 0.05


func sample(raw: Variant) -> Dictionary:
	if not raw is Array or raw.size() != 6:
		return {}
	for v: Variant in raw:
		if not (v is float or v is int) or not is_finite(v) or absf(v) > 1000.0:
			return {}
	return {"at": Vector3(raw[0], raw[1], raw[2]), "yaw": float(raw[3]), "state": STATES[clampi(int(raw[4]), 0, 3)], "speed": clampf(raw[5], 0.0, 8.0), "t": -1.0}


func stamp(path: Array[Dictionary], times: Variant) -> void:
	if not times is Array or times.size() != path.size():
		return
	var last := -1.0
	for v: Variant in times:
		if not (v is float or v is int) or not is_finite(v) or v <= last:
			return
		last = v
	for i in path.size():
		path[i].t = times[i] / 1000.0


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
	stamp(path, message.get("times"))
	if not people.has(id):
		if people.size() >= LIMIT:
			return
		people[id] = welcome(id, String(message.get("name", "Stranger")).left(24))
		people[id].body.position = path[0].at
		joined.emit(people[id].name)
	var who: Dictionary = people[id]
	who.name = String(message.get("name", who.name)).left(24)
	who.tag.text = who.name
	take(who, path)
	who.quiet = 0.0
	if not "+" in id:
		others(id, message.get("extra", []))


func take(who: Dictionary, path: Array[Dictionary]) -> void:
	var queue: Array[Dictionary] = who.queue
	var stamped: bool = path[-1].t >= 0.0
	var first: bool = who.from.is_empty()
	var newest: float = -INF if first else (who.from if queue.is_empty() else queue[-1]).t
	var still := true
	if not first:
		var last: Dictionary = who.from if queue.is_empty() else queue[-1]
		still = last.speed < 0.1
	if not stamped:
		var start := newest + STEP
		if still or start < clock - PATIENCE:
			start = maxf(start, clock - STEP * (path.size() - 1))
		for i in path.size():
			path[i].t = start + STEP * i
	var lag: float = clock - path[-1].t
	if first or who.stamped != stamped or absf(lag - who.base) > 30.0:
		queue.clear()
		who.stamped = stamped
		who.base = lag
		who.gap = STEP
		who.needs = [] as Array[float]
		who.spread = STEP
		who.wait = STEP + FRESH
		who.from = path[0]
		who.head = path[0].t
		newest = -INF
		still = true
	who.base = minf(who.base, lag)
	if not still:
		var needed := clock - newest - float(who.base)
		var batched: bool = path[-1].t - path[0].t > 0.5
		var needs: Array[float] = who.needs
		needs.append(clampf(needed, 0.0, PATIENCE if stamped else 1.5 * PATIENCE))
		while needs.size() > (RECENT / 4 if batched else RECENT):
			needs.pop_front()
		var sorted := needs.duplicate()
		sorted.sort()
		who.spread = sorted[int((0.5 if batched or not stamped else 0.97) * (sorted.size() - 1) + 0.5)]
	for one in path:
		if one.t <= who.from.t:
			continue
		var i := queue.size()
		while i > 0 and queue[i - 1].t > one.t:
			i -= 1
		if i == 0 or queue[i - 1].t < one.t:
			var since: float = one.t - (who.from.t if i == 0 else queue[i - 1].t)
			if stamped and since > 0.01 and since < 0.5:
				who.gap = lerpf(who.gap, clampf(since, SWIFT, STEP), 0.1)
			queue.insert(i, one)
	while queue.size() > KEPT:
		who.from = queue.pop_front()


func others(id: String, extra: Variant) -> void:
	if not extra is Array:
		return
	for one: Variant in extra.slice(0, 40):
		if one is Dictionary and one.get("k") == "mate":
			hear({"id": id + "+", "name": String(one.get("name", "Agent")).trim_suffix(" (agent)").left(16) + " (agent)", "path": one.get("path"), "times": one.get("times")})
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
	return {"body": body, "tag": tag, "name": called, "from": {}, "queue": [] as Array[Dictionary], "quiet": 0.0, "stamped": false, "base": 0.0, "gap": STEP, "needs": [] as Array[float], "spread": STEP, "wait": STEP + FRESH, "head": 0.0}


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
	clock += delta
	for id: String in people.keys():
		if not people.has(id):
			continue
		var one: Dictionary = people[id]
		one.quiet += delta
		if one.quiet > SILENCE:
			leave(id)
			continue
		walk(one, delta)


func walk(one: Dictionary, delta: float) -> void:
	var queue: Array[Dictionary] = one.queue
	var target: float = maxf(one.gap, one.spread) + minf(FRESH, one.gap * 0.6)
	one.wait = move_toward(one.wait, target, delta * (0.5 if target > one.wait else 0.15))
	var due: float = clock - one.base - one.wait
	var last: Dictionary = one.from if queue.is_empty() else queue[-1]
	if absf(due - one.head) > (PATIENCE if one.stamped else 1.5 * PATIENCE):
		one.head = due
	else:
		var next: float = one.head + delta * clampf(1.0 + (due - one.head), EASE, HURRY)
		if last.speed > 0.1:
			next = minf(next, last.t + AHEAD)
		one.head = maxf(one.head, next)
	while not queue.is_empty() and queue[0].t <= one.head:
		one.before = one.from
		one.from = queue.pop_front()
	var a: Dictionary = one.from
	var at: Vector3 = a.at
	var yaw: float = a.yaw
	var state: String = a.state
	var speed: float = a.speed
	if not queue.is_empty():
		var b: Dictionary = queue[0]
		var along := clampf((one.head - a.t) / maxf(b.t - a.t, 0.001), 0.0, 1.0)
		if b.t - a.t > PATIENCE or a.at.distance_to(b.at) > 4.0:
			along = 1.0 if one.head >= b.t - STEP else 0.0
		at = a.at.lerp(b.at, along)
		yaw = lerp_angle(a.yaw, b.yaw, along)
		state = b.state
		speed = b.speed
	else:
		var past: float = one.head - a.t
		var before: Dictionary = one.get("before", a)
		var span: float = a.t - before.t
		if past < AHEAD and speed > 0.1 and span > 0.001 and span < 0.5 and before.at.distance_to(a.at) < 4.0:
			var pace: Vector3 = (a.at - before.at) / span
			at += Vector3(pace.x, 0, pace.z).limit_length(8.0) * past
		else:
			at = one.body.position if speed > 0.1 and past < 1.0 else a.at
			speed = 0.0
			state = state if state != "air" else "ground"
	var gap: float = one.body.position.distance_to(at)
	one.body.position = at if gap > 4.0 else one.body.position.move_toward(at, clampf(gap * 10.0, 4.0, 7.0) * delta)
	one.body.rotation.y = lerp_angle(one.body.rotation.y, yaw, 1.0 - exp(-delta * 20.0))
	one.body.animate(state, speed, delta)
