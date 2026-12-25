extends "res://scripts/walk.gd"

const Ladders := preload("res://scripts/ladders.gd")

var failed := 0


func run() -> void:
	capsule.radius = RADIUS
	capsule.height = TALL + 0.12 - CLEAR
	await frames(5)
	space = main.player.get_world_3d().direct_space_state
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://world/factory.json"))
	if main.argument("pics"):
		await pictures(main.argument("pics"))
		return
	for ladder: Dictionary in Ladders.all():
		await climb_up(ladder)
		await climb_down(ladder)
	for door: Dictionary in data.doors:
		await walk_through(door)
	var left: Array = Ladders.all().duplicate()
	var reached := flood(RISE)
	var grid := columns(reached)
	while true:
		var next := left.filter(func(l: Dictionary) -> bool: return near(grid, Vector3(l.x + l.nx * 0.35, l.base, l.z + l.nz * 0.35), 2))
		if next.is_empty():
			break
		for ladder: Dictionary in next:
			left.erase(ladder)
			lofts.append(Vector3(ladder.ex, ladder.top, ladder.ez))
		reached = flood(RISE)
		grid = columns(reached)
	for ladder: Dictionary in left:
		result(false, "no way on foot to the ladder at %s, %s, %s" % [ladder.x, ladder.base, ladder.z])
	for nook: Dictionary in data.nooks:
		var at := Vector3(nook.pos[0], nook.pos[1], nook.pos[2])
		result(near(grid, at, 3), "nook %s at %s" % [nook.name, at])
	print("TOUR %s, %d ladders, %d nooks, %d cells, %d failures" % ["FAILED" if failed or cut else "PASSED", Ladders.all().size(), data.nooks.size(), reached.size(), failed])
	get_tree().quit(1 if failed or cut else 0)


func near(grid: Dictionary, at: Vector3, span: int) -> bool:
	for x in range(roundi(at.x / CELL) - span, roundi(at.x / CELL) + span + 1):
		for z in range(roundi(at.z / CELL) - span, roundi(at.z / CELL) + span + 1):
			for p: Vector3 in grid.get(Vector2i(x, z), []):
				if absf(p.y - at.y) < 0.6:
					return true
	return false


func result(ok: bool, what: String) -> void:
	if not ok:
		failed += 1
	print("%s  %s" % ["pass" if ok else "FAIL", what])


func steer(out: Vector2, forward: float) -> void:
	main.player.yaw = atan2(out.x, out.y)
	main.player.wish = Vector2(0, forward)


func walk_through(door: Dictionary) -> void:
	var player: Player = main.player
	var out := Vector2(door.nx, door.nz)
	var middle := Vector3(door.x, 0.15, door.z)
	var off := Vector3(out.x, 0, out.y)
	for way: float in [1.0, -1.0]:
		player.state = "ground"
		player.velocity = Vector3.ZERO
		player.place(middle - off * way * 1.1, 0.0)
		await frames(20)
		for i in 150:
			steer(-out * way, -1.0)
			await get_tree().physics_frame
			if (player.global_position - middle).dot(off * way) > 0.9:
				break
		var against := ""
		for n in player.get_slide_collision_count():
			var hit := player.get_slide_collision(n)
			if absf(hit.get_normal().y) < 0.7:
				against += " against %s at %s" % [hit.get_collider().get_parent().name, hit.get_position()]
		player.wish = Vector2.ZERO
		result((player.global_position - middle).dot(off * way) > 0.9 and absf(player.global_position.y) < 0.3, "door %s %s ended at %s%s" % [door.name, "out" if way > 0 else "in", player.global_position, against])


func climb_up(ladder: Dictionary) -> void:
	var player: Player = main.player
	var out := Vector2(ladder.nx, ladder.nz)
	player.state = "ground"
	player.velocity = Vector3.ZERO
	player.place(Vector3(ladder.x + out.x * 0.35, ladder.base + 0.15, ladder.z + out.y * 0.35), 0.0)
	await frames(20)
	var climbed := false
	for i in 720:
		steer(out, -1.0)
		await get_tree().physics_frame
		climbed = climbed or player.state == "ladder"
		if climbed and player.state == "ground":
			break
	player.wish = Vector2.ZERO
	await frames(30)
	var at := player.global_position
	result(climbed and absf(at.y - ladder.top) < 0.4, "up   ladder (%.1f, %.1f) %.1f -> %.1f ended at %s %s" % [ladder.x, ladder.z, ladder.base, ladder.top, at, player.state])


func climb_down(ladder: Dictionary) -> void:
	var player: Player = main.player
	var out := Vector2(ladder.nx, ladder.nz)
	player.state = "ground"
	player.velocity = Vector3.ZERO
	player.place(Vector3(ladder.ex, ladder.top + 0.1, ladder.ez), 0.0)
	await frames(20)
	var climbed := false
	for i in 900:
		steer(-out, -1.0)
		climbed = climbed or player.state == "ladder"
		await get_tree().physics_frame
		if climbed and player.state == "ground":
			break
	player.wish = Vector2.ZERO
	await frames(30)
	var at := player.global_position
	result(climbed and absf(at.y - ladder.base) < 0.6, "down ladder (%.1f, %.1f) %.1f -> %.1f ended at %s %s" % [ladder.x, ladder.z, ladder.top, ladder.base, at, player.state])


func pictures(dir: String) -> void:
	var camera := Camera3D.new()
	camera.fov = 68
	camera.near = 0.08
	camera.far = 300
	add_child(camera)
	camera.make_current()
	main.hud.corner.visible = false
	DirAccess.make_dir_recursive_absolute(dir)
	var views := {
		"great_long": [Vector3(-11.9, 1.7, -30), Vector3(-13, 6, -77)],
		"great_in": [Vector3(-9.5, 1.7, -46), Vector3(-24, 9, -70)],
		"great_north": [Vector3(-12, 1.7, -75), Vector3(-22, 9, -48)],
		"great_gallery": [Vector3(-32.2, 9.6, -57), Vector3(-14, 6, -72)],
		"great_crane": [Vector3(-30.5, 15.2, -51.1), Vector3(-10, 9, -62)],
		"great_up": [Vector3(-14, 1.7, -58), Vector3(-24, 22, -68)],
		"great_roof": [Vector3(-8, 23.0, -48), Vector3(-26, 22, -64)],
		"great_stair_in": [Vector3(-14, 9.7, -74.5), Vector3(-8.6, 11, -65)],
		"great_hole": [Vector3(-31, 25.5, -76), Vector3(-24, 22.5, -71)],
		"great_ridge": [Vector3(-18, 26.2, -70), Vector3(-19, 23, -46)],
		"great_belfry": [Vector3(-30.2, 29.2, -47.4), Vector3(-5, 10, -30)],
		"great_far": [Vector3(20, 7, -90), Vector3(-20, 13, -60)],
		"great_south": [Vector3(-37, 14, -8), Vector3(-14, 15, -48)],
		"great_stair": [Vector3(6, 2, -48), Vector3(-6, 13, -58)],
		"terrace": [Vector3(1.0, 6.4, -43), Vector3(14, 7, -36)],
		"sheet_in": [Vector3(-27, 2.6, -16), Vector3(6, 3, -34)],
		"sheet_gantry": [Vector3(-20, 7.7, -28.9), Vector3(10, 4.5, -26)],
		"sheet_east": [Vector3(3, 3.2, -17), Vector3(14, 1.5, -30)],
		"sheet_west": [Vector3(-12, 3.0, -33), Vector3(-28, 3.5, -39)],
		"sheet_roof": [Vector3(-29, 16, -14), Vector3(0, 11, -34)],
		"sheet_garden": [Vector3(-23, 13.6, -34), Vector3(-10, 11.5, -22)],
		"sheet_hut": [Vector3(3, 13.5, -28), Vector3(13, 11.8, -40)],
		"kiln_in": [Vector3(55.5, 3.0, 8), Vector3(72, 1.5, -4)],
		"kiln_roof": [Vector3(52, 14, 18), Vector3(70, 8, -2)],
		"furnace_roof": [Vector3(-23, 16, 11), Vector3(2, 9.5, -2)],
		"south": [Vector3(30, 6, 25), Vector3(8, 6, 8)],
		"alley": [Vector3(-20, 1.7, -12.2), Vector3(10, 3, -12.4)],
		"roofs": [Vector3(92, 30, 12), Vector3(55, 3, -40)],
		"canteen_roof": [Vector3(78, 9.5, -16), Vector3(52, 5, -28)],
		"ladder": [Vector3(13.5, 2.5, 17), Vector3(16.5, 4.5, 10.5)],
	}
	var only: String = main.argument("only")
	for view: String in views:
		if only and not view in only.split(","):
			continue
		var v: Array = views[view]
		camera.look_at_from_position(v[0], v[1])
		main.look.adapt(v[0], 100.0)
		main.player.set_physics_process(false)
		main.player.place(v[0], 0.0)
		main.player.visible = false
		await frames(8)
		for i in 8:
			await RenderingServer.frame_post_draw
		var start := Time.get_ticks_usec()
		for i in 10:
			await RenderingServer.frame_post_draw
		var ms := (Time.get_ticks_usec() - start) / 10000.0
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, view])
		print("SHOT %s %.1f ms/frame, %d draws, %d triangles" % [view, ms, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	get_tree().quit()
