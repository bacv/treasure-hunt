extends Node

const PACE := 2.6
const PITCH := 0.6
const WALKS := 10.0
const RESTS := 3.0

var main: Node3D
var out: FileAccess
var other := ""
var angle := 0.0
var gone := 0.0
var spent := 0.0
var length := 120.0
var end := 0.0


func _ready() -> void:
	Engine.max_fps = 60
	length = main.argument("seconds", "120").to_float()
	out = FileAccess.open(main.argument("out"), FileAccess.WRITE)
	main.player.driven = true
	main.player.set_physics_process(false)
	main.link.received.connect(on_message)
	end = Time.get_ticks_msec() + 240000.0
	put()


func on_message(message: Dictionary) -> void:
	match message.get("t"):
		"welcome":
			main.link.send({"t": "name", "name": main.argument("role")})
		"link":
			note("link %s" % message.state)
		"peer":
			var last: Array = message.path[-1]
			note("got %s %s %d" % [last[0], last[2], message.path.size()])


func note(what: String) -> void:
	out.store_line("%.6f %s" % [Time.get_unix_time_from_system(), what])


func put() -> void:
	var player: Player = main.player
	var wide := 3.0 + PITCH * angle / TAU
	var before := player.global_position
	player.global_position = Vector3(wide * cos(angle), 0.1, wide * sin(angle))
	var step := player.global_position - before
	if step.length() > 0.001:
		player.body.rotation.y = atan2(step.x, step.z)


func _physics_process(delta: float) -> void:
	if other.is_empty():
		return
	spent += delta
	var walking := fmod(spent, WALKS + RESTS) < WALKS
	main.player.velocity = Vector3.ZERO
	if walking:
		gone += PACE * delta
		angle += PACE * delta / (3.0 + PITCH * angle / TAU)
		put()
		main.player.velocity = main.player.body.global_basis.z * PACE


func _process(_delta: float) -> void:
	for id: String in main.crew.people:
		if other.is_empty() and not "+" in id:
			other = id
			end = Time.get_ticks_msec() + length * 1000.0
			note("met")
	var mine: Vector3 = main.player.global_position
	note("me %.4f %.4f %.4f" % [mine.x, mine.z, gone])
	if main.crew.people.has(other):
		var theirs: Vector3 = main.crew.people[other].body.global_position
		note("see %.4f %.4f" % [theirs.x, theirs.z])
	if Time.get_ticks_msec() > end:
		note("end")
		out.close()
		set_process(false)
		print("DONE  %s" % main.argument("role"))
		get_tree().quit()
