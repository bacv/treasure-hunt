class_name Quality
extends Node

const LEVELS := [
	{"name": "Low", "steps": 7, "scale": 0.6, "mirror": 0.0, "shadow": 1024, "glow": false},
	{"name": "Medium", "steps": 10, "scale": 0.77, "mirror": 12.0, "shadow": 2048, "glow": true},
	{"name": "High", "steps": 16, "scale": 1.0, "mirror": 22.0, "shadow": 4096, "glow": true},
]
const SLOW := 1.0 / 27.0
const FAST := 1.0 / 52.0

var main: Node3D
var level := 2
var automatic := true
var time := 0.0
var frames := 0
var settling := 2
var failed := [0, 0, 0]


func _ready() -> void:
	apply(2)


func choose(index: int) -> void:
	automatic = index == 0
	time = 0.0
	frames = 0
	apply(2 if automatic else index - 1)


func apply(to: int) -> void:
	level = to
	var one: Dictionary = LEVELS[level]
	if main.look.air:
		main.look.air.set_shader_parameter("steps", one.steps)
	var view := get_viewport()
	view.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	view.scaling_3d_scale = one.scale
	view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	main.look.environment.glow_enabled = one.glow
	RenderingServer.global_shader_parameter_set("mirror", one.mirror)
	RenderingServer.directional_shadow_atlas_set_size(one.shadow, true)


func _process(delta: float) -> void:
	if not automatic:
		return
	time += delta
	frames += 1
	if time < 3.0:
		return
	var mean := time / frames
	if settling > 0:
		settling -= 1
	elif mean > SLOW and level > 0:
		failed[level] += 1
		settling = 1
		apply(level - 1)
	elif mean < FAST and level < 2 and failed[level + 1] < 2:
		settling = 1
		apply(level + 1)
	time = 0.0
	frames = 0
