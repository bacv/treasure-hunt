extends Node

const WorldGen := preload("res://scripts/gen/world_gen.gd")
const Hints := preload("res://scripts/gen/hints.gd")

var main: Node3D
var failures := 0


func _ready() -> void:
	main.player.driven = true
	run.call_deferred()


func check(what: String, ok: bool, detail: Variant) -> void:
	print("%s  %s  (%s)" % ["PASS" if ok else "FAIL", what, detail])
	if not ok:
		failures += 1


func until(condition: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + seconds * 1000.0
	while not condition.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame
	return condition.call()


func reach(thing: Dictionary, sides: Array) -> bool:
	var player: Player = main.player
	var middle: Vector3 = (thing.low + thing.high) / 2.0
	var size: Vector3 = thing.high - thing.low
	var room := func(side: Vector3) -> float:
		var edge: Vector3 = middle + side * ((size * side.abs()).length() / 2.0 + 0.1)
		var hit := player.cast(edge, edge + side * 6.0)
		return 6.0 if hit.is_empty() else edge.distance_to(hit.position)
	sides = sides.duplicate()
	sides.sort_custom(func(a: Vector3, b: Vector3) -> bool: return room.call(a) > room.call(b))
	for away: float in [1.0, 0.8, 0.55]:
		for side: Vector3 in sides:
			var from: Vector3 = middle + side * ((size * side.abs()).length() / 2.0 + away)
			var there: bool = main.look.indoors(from) == main.look.indoors(middle + side * 0.1)
			for rise: float in [0.05, 0.4] if there else []:
				player.place(Vector3(from.x, rise, from.z), atan2(side.x, side.z))
				for i in 12:
					await get_tree().physics_frame
				if player.target.get("id", "") == thing.id:
					return true
	return false


func shot(called: String) -> void:
	if main.argument("out"):
		DirAccess.make_dir_recursive_absolute(main.argument("out"))
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [main.argument("out"), called])


func run() -> void:
	var secret := OS.get_environment("HUNT_SECRET")
	var world: Dictionary = main.hunt.world
	var clues: Array = Hints.build(world, Hints.choose_treasure(world, secret), secret).clues
	var around := [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]
	await until(func() -> bool: return main.link != null and main.hud.called.text != "", 20.0)
	var known: Array = []
	for thing: Dictionary in main.hunt.things:
		if thing.type != "hint":
			continue
		var clue := clues.filter(func(c: Dictionary) -> bool: return c.text == thing.text)
		if clue.is_empty():
			continue
		if not await reach(thing, around):
			check("reaches a clue", false, thing.id)
			continue
		main.inspect(true)
		await get_tree().process_frame
		main.inspect(false)
		if main.hunt.read.has(thing.id):
			known.append(clue[0])
			print("clue %d leaves %d things" % [known.size(), Hints.candidates(world, known).size()])
	check("finds every clue on the walls", known.size() == clues.size(), "%d of %d" % [known.size(), clues.size()])
	var left := Hints.candidates(world, known)
	check("the clues leave one thing", left.size() == 1, left.size())
	if left.size() != 1:
		get_tree().quit(1)
		return
	var thing: Dictionary = main.hunt.by_id[left[0]]
	check("reaches it", await reach(thing, around), main.player.global_position)
	main.inspect(true)
	await shot("working")
	check("the work is done and does not show the answer", await until(func() -> bool: return main.hunt.results.has(thing.id), 180.0) and main.hunt.results[thing.id] == "worked" and main.reveal == null, main.hunt.results.values())
	await shot("worked")
	main.claim([thing.id])
	check("the claim shows that it is the treasure", await until(func() -> bool: return main.hunt.results[thing.id] == "treasure", 60.0), main.hunt.results.values())
	main.inspect(false)
	await get_tree().create_timer(1.6).timeout
	await shot("reveal")
	check("the organiser confirms it", await until(func() -> bool: return main.crowned != "", 30.0), main.crowned)
	await get_tree().create_timer(2.0).timeout
	await shot("after")
	print("SOLVE %s" % ["OK" if failures == 0 else "FAILED"])
	get_tree().quit(1 if failures else 0)
