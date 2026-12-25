extends "res://scripts/walk.gd"


func run() -> void:
	await frames(5)
	space = main.player.get_world_3d().direct_space_state
	var player: Player = main.player
	var missed := 0
	for item: Dictionary in player.items:
		var middle: Vector3 = (item.low + item.high) / 2.0
		var tried := 0
		var won := {}
		var found := false
		for far: float in [1.0, 1.4, 0.7, 1.8]:
			for turn in 12:
				if found or tried >= 14:
					break
				var side := Vector3.FORWARD.rotated(Vector3.UP, turn * TAU / 12.0 + far)
				var gap: float = far + (item.high - item.low).length() * 0.25
				var ground := down(middle.x + side.x * gap, middle.z + side.z * gap, middle.y + 1.4, middle.y - 3.0)
				if ground.is_empty() or ground.normal.y < 0.7:
					continue
				player.state = "ground"
				player.velocity = Vector3.ZERO
				player.wish = Vector2.ZERO
				player.pitch = -0.3
				player.place(ground.position + Vector3(0, 0.05, 0), atan2(side.x, side.z))
				await frames(4)
				if player.jammed() or player.global_position.distance_to(ground.position) > 0.4:
					continue
				tried += 1
				for aim in 26:
					var to := middle - player.camera.global_position
					player.yaw = lerp_angle(player.yaw, atan2(-to.x, -to.z), 0.6)
					player.pitch = clampf(lerpf(player.pitch, atan2(to.y, Vector2(to.x, to.z).length()), 0.6), -1.2, 0.9)
					await get_tree().physics_frame
					await get_tree().process_frame
				var got: String = player.target.get("id", "nothing")
				if got == item.id:
					found = true
				else:
					won[got] = true
		if not found:
			missed += 1
			print("NEVER  %s %s at %s, %d spots tried, prompt goes to %s" % [item.id, item.name, middle.snappedf(0.01), tried, won.keys()])
	print("PROMPTS %s, %d of %d things can not be inspected" % ["FAILED" if missed else "PASSED", missed, player.items.size()])
	get_tree().quit(1 if missed else 0)
