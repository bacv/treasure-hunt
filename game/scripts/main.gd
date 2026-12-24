extends Node3D

const KEYS := {
	"forward": [KEY_W, KEY_UP], "back": [KEY_S, KEY_DOWN], "left": [KEY_A, KEY_LEFT], "right": [KEY_D, KEY_RIGHT],
	"jump": [KEY_SPACE], "run": [KEY_SHIFT], "inspect": [KEY_E], "notebook": [KEY_TAB], "talk": [KEY_T, KEY_ENTER],
}

var look: Look
var hunt: Hunt
var link: Link
var player: Player
var hud: Hud
var grade: ShaderMaterial
var opened := {}
var post_all := false
var crew: Crew
var since_told := 0.0
var told := {}


func argument(key: String, fallback := "") -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % key):
			return a.substr(key.length() + 3)
	return fallback


func _ready() -> void:
	bind_keys()
	Look.mode = argument("look", "baked")
	look = Look.new()
	add_child(look)
	hunt = Hunt.new()
	add_child(hunt)
	hunt.worked.connect(on_worked)
	player = Player.new()
	player.position = Vector3(7.5, 0.1, 0.4)
	player.yaw = 1.35
	player.items = hunt.things
	add_child(player)
	player.focused.connect(on_focus)
	add_grade()
	hud = Hud.new()
	add_child(hud)
	hud.resumed.connect(func() -> void: open_menu(false))
	hud.posting_chosen.connect(func(on: bool) -> void: post_all = on)
	hud.ps1_chosen.connect(set_ps1)
	hud.said.connect(on_said)
	crew = Crew.new()
	add_child(crew)
	crew.joined.connect(func(who: String) -> void: hud.add_line("", "%s is in the factory" % who))
	crew.departed.connect(func(who: String) -> void: hud.add_line("", "%s left" % who))
	if argument("port"):
		link = Link.new(argument("port").to_int())
		link.closed.connect(get_tree().quit)
		link.received.connect(on_message)
		add_child(link)
	var helper := "studio" if argument("shots") else argument("run")
	if helper in ["studio", "drill", "meet"]:
		var node: Node = load("res://scripts/%s.gd" % helper).new()
		node.main = self
		add_child(node)
	else:
		open_menu(true)


func bind_keys() -> void:
	for action: String in KEYS:
		InputMap.add_action(action)
		for key: Key in KEYS[action]:
			var event := InputEventKey.new()
			event.physical_keycode = key
			InputMap.action_add_event(action, event)


func add_grade() -> void:
	var canvas := CanvasLayer.new()
	var rect := ColorRect.new()
	grade = ShaderMaterial.new()
	grade.shader = load("res://shaders/grade.gdshader")
	grade.set_shader_parameter("ps1", 1.0 if Look.mode == "ps1" else 0.0)
	rect.material = grade
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(rect)
	add_child(canvas)


func set_ps1(on: bool) -> void:
	grade.set_shader_parameter("ps1", 1.0 if on else 0.0)
	RenderingServer.global_shader_parameter_set("ps1", 1.0 if on else 0.0)


func open_menu(on: bool) -> void:
	hud.menu.visible = on
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on else Input.MOUSE_MODE_CAPTURED


func on_focus(thing: Dictionary) -> void:
	hud.prompt.text = "" if thing.is_empty() else "E   %s" % thing.name
	var item: bool = not thing.is_empty() and thing.type == "item"
	RenderingServer.global_shader_parameter_set("focus_low", thing.low - Vector3.ONE * 0.03 if item else Vector3.ONE * 9999.0)
	RenderingServer.global_shader_parameter_set("focus_high", thing.high + Vector3.ONE * 0.03 if item else Vector3.ONE * 9999.0)


func inspect(on: bool) -> void:
	player.inspecting = on
	hud.paper.visible = on
	if on:
		opened = player.target
		hunt.inspect(opened)
		hud.show_thing(opened, 0.0)


func on_worked(thing: Dictionary, result: String, treasure: bool) -> void:
	if treasure:
		hud.announce("This is it. The treasure of the glassworks.")
	else:
		hud.announce("%s: worked, and empty." % thing.name)
	if link and post_all:
		link.send({"t": "post", "item": thing.id, "hash": thing.hash, "result": result})


func on_said(text: String) -> void:
	hud.add_line("You", text)
	if link:
		link.send({"t": "chat", "text": text})


func on_message(message: Dictionary) -> void:
	match message.get("t"):
		"chat":
			hud.add_line(String(message.get("who", "?")).left(24), String(message.get("text", "")).left(240))
		"peer":
			crew.hear(message)
		"left":
			crew.leave(String(message.get("id", "")))
		"notice":
			hud.announce(String(message.get("text", "")).left(120))


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if hud.entry.visible:
			hud.close_chat()
		elif hud.notebook.visible:
			hud.notebook.visible = false
		elif player.inspecting:
			inspect(false)
		else:
			open_menu(not hud.menu.visible)
	elif hud.menu.visible or hud.entry.visible:
		return
	elif event.is_action_pressed("inspect"):
		if player.inspecting:
			inspect(false)
		elif not player.target.is_empty():
			inspect(true)
	elif event.is_action_pressed("notebook"):
		hud.notebook.visible = not hud.notebook.visible
		if hud.notebook.visible:
			hud.pages.text = notes()
	elif event.is_action_pressed("talk"):
		hud.open_chat()
		get_viewport().set_input_as_handled()


func notes() -> String:
	var lines: PackedStringArray = []
	for id: String in hunt.read:
		if hunt.by_id.has(id):
			lines.append("%s\n     %s, %s" % [hunt.by_id[id].text, hunt.by_id[id].name, hunt.by_id[id].room])
	return "\n\n".join(lines) if lines else "Nothing yet. Look for notes, graffiti and scrawls on the walls."


func tell(delta: float) -> void:
	since_told += delta
	if not link or since_told < 0.2:
		return
	var p := player.global_position
	var shown := {"t": "pos", "p": [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)], "yaw": snappedf(player.body.rotation.y, 0.01),
		"s": Crew.STATES.find(player.shown), "v": snappedf(Vector2(player.velocity.x, player.velocity.z).length(), 0.1)}
	if shown == told and since_told < 3.0:
		return
	since_told = 0.0
	told = shown
	link.send(shown)


func _process(delta: float) -> void:
	tell(delta)
	var camera := get_viewport().get_camera_3d()
	if camera:
		look.adapt(camera.global_position, delta)
	player.held = hud.busy()
	hud.corner.text = "%d of %d items worked" % [hunt.results.size(), hunt.world.items.size()]
	if hunt.active:
		hud.corner.text += "\n%s  %d %%" % [hunt.by_id[hunt.active].name, hunt.progress(hunt.active) * 100.0]
	if player.inspecting and opened.type == "item":
		var share := hunt.progress(opened.id)
		hud.bar.value = share
		if share < 1.0:
			hud.verdict.text = "Working it on one core. You can walk away; it keeps going."
		elif hunt.is_treasure(hunt.results.get(opened.id, "")):
			hud.verdict.text = "This is the treasure."
		else:
			hud.verdict.text = "Worked. Nothing hidden here."
