class_name Ears
extends Node3D

const METAL := ["steel", "rust", "teal", "yellow", "blue", "dark", "corrugated", "paint"]
const WOOD := ["wood", "board", "crate", "timber", "parquet", "burlap"]
const SOFT := ["ground", "dirt", "moss", "sand"]
const CLEAR := 14000.0
const REACH := 70.0

var main: Node3D
var beds := {}
var steps: Array[AudioStreamPlayer3D] = []
var next := 0
var stride := 0.0
var was_down := true
var drip_in := 3.0
var sounds := {}
var crashes: Array[AudioStreamPlayer3D] = []
var after := 0
var knocks: Array[AudioStreamPlayer3D] = []
var last_knock := 0
var knocked := 0
var walkers := {}
var steps_of_others := 0


func _ready() -> void:
	for kind: String in ["wind", "hall", "outside", "work"]:
		var player := AudioStreamPlayer.new()
		var stream: AudioStreamOggVorbis = load("res://sounds/%s.ogg" % kind)
		stream.loop = true
		player.stream = stream
		player.volume_db = -60.0
		add_child(player)
		player.play()
		beds[kind] = player
	for i in 28:
		steps.append(mouth(5.0, 40.0, 3.0))
	for i in 8:
		crashes.append(mouth(18.0, 140.0, 9.0))
	for i in 10:
		knocks.append(mouth(10.0, 80.0, 6.0))
	if AudioServer.get_bus_effect_count(0) == 0:
		var limit := AudioEffectHardLimiter.new()
		limit.ceiling_db = -0.5
		AudioServer.add_bus_effect(0, limit)
	main.hunt.worked.connect(func(_item: Dictionary) -> void: once("empty", -6.0))
	main.hunt.judged.connect(func(_item: Dictionary, treasure: bool) -> void: once("found" if treasure else "empty", -6.0))
	main.hunt.learned.connect(func(_text: String) -> void: once("paper", -8.0))


func mouth(size: float, far: float, loudest: float) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.unit_size = size
	player.max_distance = far
	player.max_db = loudest
	player.attenuation_filter_db = -36.0
	player.attenuation_filter_cutoff_hz = CLEAR
	add_child(player)
	return player


static func behind_wall(node: Node3D, place: Vector3) -> bool:
	var camera := node.get_viewport().get_camera_3d()
	if camera == null:
		return false
	var back := (camera.global_position - place).normalized() * 0.35
	var ray := PhysicsRayQueryParameters3D.create(camera.global_position, place + back, 1)
	return not node.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


static func space(node: Node3D, place: Vector3) -> Dictionary:
	var state := node.get_world_3d().direct_space_state
	var walls: Array[float] = []
	var rays := 0
	for lift: float in [-0.15, 0.35, 0.9]:
		for turn in 8:
			var way := Vector3(cos(turn * TAU / 8.0), lift * 1.4, sin(turn * TAU / 8.0)).normalized()
			rays += 1
			var hit := state.intersect_ray(PhysicsRayQueryParameters3D.create(place, place + way * REACH, 1))
			if not hit.is_empty():
				walls.append(place.distance_to(hit.position))
	walls.sort()
	var far := walls.slice(walls.size() / 2)
	var sum := 0.0
	for one in far:
		sum += one
	return {"size": sum / maxi(far.size(), 1), "closed": float(walls.size()) / rays}


func knock(kind: String, place: Vector3, speed: float) -> void:
	last_knock = (last_knock + 1) % knocks.size()
	knocked += 1
	burst(knocks[last_knock], "rock_%s%d" % [kind, randi_range(0, 3)], place, clampf(linear_to_db(speed / 9.0), -20.0, 4.0))


func crash(called: String, place: Vector3, db: float) -> void:
	burst(crashes[after], called, place, db)
	after = (after + 1) % crashes.size()


func burst(player: AudioStreamPlayer3D, called: String, place: Vector3, db: float) -> void:
	var behind := behind_wall(self, place)
	player.global_position = place
	player.stream = sound(called)
	player.volume_db = db - (6.0 if behind else 0.0)
	player.attenuation_filter_cutoff_hz = 2200.0 if behind else CLEAR
	player.pitch_scale = randf_range(0.92, 1.06)
	player.play()


func sound(called: String) -> AudioStream:
	if not sounds.has(called):
		sounds[called] = load("res://sounds/%s.ogg" % called)
	return sounds[called]


func once(called: String, db: float) -> void:
	var player := AudioStreamPlayer.new()
	player.stream = sound(called)
	player.volume_db = db
	player.finished.connect(player.queue_free)
	add_child(player)
	player.play()


func at(called: String, place: Vector3, db: float) -> void:
	var player := steps[next]
	next = (next + 1) % steps.size()
	player.global_position = place
	player.stream = sound(called)
	player.volume_db = db
	player.pitch_scale = randf_range(0.93, 1.08)
	player.play()


func surface(place: Vector3) -> String:
	var hit: Dictionary = main.player.cast(place + Vector3(0, 0.3, 0), place - Vector3(0, 0.4, 0))
	if hit.is_empty():
		return "stone"
	var part: String = hit.collider.get_parent().name
	if not main.look.slots.has(part):
		return "stone"
	return family(main.look.surface_kind(part, hit.face_index))


func family(kind: String) -> String:
	if kind in METAL:
		return "metal"
	if kind in WOOD:
		return "wood"
	return "grass" if kind in SOFT else "stone"


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return
	var inside: bool = main.look.indoors(camera.global_position)
	var goals := {"wind": -26.0 if inside else -16.0, "hall": -15.0 if inside else -60.0, "outside": -30.0 if inside else -13.0, "work": -24.0 if main.hunt.active else -70.0}
	for kind: String in beds:
		beds[kind].volume_db = move_toward(beds[kind].volume_db, goals[kind], delta * 22.0)
	drip_in -= delta
	if drip_in < 0.0:
		drip_in = randf_range(1.5, 7.0)
		if inside:
			at("drip%d" % randi_range(0, 3), camera.global_position + Vector3(randf_range(-9, 9), randf_range(-1, 1), randf_range(-9, 9)), -14.0)
	var player: Player = main.player
	var down := player.grounded
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	if down and speed > 0.6:
		stride += delta * speed
		if stride > lerpf(1.15, 1.75, clampf((speed - 2.4) / 2.4, 0.0, 1.0)):
			stride = 0.0
			at("%s%d" % [surface(player.global_position), randi_range(0, 3)], player.global_position, -13.0 if speed < 3.5 else -8.0)
	elif player.state == "ladder" and absf(player.velocity.y) > 0.5:
		stride += delta
		if stride > 0.42:
			stride = 0.0
			at("metal%d" % randi_range(0, 3), player.global_position + Vector3(0, 1, 0), -14.0)
	if down and not was_down:
		at("%s%d" % [surface(player.global_position), randi_range(0, 3)], player.global_position, -5.0)
	was_down = down
	others(delta)


func others(delta: float) -> void:
	var bodies: Array[Node3D] = []
	for id: String in main.crew.people:
		bodies.append(main.crew.people[id].body)
	if main.mate:
		bodies.append(main.mate)
	for id: int in walkers.keys():
		if not is_instance_id_valid(id):
			walkers.erase(id)
	for body in bodies:
		walk(body, delta)


func walk(body: Node3D, delta: float) -> void:
	var place := body.global_position
	var one: Dictionary = walkers.get_or_add(body.get_instance_id(), {"at": place, "stride": 0.0, "pace": 0.0})
	var way: Vector3 = place - one.at
	one.at = place
	if way.length() > 1.5 or delta <= 0.0:
		return
	var along := Vector2(way.x, way.z).length()
	one.pace = lerpf(one.pace, along / delta, 1.0 - exp(-delta * 8.0))
	if place.distance_to(get_viewport().get_camera_3d().global_position) > 40.0:
		return
	if absf(way.y) > along * 1.5 and absf(way.y) / delta > 0.5:
		one.stride += absf(way.y) * 1.9
		if one.stride > 1.0 and surface(place) == "metal" or one.stride > 1.6:
			step(one, "metal", place + Vector3(0, 1, 0), -10.0)
		return
	one.stride += along
	if one.stride > lerpf(1.15, 1.75, clampf((one.pace - 2.4) / 2.4, 0.0, 1.0)):
		step(one, surface(place), place, -9.0 if one.pace < 3.5 else -4.0)


func step(one: Dictionary, kind: String, place: Vector3, db: float) -> void:
	one.stride = 0.0
	steps_of_others += 1
	at("%s%d" % [kind, randi_range(0, 3)], place, db - (8.0 if behind_wall(self, place + Vector3(0, 0.4, 0)) else 0.0))
