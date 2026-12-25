class_name Ears
extends Node3D

const METAL := ["steel", "rust", "teal", "yellow", "blue", "dark", "corrugated", "paint"]
const WOOD := ["wood", "board", "crate", "timber", "parquet", "burlap"]
const SOFT := ["ground", "dirt", "moss", "sand"]

var main: Node3D
var beds := {}
var steps: Array[AudioStreamPlayer3D] = []
var next := 0
var stride := 0.0
var was_down := true
var drip_in := 3.0
var sounds := {}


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
	for i in 20:
		var player := AudioStreamPlayer3D.new()
		player.unit_size = 5.0
		player.max_distance = 40.0
		add_child(player)
		steps.append(player)
	main.hunt.worked.connect(func(_item: Dictionary) -> void: once("empty", -6.0))
	main.hunt.judged.connect(func(_item: Dictionary, treasure: bool) -> void: once("found" if treasure else "empty", -6.0))
	main.hunt.learned.connect(func(_text: String) -> void: once("paper", -8.0))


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


func surface() -> String:
	var player: Player = main.player
	var hit := player.cast(player.global_position + Vector3(0, 0.3, 0), player.global_position - Vector3(0, 0.4, 0))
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
	var down := player.is_on_floor()
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	if down and speed > 0.6:
		stride += delta * speed
		if stride > lerpf(1.15, 1.75, clampf((speed - 2.4) / 2.4, 0.0, 1.0)):
			stride = 0.0
			at("%s%d" % [surface(), randi_range(0, 3)], player.global_position, -13.0 if speed < 3.5 else -8.0)
	elif player.state == "ladder" and absf(player.velocity.y) > 0.5:
		stride += delta
		if stride > 0.42:
			stride = 0.0
			at("metal%d" % randi_range(0, 3), player.global_position + Vector3(0, 1, 0), -14.0)
	if down and not was_down:
		at("%s%d" % [surface(), randi_range(0, 3)], player.global_position, -5.0)
	was_down = down
