extends SceneTree

const SLOPE := 2.0
const SECONDS := 0.9

var player: Player
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])
	failures += int(not ok)


func box(size: Vector3, at: Vector3, tilt := 0.0) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	var body := StaticBody3D.new()
	body.add_child(collider)
	body.rotation.x = tilt
	body.position = at
	root.add_child(body)


func forward(from: Vector3, seconds: float) -> Vector3:
	player.wish = Vector2.ZERO
	player.velocity = Vector3.ZERO
	player.place(from, 0.0)
	for i in 30:
		await physics_frame
	var start := player.global_position
	player.wish = Vector2(0, -1)
	for i in int(seconds * 60.0):
		await physics_frame
	return player.global_position - start


func run() -> void:
	var tilt := deg_to_rad(SLOPE)
	box(Vector3(20, 1, 20), Vector3(0, -0.5 / cos(tilt), 0), tilt)
	box(Vector3(20, 1, 20), Vector3(40, -0.5, 0))
	box(Vector3(2, 3, 0.2), Vector3(38.5, 1.5, -1))
	box(Vector3(2, 3, 0.2), Vector3(41.5, 1.5, -1))
	box(Vector3(20, 1, 20), Vector3(80, -0.5, 0))
	box(Vector3(4, 0.2, 1), Vector3(80, 1.88, -1))
	player = Player.new()
	player.driven = true
	root.add_child(player)
	var hill := await forward(Vector3(0, 0.1, 0), SECONDS)
	check(absf(hill.x) < 0.3 and hill.z < -1.5 and hill.y > 0.03, "walks straight up a %d degree slope, moved %s" % [SLOPE, hill])
	for side: float in [-1.0, 1.0]:
		var door := await forward(Vector3(40.0 + side * 0.5, 0.1, 0), 2.0)
		check(door.z < -1.5, "slips past the %s edge of a door frame, moved %s" % ["left" if side < 0.0 else "right", door])
	var low := await forward(Vector3(80, 0.1, 0), SECONDS)
	check(absf(low.x) < 0.3 and low.z < -1.5, "walks straight under a low lintel, moved %s" % low)
	print("SLIDE %s" % ("FAILED %d" % failures if failures else "OK"))
	quit(1 if failures else 0)
