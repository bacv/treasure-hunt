extends Node3D

const KEYS := {
	"forward": [KEY_W, KEY_UP], "back": [KEY_S, KEY_DOWN], "left": [KEY_A, KEY_LEFT], "right": [KEY_D, KEY_RIGHT],
	"jump": [KEY_SPACE], "run": [KEY_SHIFT], "inspect": [KEY_E], "look": [KEY_F1],
}
const ITEMS := [
	{"name": "A folded note", "position": Vector3(-15.6, 0.95, 8.6), "text": "Nine lamps burned, the tenth went cold.\nCount the bellies of the green giants,\nlook where the water looks back."},
	{"name": "Batch hopper", "position": Vector3(-2.6, 1.2, -4.6), "text": "Soda ash, sand, cullet. Someone scratched a tally into the paint: three strokes, then nothing."},
	{"name": "Roller line", "position": Vector3(2.0, 0.9, 1.4), "text": "The rollers still turn if you push them. A few green shards ride along."},
	{"name": "Rusted barrel", "position": Vector3(9.9, 0.6, 7.7), "text": "Stencilled: KILN 9. The lid has been moved lately."},
]

var look: Look
var link: Link
var player: Player
var prompt: Label
var paper: PanelContainer
var writing: Label


func argument(name: String, fallback := "") -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.substr(name.length() + 3)
	return fallback


func _ready() -> void:
	bind_keys()
	Look.mode = argument("look", "baked")
	look = Look.new()
	add_child(look)
	if argument("port"):
		link = Link.new(argument("port").to_int())
		link.closed.connect(get_tree().quit)
		add_child(link)
	player = Player.new()
	player.position = Vector3(7.5, 0.1, 0.4)
	player.yaw = 1.35
	for item in ITEMS:
		player.items.append(item)
	add_child(player)
	add_overlay()
	player.focused.connect(show_prompt)
	var helper := "studio" if argument("shots") else argument("run")
	if helper in ["studio", "drill"]:
		var node: Node = load("res://scripts/%s.gd" % helper).new()
		node.main = self
		add_child(node)
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func bind_keys() -> void:
	for action: String in KEYS:
		InputMap.add_action(action)
		for key: Key in KEYS[action]:
			var event := InputEventKey.new()
			event.physical_keycode = key
			InputMap.action_add_event(action, event)


func add_overlay() -> void:
	var grade := CanvasLayer.new()
	var rect := ColorRect.new()
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/grade.gdshader")
	material.set_shader_parameter("ps1", 1.0 if Look.mode == "ps1" else 0.0)
	rect.material = material
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grade.add_child(rect)
	add_child(grade)
	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)
	prompt = Label.new()
	prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 70)
	prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prompt.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	prompt.add_theme_font_size_override("font_size", 20)
	layer.add_child(prompt)
	paper = PanelContainer.new()
	paper.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	paper.grow_horizontal = Control.GROW_DIRECTION_BOTH
	paper.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.80, 0.74, 0.60)
	style.set_content_margin_all(36)
	style.shadow_color = Color(0, 0, 0, 0.6)
	style.shadow_size = 24
	paper.add_theme_stylebox_override("panel", style)
	writing = Label.new()
	writing.add_theme_color_override("font_color", Color(0.14, 0.10, 0.08))
	writing.add_theme_font_size_override("font_size", 22)
	paper.add_child(writing)
	paper.visible = false
	layer.add_child(paper)


func show_prompt(item: Dictionary) -> void:
	prompt.text = "" if item.is_empty() else "E   %s" % item.name


func inspect(on: bool) -> void:
	player.inspecting = on
	paper.visible = on
	if on:
		writing.text = "%s\n\n%s" % [player.target.name, player.target.text]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("ui_cancel"):
		if player.inspecting:
			inspect(false)
		else:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event.is_action_pressed("inspect"):
		if player.inspecting:
			inspect(false)
		elif not player.target.is_empty():
			inspect(true)


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera:
		look.adapt(camera.global_position, delta)
