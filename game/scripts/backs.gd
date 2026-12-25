extends Node

var main: Node3D


func _ready() -> void:
	main.player.driven = true
	run.call_deferred()


func run() -> void:
	var player: Player = main.player
	var random := RandomNumberGenerator.new()
	random.seed = 12
	for i in 10:
		await get_tree().physics_frame
	var tried := 0
	var through := 0
	var round_post := 0
	for room: Dictionary in main.hunt.world.rooms:
		if room.outdoor:
			continue
		var r: Array = room.rect
		for i in 16:
			var wall := i % 4
			var x: float = random.randf_range(r[0] + 8, r[2] - 8) if wall < 2 else (r[0] + 5.0 if wall == 2 else r[2] - 5.0)
			var z: float = random.randf_range(r[1] + 8, r[3] - 8) if wall > 1 else (r[1] + 5.0 if wall == 0 else r[3] - 5.0)
			player.velocity = Vector3.ZERO
			player.state = "ground"
			player.place(Vector3(x / 10.0, 0.15, z / 10.0), 0.0)
			await get_tree().physics_frame
			if player.jammed():
				continue
			for turn in 8:
				player.yaw = turn * TAU / 8.0
				for k in 3:
					await get_tree().process_frame
					await get_tree().physics_frame
				tried += 1
				var middle: Vector3 = player.pivot.global_position
				var shoulder: Vector3 = player.arm.global_position
				var eye: Vector3 = player.camera.global_position
				var side: Dictionary = player.cast(middle, shoulder)
				var behind: Dictionary = player.cast(shoulder, eye)
				var straight: Dictionary = player.cast(middle, eye)
				if not straight.is_empty() and side.is_empty() and behind.is_empty():
					round_post += 1
				if not side.is_empty() or not behind.is_empty():
					through += 1
					var hit: Dictionary = side if not side.is_empty() else behind
					if through <= 12:
						print("  %s %s turn %d, %s blocked by %s at %.2f, camera %.2f away" % [room.name, player.global_position.snappedf(0.01), turn, "side" if not side.is_empty() else "back", hit.collider.get_parent().name, middle.distance_to(hit.position), middle.distance_to(eye)])
	print("%s  the camera stays on the player's side of the walls (%d of %d views behind something, %d looking round a corner)" % ["PASS" if through * 200 <= tried else "FAIL", through, tried, round_post])
	get_tree().quit(0 if through * 200 <= tried else 1)
