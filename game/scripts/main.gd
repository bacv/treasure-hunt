extends Node3D

const KEYS := {
	"forward": [KEY_W, KEY_UP], "back": [KEY_S, KEY_DOWN], "left": [KEY_A, KEY_LEFT], "right": [KEY_D, KEY_RIGHT],
	"jump": [KEY_SPACE], "run": [KEY_SHIFT], "inspect": [KEY_E], "notebook": [KEY_TAB], "talk": [KEY_T, KEY_ENTER], "lamp": [KEY_F], "pick": [KEY_Q], "claim": [KEY_C],
}

const STATES := {"worked": "worked, not claimed", "sent": "claim sent", "empty": "not the treasure", "treasure": "the treasure"}

var places: Array = []
var purse := "Every claim costs gas."
var wanted: Array = []
var look: Look
var hunt: Hunt
var link: Link
var player: Player
var hud: Hud
var grade: ShaderMaterial
var opened := {}
var crew: Crew
var reveal: Reveal
var crowned := ""
var first_place := 1 << 30
var settings: Settings
var quality: Quality
var ears: Ears
var glass: Glass
var stones: Stones
var mcp: Mcp
var me := "me"
var mate: Mate
var lessons: Lessons
var since_told := 0.0


func argument(key: String, fallback := "") -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % key):
			return a.substr(key.length() + 3)
	return fallback


func _ready() -> void:
	places = JSON.parse_string(FileAccess.get_file_as_string("res://world/factory.json")).places
	bind_keys()
	DisplayServer.window_set_title("Glassworks")
	settings = Settings.new(not argument("shots") and not argument("run"))
	Look.mode = argument("look", "baked")
	look = Look.new()
	add_child(look)
	look.woods = Woods.new(look.site)
	look.add_child(look.woods)
	hunt = Hunt.new()
	add_child(hunt)
	hunt.asked.connect(on_asked)
	hunt.worked.connect(on_worked)
	hunt.judged.connect(on_judged)
	hunt.told.connect(func(thing: Dictionary) -> void: remember("Your team read %s in the %s: \"%s\"" % [thing.id, thing.room, thing.text]))
	player = Player.new()
	player.position = Vector3(7.5, 0.1, 0.4)
	player.yaw = 1.35
	player.items = hunt.things
	add_child(player)
	player.focused.connect(on_focus)
	add_grade()
	hud = Hud.new()
	hud.settings = settings
	add_child(hud)
	hud.resumed.connect(func() -> void: open_menu(false))
	hud.freed.connect(func() -> void:
		player.rescue()
		open_menu(false))
	player.edge = look.edge()
	hud.claimed.connect(claim)
	hud.name_chosen.connect(func(called: String) -> void:
		if link:
			link.send({"t": "name", "name": called}))
	hud.said.connect(on_said)
	crew = Crew.new()
	add_child(crew)
	crew.joined.connect(func(who: String) -> void:
		Mouth.wake(self)
		hud.add_line("", "%s is in the factory" % who))
	crew.departed.connect(func(who: String) -> void: hud.add_line("", "%s left" % who))
	if argument("port"):
		link = Link.new(argument("port").to_int())
		link.closed.connect(get_tree().quit)
		link.received.connect(on_message)
		add_child(link)
	quality = Quality.new()
	quality.main = self
	add_child(quality)
	ears = Ears.new()
	ears.main = self
	add_child(ears)
	glass = Glass.new()
	glass.main = self
	add_child(glass)
	stones = Stones.new()
	stones.main = self
	add_child(stones)
	crew.acted.connect(stones.hear)
	lessons = Lessons.new()
	lessons.main = self
	add_child(lessons)
	settings.changed.connect(on_setting)
	settings.values.quality = ["automatic", "low", "medium", "high"].find(argument("quality", "high")) if argument("quality") or argument("shots") else settings.values.quality
	settings.values.agent = settings.values.agent or argument("agent") != "" and argument("agent").get_slice(":", 1) in [argument("role"), argument("agent")]
	settings.values.ps1 = settings.values.ps1 or Look.mode == "ps1"
	settings.announce()
	var helper := "studio" if argument("shots") else argument("run")
	if helper in ["studio", "drill", "meet", "walk", "spots", "hands", "solve", "roam", "nav", "smash", "backs", "pay", "witness", "verdict", "tour", "edges", "terrain", "tight", "soak", "prompts", "climb", "ticks", "chatter", "delay"]:
		if DisplayServer.get_name() == "headless":
			hush.call_deferred()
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


func on_setting(key: String, value: Variant) -> void:
	match key:
		"quality":
			quality.choose(value)
		"ps1":
			set_ps1(value)
		"agent":
			open_door(value)
		"mouse":
			player.turning = value
		"volume":
			AudioServer.set_bus_volume_db(0, linear_to_db(maxf(value, 0.0001)))
		"speech":
			Voice.on = value
		"fullscreen":
			if DisplayServer.get_name() != "headless" and not argument("shots") and not argument("run"):
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if value else DisplayServer.WINDOW_MODE_WINDOWED)


func open_door(on: bool) -> void:
	if on and mcp == null:
		var file := "user://agent.key"
		var key := FileAccess.get_file_as_string(file) if FileAccess.file_exists(file) else ""
		if key.length() < 32:
			key = Crypto.new().generate_random_bytes(20).hex_encode()
			var out := FileAccess.open(file, FileAccess.WRITE)
			out.store_string(key)
			out.close()
			FileAccess.set_unix_permissions(file, 0x180)
		mcp = Mcp.new(argument("agent", str(Mcp.PORT)).to_int(), key)
		mcp.main = self
		add_child(mcp)
		hud.agent_text.text = mcp.command()
	elif not on and mcp:
		mcp.queue_free()
		mcp = null
		if mate:
			mate.queue_free()
			mate = null
	hud.agent_row.visible = on


func remember(text: String) -> void:
	if mate:
		mate.note({"text": text})


func set_ps1(on: bool) -> void:
	grade.set_shader_parameter("ps1", 1.0 if on else 0.0)
	RenderingServer.global_shader_parameter_set("ps1", 1.0 if on else 0.0)


func open_menu(on: bool) -> void:
	hud.menu.visible = on
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on else Input.MOUSE_MODE_CAPTURED


func on_focus(thing: Dictionary) -> void:
	var item: bool = not thing.is_empty() and thing.type == "item"
	RenderingServer.global_shader_parameter_set("focus_low", thing.low - Vector3.ONE * 0.03 if item else Vector3.ONE * 9999.0)
	RenderingServer.global_shader_parameter_set("focus_high", thing.high + Vector3.ONE * 0.03 if item else Vector3.ONE * 9999.0)


func mark(thing: Dictionary) -> String:
	if hunt.results.has(thing.id):
		return "   (%s)" % STATES[hunt.results[thing.id]]
	return "   (read)" if hunt.read.has(thing.id) else ""


func inspect(on: bool) -> void:
	player.inspecting = on
	hud.paper.visible = on
	if on:
		opened = player.target
		hunt.inspect(opened)
		lessons.did("read" if opened.type == "hint" else "inspect")
		hud.show_thing(opened, 0.0)


func on_asked(thing: Dictionary) -> void:
	if link:
		link.send({"t": "inspect", "item": thing.hash})


func on_worked(thing: Dictionary) -> void:
	hud.announce("%s: worked. Claim it if you think it is the treasure." % thing.name)
	remember("%s (%s) is worked. Whether it is the treasure shows only after your teammate sends a claim, which costs gas." % [thing.name, thing.id])


func on_judged(thing: Dictionary, treasure: bool) -> void:
	if treasure:
		show_treasure(thing, true)
		remember("%s (%s) IS THE TREASURE. The channel has confirmed it." % [thing.name, thing.id])
	else:
		remember("%s (%s) was claimed. It is not the treasure." % [thing.name, thing.id])


func claim(ids: Array) -> void:
	wanted = ids.filter(func(id: String) -> bool: return hunt.results.get(id, "") == "worked")
	if wanted.is_empty() or link == null:
		return
	hud.announce("Asking your blockchain node.")
	link.send({"t": "wallet"})


func settle(message: Dictionary) -> void:
	if wanted.is_empty():
		return
	var why := missing(message)
	if why:
		wanted = []
		hud.announce(why)
		hud.add_line("", "Nothing was sent or paid. " + why)
		remember("Your teammate tried to claim, but could not. " + why)
		return
	pay()


static func missing(message: Dictionary) -> String:
	var error := String(message.get("error", ""))
	if error == "no blockchain module":
		return ""
	if "syncing" in error:
		return "Your blockchain node is still catching up with the network. Try again a little later."
	if "no wallet" in error:
		return "Your blockchain node has no wallet yet. Claims are paid from it."
	if error:
		return "To claim, start the blockchain module in Logos Basecamp and try again."
	if int(message.get("balance", 0)) <= 0:
		return "Your wallet is empty. A claim needs a little money for gas."
	return ""


func pay() -> void:
	var ids := wanted.filter(func(id: String) -> bool: return hunt.results.get(id, "") == "worked")
	var hashes := ids.map(func(id: String) -> String: return hunt.by_id[id].hash)
	wanted = []
	if hashes.is_empty():
		return
	link.send({"t": "claim", "items": hashes})
	hud.announce("Paying for %d claim%s from your wallet." % [hashes.size(), "" if hashes.size() == 1 else "s"])
	lessons.did("claim")
	remember("Your teammate sent %d claims: %s" % [hashes.size(), ", ".join(ids)])


func wallet_line(message: Dictionary) -> String:
	if message.has("error"):
		return missing(message) if missing(message) else "Claims are free here."
	var cost := "The last one cost %d" % int(message.last) if message.get("last") else "A claim costs a small fee"
	return "%s, never more than %d. Your wallet has %d." % [cost, int(message.limit), int(message.balance)]


func open_notebook(on: bool) -> void:
	hud.notebook.visible = on
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on else Input.MOUSE_MODE_CAPTURED
	if on:
		hud.pages.text = notes()
		var worked := []
		for id: String in hunt.results:
			worked.append({"id": id, "name": "%s, %s" % [hunt.by_id[id].name, room_name(id)], "state": hunt.results[id]})
		hud.list_claims(worked)
		hud.purse.text = purse
		if link:
			link.send({"t": "wallet"})
		lessons.did("notebook")


func room_name(id: String) -> String:
	for one: Dictionary in hunt.world.items:
		if one.id == id:
			return hunt.world.rooms[one.room].name
	return ""


func show_treasure(thing: Dictionary, fresh: bool) -> void:
	if reveal:
		return
	reveal = Reveal.new(thing, fresh)
	add_child(reveal)


func on_said(text: String) -> void:
	hud.add_line("You", text)
	Speech.of(player.body, me).say(text)
	lessons.did("talk")
	remember("Your teammate says: %s" % text)
	if link:
		link.send({"t": "chat", "text": text})


func on_message(message: Dictionary) -> void:
	match message.get("t"):
		"welcome":
			hunt.hear(message)
			me = String(message.get("me", me))
			for id: String in hunt.results:
				if hunt.results[id] == "treasure":
					show_treasure(hunt.by_id[id], false)
			hud.called.text = message.name
			hud.network.text = network(message.link)
			link.send({"t": "wallet"})
		"link":
			hud.network.text = network(message.state)
		"work", "done", "sent":
			hunt.hear(message)
		"wallet":
			purse = wallet_line(message)
			hud.purse.text = purse
			settle(message)
		"paid", "final", "unsent", "waiting":
			hunt.hear(message)
			if hunt.by_hash.has(message.item):
				var what: String = hunt.by_hash[message.item].name
				var news: String = {
					"paid": "%s: claim posted, you paid %d." % [what, int(message.get("fee", 0))],
					"final": "%s: your claim is final on the chain. The answer follows." % what,
					"waiting": "%s: your claim waits and is tried again. %s" % [what, String(message.get("why", "")).left(120)],
					"unsent": "%s: claim not sent. %s" % [what, String(message.get("why", "")).left(120)],
				}[message.t]
				hud.add_line("", news)
				remember(news)
			link.send({"t": "wallet"})
		"verdict":
			hunt.hear(message)
			if message.found and (message.mine or int(message.place) < first_place):
				first_place = mini(first_place, int(message.place))
				var who: String = "You" if message.mine else String(message.who).left(24)
				crowned = "%s found the treasure%s" % [who, " first" if message.place == 1 else ", as number %d" % message.place]
				hud.crown("The heart of the glassworks", crowned + ".")
			elif message.mine and not message.found:
				hud.add_line("", "Your claim is on the channel. It is not the treasure.")
		"chat":
			if message.get("old", false):
				return
			hud.add_line(String(message.get("who", "?")).left(24), String(message.get("text", "")).left(240))
			var one := crew.speaker(String(message.get("id", "")), String(message.get("who", "")))
			if not one.is_empty():
				Speech.of(one.body, String(message.id) + ("+" if one.name.ends_with("(agent)") else "")).say(String(message.get("text", "")))
			remember("%s, another player, says: %s" % [String(message.get("who", "?")).left(24), String(message.get("text", "")).left(240)])
		"peer":
			crew.hear(message)
		"left":
			crew.leave(String(message.get("id", "")))
		"notice":
			hud.announce(String(message.get("text", "")).left(120))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F11:
		settings.put("fullscreen", not settings.values.fullscreen)
	elif event.is_action_pressed("ui_cancel"):
		if hud.entry.visible:
			hud.close_chat()
		elif hud.notebook.visible:
			open_notebook(false)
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
	elif player.inspecting and ["forward", "back", "left", "right"].any(func(way: String) -> bool: return event.is_action_pressed(way)):
		inspect(false)
	elif event.is_action_pressed("pick"):
		stones.pick_up()
		lessons.did("pick")
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not player.inspecting:
		stones.aim()
		lessons.did("throw")
	elif event.is_action_pressed("claim") and player.inspecting and opened.type == "item":
		claim([opened.id])
	elif event.is_action_pressed("lamp"):
		player.lamp.visible = not player.lamp.visible
		lessons.did("lamp")
	elif event.is_action_pressed("notebook"):
		open_notebook(not hud.notebook.visible)
	elif event.is_action_pressed("talk"):
		hud.open_chat()
		get_viewport().set_input_as_handled()


func network(state: String) -> String:
	return "Network: %s" % state


func notes() -> String:
	var lines: PackedStringArray = []
	for id: String in hunt.read:
		if hunt.by_id.has(id):
			lines.append("%s\n     %s, %s" % [hunt.by_id[id].text, hunt.by_id[id].name, hunt.by_id[id].room])
	return "\n\n".join(lines) if lines else "Nothing yet. Look for notes, graffiti and scrawls on the walls."


func tell(delta: float) -> void:
	since_told += delta
	if not link or since_told < Link.STEP:
		return
	since_told = fmod(since_told, Link.STEP)
	var p := player.global_position
	var extra: Array = stones.news + (mate.share() if mate else [])
	stones.news = []
	link.tell([snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01), snappedf(player.body.rotation.y, 0.01),
		Crew.STATES.find(player.shown), snappedf(Vector2(player.velocity.x, player.velocity.z).length(), 0.1)], extra, crew.get("feed"))


func _process(delta: float) -> void:
	tell(delta)
	hud.turn_compass(player.yaw, place_at(player.global_position))
	var camera := get_viewport().get_camera_3d()
	if camera:
		look.adapt(camera.global_position, delta)
	player.held = hud.busy()
	hud.corner.text = "%d of %d things worked\n%d of %d notes read" % [hunt.results.size(), hunt.world.items.size(), hunt.read.size(), hunt.world.spots.size()]
	hud.corner.text += "\n%d stones" % stones.pocket
	if player.target.is_empty():
		hud.prompt.text = "Q   Pick up the stone" if not stones.near.is_empty() else ""
	else:
		hud.prompt.text = "E   %s%s%s" % [player.target.name, ", chalk %s" % player.target.chalk if player.target.has("chalk") else "", mark(player.target)]
	if hunt.active:
		hud.corner.text += "\n%s  %d %%" % [hunt.by_id[hunt.active].name, hunt.progress(hunt.active) * 100.0]
	if player.inspecting and opened.type == "item":
		var share := hunt.progress(opened.id)
		hud.bar.value = share
		if share < 1.0:
			hud.verdict.text = "Working it on one core. You can walk away; it keeps going." if link else "Start the game from Basecamp to work items."
		else:
			hud.verdict.text = {
				"worked": "Worked. Nobody can see from this whether it hides the treasure. Press C to send a claim, if you think it does. " + purse,
				"sent": "Your claim is sent. The answer comes from the channel.",
				"empty": "Claimed. It is not the treasure.",
				"treasure": "This is the treasure.",
			}[hunt.results.get(opened.id, "worked")]


func hush() -> void:
	ears.set_process(false)
	for sound: AudioStreamPlayer3D in find_children("*", "AudioStreamPlayer3D", true, false):
		sound.stop()


func halls() -> Array:
	var out: Array = hunt.world.rooms.filter(func(room: Dictionary) -> bool: return not room.outdoor)
	for place: Dictionary in places:
		if not "oof" in place.name:
			out.append({"name": place.name, "outdoor": false, "rect": [place.low[0] * 10, place.low[2] * 10, place.high[0] * 10, place.high[2] * 10]})
	return out


func place_at(p: Vector3) -> String:
	var yard := "Yard"
	for room: Dictionary in hunt.world.rooms:
		var r: Array = room.rect
		if p.x * 10 >= r[0] and p.x * 10 <= r[2] and p.z * 10 >= r[1] and p.z * 10 <= r[3]:
			if not room.outdoor:
				return room.name if p.y < room.height / 10.0 else "Roof of the %s" % room.name
	for place: Dictionary in places:
		var low := Vector3(place.low[0], place.low[1], place.low[2])
		if AABB(low, Vector3(place.high[0], place.high[1], place.high[2]) - low).has_point(p):
			return place.name
	if look.deep(p) > 0.05:
		return "forest"
	if p.distance_to(Vector3(12, 0, 22)) < 7.0:
		return "workers' resting place by the creek"
	if p.distance_to(Vector3(-30.5, 0, -84)) < 9.0:
		return "camp with the tent"
	return yard if p.z > 10.0 and p.z < 21.0 and p.x < 36.0 else "meadow round the factory"
