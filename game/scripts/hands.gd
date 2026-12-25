extends Node

var main: Node3D
var failures := 0
var said: Array[String] = []


func _ready() -> void:
	main.hud.said.connect(func(text: String) -> void: said.append(text))
	main.open_menu(true)
	run.call_deferred()


func check(what: String, ok: bool, detail: Variant) -> void:
	print("%s  %s  (%s)" % ["PASS" if ok else "FAIL", what, detail])
	if not ok:
		failures += 1


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func key(code: Key, down: bool, letter := 0) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.unicode = letter
	event.pressed = down
	Input.parse_input_event(event)


func tap(code: Key, letter := 0) -> void:
	key(code, true, letter)
	await wait(0.12)
	key(code, false)
	await wait(0.25)


func hold(code: Key, seconds: float) -> void:
	key(code, true)
	await wait(seconds)
	key(code, false)
	await wait(0.5)


func click(control: Control) -> void:
	var at := get_viewport().get_final_transform() * control.get_global_transform_with_canvas() * (control.size / 2.0)
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = at
		event.global_position = at
		event.pressed = down
		Input.parse_input_event(event)
		await wait(0.15)


func turn(x: float, y: float) -> void:
	for i in 10:
		var event := InputEventMouseMotion.new()
		event.relative = Vector2(x, y) / 10.0
		event.screen_relative = event.relative
		event.position = Vector2(640, 360)
		Input.parse_input_event(event)
		await get_tree().process_frame


func button(text: String) -> Button:
	for node: Button in main.hud.menu.find_children("*", "Button", true, false):
		if node.text == text:
			return node
	return null


func run() -> void:
	var hud: Hud = main.hud
	var player: Player = main.player
	await wait(1.5)
	check("starts in the menu with a free mouse", hud.menu.visible and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, Input.mouse_mode)
	var before := player.global_position
	await hold(KEY_W, 0.8)
	check("does not walk while the menu is open", player.global_position.distance_to(before) < 0.1, player.global_position)
	await click(button("Play"))
	await wait(0.4)
	check("Play closes the menu and takes the mouse", not hud.menu.visible and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, Input.mouse_mode)
	var yaw := player.yaw
	await turn(300, 0)
	check("the mouse turns the view", absf(player.yaw - yaw) > 0.5, player.yaw - yaw)
	await turn(-300, 0)
	before = player.global_position
	await hold(KEY_W, 1.5)
	var walked := player.global_position - before
	check("W walks forward", walked.dot(-Basis(Vector3.UP, player.yaw).z) > 1.5, walked)
	before = player.global_position
	await hold(KEY_D, 1.0)
	check("D walks to the right", (player.global_position - before).dot(Basis(Vector3.UP, player.yaw).x) > 0.8, player.global_position - before)
	var top := 0.0
	key(KEY_SPACE, true)
	for i in 30:
		await get_tree().physics_frame
		top = maxf(top, player.global_position.y - before.y)
	key(KEY_SPACE, false)
	check("Space jumps", top > 0.4, top)
	await tap(KEY_F)
	check("F lights the lamp", player.lamp.visible, player.lamp.visible)
	await tap(KEY_F)
	check("F puts it out", not player.lamp.visible, player.lamp.visible)
	var note: Dictionary = main.hunt.by_id["r01.s0"]
	var middle: Vector3 = (note.low + note.high) / 2.0
	var angle: float = main.hunt.spots["r01.s0"][3] * PI / 2.0
	var out := Vector3(sin(angle), 0, cos(angle))
	player.place(Vector3(middle.x, 0.05, middle.z) + out * 1.0, atan2(out.x, out.z))
	await wait(0.6)
	check("shows what can be inspected", "Pinned note" in hud.prompt.text, hud.prompt.text)
	await tap(KEY_E)
	check("E opens the note", hud.paper.visible and hud.writing.text == note.text, hud.writing.text)
	await tap(KEY_E)
	check("E closes it", not hud.paper.visible, hud.paper.visible)
	var faced := player.yaw
	var named := []
	for turn: float in [0.0, -PI / 2.0, PI, PI / 2.0]:
		player.yaw = turn
		await wait(0.1)
		var ahead := Vector3.FORWARD.rotated(Vector3.UP, turn)
		var want: String = "E" if ahead.x > 0.5 else ("W" if ahead.x < -0.5 else ("S" if ahead.z > 0.5 else "N"))
		named.append("[%s]" % want in hud.compass.text)
	player.yaw = faced
	check("the compass names north, east, south and west", not false in named, hud.compass.text)
	await tap(KEY_E)
	await hold(KEY_S, 0.5)
	check("walking on closes it too", not hud.paper.visible, hud.paper.visible)
	await tap(KEY_TAB)
	check("Tab opens the notebook with the note", hud.notebook.visible and note.text in hud.pages.text, hud.pages.text.length())
	await tap(KEY_TAB)
	check("Tab closes it", not hud.notebook.visible, hud.notebook.visible)
	await tap(KEY_T)
	check("T opens the chat", hud.entry.visible, hud.entry.visible)
	before = player.global_position
	for letter in "wade":
		await tap(OS.find_keycode_from_string(letter.to_upper()), letter.unicode_at(0))
	check("typing goes to the chat, not to the legs", hud.entry.text == "wade" and player.global_position.distance_to(before) < 0.1, hud.entry.text)
	await tap(KEY_ENTER)
	check("Enter sends the line", said == (["wade"] as Array[String]) and not hud.entry.visible, said)
	player.place(Vector3(-16.6, 0.05, 6.1), PI / 2.0)
	await wait(0.3)
	key(KEY_W, true)
	for i in 120:
		await get_tree().physics_frame
		if player.state == "ladder":
			break
	key(KEY_W, false)
	var caught := player.state
	await hold(KEY_SPACE, 3.5)
	check("Space climbs the ladder to the top", caught == "ladder" and player.global_position.y > 3.2, "%s, height %.2f" % [caught, player.global_position.y])
	await wait(1.2)
	var above := player.global_position
	player.yaw = -PI / 2.0
	key(KEY_W, true)
	for i in 420:
		await get_tree().physics_frame
		if player.state == "ground" and player.global_position.y < 0.5:
			break
	key(KEY_W, false)
	check("walking off the top climbs down the ladder", above.y > 3.3 and player.global_position.y < 0.5 and player.global_position.x < -16.0, "%s to %s" % [above, player.global_position])
	player.yaw = PI / 2.0
	await hold(KEY_W, 0.6)
	await tap(KEY_ESCAPE)
	check("Esc opens the menu", hud.menu.visible and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, Input.mouse_mode)
	print("HANDS %s" % ["OK" if failures == 0 else "FAILED"])
	await click(button("Leave"))
	await wait(3.0)
	print("FAIL  Leave does not close the game")
	get_tree().quit(1)
