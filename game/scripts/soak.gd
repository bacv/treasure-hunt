extends Node

var main: Node3D


func _ready() -> void:
	main.player.driven = true
	run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func run() -> void:
	var player: Player = main.player
	var random := RandomNumberGenerator.new()
	random.seed = main.argument("seed", "1").to_int()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://world/factory.json"))
	var probe := SphereShape3D.new()
	probe.radius = 0.06
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = probe
	query.exclude = [player.get_rid()]
	var total := {"fell": 0, "stuck": 0, "camera": 0, "seconds": 0}
	for nook: Dictionary in data.nooks:
		var start := Vector3(nook.pos[0], nook.pos[1] + 0.15, nook.pos[2])
		var before := player.rescued
		var anchor := start
		var idle := 0
		var inside := 0
		player.state = "ground"
		player.velocity = Vector3.ZERO
		player.trail.clear()
		player.place(start, random.randf_range(-PI, PI))
		await frames(20)
		for i in 20:
			player.yaw += random.randf_range(-1.4, 1.4)
			player.pitch = random.randf_range(-1.2, 0.9)
			player.wish = Vector2(random.randf_range(-0.5, 0.5), -1.0)
			player.want_run = random.randf() < 0.5
			player.want_jump = random.randf() < 0.45
			for k in 60:
				await get_tree().physics_frame
				if k == 5:
					player.want_jump = false
				if k % 15 == 14:
					query.transform = Transform3D(Basis(), player.camera.global_position)
					var hits := player.get_world_3d().direct_space_state.intersect_shape(query, 1)
					if hits:
						inside += 1
						if inside == 1:
							print("CAMERA  near %s: eye %s in %s, player %s" % [nook.name, player.camera.global_position, hits[0].collider.get_parent().name, player.global_position])
			total.seconds += 1
			var at := player.global_position
			if at.y < -7.5 or not at.is_finite():
				total.fell += 1
				print("FELL  from %s near %s" % [anchor, nook.name])
				break
			idle = idle + 1 if at.distance_to(anchor) < 0.6 else 0
			if idle == 0:
				anchor = at
			if idle > 12:
				total.stuck += 1
				print("STUCK  from %s at %s, %d ways out, %s" % [nook.name, at, player.exits(), player.state])
				break
		if player.rescued > before:
			print("RESCUED  %d times from %s, now %s" % [player.rescued - before, nook.name, player.global_position])
		total.camera += inside
	print("SOAK %s rescued %d" % [total, player.rescued])
	get_tree().quit()
