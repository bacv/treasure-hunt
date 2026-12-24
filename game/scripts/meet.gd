extends Node

const PLACES := {"Ada": Vector3(6.0, 0.1, 0.6), "Bruno": Vector3(3.2, 0.1, 0.2)}

var main: Node3D
var failures := 0
var heard: Array[String] = []


func _ready() -> void:
	main.player.driven = true
	main.link.received.connect(func(message: Dictionary) -> void:
		if message.get("t") == "chat":
			heard.append(message.text))
	run.call_deferred()


func check(what: String, ok: bool, detail: Variant) -> void:
	print("%s  %s: %s  (%s)" % ["PASS" if ok else "FAIL", main.argument("role"), what, detail])
	if not ok:
		failures += 1


func until(condition: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + seconds * 1000.0
	while not condition.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame
	return condition.call()


func run() -> void:
	var role: String = main.argument("role")
	var other := "Bruno" if role == "Ada" else "Ada"
	var player: Player = main.player
	var place: Vector3 = PLACES[role]
	var facing: Vector3 = PLACES[other] - place
	player.place(place, atan2(-facing.x, -facing.z))
	check("sees the other player", await until(func() -> bool: return main.crew.people.has(other), 60.0), main.crew.people.keys())
	if main.crew.people.has(other):
		var one: Dictionary = main.crew.people[other]
		check("sees them in the right place", await until(func() -> bool: return one.body.position.distance_to(PLACES[other]) < 0.6, 30.0), one.body.position)
	main.on_said("Hello from %s" % role)
	check("hears the other player", await until(func() -> bool: return "Hello from %s" % other in heard, 30.0), heard)
	await get_tree().create_timer(2.0).timeout
	DirAccess.make_dir_recursive_absolute(main.argument("out"))
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [main.argument("out"), role])
	player.wish = Vector2(0, -1)
	await get_tree().create_timer(1.0).timeout
	player.wish = Vector2.ZERO
	if role == "Bruno":
		await get_tree().create_timer(4.0).timeout
	else:
		check("sees them leave", await until(func() -> bool: return not main.crew.people.has(other), 40.0), main.crew.people.keys())
	get_tree().quit(1 if failures else 0)
