class_name Player
extends CharacterBody3D

const WALK := 2.6
const RUN := 4.8
const JUMP := 5.4
const GRAVITY := 14.0
const REACH := 1.7
const STEP := 0.34
const SHOULDER := 0.45
const LADDER_TOP := AABB(Vector3(-18.4, 3.2, 5.6), Vector3(1.2, 0.7, 1.0))
const BEHIND := 3.3
const LADDER := AABB(Vector3(-17.75, -0.2, 5.75), Vector3(0.95, 4.2, 0.75))

signal focused(item: Dictionary)

var body: Body
var pivot: Node3D
var arm: SpringArm3D
var camera: Camera3D
var lamp: SpotLight3D
var state := "ground"
var shown := "ground"
var yaw := 0.0
var pitch := -0.12
var from := Vector3.ZERO
var to := Vector3.ZERO
var progress := 0.0
var coyote := 0.0
var items: Array[Dictionary] = []
var target := {}
var inspecting := false
var held := false
var driven := false
var wish := Vector2.ZERO
var want_jump := false
var want_run := false
var want_climb := false
var turning := 1.0
var edge := Rect2(-1000, -1000, 2000, 2000)
var trail: Array[Vector3] = []
var wedged := 0.0
var descending := false
var tried := {}
var post := Vector3.ZERO
var rescued := 0


func _ready() -> void:
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.28
	capsule.height = 1.72
	shape.shape = capsule
	shape.position.y = 0.86
	add_child(shape)
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(50)
	body = Body.new()
	add_child(body)
	pivot = Node3D.new()
	pivot.top_level = true
	add_child(pivot)
	arm = SpringArm3D.new()
	arm.spring_length = BEHIND
	arm.margin = 0.15
	arm.position = Vector3(SHOULDER, 0, 0)
	var probe := SphereShape3D.new()
	probe.radius = 0.18
	arm.shape = probe
	arm.add_excluded_object(get_rid())
	pivot.add_child(arm)
	camera = Camera3D.new()
	camera.fov = 62
	camera.near = 0.08
	camera.far = 260
	arm.add_child(camera)
	lamp = SpotLight3D.new()
	lamp.position = Vector3(0.35, -0.25, -0.35)
	lamp.light_color = Color(1.0, 0.86, 0.62)
	lamp.light_energy = 4.5
	lamp.spot_range = 17.0
	lamp.spot_angle = 34.0
	lamp.spot_angle_attenuation = 3.0
	lamp.spot_attenuation = 1.1
	lamp.shadow_enabled = true
	lamp.shadow_bias = 0.05
	lamp.visible = false
	pivot.add_child(lamp)
	place(global_position, yaw)


func place(p: Vector3, angle: float) -> void:
	global_position = p
	yaw = angle
	body.rotation.y = angle + PI
	pivot.global_position = p + Vector3(0, 1.55, 0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * 0.0026 * turning
		pitch = clampf(pitch - event.relative.y * 0.0024 * turning, -1.2, 0.9)


func read_input() -> void:
	if driven:
		return
	wish = Vector2.ZERO
	want_jump = false
	want_run = false
	want_climb = false
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or inspecting or held:
		return
	wish = Input.get_vector("left", "right", "forward", "back")
	want_jump = Input.is_action_just_pressed("jump")
	want_run = Input.is_action_pressed("run")
	want_climb = Input.is_action_pressed("jump")


func _physics_process(delta: float) -> void:
	read_input()
	match state:
		"mantle":
			mantle(delta)
		"ladder":
			ladder()
		_:
			walk(delta)
	var speed := Vector2(velocity.x, velocity.z).length()
	shown = "climb" if state in ["mantle", "ladder"] else ("air" if not is_on_floor() and coyote > 0.12 else "ground")
	if inspecting:
		shown = "inspect"
	if state == "ladder":
		speed = absf(velocity.y) * 2.0
	body.animate(shown, speed, delta)
	look_for_items()
	keep_safe(delta)


func keep_safe(delta: float) -> void:
	if state != "ground":
		return
	var inside := Vector2(global_position.x, global_position.z).clamp(edge.position, edge.end)
	global_position.x = inside.x
	global_position.z = inside.y
	if global_position.y < -8.0:
		rescue()
	if is_on_floor() and (trail.is_empty() or trail[-1].distance_to(global_position) > 1.2) and exits() > 5:
		trail.append(global_position)
		if trail.size() > 12:
			trail.pop_front()
	if wish.length() < 0.3 or post.distance_to(global_position) > 0.3:
		post = global_position
		wedged = 0.0
		tried.clear()
	wedged += delta
	tried[posmod(roundi((yaw + atan2(-wish.x, -wish.y)) / (PI / 2.0)), 4)] = true
	if wedged > 3.0 and jammed() or wedged > 7.0 and tried.size() > 2:
		wedged = 0.0
		rescue()


func jammed() -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.278
	capsule.height = 1.66
	query.shape = capsule
	query.transform = Transform3D(Basis(), global_position + Vector3(0, 0.88, 0))
	query.exclude = [get_rid()]
	return exits() < 3 or not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func exits() -> int:
	var free := 0
	var raised := global_transform.translated(Vector3(0, STEP, 0))
	for i in 8:
		var way := Vector3.FORWARD.rotated(Vector3.UP, i * TAU / 8.0) * 0.45
		if not test_move(global_transform, way) or not test_move(raised, way):
			free += 1
	return free


func rescue() -> void:
	rescued += 1
	var here := global_position
	while not trail.is_empty():
		var spot: Vector3 = trail.pop_back()
		if spot.distance_to(here) > 1.0:
			velocity = Vector3.ZERO
			place(spot + Vector3(0, 0.05, 0), yaw)
			return
	velocity = Vector3.ZERO
	place(Vector3(7.5, 0.1, 0.4), yaw)


func _process(delta: float) -> void:
	var goal := global_position + Vector3(0, 1.55 if not inspecting else 1.15, 0)
	pivot.global_position = pivot.global_position.lerp(goal, 1.0 - exp(-delta * 16.0))
	pivot.rotation = Vector3(pitch, yaw, 0)
	var middle := pivot.global_position
	var right := pivot.global_basis.x
	var wall := cast(middle, middle + right * (SHOULDER + 0.25))
	var room := SHOULDER if wall.is_empty() else clampf(middle.distance_to(wall.position) - 0.25, 0.0, SHOULDER)
	arm.position.x = room if room < arm.position.x else lerpf(arm.position.x, room, 1.0 - exp(-delta * 6.0))
	var start := middle + right * arm.position.x
	var back := pivot.global_basis.z
	var block := cast(start, start + back * (BEHIND + 0.25))
	var free := BEHIND if block.is_empty() else clampf(start.distance_to(block.position) - 0.25, 0.05, BEHIND)
	arm.spring_length = free if free < arm.spring_length else lerpf(arm.spring_length, free, 1.0 - exp(-delta * 8.0))


func walk(delta: float) -> void:
	coyote = 0.0 if is_on_floor() else coyote + delta
	var direction := (Basis(Vector3.UP, yaw) * Vector3(wish.x, 0, wish.y)).limit_length(1.0)
	var speed := RUN if want_run else WALK
	var goal := direction * speed
	var grip := 11.0 if is_on_floor() else 3.0
	velocity.x = lerpf(velocity.x, goal.x, 1.0 - exp(-delta * grip))
	velocity.z = lerpf(velocity.z, goal.z, 1.0 - exp(-delta * grip))
	velocity.y -= GRAVITY * delta
	if direction.length() > 0.1:
		body.rotation.y = lerp_angle(body.rotation.y, atan2(direction.x, direction.z), 1.0 - exp(-delta * 12.0))
	if want_jump:
		if try_mantle():
			return
		if coyote < 0.12:
			velocity.y = JUMP
			coyote = 1.0
	elif not is_on_floor() and velocity.y < 1.0 and direction.length() > 0.5 and try_mantle():
		return
	if LADDER.has_point(global_position + Vector3(0, 0.2, 0)) and direction.length() > 0.5 and direction.x < -0.3 and global_position.y < 3.2:
		state = "ladder"
		velocity = Vector3.ZERO
		return
	if LADDER_TOP.has_point(global_position) and is_on_floor() and direction.x > 0.6:
		state = "ladder"
		descending = true
		velocity = Vector3.ZERO
		return
	if is_on_floor():
		step_up(delta)
		slip_past(direction, delta)
	move_and_slide()


func slip_past(direction: Vector3, delta: float) -> void:
	if direction.length() < 0.5:
		return
	var ahead := direction.normalized()
	if not test_move(global_transform, ahead * 0.1) or not test_move(global_transform.translated(Vector3(0, 0.1, 0)), ahead * 0.1):
		return
	var side := ahead.cross(Vector3.UP)
	var here := global_transform.translated(-ahead * 0.06 + Vector3(0, 0.03, 0))
	for off: float in [0.1, 0.2, 0.3, 0.4]:
		for way: Vector3 in [side * off, -side * off]:
			if not test_move(here, way) and not test_move(here.translated(way), ahead * 0.46):
				var push := way.normalized() * WALK * 0.6
				velocity.x = push.x + ahead.x * 0.2
				velocity.z = push.z + ahead.z * 0.2
				return


func step_up(delta: float) -> void:
	var motion := Vector3(velocity.x, 0, velocity.z) * delta
	if motion.length() < 0.005 or not test_move(global_transform, motion):
		return
	var ahead := motion.normalized() * maxf(motion.length(), 0.12)
	var raised := global_transform.translated(Vector3(0, STEP, 0))
	if test_move(global_transform, Vector3(0, STEP, 0)) or test_move(raised, ahead):
		return
	var landing := KinematicCollision3D.new()
	if test_move(raised.translated(ahead), Vector3(0, -STEP - 0.05, 0), landing) and landing.get_normal().y > 0.7:
		global_position.y += STEP + landing.get_travel().y + 0.01


func cast(a: Vector3, b: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(a, b)
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)


func try_mantle() -> bool:
	var ahead := body.global_basis.z
	for reach: float in [0.55, 0.8]:
		var top := global_position + Vector3(0, 2.45, 0) + ahead * reach
		var hit := cast(top, top - Vector3(0, 2.05, 0))
		if hit.is_empty() or hit.normal.y < 0.75:
			continue
		var spot: Vector3 = hit.position + Vector3(0, 0.03, 0)
		if not cast(global_position + Vector3(0, 1.0, 0), Vector3(global_position.x, spot.y + 0.4, global_position.z)).is_empty():
			continue
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.30
		capsule.height = 1.72
		var room := PhysicsShapeQueryParameters3D.new()
		room.shape = capsule
		room.transform = Transform3D(Basis(), spot + Vector3(0, 0.89, 0))
		room.exclude = [get_rid()]
		if not get_world_3d().direct_space_state.intersect_shape(room, 1).is_empty():
			continue
		state = "mantle"
		from = global_position
		to = spot
		progress = 0.0
		velocity = Vector3.ZERO
		return true
	return false


func mantle(delta: float) -> void:
	progress = minf(progress + delta / (0.35 + 0.25 * (to.y - from.y)), 1.0)
	var rise := smoothstep(0.0, 0.7, progress)
	var push := smoothstep(0.55, 1.0, progress)
	global_position = Vector3(lerpf(from.x, to.x, push), lerpf(from.y, to.y, rise), lerpf(from.z, to.z, push))
	if progress >= 1.0:
		state = "ground"


func ladder() -> void:
	body.rotation.y = lerp_angle(body.rotation.y, -PI / 2.0, 0.2)
	global_position.x = lerpf(global_position.x, -17.02, 0.2)
	global_position.z = lerpf(global_position.z, 6.1, 0.2)
	var climb := 1.0 if want_climb and wish.y <= 0.0 else -wish.y
	if wish.length() < 0.1:
		descending = false
	if descending:
		climb = -absf(climb)
	velocity = Vector3(0, climb * 1.9, 0)
	move_and_slide()
	if want_jump and wish.y > 0.0:
		state = "ground"
		velocity = Vector3(2.5, 2.0, 0)
	elif global_position.y > 3.0 and climb > 0.0:
		state = "mantle"
		from = global_position
		to = Vector3(-17.85, 3.5, 6.1)
		progress = 0.0
	elif is_on_floor() and climb < 0.0 and global_position.y < 1.0:
		state = "ground"
		descending = false


func look_for_items() -> void:
	if inspecting:
		return
	var best := {}
	var score := 0.45
	var eye := global_position + Vector3(0, 1.2, 0)
	var ahead := -Basis(Vector3.UP, yaw).z
	for item in items:
		var near: Vector3 = eye.clamp(item.low, item.high)
		var d := near - eye
		var hint: bool = item.type == "hint"
		var reach := REACH + (0.4 if hint else 0.0)
		if d.length() > reach:
			continue
		var flat := Vector3(d.x, 0, d.z)
		var facing := 0.7 if flat.length() < 0.15 else ahead.dot(flat.normalized())
		var s := facing + 0.6 * (1.0 - d.length() / reach) + (0.25 if hint else 0.0)
		if s > score and seen(eye, item):
			score = s
			best = item
	if best != target:
		target = best
		focused.emit(target)


func seen(eye: Vector3, item: Dictionary) -> bool:
	var middle: Vector3 = (item.low + item.high) / 2.0
	if item.has("out") and (eye - middle).dot(item.out) < 0.05:
		return false
	var hit := cast(eye, middle)
	if hit.is_empty():
		return true
	return AABB(item.low, item.high - item.low).grow(0.25 if item.type == "hint" else 0.07).has_point(hit.position)
