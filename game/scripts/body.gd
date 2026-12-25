class_name Body
extends Node3D

var parts := {}
var rest := {}
var phase := 0.0
var pose := {}


func _init(tint := Color.WHITE) -> void:
	var scene: Node3D = load("res://world/actor.glb").instantiate()
	add_child(scene)
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/actor.gdshader")
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("cloth", 1.0)
	for node: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		node.material_override = material
		parts[String(node.name)] = node
		rest[String(node.name)] = node.position


func swing(part: String, x: float, z := 0.0, y := 0.0) -> void:
	pose[part] = Vector3(x, y, z)


func animate(state: String, speed: float, delta: float) -> void:
	var stride := clampf(speed / 4.6, 0.0, 1.0)
	phase += delta * (2.0 + speed * 1.75)
	var s := sin(phase)
	var c := cos(phase)
	var drop := 0.0
	pose.clear()
	match state:
		"air":
			swing("ThighL", -0.75)
			swing("ShinL", 1.0)
			swing("ThighR", 0.15)
			swing("ShinR", 0.7)
			swing("UpperArmL", -0.5, 0.9)
			swing("UpperArmR", -0.5, -0.9)
			swing("ForeArmL", -0.6)
			swing("ForeArmR", -0.6)
			swing("Torso", 0.12)
		"climb":
			var k := sin(phase * 1.3)
			swing("UpperArmL", -2.5 + k * 0.4, 0.1)
			swing("UpperArmR", -2.5 - k * 0.4, -0.1)
			swing("ForeArmL", -0.5 - k * 0.3)
			swing("ForeArmR", -0.5 + k * 0.3)
			swing("ThighL", -0.9 - k * 0.5)
			swing("ThighR", -0.9 + k * 0.5)
			swing("ShinL", 1.3 + k * 0.3)
			swing("ShinR", 1.3 - k * 0.3)
			swing("Head", -0.3)
		"inspect":
			swing("ThighL", -1.45)
			swing("ShinL", 1.75)
			swing("ThighR", -0.25)
			swing("ShinR", 1.8)
			swing("Torso", 0.45)
			swing("Head", 0.25)
			swing("UpperArmL", -0.9, 0.15)
			swing("UpperArmR", -1.05, -0.1)
			swing("ForeArmL", -0.8)
			swing("ForeArmR", -0.7)
			drop = -0.42
		_:
			var breathe := sin(phase * 0.6) * (1.0 - stride)
			swing("ThighL", -s * 0.75 * stride)
			swing("ThighR", s * 0.75 * stride)
			swing("ShinL", (0.35 + 0.65 * maxf(0.0, c)) * stride)
			swing("ShinR", (0.35 + 0.65 * maxf(0.0, -c)) * stride)
			swing("UpperArmL", s * 0.65 * stride, 0.08)
			swing("UpperArmR", -s * 0.65 * stride, -0.08)
			swing("ForeArmL", -0.25 - 0.5 * stride)
			swing("ForeArmR", -0.25 - 0.5 * stride)
			swing("Torso", 0.05 + 0.13 * stride + breathe * 0.012, 0.0, s * 0.1 * stride)
			swing("Head", -0.05 * stride + breathe * 0.02)
			drop = -absf(c) * 0.045 * stride
	var blend := 1.0 - exp(-delta * 14.0)
	for part: String in parts:
		var target: Vector3 = pose.get(part, Vector3.ZERO)
		var node: Node3D = parts[part]
		node.rotation = node.rotation.lerp(target, blend)
	var pelvis: Node3D = parts["Pelvis"]
	pelvis.position.y = lerpf(pelvis.position.y, rest["Pelvis"].y + drop, blend)
