extends Node

var main: Node3D
var failures := 0


func _ready() -> void:
	main.player.driven = true
	run.call_deferred()


func ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func check(what: String, ok: bool, detail: Variant) -> void:
	print("%s  %s  (%s)" % ["PASS" if ok else "FAIL", what, detail])
	if not ok:
		failures += 1


func at(p: Vector3, yaw: float) -> void:
	main.player.state = "ground"
	main.player.velocity = Vector3.ZERO
	main.player.wish = Vector2.ZERO
	main.player.place(p, yaw)
	await ticks(20)


func run() -> void:
	var player: Player = main.player
	await at(Vector3(17, 0.3, 0), PI / 2.0)
	check("stands on the hall floor", player.is_on_floor(), player.global_position)

	var start := player.global_position
	player.wish = Vector2(0, -1)
	await ticks(60)
	var walked := start.distance_to(player.global_position)
	check("walks", walked > 1.8 and walked < 3.0, "%.2f m in 1 s" % walked)
	await at(Vector3(20.5, 0.3, 0), PI / 2.0)
	player.wish = Vector2(0, -1)
	player.want_run = true
	start = player.global_position
	await ticks(60)
	var ran := start.distance_to(player.global_position)
	check("runs faster", ran > walked * 1.4, "%.2f m in 1 s" % ran)
	player.want_run = false

	await at(Vector3(18, 0.3, 0), PI / 2.0)
	player.want_jump = true
	await ticks(1)
	player.want_jump = false
	var top := 0.0
	for i in 60:
		await ticks(1)
		top = maxf(top, player.global_position.y)
	check("jumps", top > 0.8 and top < 1.4 and player.is_on_floor(), "%.2f m high" % top)

	await at(Vector3(17.6, 0.3, 6.4), PI)
	player.wish = Vector2(0, -1)
	await ticks(20)
	player.want_jump = true
	await ticks(1)
	player.want_jump = false
	player.wish = Vector2.ZERO
	await ticks(90)
	check("climbs onto the generator", player.global_position.y > 1.1, player.global_position)

	await at(Vector3(-16.6, 0.3, 6.1), PI / 2.0)
	player.wish = Vector2(0, -1)
	await ticks(260)
	check("climbs the ladder to the mezzanine", player.global_position.y > 3.3 and player.is_on_floor(), player.global_position)

	await at(Vector3(-15.6, 0.3, 7.6), PI)
	check("finds the note", player.target.get("name", "") == "A folded note", player.target.get("name", "nothing"))
	main.inspect(not player.target.is_empty())
	await ticks(10)
	check("opens the note", main.paper.visible and main.writing.text.contains("Nine lamps"), main.writing.text.length())
	main.inspect(false)

	await at(Vector3(19, 0.3, -0.5), -PI / 2.0)
	player.wish = Vector2(0, -1)
	await ticks(200)
	check("walks out through the loading door", player.global_position.x > 24.0 and player.is_on_floor(), player.global_position)

	await at(Vector3(0, 0.3, -6.5), 0.0)
	player.wish = Vector2(0, -1)
	await ticks(200)
	check("the wall stops the player", player.global_position.z > -10.0, player.global_position)
	print("DRILL %s" % ("FAILED %d" % failures if failures else "OK"))
	get_tree().quit(1 if failures else 0)
