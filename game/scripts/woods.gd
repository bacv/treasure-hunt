class_name Woods
extends Node3D

const DEPTH := 78.0
const SEAM := 8.0
const CELL := 3.0
const BLOCK := 28.0
const NEAR := 52.0
const KINDS := 4

var main_look: Look
var site: Array
var random := RandomNumberGenerator.new()
var bark: ShaderMaterial
var leaf: ShaderMaterial
var bush_leaf: ShaderMaterial
var strands: ShaderMaterial
var ivy: ShaderMaterial
var fern: ShaderMaterial
var floor_material: ShaderMaterial
var trunks: Array[Vector3] = []
var solid: StaticBody3D


func _init(own_site: Array) -> void:
	site = own_site


func _ready() -> void:
	random.seed = 1901
	bark = paint("bark", 0.0)
	leaf = paint("spray", 1.0)
	bush_leaf = paint("spray", 0.5)
	strands = paint("strands", 1.5)
	ivy = paint("ivy", 0.1)
	fern = paint("fern", 0.8)
	floor_material = paint("ground", 0.0)
	solid = StaticBody3D.new()
	add_child(solid)
	land()
	plant_trees()
	undergrowth()
	water()
	add_child(Hearth.new(spot(-32.1, 80.8) + Vector3(0, 0.15, 0), 1.0))
	add_child(Hearth.new(spot(14.27, -20.82) + Vector3(0, 0.72, 0), 0.75))
	for x: float in [-70.0, -45.0, -20.0, 5.0, 30.0, 55.0, 80.0, 110.0]:
		var sound := AudioStreamPlayer3D.new()
		sound.stream = load("res://sounds/creek.ogg")
		sound.stream.loop = true
		sound.unit_size = 4.0
		sound.max_distance = 30.0
		sound.volume_db = -4.0
		sound.position = Vector3(x, -0.3, -creek(x))
		add_child(sound)
		sound.play(randf() * 6.0)


func paint(kind: String, soft: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/woods.gdshader" if soft == 0.0 else "res://shaders/woods_leaf.gdshader")
	material.set_shader_parameter("albedo_map", load("res://textures/%s.png" % kind))
	if soft > 0.0:
		material.set_shader_parameter("sway", soft)
	return material


func smooth_step(a: float, b: float, v: float) -> float:
	return smoothstep(a, b, v)


func creek(x: float) -> float:
	var away := maxf(0.0, maxf(-44.0 - x, x - 114.0))
	return -27.2 + 1.2 * sin(x * 0.12) + 0.6 * sin(x * 0.05 + 2.0) - 0.006 * away * away


func creek_distance(x: float, y: float) -> float:
	var slope := creek(x + 0.5) - creek(x - 0.5)
	return absf(y - creek(x)) / sqrt(1.0 + slope * slope)


func outside(x: float, y: float) -> float:
	return maxf(0.0, maxf(maxf(site[0] - x, x - site[2]), maxf(site[1] - y, y - site[3])))


func height(x: float, y: float) -> float:
	var out := outside(x, y)
	var far := maxf(0.0, out - 40.0)
	var bump := 0.10 * sin(x * 0.6) * cos(y * 0.45) + 0.02 * sin(x * 1.7 + y)
	var roll := smoothstep(0.0, 16.0, out) * (0.8 * sin(x * 0.09 + 1.0) * cos(y * 0.075) + 0.4 * sin(x * 0.21 + y * 0.17)) + 0.006 * far * far
	var h := bump + roll - 0.05
	var d := creek_distance(x, y)
	var flat := smoothstep(3.0, 10.0, d)
	return h * flat - 0.05 * (1.0 - flat) - 0.95 * (1.0 - smoothstep(0.7, 2.9, d))


func spot(x: float, y: float) -> Vector3:
	return Vector3(x, height(x, y), -y)


func land() -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var low := Vector2(floorf((site[0] - SEAM) / 2.0) * 2.0, floorf((site[1] - SEAM) / 2.0) * 2.0)
	var high := Vector2((floorf((site[2] + SEAM) / 2.0) + 1.0) * 2.0, (floorf((site[3] + SEAM) / 2.0) + 1.0) * 2.0)
	var faces := PackedVector3Array()
	var xs := lines(low.x, high.x)
	var ys := lines(low.y, high.y)
	for i in xs.size() - 1:
		for j in ys.size() - 1:
			var a := Vector2(xs[i], ys[j])
			var b := Vector2(xs[i + 1], ys[j + 1])
			if a.x >= low.x - 0.01 and b.x <= high.x + 0.01 and a.y >= low.y - 0.01 and b.y <= high.y + 0.01:
				continue
			var p := [spot(a.x, a.y), spot(b.x, a.y), spot(b.x, b.y), spot(a.x, b.y)]
			for k: int in [0, 2, 1, 0, 3, 2]:
				var v: Vector3 = p[k]
				tool.set_uv(Vector2(v.x, -v.z) / 3.0)
				var wet := creek_distance(v.x, -v.z) < 2.2
				tool.set_color(Color(0.28, 0.27, 0.25) if wet else Color(0.30, 0.24, 0.17) * randf_range(0.85, 1.1))
				tool.add_vertex(v)
				faces.append(v)
	tool.generate_normals()
	var node := MeshInstance3D.new()
	node.mesh = tool.commit()
	node.material_override = floor_material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var holder := CollisionShape3D.new()
	holder.shape = shape
	solid.add_child(holder)


func lines(low: float, high: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var v := low - DEPTH
	while v < low - 0.5:
		out.append(v)
		v += CELL
	v = low
	while v < high + 0.01:
		out.append(v)
		v += 2.0
	v = high + CELL
	while v < high + DEPTH:
		out.append(v)
		v += CELL
	return out


func old_tree(kind: int, fine: bool) -> ArrayMesh:
	random.seed = 300 + kind
	var mesh := ArrayMesh.new()
	var wood := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tall := [24.0, 29.0, 21.0, 33.0][kind] as float
	var wide := [0.62, 0.8, 0.95, 0.72][kind] as float
	var lean := Vector3(random.randf_range(-1.6, 1.6), 0, random.randf_range(-1.6, 1.6))
	var spine: Array[Vector3] = []
	for i in 9:
		var t := i / 8.0
		spine.append(Vector3(0, tall * t - 0.5, 0) + lean * t * t + Vector3(sin(t * 5.0 + kind), 0, cos(t * 4.0 + kind)) * 0.25)
	if fine:
		limb(wood, spine, wide, 0.10, 9, true)
	else:
		limb(wood, [spine[0], spine[2], spine[5], spine[8]], wide * 1.1, 0.10, 5, false)
	var boughs := []
	var count := 13
	for i in count:
		var t := 0.34 + 0.62 * i / count
		var from := spine[int(t * 8.0)].lerp(spine[mini(int(t * 8.0) + 1, 8)], fposmod(t * 8.0, 1.0))
		var angle := i * 2.4 + random.randf_range(-0.4, 0.4)
		var reach := (7.4 - 5.0 * t) * random.randf_range(0.8, 1.15) * (1.25 if kind == 2 else 1.0)
		var way := Vector3(cos(angle), random.randf_range(0.05, 0.5), sin(angle))
		var middle := from + way * reach * 0.55 + Vector3(0, 0.3, 0)
		var tip := from + way * reach + Vector3(0, random.randf_range(-0.8, 0.9), 0)
		if fine:
			limb(wood, [from, middle, tip], wide * 0.30 * (1.15 - t), 0.03, 5, false)
		boughs.append([from, tip, t])
	for i in 4 if fine else 0:
		var angle := i * 1.7
		var from := spine[1].lerp(spine[3], i / 4.0)
		limb(wood, [from, from + Vector3(cos(angle), 0.15, sin(angle)) * random.randf_range(0.7, 1.8)], 0.06, 0.02, 4, false)
	wood.generate_normals()
	wood.commit(mesh)
	mesh.surface_set_material(0, bark)
	var green := SurfaceTool.new()
	green.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hang := SurfaceTool.new()
	hang.begin(Mesh.PRIMITIVE_TRIANGLES)
	for bough: Array in boughs:
		var way: Vector3 = (bough[1] - bough[0]).normalized()
		var reach: float = bough[0].distance_to(bough[1])
		for j in 4 if fine else 2:
			var q := (0.28 + 0.24 * j) if fine else (0.35 + 0.45 * j)
			var out := (way + Vector3(random.randf_range(-0.7, 0.7), random.randf_range(-0.35, 0.5), random.randf_range(-0.7, 0.7))).normalized()
			var size := clampf(reach * 0.62, 2.2, 3.9) * random.randf_range(0.8, 1.15) * (1.0 if fine else 1.45)
			var light: Color = Color(1, 1, 1) * (0.24 + 0.16 * q + 0.10 * bough[2] + random.randf_range(-0.03, 0.03))
			var spin := random.randf_range(-0.5, 0.5)
			frond(green, bough[0].lerp(bough[1], q), out, size, size, spin, light, false)
			frond(green, bough[0].lerp(bough[1], q), out, size, size, spin + 1.45, light, false)
		if kind == 1 or kind == 2 or random.randf() < 0.2:
			for q: float in [0.45, 0.9] if fine else [0.8]:
				frond(hang, bough[0].lerp(bough[1], q), Vector3(random.randf_range(-0.05, 0.05), -1, random.randf_range(-0.05, 0.05)), random.randf_range(2.0, 3.2), random.randf_range(2.4, 5.2), random.randf() * PI, Color(1, 1, 1) * random.randf_range(0.34, 0.46), true)
	for j in 7 if fine else 4:
		var a := j * 0.95
		frond(green, spine[7].lerp(spine[8], random.randf()), Vector3(cos(a), random.randf_range(0.3, 1.5), sin(a)), 3.4, 3.4, random.randf(), Color(1, 1, 1) * 0.5, false)
	green.commit(mesh)
	mesh.surface_set_material(1, leaf)
	frond(hang, bough_start(boughs), Vector3.DOWN, 1.5, 2.4, 0.4, Color(0.4, 0.4, 0.4), true)
	hang.commit(mesh)
	mesh.surface_set_material(2, strands)
	if fine and kind != 3:
		var climb := SurfaceTool.new()
		climb.begin(Mesh.PRIMITIVE_TRIANGLES)
		for j in 13:
			var a := j * 2.4
			var high := random.randf_range(2.2, 9.0)
			var at := spine[int(high / tall * 8.0)].lerp(spine[int(high / tall * 8.0) + 1], fposmod(high / tall * 8.0, 1.0))
			var side := Vector3(cos(a), 0, sin(a))
			frond(climb, at + side * wide * (1.12 - 0.5 * high / tall), Vector3.DOWN + side * 0.06, wide * random.randf_range(1.5, 2.3), minf(high, random.randf_range(2.0, 4.0)), -a + PI / 2.0, Color(1, 1, 1) * random.randf_range(0.24, 0.36), true)
		climb.commit(mesh)
		mesh.surface_set_material(3, ivy)
	return mesh


func bough_start(boughs: Array) -> Vector3:
	return boughs[2][0].lerp(boughs[2][1], 0.6)


func frond(tool: SurfaceTool, at: Vector3, way: Vector3, w: float, h: float, spin: float, colour: Color, hanging: bool) -> void:
	way = way.normalized()
	var side := way.cross(Vector3.UP if absf(way.y) < 0.95 else Vector3.RIGHT).normalized().rotated(way, spin)
	var p := [at - side * w / 2.0, at + side * w / 2.0, at + side * w / 2.0 + way * h, at - side * w / 2.0 + way * h]
	var root := 0.0 if hanging else 1.0
	var uv := [Vector2(0, root), Vector2(1, root), Vector2(1, 1.0 - root), Vector2(0, 1.0 - root)]
	for k: int in [0, 1, 2, 0, 2, 3]:
		tool.set_uv(uv[k])
		tool.set_color(colour)
		tool.set_normal(side.cross(way))
		tool.add_vertex(p[k])


func limb(tool: SurfaceTool, spine: Array, from: float, to: float, sides: int, roots: bool) -> void:
	var rings: Array = []
	for i in spine.size():
		var ahead: Vector3 = (spine[mini(i + 1, spine.size() - 1)] - spine[maxi(i - 1, 0)]).normalized()
		var u := ahead.cross(Vector3.RIGHT if absf(ahead.x) < 0.8 else Vector3.UP).normalized()
		var v := ahead.cross(u)
		var t := float(i) / (spine.size() - 1)
		var ring: Array[Vector3] = []
		for k in sides:
			var a := k * TAU / sides
			var r := lerpf(from, to, pow(t, 0.8))
			if roots:
				r *= 1.0 + 0.10 * sin(a * 3.0 + t * 6.0)
				if i == 0:
					r *= 1.7 + 0.5 * sin(a * 4.0)
			ring.append(spine[i] + (u * cos(a) + v * sin(a)) * r)
		rings.append(ring)
	var along := 0.0
	for i in spine.size() - 1:
		var step: float = spine[i].distance_to(spine[i + 1])
		for k in sides:
			var a: Vector3 = rings[i][k]
			var b: Vector3 = rings[i][(k + 1) % sides]
			var c: Vector3 = rings[i + 1][(k + 1) % sides]
			var d: Vector3 = rings[i + 1][k]
			var ku := float(k) / sides * maxf(1.0, roundf(from * 4.0))
			var kv := float(k + 1) / sides * maxf(1.0, roundf(from * 4.0))
			for pair: Array in [[a, ku, 0.0], [c, kv, step], [b, kv, 0.0], [a, ku, 0.0], [d, ku, step], [c, kv, step]]:
				tool.set_uv(Vector2(pair[1], (along + pair[2]) / 1.6))
				tool.set_color(Color(0.34, 0.33, 0.30))
				tool.add_vertex(pair[0])
		along += step


func card(tool: SurfaceTool, at: Vector3, turn: Basis, w: float, h: float, colour: Color) -> void:
	var p := [at + turn * Vector3(-w / 2, -h / 2, 0), at + turn * Vector3(w / 2, -h / 2, 0), at + turn * Vector3(w / 2, h / 2, 0), at + turn * Vector3(-w / 2, h / 2, 0)]
	var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	for k: int in [0, 1, 2, 0, 2, 3]:
		tool.set_uv(uv[k])
		tool.set_color(colour)
		tool.set_normal(turn * Vector3.BACK)
		tool.add_vertex(p[k])


func plant_trees() -> void:
	var meshes: Array[ArrayMesh] = []
	var plain: Array[ArrayMesh] = []
	for i in KINDS:
		meshes.append(old_tree(i, true))
		plain.append(old_tree(i, false))
	random.seed = 77
	var lots := {}
	var grid := {}
	for tries in 9000:
		var x := random.randf_range(site[0] - DEPTH - 4.0, site[2] + DEPTH + 4.0)
		var y := random.randf_range(site[1] - DEPTH - 4.0, site[3] + DEPTH + 4.0)
		var out := outside(x, y)
		if out < 9.0 or creek_distance(x, y) < 3.4:
			continue
		var apart := lerpf(8.5, 4.6, smoothstep(9.0, 34.0, out))
		var key := Vector2i(int(floorf(x / 9.0)), int(floorf(y / 9.0)))
		var crowded := false
		for i in range(-1, 2):
			for j in range(-1, 2):
				for q: Vector2 in grid.get(key + Vector2i(i, j), []):
					if q.distance_to(Vector2(x, y)) < apart:
						crowded = true
		if crowded:
			continue
		if not grid.has(key):
			grid[key] = []
		grid[key].append(Vector2(x, y))
		var kind := random.randi() % KINDS
		var size := random.randf_range(0.72, 1.2) * lerpf(0.72, 1.0, smoothstep(9.0, 24.0, out))
		var at := spot(x, y)
		trunks.append(Vector3(at.x, [0.62, 0.8, 0.95, 0.72][kind] * size, at.z))
		var block := Vector3i(int(floorf(x / BLOCK)), int(floorf(y / BLOCK)), kind)
		if not lots.has(block):
			lots[block] = []
		lots[block].append(Transform3D(Basis(Vector3.UP, random.randf() * TAU).scaled(Vector3.ONE * size), at - Vector3(0, 0.1, 0)))
		var pole := CylinderShape3D.new()
		pole.radius = [0.62, 0.8, 0.95, 0.72][kind] * size * 0.95
		pole.height = 9.0
		var holder := CollisionShape3D.new()
		holder.shape = pole
		holder.position = at + Vector3(0, 4.0, 0)
		solid.add_child(holder)
	for block: Vector3i in lots:
		crowd(meshes[block.z], lots[block], NEAR)
		crowd(plain[block.z], lots[block], 0.0, NEAR)


func crowd(mesh: Mesh, places: Array, far: float, near := 0.0) -> void:
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.mesh = mesh
	many.instance_count = places.size()
	for i in places.size():
		many.set_instance_transform(i, places[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = many
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_range_end = far
	node.visibility_range_begin = near
	add_child(node)


func undergrowth() -> void:
	var tuft := ArrayMesh.new()
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 3:
		card(tool, Vector3(0, 0.42, 0), Basis(Vector3.UP, i * PI / 3.0) * Basis(Vector3.RIGHT, 0.2), 1.25, 0.95, Color(0.62, 0.66, 0.5))
	tool.commit(tuft)
	tuft.surface_set_material(0, fern)
	var bush := ArrayMesh.new()
	tool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 9:
		var a := i * 0.7
		frond(tool, Vector3(cos(a) * 0.2, 0.0, sin(a) * 0.2), Vector3(cos(a), random.randf_range(0.7, 2.2), sin(a)), 1.5, random.randf_range(1.2, 1.8), random.randf_range(-0.4, 0.4), Color(1, 1, 1) * random.randf_range(0.3, 0.45), false)
	tool.commit(bush)
	bush.surface_set_material(0, bush_leaf)
	var log := ArrayMesh.new()
	tool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	limb(tool, [Vector3(-3.2, 0.25, 0), Vector3(0, 0.3, 0.2), Vector3(3.4, 0.2, -0.1)], 0.42, 0.24, 8, false)
	tool.generate_normals()
	tool.commit(log)
	log.surface_set_material(0, bark)
	var lots := {}
	for i in 11000:
		var x := random.randf_range(site[0] - 52.0, site[2] + 52.0)
		var y := random.randf_range(site[1] - 52.0, site[3] + 52.0)
		var out := outside(x, y)
		if out < 3.0 or creek_distance(x, y) < 1.7:
			continue
		var kind := 0 if random.randf() < 0.86 else 1
		if random.randf() < 0.016 and out > 14.0:
			kind = 2
		var block := Vector3i(int(floorf(x / 24.0)), int(floorf(y / 24.0)), kind)
		if not lots.has(block):
			lots[block] = []
		lots[block].append(Transform3D(Basis(Vector3.UP, random.randf() * TAU).scaled(Vector3.ONE * random.randf_range(0.6, 1.35)), spot(x, y) - Vector3(0, 0.05, 0)))
	for block: Vector3i in lots:
		crowd([tuft, bush, log][block.z], lots[block], [44.0, 60.0, 0.0][block.z])


func water() -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x: float = site[0] - DEPTH + 4.0
	var along := 0.0
	while x < site[2] + DEPTH - 4.0:
		var y0 := creek(x)
		var y1 := creek(x + 1.5)
		var step := Vector2(1.5, y1 - y0).length()
		var a := Vector3(x, -0.50, -(y0 - 2.4))
		var b := Vector3(x + 1.5, -0.50, -(y1 - 2.4))
		var c := Vector3(x + 1.5, -0.50, -(y1 + 2.4))
		var d := Vector3(x, -0.50, -(y0 + 2.4))
		for pair: Array in [[a, 0.0, 0.0], [c, 1.0, step], [b, 0.0, step], [a, 0.0, 0.0], [d, 1.0, 0.0], [c, 1.0, step]]:
			tool.set_uv(Vector2(along + pair[2], pair[1]))
			tool.set_normal(Vector3.UP)
			tool.add_vertex(pair[0])
		along += step
		x += 1.5
	var node := MeshInstance3D.new()
	node.mesh = tool.commit()
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/water.gdshader")
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
