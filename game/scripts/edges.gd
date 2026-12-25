extends "res://scripts/walk.gd"

const OFFSETS := [0.0, 0.15, 0.3, 0.45, 0.6]
const LIMIT := 0.08


func run() -> void:
	await frames(5)
	var tried := 0
	var stops := 0
	for door: Dictionary in doors():
		var here := 0
		for part: float in OFFSETS:
			for side: float in [-1.0, 1.0]:
				if part == 0.0 and side > 0.0:
					continue
				for angle: float in [0.0, 0.35]:
					var u: float = side * (door.w / 2.0 - 0.28 + part - 0.3)
					tried += 1
					if not await passes(door, u, side * angle):
						here += 1
		if here:
			stops += here
			print("STOPS %d  %s at (%.1f, %.1f), %.1f m wide" % [here, door.name, door.x, door.z, door.w])
	print("EDGES %d walks through doors, %d stopped (%d %%)" % [tried, stops, stops * 100.0 / maxi(1, tried)])
	get_tree().quit(1 if stops > tried * LIMIT else 0)


func doors() -> Array:
	var out := []
	for door: Dictionary in main.hunt.world.doors:
		if door.get("kind", "door") != "door":
			continue
		var along: bool = door.axis == "x"
		out.append({"name": "door %d-%d" % [door.a, door.b], "x": door.pos[0] / 10.0, "z": door.pos[2] / 10.0, "nx": 0.0 if along else 1.0, "nz": 1.0 if along else 0.0, "w": door.width / 10.0})
	return out


func passes(door: Dictionary, u: float, angle: float) -> bool:
	var player: Player = main.player
	var out := Vector3(door.nx, 0, door.nz)
	var side := Vector3(-door.nz, 0, door.nx)
	var middle := Vector3(door.x, 0.15, door.z)
	player.state = "ground"
	player.velocity = Vector3.ZERO
	player.place(middle - out * 1.1 + side * u, 0.0)
	await frames(6)
	if player.jammed():
		return true
	var way := out.rotated(Vector3.UP, angle)
	player.yaw = atan2(-way.x, -way.z)
	player.wish = Vector2(0, -1)
	for i in 110:
		await get_tree().physics_frame
		if (player.global_position - middle).dot(out) > 0.5:
			player.wish = Vector2.ZERO
			return true
	player.wish = Vector2.ZERO
	return false
