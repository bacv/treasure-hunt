class_name Look
extends Node3D

const SUN_DIRECTION := Vector3(0.36, -0.52, -0.74)
const SUN_COLOR := Vector3(7.0, 5.5, 3.7)
const LEAVES := ["leaves", "spray", "strands", "ivy", "grass", "fern", "drips", "litter", "decals", "marks", "murals"]
const SWAY := {"leaves": 1.0, "spray": 1.0, "strands": 1.6, "grass": 1.2, "fern": 0.8, "ivy": 0.5}
const GLOSS := {"floor": 0.35, "steel": 0.5, "teal": 0.4, "yellow": 0.4, "blue": 0.35, "dark": 0.4, "cement": 0.15, "tiles": 0.55, "checker": 0.6, "parquet": 0.35, "paint": 0.25}
const WET := {"floor": 1.0, "cement": 0.8, "checker": 0.7, "tiles": 0.5, "concrete": 0.4}
const DAMP_GROUPS := ["floor", "outside"]

const INSIDE := 2.1
const OUTSIDE := 0.8
const FILL := {"Sheet Hall": 4.0, "Kiln Shed": 3.4, "Great Hall": 2.8}
const DIM := {"Sheet Hall": 3.1, "Kiln Shed": 3.1, "Great Hall": 2.7, "Packing Room": 3.0, "Annealing Gallery": 2.5, "Warehouse": 1.65}

static var mode := "baked"
static var known := {}

var slots: Dictionary
var rooms: Array = []
var materials := {}
var faces := {}
var solids: Array[MeshInstance3D] = []
var gate: Array = []
var site: Array = []
var woods: Woods
var air: ShaderMaterial
var sun: DirectionalLight3D
var environment: Environment
var exposure := INSIDE
var fill := 0.0
var dim: Array = []


static func volume(path: String, dims: Array, format: Image.Format, bytes: int) -> ImageTexture3D:
	var raw := FileAccess.get_file_as_bytes(path)
	var stride: int = int(dims[0]) * int(dims[1]) * bytes
	var slices: Array[Image] = []
	for z in int(dims[2]):
		slices.append(Image.create_from_data(int(dims[0]), int(dims[1]), false, format, raw.slice(z * stride, (z + 1) * stride)))
	var texture := ImageTexture3D.new()
	texture.create(format, int(dims[0]), int(dims[1]), int(dims[2]), false, slices)
	return texture


static func set_global(name: String, type: RenderingServer.GlobalShaderParameterType, value: Variant) -> void:
	if name in known:
		RenderingServer.global_shader_parameter_set(name, value)
	else:
		known[name] = true
		RenderingServer.global_shader_parameter_add(name, type, value)


static func along_sun(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z) - Vector2(SUN_DIRECTION.x, SUN_DIRECTION.z) / SUN_DIRECTION.y * p.y


static func crown_area(crowns: Array) -> Rect2:
	var area := Rect2()
	for c: Array in crowns:
		var spot := Rect2(along_sun(Vector3(c[0], c[2], -c[1])), Vector2.ZERO).grow(c[3] * 2.4)
		area = area.merge(spot) if area.has_area() else spot
	return area


static func crown_map(crowns: Array, area: Rect2) -> ImageTexture:
	var size := Vector2i(512, 512)
	var image := Image.create(size.x, size.y, false, Image.FORMAT_RG8)
	var scale := Vector2(size) / area.size
	var slope := Vector2(SUN_DIRECTION.x, SUN_DIRECTION.z) / -SUN_DIRECTION.y
	var ahead := slope.normalized()
	for c: Array in crowns:
		var middle := along_sun(Vector3(c[0], c[2], -c[1]))
		var long: float = c[3] * sqrt(1.0 + slope.length_squared())
		var reach := Vector2(long, long)
		var from := Vector2i(((middle - reach - area.position) * scale).floor()).clampi(0, size.x - 1)
		var to := Vector2i(((middle + reach - area.position) * scale).ceil()).clampi(0, size.x - 1)
		for y in range(from.y, to.y + 1):
			for x in range(from.x, to.x + 1):
				var q := area.position + (Vector2(x, y) + Vector2(0.5, 0.5)) / scale - middle
				var far := Vector2(q.dot(ahead) / long, q.dot(ahead.orthogonal()) / float(c[3])).length()
				var cover := 1.0 - smoothstep(0.62, 1.0, far)
				var old := image.get_pixel(x, y)
				if cover > 0.0:
					image.set_pixel(x, y, Color(1.0 - (1.0 - old.r) * (1.0 - cover), maxf(old.g, float(c[2]) / 24.0), 0.0))
	return ImageTexture.create_from_image(image)


static func bind_globals() -> void:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://light/volume.json"))
	set_global("sun_volume", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER3D, volume("res://light/sun.bin", info.sun, Image.FORMAT_R8, 1))
	set_global("amb_volume", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER3D, volume("res://light/amb.bin", info.amb, Image.FORMAT_RGBAH, 8))
	set_global("dir_volume", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER3D, volume("res://light/dir.bin", info.amb, Image.FORMAT_RGBAH, 8))
	set_global("volume_origin", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3(info.origin[0], info.origin[1], info.origin[2]))
	set_global("volume_size", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3(info.amb[0], info.amb[1], info.amb[2]))
	set_global("sun_color", RenderingServer.GLOBAL_VAR_TYPE_VEC3, SUN_COLOR)
	set_global("sun_direction", RenderingServer.GLOBAL_VAR_TYPE_VEC3, SUN_DIRECTION.normalized())
	set_global("site", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4(-38, -91.3, 108.4, 32))
	var map: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://world/slots.json"))
	var area := crown_area(map.crowns)
	set_global("crown_area", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4(area.position.x, area.position.y, area.size.x, area.size.y))
	set_global("crown_map", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, crown_map(map.crowns, area))
	set_global("dapple_map", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, load("res://textures/dapple.png"))
	set_global("focus_low", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3.ONE * 9999.0)
	set_global("focus_high", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3.ONE * 9999.0)
	set_global("ps1", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 1.0 if mode == "ps1" else 0.0)
	set_global("mirror", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 22.0)
	set_global("fill", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)
	set_global("time_of_play", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)


func _enter_tree() -> void:
	bind_globals()


func _ready() -> void:
	var world: Node3D = load("res://world/world.glb").instantiate()
	add_child(world)
	var map: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://world/slots.json"))
	slots = map.parts
	gate = map.gate
	site = map.site
	RenderingServer.global_shader_parameter_set("site", Vector4(site[0], -site[3], site[2], -site[1]))
	for part: String in slots:
		var r: Variant = slots[part].room
		if r != null and not rooms.has(r):
			rooms.append(r)
	rooms.append_array(map.get("more", []))
	for node: MeshInstance3D in world.find_children("*", "MeshInstance3D", true, false):
		dress(node)
	var halls: Array = JSON.parse_string(FileAccess.get_file_as_string("res://world/factory.json")).places
	for room: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://world/plan.json")).rooms:
		halls.append({"name": room.name, "low": [room.rect[0] / 10.0, -0.5, room.rect[1] / 10.0], "high": [room.rect[2] / 10.0, room.height / 10.0, room.rect[3] / 10.0]})
	for place: Dictionary in halls:
		if DIM.has(place.name):
			var low := Vector3(place.low[0], place.low[1], place.low[2])
			dim.append([AABB(low, Vector3(place.high[0], place.high[1], place.high[2]) - low), DIM[place.name], FILL.get(place.name, 0.0)])
	add_sun()
	add_environment()
	if mode != "realtime":
		add_air()


func dress(node: MeshInstance3D) -> void:
	var part := String(node.name)
	var solid: bool = slots[part].lit
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if mode == "realtime" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if part.ends_with("_glass"):
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in node.mesh.get_surface_count():
		var kind: String = slots[part].materials[i]
		node.set_surface_override_material(i, realtime_material(kind) if mode == "realtime" else baked_material(part, kind))
	if solid:
		var ends: PackedInt32Array = []
		var total := 0
		for i in node.mesh.get_surface_count():
			total += node.mesh.surface_get_array_index_len(i) / 3
			ends.append(total)
		faces[part] = ends
		solids.append(node)
		node.create_trimesh_collision()


func baked_material(part: String, kind: String) -> ShaderMaterial:
	if not slots[part].lit:
		if not materials.has(kind):
			materials[kind] = make_material(part, kind)
		return materials[kind]
	return make_material(part, kind)


func make_material(part: String, kind: String) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	var texture: Texture2D = load("res://textures/%s.png" % kind)
	if kind == "panes":
		material.shader = load("res://shaders/pane.gdshader")
	elif kind == "glass":
		material.shader = load("res://shaders/glass.gdshader")
	elif kind in LEAVES:
		material.shader = load("res://shaders/leaf.gdshader")
		material.set_shader_parameter("translucency", 0.65 if kind in SWAY else 0.0)
		material.set_shader_parameter("sway", SWAY.get(kind, 0.0))
	else:
		material.shader = load("res://shaders/solid.gdshader")
		material.set_shader_parameter("sun_map", load("res://light/%s_sun.png" % part))
		material.set_shader_parameter("indirect_map", load("res://light/%s_ind.hdr" % part))
		material.set_shader_parameter("gloss", GLOSS.get(kind, 0.0))
		material.set_shader_parameter("wet", WET.get(kind, 0.0))
		var room: Variant = slots[part].room
		material.set_shader_parameter("indoors", 0.0 if room == null else 1.0)
		if room != null:
			material.set_shader_parameter("room_low", Vector3(room[0], 0.0, -room[3]))
			material.set_shader_parameter("room_high", Vector3(room[2], room[4], -room[1]))
	material.set_shader_parameter("albedo_map", texture)
	return material


func realtime_material(kind: String) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_texture = load("res://textures/%s.png" % kind)
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color(2, 2, 2)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = 0.55 if kind in GLOSS else 0.95
	if kind in LEAVES:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		material.backlight_enabled = kind in SWAY
		material.backlight = Color(0.5, 0.5, 0.4)
	elif kind == "panes":
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.backlight_enabled = true
		material.backlight = Color(0.8, 0.8, 0.7)
	return material


func add_motes() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_custom_data = true
	many.mesh = QuadMesh.new()
	many.instance_count = 900
	for i in many.instance_count:
		many.set_instance_transform(i, Transform3D())
		many.set_instance_custom_data(i, Color(random.randf(), random.randf(), random.randf(), random.randf()))
	var node := MultiMeshInstance3D.new()
	node.multimesh = many
	node.custom_aabb = AABB(Vector3(-500, -500, -500), Vector3(1000, 1000, 1000))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/mote.gdshader")
	node.material_override = material
	add_child(node)


func add_sun() -> void:
	sun = DirectionalLight3D.new()
	sun.look_at_from_position(Vector3.ZERO, SUN_DIRECTION)
	sun.light_color = Color(1.0, 0.8, 0.55)
	sun.light_energy = 7.0
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.0
	sun.light_angular_distance = 0.0
	if mode == "realtime":
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sun.directional_shadow_max_distance = 60.0
		sun.light_volumetric_fog_energy = 1.4
	else:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = 24.0
	add_child(sun)


func add_environment() -> void:
	environment = Environment.new()
	var sky := Sky.new()
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/sky.gdshader")
	sky.sky_material = material
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = exposure
	environment.glow_enabled = true
	environment.glow_intensity = 0.55
	environment.glow_strength = 1.0
	environment.glow_bloom = 0.03
	environment.glow_hdr_threshold = 0.9
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	if mode == "realtime":
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		environment.ambient_light_sky_contribution = 1.0
		environment.sdfgi_enabled = true
		environment.sdfgi_use_occlusion = true
		environment.sdfgi_min_cell_size = 0.2
		environment.ssao_enabled = true
		environment.volumetric_fog_enabled = true
		environment.volumetric_fog_density = 0.02
		environment.volumetric_fog_anisotropy = 0.5
		environment.volumetric_fog_length = 50.0
	var node := WorldEnvironment.new()
	node.environment = environment
	add_child(node)


func add_air() -> void:
	var quad := MeshInstance3D.new()
	var mesh := QuadMesh.new()
	mesh.size = Vector2(2, 2)
	quad.mesh = mesh
	quad.extra_cull_margin = 16384.0
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/air.gdshader")
	material.render_priority = 100
	material.set_shader_parameter("blue_noise", load("res://textures/bluenoise.png"))
	air = material
	add_motes()
	quad.material_override = material
	add_child(quad)


func surface_kind(part: String, face: int) -> String:
	var ends: PackedInt32Array = faces.get(part, PackedInt32Array())
	for i in ends.size():
		if face < ends[i]:
			return slots[part].materials[i]
	return ""


func edge() -> Rect2:
	return Rect2(site[0], -site[3], site[2] - site[0], site[3] - site[1]).grow(62.0)


func deep(p: Vector3) -> float:
	return smoothstep(2.0, 20.0, maxf(maxf(site[0] - p.x, p.x - site[2]), maxf(-site[3] - p.z, p.z + site[1])))


func indoors(p: Vector3) -> bool:
	for r: Array in rooms:
		if p.x > r[0] and p.x < r[2] and -p.z > r[1] and -p.z < r[3] and p.y < r[4]:
			return true
	return false


func fitting(eye: Vector3) -> float:
	for hall: Array in dim:
		if hall[0].has_point(eye):
			return hall[1]
	return INSIDE if indoors(eye) else lerpf(OUTSIDE, 1.75, deep(eye))


func filling(eye: Vector3) -> float:
	for hall: Array in dim:
		if hall[0].has_point(eye):
			return hall[2]
	return 0.0


func adapt(eye: Vector3, delta: float) -> void:
	fill = lerpf(fill, filling(eye), 1.0 - exp(-delta * 1.6))
	RenderingServer.global_shader_parameter_set("fill", fill)
	exposure = lerpf(exposure, fitting(eye), 1.0 - exp(-delta * 1.6))
	environment.tonemap_exposure = exposure


func _process(_delta: float) -> void:
	RenderingServer.global_shader_parameter_set("time_of_play", Time.get_ticks_msec() / 1000.0)
