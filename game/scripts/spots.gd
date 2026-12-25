extends Node

const HALF := {"note": Vector2(0.27, 0.21), "tag": Vector2(0.72, 0.30), "graffiti": Vector2(1.12, 0.52)}

var main: Node3D
var placed: Array[Vector3] = []


func _ready() -> void:
	main.player.driven = true
	run.call_deferred()


func wall(p: Vector3, out: Vector3, side: Vector3, half: Vector2) -> float:
	var depth := INF
	var part: Object = null
	for x: float in [-1.0, -0.66, -0.33, 0.0, 0.33, 0.66, 1.0]:
		for y: float in [-1.0, -0.33, 0.33, 1.0]:
			var q := p + side * half.x * x + Vector3(0, half.y * y, 0)
			var hit: Dictionary = main.player.cast(q + out * (2.1 if half.x > 0.5 else 1.1), q - out * 0.3)
			if hit.is_empty() or hit.collider.collision_layer & Glass.LAYER or hit.normal.dot(out) < 0.98:
				return INF
			if part == null:
				part = hit.collider
			elif part != hit.collider:
				return INF
			if not main.player.cast(hit.position + out * 0.02, q + out * (2.1 if half.x > 0.5 else 1.1)).is_empty():
				return INF
			for thing: Dictionary in main.hunt.things:
				if thing.type == "item" and AABB(thing.low, thing.high - thing.low).grow(0.1).has_point(hit.position):
					return INF
			var d: float = (hit.position - p).dot(out)
			if depth == INF:
				depth = d
			elif absf(d - depth) > 0.02:
				return INF
	return depth


func standing(p: Vector3, out: Vector3) -> bool:
	var player: Player = main.player
	for reach: float in [0.6, 0.9, 1.2]:
		var from := p + out * reach
		var hit := player.cast(from, from - Vector3(0, 3.0, 0))
		if hit.is_empty() or hit.position.y > p.y - 0.9:
			continue
		var shape := PhysicsShapeQueryParameters3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.28
		capsule.height = 1.4
		shape.shape = capsule
		shape.transform = Transform3D(Basis(), hit.position + Vector3(0, 1.05, 0))
		shape.exclude = [player.get_rid()]
		if player.get_world_3d().direct_space_state.intersect_shape(shape, 1).is_empty():
			return true
	return false


func hidden(p: Vector3, out: Vector3) -> bool:
	var side := Vector3(out.z, 0, -out.x)
	var open := 0
	for along: float in [-0.7, 0.0, 0.7]:
		for reach: float in [0.7, 1.1]:
			var foot := p + out * reach + side * along
			var floor_hit: Dictionary = main.player.cast(foot, foot - Vector3(0, 3.0, 0))
			if floor_hit.is_empty():
				continue
			var eye: Vector3 = floor_hit.position + Vector3(0, 1.2, 0)
			if main.player.cast(eye, p + out * 0.03).is_empty():
				open += 1
	return open < 3


func find(spot: Dictionary, half: Vector2) -> Array:
	var room: Dictionary = main.hunt.world.rooms[spot.room]
	var home: Vector3 = main.hunt.WorldGen.metres(spot.pos) + Vector3(0, 0.3 if spot.kind == "graffiti" else 0.0, 0)
	var best := []
	var least := INF
	for turn in 4:
		var angle := turn * PI / 2.0
		var out := Vector3(sin(angle), 0, cos(angle)).round()
		var side := Vector3(out.z, 0, -out.x)
		var start := home
		var away := 0.0
		if turn != spot.yaw:
			away = 6.0
			var middle := Vector3(room.rect[0] + room.rect[2], 0, room.rect[1] + room.rect[3]) / 20.0
			var size := Vector3(room.rect[2] - room.rect[0], 0, room.rect[3] - room.rect[1]) / 20.0
			start = middle - out * size.dot(out.abs()) + Vector3(0, home.y, 0)
		for i in range(-90, 91):
			var along := i * 0.1
			for rise: float in [0.0, 0.2, -0.2, 0.4, -0.35]:
				var cost := absf(along) + absf(rise) * 2.0 + away
				if cost >= least:
					continue
				var p := start + side * along + Vector3(0, rise, 0)
				var edge := p + out * 0.5
				if edge.x * 10.0 < room.rect[0] + 3 or edge.x * 10.0 > room.rect[2] - 3 or edge.z * 10.0 < room.rect[1] + 3 or edge.z * 10.0 > room.rect[3] - 3:
					continue
				if placed.any(func(o: Vector3) -> bool: return o.distance_to(p) < 2.4):
					continue
				var depth := wall(p, out, side, half)
				if depth == INF or not standing(p, out) or hidden(p + out * (depth + 0.012), out):
					continue
				least = cost
				best = [p + out * (depth + 0.012), turn, along, rise]
	return best


func run() -> void:
	for i in 5:
		await get_tree().physics_frame
	var out := {}
	var lost := 0
	for spot: Dictionary in main.hunt.world.spots:
		if main.hunt.world.rooms[spot.room].outdoor:
			continue
		var small := 0
		var found := find(spot, HALF[spot.kind])
		if found.is_empty():
			small = 1
			found = find(spot, HALF.note)
		if found.is_empty():
			lost += 1
			print("LOST  %s %s" % [spot.id, spot.kind])
			continue
		var p: Vector3 = found[0]
		placed.append(p)
		out[spot.id] = [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001), found[1], small]
		print("%s %s moved %.1f m, up %.1f, wall %d (was %d)" % [spot.id, spot.kind, found[2], found[3], found[1], spot.yaw])
	var file := FileAccess.open("res://world/spots.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(out, "", true) + "\n")
	file.close()
	print("SPOTS %d placed, %d lost" % [out.size(), lost])
	get_tree().quit(1 if lost else 0)
