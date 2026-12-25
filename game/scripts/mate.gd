class_name Mate
extends Node3D

signal arrived(how: String)

const PACE := 2.6
const HURRY := 4.6
const CLIMB := 1.9
const SPRING := 3.0
const DROP := 4.5
const Ladders := preload("res://scripts/ladders.gd")
const Places := preload("res://scripts/places.gd")

var main: Node3D
var called := "Robin"
var body: Body
var tag: Label3D
var voice: Voice
var speech: Speech
var view: SubViewport
var eye: Camera3D
var path := PackedVector3Array()
var along := 0
var rungs := {}
var follows := false
var goal := {}
var speed := 0.0
var state := "ground"
var stooped := 0.0
var again := 0.0
var since := 0.0
var trail: Array = []
var stamps: Array = []
var events: Array[Dictionary] = []
var map: RID
var region: RID
var links := {}
var ready_to_walk := false


func _ready() -> void:
	body = Body.new(Color(0.45, 0.85, 0.95))
	add_child(body)
	tag = Label3D.new()
	tag.text = called
	tag.position = Vector3(0, 2.02, 0)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.pixel_size = 0.0045
	tag.font_size = 36
	tag.outline_size = 10
	tag.modulate = Color(0.62, 0.92, 1.0)
	add_child(tag)
	speech = Speech.of(body, main.me + "+")
	voice = speech.voice
	map = NavigationServer3D.map_create()
	NavigationServer3D.map_set_cell_size(map, 0.15)
	NavigationServer3D.map_set_cell_height(map, 0.05)
	NavigationServer3D.map_set_active(map, true)
	region = NavigationServer3D.region_create()
	NavigationServer3D.region_set_map(region, map)
	NavigationServer3D.region_set_navigation_mesh(region, load("res://world/nav.res"))
	for ladder: Dictionary in Ladders.all():
		join(Ladders.foot(ladder), Ladders.head(ladder), {"ladder": ladder}, 1.0, PACE / CLIMB)
	for hop: Array in load("res://world/nav.res").get_meta("hops", []):
		join(hop[0], hop[1], {"over": hop[2]}, 4.0, 1.0)
	var near: Vector3 = main.player.global_position + main.player.global_basis.x * 1.3
	global_position = near
	settle.call_deferred()


func join(from: Vector3, to: Vector3, how: Dictionary, toll: float, cost: float) -> void:
	var link := NavigationServer3D.link_create()
	NavigationServer3D.link_set_map(link, map)
	NavigationServer3D.link_set_start_position(link, from)
	NavigationServer3D.link_set_end_position(link, to)
	NavigationServer3D.link_set_bidirectional(link, true)
	NavigationServer3D.link_set_enter_cost(link, toll)
	NavigationServer3D.link_set_travel_cost(link, cost)
	links[link] = how


func settle() -> void:
	var beside := global_position
	var end := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < end:
		await get_tree().physics_frame
		if NavigationServer3D.map_get_iteration_id(map) > 0 and floor_at(beside) != Vector3.ZERO:
			break
	global_position = floor_at(beside)
	for place in Places.all():
		place.erase("stand")
	ready_to_walk = true


func _exit_tree() -> void:
	for link: RID in links:
		NavigationServer3D.free_rid(link)
	NavigationServer3D.free_rid(region)
	NavigationServer3D.free_rid(map)


func floor_at(p: Vector3) -> Vector3:
	return NavigationServer3D.map_get_closest_point(map, p)


func below(p: Vector3) -> Vector3:
	for drop in 6:
		var found := floor_at(p - Vector3(0, drop * 0.5, 0))
		if found.y < p.y + 0.3 and Vector2(found.x - p.x, found.z - p.z).length() < 0.5:
			return Vector3(p.x, found.y, p.z)
	return Vector3(p.x, 0, p.z)


func level(x: float, z: float) -> Vector3:
	var best := Vector3(x, 0, z)
	var least := INF
	var from := Vector3(x, 40, z)
	for i in 40:
		var hit: Dictionary = main.player.cast(from, Vector3(x, -4, z))
		if hit.is_empty():
			break
		var found := floor_at(hit.position)
		if absf(found.y - hit.position.y) < 0.3 and Vector2(found.x - x, found.z - z).length() < 0.5 and absf(found.y - global_position.y) < least:
			least = absf(found.y - global_position.y)
			best = found
		from.y = hit.position.y - 0.05
	return best


func note(what: Dictionary) -> void:
	events.append(what)
	if events.size() > 80:
		events.pop_front()


func on_ladder() -> bool:
	return rungs.has(along) and along < path.size()


func landing() -> int:
	var last := along
	while rungs.has(last + 1):
		last += 1
	return last


func route(to: Vector3) -> Dictionary:
	var ask := NavigationPathQueryParameters3D.new()
	ask.map = map
	ask.start_position = path[landing()] if on_ladder() else global_position
	ask.target_position = to
	ask.path_search_max_polygons = 0
	var answer := NavigationPathQueryResult3D.new()
	NavigationServer3D.query_path(ask, answer)
	var points := PackedVector3Array()
	var steps := {}
	if answer.path.is_empty():
		return {"points": points, "rungs": steps}
	if on_ladder():
		for i in range(along, landing() + 1):
			steps[points.size()] = rungs[i]
			points.append(path[i])
	for i in answer.path.size():
		if i > 0 and links.has(answer.path_rids[i - 1]):
			var how: Dictionary = links[answer.path_rids[i - 1]]
			if how.has("ladder"):
				by_ladder(points, steps, how.ladder, answer.path[i - 1], answer.path[i])
			else:
				by_hop(points, steps, how.over, answer.path[i - 1], answer.path[i])
		else:
			points.append(answer.path[i])
	return {"points": points, "rungs": steps}


func rung(points: PackedVector3Array, steps: Dictionary, p: Vector3, manner: String, pace: float, yaw: float) -> void:
	steps[points.size()] = {"state": manner, "pace": pace, "yaw": yaw}
	points.append(p)


func by_ladder(points: PackedVector3Array, steps: Dictionary, ladder: Dictionary, from: Vector3, to: Vector3) -> void:
	var yaw := atan2(-ladder.nx, -ladder.nz)
	var up := to.y > from.y
	rung(points, steps, Vector3(ladder.x, from.y, ladder.z), "ground" if up else "climb", CLIMB, yaw)
	rung(points, steps, Vector3(ladder.x, to.y, ladder.z), "climb", CLIMB, yaw)
	rung(points, steps, to, "climb" if up else "ground", CLIMB, yaw)


func by_hop(points: PackedVector3Array, steps: Dictionary, over: float, from: Vector3, to: Vector3) -> void:
	var yaw := atan2(to.x - from.x, to.z - from.z)
	var rise := "climb" if over - from.y > 0.7 else "air"
	rung(points, steps, Vector3(from.x, over, from.z), rise, SPRING, yaw)
	rung(points, steps, Vector3(to.x, over, to.z), rise, SPRING, yaw)
	rung(points, steps, to, "air", DROP, yaw)


func take(way: Dictionary) -> void:
	path = way.points
	rungs = way.rungs
	along = 0


func halt() -> void:
	if on_ladder():
		path = path.slice(0, landing() + 1)
	else:
		path = PackedVector3Array()
		rungs = {}
		along = 0


func go(to: Vector3, face: Vector3) -> bool:
	var way := route(to)
	if way.points.is_empty() or way.points[-1].distance_to(to) > 2.2:
		return false
	take(way)
	goal = {"face": face}
	stooped = 0.0
	return true


func stop() -> void:
	halt()
	follows = false
	goal = {}


func say(text: String) -> void:
	main.hud.add_line(called, text)
	speech.say(text)
	if main.link:
		main.link.send({"t": "chat", "text": text, "as": called + " (agent)"})


func stoop() -> void:
	stooped = 4.0


func turn_to(p: Vector3) -> void:
	if on_ladder():
		return
	var d := p - global_position
	if Vector2(d.x, d.z).length() > 0.05:
		body.rotation.y = atan2(d.x, d.z)


func beside(player: Player) -> Vector3:
	if player.state == "ladder":
		var ladder: Dictionary = player.climbing
		return Ladders.head(ladder) if player.global_position.y > (ladder.base + ladder.top) / 2.0 else Ladders.foot(ladder)
	if player.grounded and player.state == "ground":
		return player.global_position
	var hit := player.cast(player.global_position + Vector3(0, 0.2, 0), player.global_position - Vector3(0, 2.0, 0))
	return Vector3.INF if hit.is_empty() else hit.position


func _physics_process(delta: float) -> void:
	var player: Player = main.player
	again -= delta
	if follows and again < 0.0:
		again = 0.6
		var to := beside(player)
		if to.is_finite() and global_position.distance_to(player.global_position) > 2.4 and (along >= path.size() or path[-1].distance_to(to) > 1.0):
			var way := route(to)
			if not way.points.is_empty():
				take(way)
				goal = {"face": player.global_position}
		elif to.is_finite() and global_position.distance_to(player.global_position) <= 2.4:
			halt()
	speed = 0.0
	var manner := "ground"
	if along < path.size():
		var stride := HURRY if follows and global_position.distance_to(player.global_position) > 7.0 or path_left() > 14.0 else PACE
		var left := delta
		while left > 0.0 and along < path.size():
			var step := path[along] - global_position
			var how: Dictionary = rungs.get(along, {})
			var pace: float = how.get("pace", stride)
			manner = how.get("state", "ground")
			speed = pace * (2.0 if manner == "climb" else 1.0)
			if how:
				body.rotation.y = lerp_angle(body.rotation.y, how.yaw, 1.0 - exp(-delta * 9.0))
			if step.length() <= left * pace:
				global_position = path[along]
				left -= step.length() / pace
				along += 1
			else:
				global_position += step.normalized() * left * pace
				if not how and Vector2(step.x, step.z).length() > 0.02:
					body.rotation.y = lerp_angle(body.rotation.y, atan2(step.x, step.z), 1.0 - exp(-delta * 9.0))
				left = 0.0
		if along >= path.size():
			path = PackedVector3Array()
			rungs = {}
			along = 0
			if goal.has("face"):
				turn_to(goal.face)
			arrived.emit("there")
	if manner == "ground":
		var hit := player.cast(global_position + Vector3(0, 0.7, 0), global_position - Vector3(0, 0.6, 0))
		if not hit.is_empty():
			body.position.y = lerpf(body.position.y, hit.position.y - global_position.y, 0.3)
	else:
		body.position.y = lerpf(body.position.y, 0.0, 0.3)
	stooped = maxf(0.0, stooped - delta)
	state = "inspect" if stooped > 0.0 and speed == 0.0 else manner
	body.animate(state, speed, delta)
	since += delta
	if since > Crew.STEP and main.link:
		since = 0.0
		var p := body.global_position
		trail.append([snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01), snappedf(body.rotation.y, 0.01), Crew.STATES.find(state), speed])
		stamps.append(Time.get_ticks_msec())


func path_left() -> float:
	var sum := 0.0
	var at := global_position
	for i in range(along, path.size()):
		sum += at.distance_to(path[i])
		at = path[i]
	return sum


func share() -> Array:
	if trail.is_empty():
		return []
	var out := [{"k": "mate", "name": called, "path": trail.slice(-7), "times": stamps.slice(-7)}]
	trail = []
	stamps = []
	return out


func look_around(turn: float, tilt: float) -> PackedByteArray:
	if view == null:
		view = SubViewport.new()
		view.size = Vector2i(768, 432)
		view.world_3d = get_viewport().world_3d
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		eye = Camera3D.new()
		eye.fov = 75
		eye.near = 0.08
		eye.far = 260
		view.add_child(eye)
		add_child(view)
		eye.current = true
	eye.global_position = body.global_position + Vector3(0, 1.62, 0) + body.global_basis.z * 0.35
	eye.rotation = Vector3(deg_to_rad(tilt), body.rotation.y + PI - deg_to_rad(turn), 0)
	var world_look: Environment = main.look.environment.duplicate()
	world_look.tonemap_exposure = main.look.fitting(eye.global_position)
	eye.environment = world_look
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	return image.save_jpg_to_buffer(0.82) if image else PackedByteArray()
