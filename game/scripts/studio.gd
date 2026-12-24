extends Node

const VIEWS := {
	"hall": [Vector3(18.5, 2.2, -4.5), Vector3(-10, 2.6, 2.5), Vector3(9.0, 0.1, -1.4), -1.9],
	"windows": [Vector3(3.0, 1.7, -5.6), Vector3(-7.5, 3.2, 10), Vector3(-0.5, 0.1, 2.2), 0.4],
	"furnace": [Vector3(-3.6, 1.8, 6.6), Vector3(-12, 2.6, -2), Vector3(-5.8, 0.1, 5.0), 2.2],
	"tanks": [Vector3(-7.4, 1.7, 0.6), Vector3(6, 3.4, -7.0), Vector3(-2.2, 0.1, -1.6), -1.3],
	"collapse": [Vector3(6.4, 1.8, 3.4), Vector3(15, 2.6, -2.2), Vector3(9.2, 0.1, 1.2), -0.9],
	"door": [Vector3(13.0, 1.7, 3.8), Vector3(26, 2.0, -1.0), Vector3(17.0, 0.1, 1.2), -1.4],
	"yard": [Vector3(36, 2.6, 9), Vector3(18, 3.6, -2), Vector3(30.5, 0.3, 3.0), 1.2],
	"track": [Vector3(27.5, 2.0, 17.5), Vector3(0, 3.4, 11), Vector3(22.5, 0.3, 15.0), 1.4],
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
	for view: String in VIEWS:
		if only and not view in only.split(","):
			continue
		var v: Array = VIEWS[view]
		camera.look_at_from_position(v[0], v[1])
		main.player.place(v[2], v[3])
		main.look.exposure = Look.INSIDE if main.look.indoors(v[0]) else Look.OUTSIDE
		await frames(40 if Look.mode == "realtime" else 6)
		var start := Time.get_ticks_usec()
		await frames(5)
		var ms := (Time.get_ticks_usec() - start) / 5000.0
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, view])
		print("%s %.0f ms/frame, %d draws, %d triangles" % [view, ms, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	get_tree().quit()
