class_name Hearth
extends Node3D

var lamp: OmniLight3D
var strength := 1.0
var time := 0.0


func _init(at: Vector3, size: float) -> void:
	position = at
	strength = size


func _ready() -> void:
	lamp = OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.55, 0.22)
	lamp.omni_range = 7.0 * strength
	lamp.position.y = 0.5
	add_child(lamp)
	add_child(cloud(26, 0.7, Color(3.4, 1.35, 0.30, 0.8), 0.20, 0.9, 0.16))
	add_child(cloud(16, 4.5, Color(0.42, 0.43, 0.42, 0.13), 0.55, 0.75, 0.10))
	var sound := AudioStreamPlayer3D.new()
	sound.stream = load("res://sounds/fire.ogg")
	sound.stream.loop = true
	sound.unit_size = 3.0
	sound.max_distance = 26.0
	add_child(sound)
	sound.play()


func cloud(count: int, life: float, colour: Color, size: float, speed: float, wide: float) -> CPUParticles3D:
	var out := CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * size * strength
	out.mesh = quad
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	var soft := GradientTexture2D.new()
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(0.5, 0.0)
	soft.width = 32
	soft.height = 32
	var ramp := Gradient.new()
	ramp.set_color(0, Color.WHITE)
	ramp.set_color(1, Color(1, 1, 1, 0))
	soft.gradient = ramp
	material.albedo_texture = soft
	out.material_override = material
	out.amount = count
	out.lifetime = life
	out.preprocess = life
	out.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	out.emission_sphere_radius = wide * strength
	out.direction = Vector3.UP
	out.spread = 9.0
	out.gravity = Vector3(0.12, 0.25, 0.05)
	out.initial_velocity_min = speed * 0.6
	out.initial_velocity_max = speed
	out.color = colour
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.9))
	fade.set_color(1, Color(1, 0.4, 0.2, 0.0) if life < 1.0 else Color(1, 1, 1, 0))
	out.color_ramp = fade
	var grow := Curve.new()
	grow.max_value = 4.0
	grow.add_point(Vector2(0, 0.9))
	grow.add_point(Vector2(1, 0.15 if life < 1.0 else 3.4))
	out.scale_amount_curve = grow
	return out


func _process(delta: float) -> void:
	time += delta
	lamp.light_energy = strength * (2.0 + 0.5 * sin(time * 11.0) + 0.4 * sin(time * 17.3 + 1.0) + 0.3 * sin(time * 5.1))
