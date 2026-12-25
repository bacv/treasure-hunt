extends Node

const MINUTES := 0.7

var main: Node3D


func _ready() -> void:
	main.player.driven = true
	run.call_deferred()


func run() -> void:
	var player: Player = main.player
	var random := RandomNumberGenerator.new()
	random.seed = main.argument("seed", "5").to_int()
	var fell := 0
	var stuck := 0
	var seconds := 0.0
	var areas: Array = main.hunt.world.rooms + main.halls().slice(13)
	for ladder: Dictionary in Player.Ladders.all():
		areas.append({"name": "top of the ladder at %s, %s" % [ladder.x, ladder.z], "top": Vector3(ladder.ex, ladder.top + 0.1, ladder.ez)})
	for room: Dictionary in areas:
		var start := Vector3.INF
		for tries in 0 if room.has("top") else 200:
			var p := Vector3(random.randf_range(room.rect[0] + 10, room.rect[2] - 10) / 10.0, 1.2, random.randf_range(room.rect[1] + 10, room.rect[3] - 10) / 10.0)
			var hit := player.cast(p, p - Vector3(0, 2, 0))
			if not hit.is_empty() and hit.position.y < 0.1:
				start = hit.position + Vector3(0, 0.1, 0)
				break
		if room.has("top"):
			start = room.top
		player.place(start, 0.0)
		player.velocity = Vector3.ZERO
		var anchor := start
		var idle := 0.0
		var highest := 0.0
		var far := 0.0
		for i in int(MINUTES * 60.0):
			player.yaw += random.randf_range(-1.4, 1.4)
			player.wish = Vector2(random.randf_range(-0.5, 0.5), -1.0)
			player.want_run = random.randf() < 0.5
			player.want_jump = random.randf() < 0.45
			for k in 60:
				await get_tree().physics_frame
				if k == 5:
					player.want_jump = false
			seconds += 1.0
			var at := player.global_position
			highest = maxf(highest, at.y)
			far = maxf(far, at.distance_to(start))
			if at.y < -8.5 or not at.is_finite() or absf(at.x) > 400.0 or absf(at.z) > 400.0:
				fell += 1
				print("FELL  from %s at %s" % [anchor, at])
				player.place(start, 0.0)
				player.velocity = Vector3.ZERO
				anchor = start
				continue
			idle = idle + 1.0 if at.distance_to(anchor) < 0.6 else 0.0
			if idle == 0.0:
				anchor = at
			if idle > 25.0:
				stuck += 1
				print("STUCK  in %s at %s, %d ways out, %s" % [room.name, at, player.exits(), player.state])
				player.place(start, 0.0)
				idle = 0.0
		print("%s: went %.0f m away, up to %.1f m high" % [room.name, far, highest])
	print("ROAM %d s, fell %d, stuck %d, rescued %d" % [seconds, fell, stuck, player.rescued])
	get_tree().quit(1 if fell or stuck else 0)
