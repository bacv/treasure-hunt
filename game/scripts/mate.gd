class_name Mate
extends Node3D

signal arrived(how: String)

const PACE := 2.6
const HURRY := 4.6

var main: Node3D
var called := "Robin"
var body: Body
var tag: Label3D
var voice: Voice
var view: SubViewport
var eye: Camera3D
var path := PackedVector3Array()
var along := 0
var follows := false
var goal := {}
var speed := 0.0
var state := "ground"
var stooped := 0.0
var again := 0.0
var since := 0.0
var trail: Array = []
var events: Array[Dictionary] = []
var map: RID
var region: RID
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
	voice = Voice.new()
	add_child(voice)
	map = NavigationServer3D.map_create()
	NavigationServer3D.map_set_cell_size(map, 0.15)
	NavigationServer3D.map_set_cell_height(map, 0.05)
	NavigationServer3D.map_set_active(map, true)
	region = NavigationServer3D.region_create()
	NavigationServer3D.region_set_map(region, map)
	NavigationServer3D.region_set_navigation_mesh(region, load("res://world/nav.res"))
	var beside: Vector3 = main.player.global_position + main.player.global_basis.x * 1.3
	global_position = beside
	settle.call_deferred()


func settle() -> void:
	var beside := global_position
	for i in 600:
		await get_tree().physics_frame
		if floor_at(beside).distance_to(beside) < 6.0:
			break
	global_position = floor_at(beside)
	ready_to_walk = true


func _exit_tree() -> void:
	NavigationServer3D.free_rid(region)
	NavigationServer3D.free_rid(map)


func floor_at(p: Vector3) -> Vector3:
	return NavigationServer3D.map_get_closest_point(map, p)


func note(what: Dictionary) -> void:
	events.append(what)
	if events.size() > 80:
		events.pop_front()


func route(to: Vector3) -> PackedVector3Array:
	var ask := NavigationPathQueryParameters3D.new()
	ask.map = map
	ask.start_position = global_position
	ask.target_position = to
	ask.path_search_max_polygons = 0
	var answer := NavigationPathQueryResult3D.new()
	NavigationServer3D.query_path(ask, answer)
	return answer.path


func go(to: Vector3, face: Vector3) -> bool:
	var way := route(to)
	if way.is_empty() or way[-1].distance_to(to) > 2.2:
		return false
	path = way
	along = 0
	goal = {"face": face}
	stooped = 0.0
	return true


func stop() -> void:
	path = PackedVector3Array()
	follows = false
	goal = {}


func say(text: String) -> void:
	main.hud.add_line(called, text)
	voice.say(text)
	if main.link:
		main.link.send({"t": "chat", "text": text, "as": called + " (agent)"})


func stoop() -> void:
	stooped = 4.0


func turn_to(p: Vector3) -> void:
	var d := p - global_position
	if Vector2(d.x, d.z).length() > 0.05:
		body.rotation.y = atan2(d.x, d.z)


func _physics_process(delta: float) -> void:
	var player: Player = main.player
	again -= delta
	if follows and again < 0.0:
		again = 0.6
		if global_position.distance_to(player.global_position) > 2.4:
			var way := route(player.global_position)
			if not way.is_empty():
				path = way
				along = 0
				goal = {"face": player.global_position}
		else:
			path = PackedVector3Array()
	speed = 0.0
	if along < path.size():
		var pace := HURRY if follows and global_position.distance_to(player.global_position) > 7.0 or path_left() > 14.0 else PACE
		var left := pace * delta
		while left > 0.0 and along < path.size():
			var step := path[along] - global_position
			if step.length() <= left:
				global_position = path[along]
				left -= step.length()
				along += 1
			else:
				global_position += step.normalized() * left
				if Vector2(step.x, step.z).length() > 0.02:
					body.rotation.y = lerp_angle(body.rotation.y, atan2(step.x, step.z), 1.0 - exp(-delta * 9.0))
				left = 0.0
		speed = pace
		if along >= path.size():
			path = PackedVector3Array()
			if goal.has("face"):
				turn_to(goal.face)
			arrived.emit("there")
	var hit := player.cast(global_position + Vector3(0, 0.7, 0), global_position - Vector3(0, 0.6, 0))
	if not hit.is_empty():
		body.position.y = lerpf(body.position.y, hit.position.y - global_position.y, 0.3)
	stooped = maxf(0.0, stooped - delta)
	state = "inspect" if stooped > 0.0 and speed == 0.0 else "ground"
	body.animate(state, speed, delta)
	since += delta
	if since > Crew.STEP and main.link:
		since = 0.0
		var p := body.global_position
		trail.append([snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01), snappedf(body.rotation.y, 0.01), Crew.STATES.find(state), speed])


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
	var out := [{"k": "mate", "name": called, "path": trail.slice(-7)}]
	trail = []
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
	world_look.tonemap_exposure = main.look.fitting(eye.global_position, -eye.global_basis.z) * Moods.at(main.hunt.world, eye.global_position).light
	eye.environment = world_look
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	return image.save_jpg_to_buffer(0.82) if image else PackedByteArray()
