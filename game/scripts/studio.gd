extends Node

const VIEWS := {
	"hall": [Vector3(18.5, 2.2, -4.5), Vector3(-10, 2.6, 2.5), Vector3(9.0, 0.1, -1.4), -1.9],
	"windows": [Vector3(3.0, 1.7, -5.6), Vector3(-7.5, 3.2, 10), Vector3(-0.5, 0.1, 2.2), 0.4],
	"furnace": [Vector3(-3.6, 1.8, 6.6), Vector3(-12, 2.6, -2), Vector3(-5.8, 0.1, 5.0), 2.2],
	"tanks": [Vector3(-7.4, 1.7, 0.6), Vector3(6, 3.4, -7.0), Vector3(-2.2, 0.1, -1.6), -1.3],
	"track": [Vector3(20.0, 2.0, 17.5), Vector3(-6, 3.0, 11), Vector3(15.0, 0.3, 16.5), 1.4],
}

var main: Node3D
var camera: Camera3D


func _ready() -> void:
	process_priority = 10
	camera = Camera3D.new()
	camera.fov = 62
	camera.near = 0.08
	camera.far = 260
	add_child(camera)
	camera.make_current()
	main.hud.corner.visible = not main.argument("clean")
	main.hud.compass.visible = not main.argument("clean")
	if main.argument("lamp"):
		main.player.lamp.reparent(camera, false)
		main.player.lamp.visible = true
	main.player.driven = true
	run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await RenderingServer.frame_post_draw


func run() -> void:
	var dir: String = main.argument("shots")
	var only: String = main.argument("only")
	DirAccess.make_dir_recursive_absolute(dir)
	print("renderer %s, %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_current_rendering_method()])
	var views := VIEWS.duplicate()
	var world: Dictionary = main.hunt.world
	for room: Dictionary in world.rooms:
		if room.id == 0 or room.outdoor:
			continue
		var r: Array = room.rect
		var low := Vector3(r[0] / 10.0, 0, r[1] / 10.0)
		var high := Vector3(r[2] / 10.0, 0, r[3] / 10.0)
		var eye := Vector3(low.x + 1.1, minf(2.3, room.height / 10.0 - 1.0), high.z - 1.1)
		var to := Vector3(high.x - 2.0, 1.4, low.z + 2.0)
		var back := Vector3(high.x - 1.1, eye.y, low.z + 1.1)
		views[room.type] = [eye, to, eye.lerp(to, 0.32) * Vector3(1, 0, 1), atan2(eye.x - to.x, eye.z - to.z)]
		views[room.type + "_back"] = [back, Vector3(low.x + 2.0, 1.4, high.z - 2.0), back.lerp(low, 0.4) * Vector3(1, 0, 1), 0.0]
	var gate: Array = main.look.gate
	views["gate"] = [Vector3(gate[0] - 7.0, 1.9, -gate[1] + 11.0), Vector3(gate[0] + 2.0, 2.6, -gate[1]), Vector3(gate[0] - 3.0, 0.2, -gate[1] + 6.5), -2.6]
	views["site"] = [Vector3(gate[0] - 24.0, 26.0, -gate[1] + 34.0), Vector3(gate[0] + 14.0, 0.0, -gate[1] - 26.0), Vector3(gate[0], 0.2, -gate[1] + 4.0), 0.0]
	if only == "notebook":
		for k in 5:
			main.hunt.results[main.hunt.world.items[20 + k * 9].id] = ["worked", "worked", "sent", "empty", "worked"][k]
		for spot: Dictionary in main.hunt.world.spots:
			main.hunt.read[spot.id] = true
		main.open_notebook(true)
		await frames(10)
		get_viewport().get_texture().get_image().save_png("%s/notebook.png" % dir)
	if only == "menu":
		var v: Array = views["windows"]
		camera.look_at_from_position(v[0], v[1])
		main.hud.menu.visible = true
		await frames(10)
		get_viewport().get_texture().get_image().save_png("%s/menu.png" % dir)
	views["edge"] = [Vector3(-20, 2.0, 24.0), Vector3(-60, 3.5, 42.0), Vector3(-25, 0.0, 27.0), 1.0]
	views["forest"] = [Vector3(-66, 1.8, 44.0), Vector3(-92, 4.0, 30.0), Vector3(-70, main.look.woods.height(-70, -42), 42.0), 1.0]
	views["creek"] = [Vector3(-46, 1.2, 28.0), Vector3(-30, -0.4, 27.0), Vector3(-39, 0.0, 24.5), 0.6]
	views["chill"] = [Vector3(5.5, 2.0, 17.6), Vector3(14, 0.8, 23.5), Vector3(10.2, 0.0, 20.8), 1.0]
	views["tent"] = [Vector3(-35.0, 2.0, -78.0), Vector3(-29.5, 0.6, -84.5), Vector3(-34, 0.0, -80.9), 1.0]
	views["shade"] = [Vector3(20.0, 5.5, 20.0), Vector3(13.0, 0.0, 12.5), Vector3(14.0, 0.0, 13.5), 2.4]
	views["back"] = [Vector3(-60, 2.2, 30.0), Vector3(-20, 3.0, 8.0), Vector3(-54, main.look.woods.height(-54, -28.5), 28.5), 0.0]
	for thing: Dictionary in main.hunt.things:
		if thing.type == "hint":
			var middle: Vector3 = (thing.low + thing.high) / 2.0
			var turn: float = main.hunt.spots.get(thing.id, [0, 0, 0, 0])[3] * PI / 2.0
			var out := Vector3(sin(turn), 0, cos(turn))
			views["note_" + thing.id] = [middle + out * (1.0 if thing.name == "Pinned note" else 2.0), middle, middle + out * 6.0 - Vector3(0, middle.y, 0), 0.0]
	for view: String in views:
		if view.begins_with("note_") and not only.begins_with("note_"):
			continue
		if only and not view in only.split(",") and not (only == "note_all" and view.begins_with("note_")):
			continue
		var v: Array = views[view]
		camera.look_at_from_position(v[0], v[1])
		main.player.place(v[2], v[3])
		main.look.adapt(v[0], 100.0)
		await frames(40 if Look.mode == "realtime" else 6)
		var start := Time.get_ticks_usec()
		await frames(5)
		var ms := (Time.get_ticks_usec() - start) / 5000.0
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, view])
		if main.argument("wind"):
			await get_tree().create_timer(float(main.argument("wind"))).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/%s_later.png" % [dir, view])
		print("%s %.0f ms/frame, %d draws, %d triangles" % [view, ms, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	get_tree().quit()
