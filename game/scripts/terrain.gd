extends "res://scripts/walk.gd"

var bad := 0
var total := 0


func run() -> void:
	await frames(5)
	space = main.player.get_world_3d().direct_space_state
	var random := RandomNumberGenerator.new()
	random.seed = 31
	var track := []
	for i in 24:
		var x := -16.0 + i * 1.6
		for way: float in [0.0, PI]:
			track.append([Vector3(x, 0, 17.0 + (1.9 if way == 0.0 else -1.9)), way + random.randf_range(-0.6, 0.6)])
	await batch("train tracks", track, 1.8)
	var site: Array = main.look.site
	var grass := []
	while grass.size() < 90:
		var p := Vector3(random.randf_range(site[0] + 3, site[2] - 3), 0, random.randf_range(-site[3] + 3, -site[1] - 9))
		if main.place_at(p).begins_with("meadow"):
			grass.append([p, random.randf_range(0, TAU)])
	await batch("grass", grass, 1.5)
	var hills := []
	while hills.size() < 90:
		var side := random.randi_range(0, 3)
		var p := Vector3(random.randf_range(site[0] - 16, site[2] + 16), 0, random.randf_range(-site[3] - 16, -site[1] + 16))
		if side < 2:
			p.x = site[0] - random.randf_range(4, 16) if side == 0 else site[2] + random.randf_range(4, 16)
		else:
			p.z = -site[3] - random.randf_range(4, 16) if side == 2 else -site[1] + random.randf_range(4, 16)
		hills.append([p, random.randf_range(0, TAU)])
	await batch("forest hills", hills, 1.5)
	var banks := []
	for i in 40:
		var x := -30.0 + i * 3.2
		var away := maxf(0.0, maxf(-44.0 - x, x - 114.0))
		var z := 27.2 - 1.2 * sin(x * 0.12) - 0.6 * sin(x * 0.05 + 2.0) + 0.006 * away * away
		banks.append([Vector3(x, 0, z), 0.0 if i % 2 else PI])
	await batch("creek banks", banks, 1.5)
	print("TERRAIN %s, %d of %d walks held up or pushed aside" % ["FAILED" if bad * 25 > total else "PASSED", bad, total])
	get_tree().quit(1 if bad * 25 > total else 0)


func blocked(start: Vector3, way: Vector3, far: float) -> bool:
	for i in range(1, int(far / 0.2) + 3):
		var p := start + way * i * 0.2
		var ground := down(p.x, p.z, p.y + 0.6, p.y - 2.5)
		if ground.is_empty():
			return true
		p.y = ground.position.y
		var query := PhysicsShapeQueryParameters3D.new()
		var tall := CapsuleShape3D.new()
		tall.radius = 0.3
		tall.height = 1.25
		query.shape = tall
		query.transform = Transform3D(Basis(), p + Vector3(0, 0.47 + tall.height / 2.0, 0))
		query.exclude = [main.player.get_rid()]
		if not space.intersect_shape(query, 1).is_empty():
			return true
		start.y = p.y
	return false


func batch(title: String, list: Array, seconds: float) -> void:
	var player: Player = main.player
	var slow := 0
	var aside := 0
	var count := 0
	for one: Array in list:
		var ground := down(one[0].x, one[0].z, 3.0, -3.0)
		if ground.is_empty() or ground.normal.y < 0.6 or ground.position.y > 1.6:
			continue
		player.state = "ground"
		player.velocity = Vector3.ZERO
		player.place(ground.position + Vector3(0, 0.1, 0), one[1])
		player.wish = Vector2.ZERO
		await frames(12)
		var start := player.global_position
		var way := -Basis(Vector3.UP, one[1]).z
		var clear := player.cast(start + Vector3(0, 0.75, 0), start + Vector3(0, 0.75, 0) + way * (seconds * Player.WALK + 0.6)).is_empty()
		if not clear and title != "creek banks" or player.jammed() or blocked(start, way, seconds * Player.WALK):
			continue
		count += 1
		player.wish = Vector2(0, -1)
		player.want_run = count % 3 == 0
		var pace: float = Player.RUN if player.want_run else Player.WALK
		var touched := ""
		for i in int(seconds * 60.0 * Player.WALK / pace):
			await get_tree().physics_frame
			for n in player.get_slide_collision_count():
				var hit := player.get_slide_collision(n)
				if hit.get_normal().y < 0.6 and not touched:
					var spot := hit.get_position()
					var top := down(spot.x + way.x * 0.06, spot.z + way.z * 0.06, spot.y + 1.6, spot.y - 1.0)
					touched = "%s at %s, %.2f m above the feet, top %.2f" % [hit.get_collider().get_parent().name, spot.snappedf(0.01), spot.y - player.global_position.y, 9.0 if top.is_empty() else top.position.y - player.global_position.y]
		player.wish = Vector2.ZERO
		var moved := player.global_position - start
		var ahead := moved.dot(way)
		var side := absf(moved.dot(way.cross(Vector3.UP)))
		if side > 0.35:
			aside += 1
		elif ahead < seconds * Player.WALK * 0.62:
			slow += 1
		if (side > 0.35 or ahead < seconds * Player.WALK * 0.62) and slow + aside <= 9:
			print("  %s from %s: %.2f m ahead, %.2f m aside, now at height %.2f, touched %s" % [title, start.snappedf(0.1), ahead, side, player.global_position.y, touched])
	print("%s: %d walks, %d held up, %d pushed aside" % [title, count, slow, aside])
	bad += slow + aside
	total += count
