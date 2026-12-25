extends "res://scripts/tour.gd"

const Places := preload("res://scripts/places.gd")

var mcp: Mcp
var mate: Mate
var last := Vector3.INF
var odd := {}
var walked: Array[Vector3] = []
var highest := 0.0
var rungs := 0
var watching := false


func _physics_process(_delta: float) -> void:
	if not watching:
		last = Vector3.INF
		walked.clear()
		return
	var at := mate.global_position
	if last.is_finite():
		var step := at - last
		if step.length() > 5.0 / 60.0:
			note("jumped %.2f m in a frame" % step.length(), at)
		if mate.state == "ground":
			if Vector2(step.x, step.z).length() > 0.005:
				var wall := ray(last + Vector3(0, 1.0, 0), at + Vector3(0, 1.0, 0))
				if not wall.is_empty():
					note("walked through %s" % wall.collider.get_parent().name, at)
			if [Vector3.ZERO, Vector3(0.1, 0, 0.1), Vector3(-0.1, 0, -0.1)].all(func(off: Vector3) -> bool: return ray(at + off + Vector3(0, 0.6, 0), at + off - Vector3(0, 0.6, 0)).is_empty()):
				note("walked on air", at)
			walked.append(at)
			if walked.size() > 12:
				var run: Vector3 = at - walked.pop_front()
				if absf(run.y) > 0.4 and absf(run.y) > Vector2(run.x, run.z).length() * 1.4:
					note("rose without climbing", at)
		else:
			walked.clear()
			rungs += 1 if mate.state == "climb" else 0
	highest = maxf(highest, at.y)
	last = at


func ray(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, main.player.collision_mask)
	query.exclude = [main.player.get_rid()]
	return space.intersect_ray(query)


func note(what: String, at: Vector3) -> void:
	if not odd.has(what):
		odd[what] = []
	odd[what].append(at.snappedf(0.1))


func call_tool(called: String, a: Dictionary) -> String:
	var answer: Dictionary = await mcp.run(called, a)
	return ("ERROR " if answer.isError else "") + answer.content[-1].text


func put(p: Vector3) -> void:
	watching = false
	mate.stop()
	mate.path = PackedVector3Array()
	mate.rungs = {}
	mate.along = 0
	mate.global_position = mate.floor_at(p)
	await frames(2)
	watching = true


func stand_player(p: Vector3) -> void:
	main.player.state = "ground"
	main.player.velocity = Vector3.ZERO
	main.player.wish = Vector2.ZERO
	main.player.place(p + Vector3(0, 0.1, 0), 0.0)
	await frames(30)


func catch_up(what: String) -> void:
	var frame := 0
	while frame < 60 * 150 and (mate.on_ladder() or mate.global_position.distance_to(main.player.global_position) > 2.5):
		await get_tree().physics_frame
		frame += 1
	result(mate.global_position.distance_to(main.player.global_position) <= 2.5, "follows the teammate %s in %.0f s, teammate %s, agent %s" % [what, frame / 60.0, main.player.global_position.snappedf(0.1), mate.global_position.snappedf(0.1)])


func run() -> void:
	await frames(5)
	space = main.player.get_world_3d().direct_space_state
	var began := Time.get_ticks_msec()
	mcp = main.mcp if main.mcp else Mcp.new(main.argument("door", "7791").to_int(), "climb")
	if not main.mcp:
		mcp.main = main
		main.add_child(mcp)
	mcp.enter()
	mate = mcp.mate
	while not mate.ready_to_walk:
		await get_tree().physics_frame
	print("CLIMB the map is ready after %.1f s" % ((Time.get_ticks_msec() - began) / 1000.0))
	watching = true
	if main.argument("things"):
		await things()
	else:
		await places()
		await ladders()
		await levels()
		await following()
	for what: String in odd:
		result(false, "%s, %d frames, first at %s" % [what, odd[what].size(), odd[what].slice(0, 4)])
	print("CLIMB %s, %d failures, highest %.1f m, %d frames climbing, %.0f s" % ["FAILED" if failed else "PASSED", failed, highest, rungs, (Time.get_ticks_msec() - began) / 1000.0])
	get_tree().quit(1 if failed else 0)


func places() -> void:
	var list := await call_tool("rooms", {})
	for called: String in ["west gallery of the Great Hall", "Roof of the Great Hall", "belfry", "Roof terrace"]:
		result(called in list, "rooms lists the %s" % called)
	for place in Places.all():
		var before := rungs
		var from := mate.global_position
		var spot := Places.stand(mate, place)
		var said := await call_tool("go_to", {"target": place.id})
		var there := spot.is_finite() and mate.global_position.distance_to(spot) < 0.3 and not said.begins_with("ERROR")
		result(there, "go_to %s %s from %s, climbed %d frames, now %s: %s" % [place.id, place.name, from.snappedf(0.1), rungs - before, mate.global_position.snappedf(0.1), said])


func ladders() -> void:
	for ladder: Dictionary in Ladders.all():
		for up: bool in [true, false]:
			var ends := [Ladders.foot(ladder), Ladders.head(ladder)]
			var from: Vector3 = ends[0 if up else 1]
			var to: Vector3 = ends[1 if up else 0]
			await put(from)
			var before := rungs
			await call_tool("go_to", {"target": "%f,%f,%f" % [to.x, to.y, to.z]})
			var needed := int((ladder.top - ladder.base) / Mate.CLIMB * 60.0 * 0.9)
			result(mate.global_position.distance_to(to) < 0.5 and rungs - before > needed, "agent %s ladder (%.1f, %.1f) %.1f -> %.1f, %d frames climbing, ended at %s" % ["up  " if up else "down", ladder.x, ladder.z, ladder.base, ladder.top, rungs - before, mate.global_position.snappedf(0.1)])


func levels() -> void:
	await put(Vector3(-26.4, 21.35, -47.0))
	await call_tool("go_to", {"target": "-11.6,-47.5"})
	result(absf(mate.global_position.y - 21.35) < 0.4, "x,z on the roof stays on the roof, at %s" % mate.global_position.snappedf(0.1))
	await call_tool("go_to", {"target": "-11.6,0,-47.5"})
	result(absf(mate.global_position.y) < 0.4, "x,height,z goes down to the floor, at %s" % mate.global_position.snappedf(0.1))
	await call_tool("go_to", {"target": "-10.0,-50.0"})
	result(absf(mate.global_position.y) < 0.4, "x,z on the floor stays on the floor, at %s" % mate.global_position.snappedf(0.1))
	var tall: Dictionary = Ladders.all()[7]
	await put(Ladders.foot(tall))
	call_tool("go_to", {"target": "p01"})
	for i in 600:
		if mate.global_position.y < 5.0:
			await get_tree().physics_frame
	result(mate.on_ladder(), "is half way up a ladder at %s" % mate.global_position.snappedf(0.1))
	var said := await call_tool("go_to", {"target": "r01"})
	result(not said.begins_with("ERROR"), "a new order half way up a ladder: %s" % said)
	result((await call_tool("look", {})).contains("height"), "look tells the height")
	result((await call_tool("go_to", {"target": "nowhere"})).begins_with("ERROR"), "refuses an unknown place")
	result((await call_tool("go_to", {"target": "Canteen"})).contains("in the Canteen"), "goes to a room by its name")


func following() -> void:
	await stand_player(Vector3(7.5, 0.1, 0.4))
	await put(Vector3(6.0, 0.1, 0.4))
	await call_tool("follow", {"on": true})
	for stop: Array in [["to the west gallery", Vector3(-32.3, 8.05, -64.0)], ["to the roof of the Great Hall", Vector3(-26.4, 21.35, -45.4)], ["to the belfry", Vector3(-31.0, 27.5, -45.4)], ["back to the Furnace Hall", Vector3(7.5, 0.1, 0.4)], ["to the kiln roof", Vector3(80.0, 7.9, 10.0)]]:
		await stand_player(stop[1])
		await catch_up(stop[0])
	var ladder: Dictionary = Ladders.all()[1]
	await put(Vector3(16.5, 0.1, 14.0))
	mate.follows = true
	await climb_up(ladder)
	await catch_up("up a ladder it climbed itself")
	await climb_down(ladder)
	await catch_up("down again")
	mate.stop()


func things() -> void:
	var lost: PackedStringArray = []
	for thing: Dictionary in main.hunt.things:
		var said := await call_tool("go_to", {"target": thing.id})
		if said.begins_with("ERROR") or not main.player.seen(mate.global_position + Vector3(0, 1.2, 0), thing):
			lost.append(thing.id)
	result(lost.is_empty(), "THINGS %d of %d reached, not %s" % [main.hunt.things.size() - lost.size(), main.hunt.things.size(), ", ".join(lost)])
