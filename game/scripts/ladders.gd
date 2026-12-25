extends RefCounted

static var known: Array = []


static func all() -> Array:
	if known.is_empty() and FileAccess.file_exists("res://world/factory.json"):
		known = JSON.parse_string(FileAccess.get_file_as_string("res://world/factory.json")).ladders
	return known


static func foot(ladder: Dictionary) -> Vector3:
	return Vector3(ladder.x + ladder.nx * 0.35, ladder.base, ladder.z + ladder.nz * 0.35)


static func head(ladder: Dictionary) -> Vector3:
	return Vector3(ladder.ex, ladder.top, ladder.ez)


static func grab(player: CharacterBody3D, direction: Vector3) -> Dictionary:
	if direction.length() < 0.5:
		return {}
	var here := player.global_position
	var way := Vector2(direction.x, direction.z).normalized()
	for ladder: Dictionary in all():
		var out := Vector2(ladder.nx, ladder.nz)
		if way.dot(out) < -0.3 and Vector2(here.x - ladder.x, here.z - ladder.z).length() < 0.6 and here.y > ladder.base - 0.4 and here.y < ladder.top - 0.6:
			return ladder
		if way.dot(out) > 0.5 and absf(here.y - ladder.top) < 0.5 and Vector2(here.x - ladder.ex, here.z - ladder.ez).length() < 0.8:
			if not player.grounded:
				continue
			player.global_position = Vector3(ladder.x, ladder.top - 0.55, ladder.z)
			player.descending = true
			return ladder
	return {}


static func climb(player: CharacterBody3D, ladder: Dictionary) -> void:
	player.body.rotation.y = lerp_angle(player.body.rotation.y, atan2(-ladder.nx, -ladder.nz), 0.2)
	player.global_position.x = lerpf(player.global_position.x, ladder.x, 0.2)
	player.global_position.z = lerpf(player.global_position.z, ladder.z, 0.2)
	var rise: float = 1.0 if player.want_climb and player.wish.y <= 0.0 else -player.wish.y
	if player.wish.length() < 0.1:
		player.descending = false
	if player.descending:
		rise = -absf(rise)
	player.velocity = Vector3(0, rise * 1.9, 0)
	player.move_and_slide()
	if player.want_jump and player.wish.y > 0.0:
		player.state = "ground"
		player.velocity = Vector3(ladder.nx * 2.5, 2.0, ladder.nz * 2.5)
	elif player.global_position.y > ladder.top - 0.5 and rise > 0.0:
		player.state = "mantle"
		player.from = player.global_position
		player.to = Vector3(ladder.ex, ladder.top, ladder.ez)
		player.progress = 0.0
	elif rise < 0.0 and player.global_position.y < ladder.base + 1.0 and (player.ground_below(0.4, -0.05) > -INF or player.global_position.y < ladder.base + 0.05):
		player.state = "ground"
		player.descending = false
