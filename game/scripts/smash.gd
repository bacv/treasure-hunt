extends Node

var main: Node3D


func _ready() -> void:
	main.player.driven = true
	run.call_deferred()


func shot(called: String) -> void:
	if main.argument("out"):
		DirAccess.make_dir_recursive_absolute(main.argument("out"))
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [main.argument("out"), called])


func run() -> void:
	for i in 10:
		await get_tree().physics_frame
	var player: Player = main.player
	print("panes %d, stones %d" % [main.glass.panes.size(), main.stones.lying.size()])
	var one: Dictionary = main.stones.lying[3]
	player.place(one.node.position + Vector3(0.4, 0.1, 0.4), 0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var had: int = main.stones.pocket
	main.stones.pick_up()
	print("%s  picks up a stone (%d)" % ["PASS" if main.stones.pocket == had + 1 else "FAIL", main.stones.pocket])
	player.place(Vector3(-1.5, 0.1, 7.4), PI)
	player.pitch = 0.12
	for i in 50:
		await get_tree().physics_frame
	await shot("before")
	for turn: float in [0.0, 0.10, -0.10]:
		player.yaw = PI + turn
		for i in 12:
			await get_tree().process_frame
		main.stones.aim()
		for i in 34:
			await get_tree().physics_frame
		if turn == 0.0:
			await shot("flying")
	for i in 90:
		await get_tree().physics_frame
	await shot("after")
	print("%s  breaks windows (%d broken, %d shards)" % ["PASS" if main.glass.broken.size() >= 2 else "FAIL", main.glass.broken.size(), main.glass.flying.size()])
	get_tree().quit(0 if main.glass.broken.size() >= 2 else 1)
