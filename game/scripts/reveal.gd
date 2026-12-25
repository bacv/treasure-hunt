class_name Reveal
extends Node3D

const GOLD := Color(1.0, 0.72, 0.34)

var heart: MeshInstance3D
var lamp: OmniLight3D
var sparks: CPUParticles3D
var age := 0.0
var fresh := true
var top := Vector3.ZERO


func _init(thing: Dictionary, just_found: bool) -> void:
	fresh = just_found
	var middle: Vector3 = (thing.low + thing.high) / 2.0
	top = Vector3(middle.x, thing.high.y, middle.z)


func _ready() -> void:
	position = top
	heart = MeshInstance3D.new()
	heart.mesh = gem()
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/heart.gdshader")
	heart.material_override = material
	heart.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(heart)
	lamp = OmniLight3D.new()
	lamp.light_color = GOLD
	lamp.omni_range = 9.0
	lamp.omni_attenuation = 1.3
	lamp.light_energy = 0.0
	add_child(lamp)
	sparks = CPUParticles3D.new()
	var shard := PrismMesh.new()
	shard.size = Vector3(0.028, 0.05, 0.008)
	sparks.mesh = shard
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(3.2, 2.2, 1.1)
	sparks.material_override = glow
	sparks.amount = 150 if fresh else 14
	sparks.lifetime = 3.4
	sparks.explosiveness = 0.72 if fresh else 0.0
	sparks.one_shot = fresh
	sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	sparks.emission_sphere_radius = 0.28
	sparks.direction = Vector3.UP
	sparks.spread = 70.0
	sparks.initial_velocity_min = 0.5 if fresh else 0.05
	sparks.initial_velocity_max = 2.6 if fresh else 0.2
	sparks.gravity = Vector3(0, -0.9, 0) if fresh else Vector3(0, 0.05, 0)
	sparks.damping_min = 0.4
	sparks.damping_max = 1.2
	sparks.angular_velocity_min = -220.0
	sparks.angular_velocity_max = 220.0
	sparks.particle_flag_rotate_y = true
	var fade := Curve.new()
	fade.add_point(Vector2(0, 0.3))
	fade.add_point(Vector2(0.15, 1))
	fade.add_point(Vector2(1, 0))
	sparks.scale_amount_curve = fade
	add_child(sparks)
	sparks.emitting = true


func gem() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := [[0.0, 0.30], [0.10, 0.20], [0.165, 0.06], [0.12, -0.10], [0.0, -0.26]]
	for i in rings.size() - 1:
		for k in 7:
			var a: Array = [point(rings[i], k), point(rings[i], k + 1), point(rings[i + 1], k + 1), point(rings[i + 1], k)]
			for v: Vector3 in [a[0], a[1], a[2], a[0], a[2], a[3]]:
				tool.add_vertex(v)
	tool.generate_normals()
	return tool.commit()


func point(ring: Array, k: int) -> Vector3:
	var angle := k * TAU / 7.0
	return Vector3(cos(angle) * ring[0], ring[1], sin(angle) * ring[0])


func _process(delta: float) -> void:
	age += delta
	var rise := smoothstep(0.0, 2.2, age) if fresh else 1.0
	heart.position.y = lerpf(-0.3, 0.42, rise) + sin(age * 1.4) * 0.03 * rise
	heart.rotation.y = age * 0.7
	heart.scale = Vector3.ONE * lerpf(0.2, 1.0, rise)
	lamp.position = Vector3(0, heart.position.y + 0.1, 0)
	var flare := exp(-pow((age - 1.4) / 0.9, 2.0)) * 4.0 if fresh else 0.0
	lamp.light_energy = rise * (1.1 + 0.15 * sin(age * 2.3)) + flare
	heart.material_override.set_shader_parameter("flare", 1.0 + flare * 0.25)
