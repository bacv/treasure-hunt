extends "res://scripts/walk.gd"


func run() -> void:
	await frames(5)
	space = main.player.get_world_3d().direct_space_state
	var player: Player = main.player
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://world/factory.json"))
	var spots := [["cupola edge", Vector3(-10.5, 12.1, -25.1)], ["cupola edge low", Vector3(-10.5, 11.35, -25.1)]]
	for nook: Dictionary in data.nooks:
		spots.append([nook.name, Vector3(nook.pos[0], nook.pos[1] + 0.05, nook.pos[2])])
	for spot: Array in spots:
		player.state = "ground"
		player.velocity = Vector3.ZERO
		player.wish = Vector2.ZERO
		player.place(spot[1], 0.0)
		await frames(15)
		var home := player.global_position
		var closest := 9.0
		var inside := 0
		for turn in 16:
			player.yaw = turn * TAU / 16.0
			for i in 6:
				await get_tree().process_frame
				await get_tree().physics_frame
			var eye := player.camera.global_position
			closest = minf(closest, eye.distance_to(player.pivot.global_position))
			var ball := SphereShape3D.new()
			ball.radius = 0.09
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = ball
			query.transform = Transform3D(Basis(), eye)
			query.exclude = [player.get_rid()]
			if not space.intersect_shape(query, 1).is_empty():
				inside += 1
		var free := 0
		for turn in 16:
			player.velocity = Vector3.ZERO
			player.state = "ground"
			player.place(home + Vector3(0, 0.02, 0), turn * TAU / 16.0)
			player.wish = Vector2(0, -1)
			await frames(40)
			player.wish = Vector2.ZERO
			if player.global_position.distance_to(home) > 0.6:
				free += 1
		if inside or free < 6 or closest < 0.35:
			print("TIGHT %s at %s: %d of 16 ways out, camera touches something in %d of 16, closest %.2f m to the head" % [spot[0], home.snappedf(0.01), free, inside, closest])
	print("TIGHT done, %d spots" % spots.size())
	get_tree().quit()
