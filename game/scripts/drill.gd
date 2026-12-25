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
	check("stands on the hall floor", player.grounded, player.global_position)

	var start := player.global_position
	player.wish = Vector2(0, -1)
	await ticks(60)
	var walked := start.distance_to(player.global_position)
	var ears: Ears = main.get_children().filter(func(n: Node) -> bool: return n is Ears)[0]
	check("walks", walked > 1.8 and walked < 3.0, "%.2f m in 1 s" % walked)
	await at(Vector3(20.5, 0.3, 0), PI / 2.0)
	player.wish = Vector2(0, -1)
	check("hears stone underfoot", ears.surface(main.player.global_position) == "stone", ears.surface(main.player.global_position))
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
	check("jumps", top > 0.8 and top < 1.4 and player.grounded, "%.2f m high" % top)

	var crate := {}
	for item: Dictionary in main.hunt.world.items:
		if item.kind == "crate" and item.room == 1 and item.on == "":
			crate = main.hunt.by_id[item.id]
			for side: Vector3 in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
				var middle: Vector3 = (crate.low + crate.high) / 2.0
				var from: Vector3 = middle + side * (((crate.high - crate.low) * side.abs()).length() / 2.0 + 0.55)
				from.y = 0.3
				await at(from, atan2(side.x, side.z))
				if player.global_position.y < 0.2 and player.target.get("id", "") == crate.id:
					break
			if player.target.get("id", "") == crate.id:
				break
	check("focuses a crate", player.target.get("id", "") == crate.id, crate.name)
	player.body.rotation.y = player.yaw + PI
	player.want_jump = true
	await ticks(1)
	player.want_jump = false
	await ticks(90)
	check("hears wood on the crate", ears.surface(main.player.global_position) == "wood", ears.surface(main.player.global_position))
	check("climbs onto the crate", absf(player.global_position.y - crate.high.y) < 0.12, player.global_position)

	await at(Vector3(-16.6, 0.3, 6.1), PI / 2.0)
	player.wish = Vector2(0, -1)
	await ticks(260)
	check("climbs the ladder to the mezzanine", player.global_position.y > 3.3 and player.grounded, player.global_position)

	var hint := {}
	for spot: Dictionary in main.hunt.world.spots:
		if spot.room > 0 and not main.hunt.world.rooms[spot.room].outdoor:
			hint = main.hunt.by_id[spot.id]
			var out := Vector3(sin(spot.yaw * PI / 2.0), 0, cos(spot.yaw * PI / 2.0))
			var middle: Vector3 = (hint.low + hint.high) / 2.0
			await at(Vector3(middle.x, 0.3, middle.z) + out * 1.0, atan2(out.x, out.z))
			if player.target.get("id", "") == hint.id:
				break
	check("finds a hint on a wall", player.target.get("id", "") == hint.id, player.target.get("name", "nothing"))
	main.inspect(true)
	check("reads the hint into the notebook", main.notes().contains(hint.text), hint.text)
	main.inspect(false)

	player.target = crate
	main.inspect(true)
	check("opens the item sheet", main.hud.paper.visible and main.hud.title.text == crate.name, main.hud.title.text)
	main.inspect(false)

	await at(Vector3(19, 0.3, -0.5), -PI / 2.0)
	player.wish = Vector2(0, -1)
	await ticks(200)
	check("walks from the hall into the next room", player.global_position.x > 23.0 and player.grounded, player.global_position)

	var lost := []
	for room: Dictionary in main.hunt.world.rooms:
		var centre := Vector3(room.rect[0] + room.rect[2], 6.0, room.rect[1] + room.rect[3]) / 20.0
		centre.y = 3.6 if room.outdoor else minf(3.6, room.height / 10.0 - 2.6)
		await at(centre, 0.0)
		await ticks(50)
		if not player.grounded:
			await at(centre + Vector3(1.6, 0, 1.6), 0.0)
			await ticks(50)
		if player.global_position.y < -0.3 or not player.grounded:
			lost.append(room.name)
	check("every room has a floor", lost.is_empty(), lost)
	var blocked := []
	for door: Dictionary in main.hunt.world.doors:
		if door.kind != "door":
			continue
		var through := Vector3(1, 0, 0) if door.axis == "z" else Vector3(0, 0, 1)
		var middle := Vector3(door.pos[0], 3, door.pos[2]) / 10.0
		await at(middle - through * 1.6, atan2(-through.x, -through.z))
		player.wish = Vector2(0, -1)
		await ticks(100)
		if (player.global_position - middle).dot(through) < 0.8:
			blocked.append("%d-%d" % [door.a, door.b])
	check("every door can be walked through", blocked.is_empty(), blocked)

	await at(Vector3(0, 0.3, -6.5), 0.0)
	player.wish = Vector2(0, -1)
	await ticks(200)
	check("the wall stops the player", player.global_position.z > -10.0, player.global_position)
	at(Vector3(7.5, 0.1, 0.4), 0.0)
	await ticks(10)
	for turn in 4:
		player.yaw = turn * PI / 2.0
		player.wish = Vector2(0, -1)
		await ticks(200)
		if player.velocity.length() < 0.3:
			break
	var leaning := player.global_position
	var before := player.rescued
	await ticks(600)
	player.wish = Vector2.ZERO
	check("leaning on something for ten seconds does not move the player away", player.rescued == before and player.global_position.distance_to(leaning) < 1.0, player.global_position.distance_to(leaning))
	print("DRILL %s" % ("FAILED %d" % failures if failures else "OK"))
	get_tree().quit(1 if failures else 0)
