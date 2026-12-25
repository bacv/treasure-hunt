extends "res://scripts/walk.gd"

const SPOTS := 80


func run() -> void:
	await frames(5)
	space = main.player.get_world_3d().direct_space_state
	var player: Player = main.player
	player.set_physics_process(false)
	var random := RandomNumberGenerator.new()
	random.seed = 5
	var all: Array[float] = []
	var worst: Array = []
	var spots := []
	for item: Dictionary in player.items:
		var middle: Vector3 = (item.low + item.high) / 2.0
		var side := Vector3.FORWARD.rotated(Vector3.UP, random.randf() * TAU)
		spots.append([middle + side * 1.3, atan2(side.x, side.z), item.id])
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://world/factory.json"))
	for nook: Dictionary in data.nooks:
		for turn in 4:
			spots.append([Vector3(nook.pos[0], nook.pos[1] + 0.1, nook.pos[2]), turn * TAU / 4.0, nook.name])
	for i in spots.size():
		if i % maxi(1, spots.size() / SPOTS) != 0:
			continue
		var spot: Array = spots[i]
		player.state = "ground"
		player.velocity = Vector3.ZERO
		player.place(Vector3(spot[0].x, maxf(0.1, spot[0].y if i >= player.items.size() else 0.1), spot[0].z), spot[1])
		player.wish = Vector2(0, -1)
		var took: Array[float] = []
		for k in 270:
			await get_tree().physics_frame
			var begun := Time.get_ticks_usec()
			player._physics_process(1.0 / 60.0)
			took.append((Time.get_ticks_usec() - begun) / 1000.0)
		player.wish = Vector2.ZERO
		var pushing := took.slice(30)
		pushing.sort()
		all.append_array(pushing)
		worst.append([pushing[pushing.size() / 2], pushing[-1], spot[2], player.global_position.snappedf(0.1)])
	all.sort()
	worst.sort()
	worst.reverse()
	print("TICKS median %.2f ms, 95 %% %.2f ms, 99 %% %.2f ms, worst %.2f ms" % [all[all.size() / 2], all[int(all.size() * 0.95)], all[int(all.size() * 0.99)], all[-1]])
	for one: Array in worst.slice(0, 8):
		print("  median %.2f ms, worst %.2f ms at %s %s" % one)
	get_tree().quit(1 if all[int(all.size() * 0.95)] > 4.0 else 0)
