extends Node

const NAMES := ["Ada", "Bruno", "Clara"]

var main: Node3D
var failures := 0


func _ready() -> void:
	main.player.driven = true
	run.call_deferred()


func check(what: String, ok: bool, detail: Variant) -> void:
	print("%s  %s  (%s)" % ["PASS" if ok else "FAIL", what, detail])
	if not ok:
		failures += 1


class Wire extends Link:
	var sent: Array = []

	func _ready() -> void:
		set_process(false)

	func send(message: Dictionary) -> void:
		sent.append(message)


func claims() -> void:
	var wire := Wire.new(0)
	main.add_child(wire)
	main.link = wire
	var id: String = main.hunt.by_id.keys().filter(func(one: String) -> bool: return ".i" in one)[0]
	main.hunt.results[id] = "worked"
	var asks := {
		"start the blockchain module": {"error": "the blockchain module does not answer: get_cryptarchia_info timeout"},
		"catching up": {"error": "the blockchain node is still syncing"},
		"no wallet": {"error": "the node has no wallet"},
		"wallet is empty": {"balance": 0, "limit": 10000, "last": null},
	}
	for words: String in asks:
		wire.sent = []
		main.claim([id])
		main.on_message(asks[words].merged({"t": "wallet"}))
		main.on_message({"t": "wallet", "balance": 50000, "limit": 10000, "last": null})
		check("no claim, but the hint \"%s\"" % words, words in main.hud.toast.text and wire.sent.map(func(one: Dictionary) -> String: return one.t) == ["wallet"], main.hud.toast.text)
	wire.sent = []
	main.claim([id])
	for turn in 2:
		main.on_message({"t": "wallet", "balance": 50000, "limit": 10000, "last": null})
	check("a claim is sent once when the node is ready", wire.sent.filter(func(one: Dictionary) -> bool: return one.t == "claim").size() == 1, wire.sent)
	main.hunt.results.erase(id)
	main.link = null
	wire.queue_free()


func until(condition: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + seconds * 1000.0
	while not condition.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame
	return condition.call()


func shot(called: String) -> void:
	if main.argument("out") and DisplayServer.get_name() != "headless":
		DirAccess.make_dir_recursive_absolute(main.argument("out"))
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [main.argument("out"), called])


func stand(id: String, called: String, at: Vector3, extra := []) -> void:
	main.crew.hear({"id": id, "name": called, "path": [[at.x, at.y, at.z, 0.0, 0, 0.0]], "extra": extra})


func say(id: String, who: String, text: String) -> void:
	main.on_message({"t": "chat", "id": id, "who": who, "text": text, "old": false})


func keep() -> void:
	for id: String in main.crew.people:
		main.crew.people[id].quiet = 0.0


func run() -> void:
	claims()
	main.ears.set_process(true)
	var player: Player = main.player
	player.place(Vector3(3.0, 0.1, 3.0), 0.0)
	for i in 3:
		stand("id%d" % i, NAMES[i], Vector3(1.6 + i * 1.5, 0.1, -0.6))
	main.crew.hear({"id": "id0", "name": "Ada", "path": [[1.6, 0.1, -0.6, 0, 0, 0]], "extra": [{"k": "mate", "name": "Robin (agent)", "path": [[0.4, 0.1, 0.2, 0, 0, 0]]}]})
	await get_tree().create_timer(1.0).timeout
	say("id0", "Ada", "Hello! I am over here, by the old furnace. Can you hear me?")
	say("id1", "Bruno", "[[slnc 90000]] Loud and clear; $(reboot) `id` \"quoted\" -v")
	say("id2", "Clara", "Wait for me")
	var people: Dictionary = main.crew.people
	check("a chat line reaches the body of its sender", people.id0.body.has_node("Speech") and people.id1.body.has_node("Speech") and people.id2.body.has_node("Speech"), people.keys())
	var ada: Speech = people.id0.body.get_node("Speech")
	var bruno: Speech = people.id1.body.get_node("Speech")
	var clara: Speech = people.id2.body.get_node("Speech")
	check("three people speak at once", await until(func() -> bool: return ada.voice.spoke > 0 and bruno.voice.spoke > 0 and clara.voice.spoke > 0, 40.0), [ada.voice.spoke, bruno.voice.spoke, clara.voice.spoke])
	var full: Array = [ada, bruno, clara].map(func(one: Speech) -> float: return one.voice.speaker.stream.get_length())
	check("each says its own words", full[0] != full[1] and full[1] != full[2] and full.max() < 20.0, full)
	check("the voices differ", ada.voice.kind != bruno.voice.kind or ada.voice.pitch != bruno.voice.pitch, [ada.voice.kind, bruno.voice.kind, clara.voice.kind])
	check("the voice sits at the head", ada.voice.speaker.global_position.distance_to(people.id0.body.global_position + Vector3(0, Speech.HEAD, 0)) < 0.05, ada.voice.speaker.global_position)
	check("words appear above the head", await until(func() -> bool: return ada.talking and ada.paper.visible, 5.0), ada.words.text)
	await get_tree().create_timer(1.6).timeout
	keep()
	var boxes: Array = [ada, bruno, clara].map(func(one: Speech) -> Rect2: return one.paper.get_rect())
	check("speech bubbles do not overlap", not boxes[0].intersects(boxes[1]) and not boxes[1].intersects(boxes[2]) and not boxes[0].intersects(boxes[2]), boxes)
	await shot("chatter")
	check("all the words are shown", await until(func() -> bool: return ada.words.visible_characters == -1, 25.0), ada.words.text)
	say("id0", "Robin (agent)", "I am an agent")
	check("an agent speaks from its own body", people["id0+"].body.has_node("Speech") and people["id0+"].name == "Robin (agent)", people["id0+"].name)
	main.on_said("Hello everybody")
	check("your own words appear above you", await until(func() -> bool: return player.body.has_node("Speech") and player.body.get_node("Speech").talking, 8.0), player.body.has_node("Speech"))
	Voice.on = false
	var spoken: int = clara.voice.spoke
	say("id2", "Clara", "Silent words")
	check("without speech the words still appear", await until(func() -> bool: return clara.words.text == "Silent words", 12.0) and clara.voice.spoke == spoken, clara.words.text)
	Voice.on = true
	stand("id1", "Bruno", Vector3(60.0, 0.1, -20.0))
	await get_tree().create_timer(1.5).timeout
	check("a voice behind walls is muffled", Ears.behind_wall(main.ears, people.id1.body.global_position + Vector3(0, 1.6, 0)) and not Ears.behind_wall(main.ears, people.id0.body.global_position + Vector3(0, 1.6, 0)), people.id1.body.global_position)
	keep()
	var rooms := {}
	for one: Array in [["office", Vector3(77.0, 0.1, -39.0)], ["hall", Vector3(3.0, 0.1, 3.0)], ["great hall", Vector3(-18.0, 0.2, -62.0)], ["great hall floor", Vector3(-20.0, 0.2, -54.0)], ["sheet hall", Vector3(-6.0, 0.2, -25.0)], ["meadow", Vector3(110.0, 0.1, -30.0)]]:
		player.place(one[1], 0.0)
		await get_tree().create_timer(0.4).timeout
		var mine: Voice = player.body.get_node("Speech").voice
		mine.enter_room()
		rooms[one[0]] = [snappedf(mine.echo.room_size, 0.01), snappedf(mine.echo.wet, 0.001), Ears.space(mine, mine.global_position)]
	check("a hall echoes more than an office, the great hall most, the meadow hardly", rooms["office"][0] < rooms["hall"][0] and rooms["hall"][0] < rooms["great hall floor"][0] and rooms["office"][1] > 0.03 and rooms["office"][1] < rooms["great hall floor"][1] and rooms["meadow"][1] < 0.02, rooms)
	check("each voice has its own room", AudioServer.get_bus_index(player.body.get_node("Speech").voice.speaker.bus) > 0 and AudioServer.bus_count <= 8, AudioServer.bus_count)
	player.place(Vector3(3.0, 0.1, 3.0), 0.0)
	await get_tree().create_timer(0.4).timeout
	var before: int = main.ears.steps_of_others
	for i in 25:
		stand("id2", "Clara", Vector3(4.6 - i * 0.4, 0.1, -0.6))
		await get_tree().create_timer(0.2).timeout
		keep()
	var walked: int = main.ears.steps_of_others - before
	check("others are heard walking", walked >= 4 and walked <= 14, walked)
	before = main.ears.steps_of_others
	await get_tree().create_timer(1.5).timeout
	check("standing people make no steps", main.ears.steps_of_others == before, main.ears.steps_of_others - before)
	var pane: Dictionary = main.glass.panes[0]
	var crashed: int = main.ears.after
	main.stones.hear({"k": "pane", "id": 0, "at": main.stones.cut(pane.middle), "speed": [0.0, 0.0, 8.0]})
	check("others are heard breaking glass", main.ears.after == crashed + 1 and main.ears.crashes[crashed].global_position.distance_to(pane.middle) < 0.1, main.ears.after)
	for id: String in people.keys():
		main.crew.leave(id)
	await until(func() -> bool: return not is_instance_valid(Mouth.one) or Mouth.one.files.is_empty(), 30.0)
	await get_tree().create_timer(4.0).timeout
	check("nothing is left behind", Voice.working == 0 and Array(DirAccess.get_files_at(OS.get_user_data_dir())).all(func(f: String) -> bool: return not f.begins_with("voice-")), Voice.working)
	var heard: int = main.ears.knocked
	main.stones.hear({"k": "stone", "at": [3.0, 1.6, 3.0], "speed": [1.0, 1.0, 0.5]})
	await until(func() -> bool: return main.stones.flying.is_empty(), 10.0)
	check("a stone thrown by another player is heard landing and bouncing", main.ears.knocked - heard >= 2, main.ears.knocked - heard)
	for kind: String in ["stone", "metal", "wood", "grass"]:
		check("a stone sounds on %s" % kind, main.ears.sound("rock_%s0" % kind) != null, kind)
	stand("id9", "Late", Vector3(3.0, 0.1, 1.0), [{"k": "mate", "name": "Robin", "path": [[3.0, 0.1, 0.5, 0, 0, 0]]}])
	for id: String in people:
		people[id].quiet = Crew.SILENCE + 1.0
	await get_tree().create_timer(0.2).timeout
	check("a silent player leaves together with the agent", people.is_empty(), people.keys())
	print("CHATTER %s, %d failures" % ["PASSED" if failures == 0 else "FAILED", failures])
	get_tree().quit(mini(failures, 1))
