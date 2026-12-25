extends "res://scripts/solve.gd"

const AROUND := [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]
const NAMES := {"claimer": "Ada", "watcher": "Bruno"}
const WRONG := "It is not the treasure."

var lines: Array[String] = []
var crown_text := ""


func _process(_delta: float) -> void:
	for line: Node in main.hud.log_box.get_children():
		if line is Label and line.text and not line.text in lines:
			lines.append(line.text)


func told(text: String) -> bool:
	return lines.any(func(line: String) -> bool: return text in line)


func met(called: String) -> bool:
	return main.crew.people.values().any(func(one: Dictionary) -> bool: return one.name == called)


func shown() -> bool:
	return main.hud.banner != null and main.hud.banner.modulate.a > 0.5


func watch_crown(role: String) -> void:
	await until(shown, 3000.0)
	if shown():
		crown_text = main.hud.banner.get_child(1).text
		await shot("%s-crown" % role)


func card(thing: Dictionary, state: String, text: String, called: String) -> void:
	if not await reach(thing, AROUND):
		check("reaches %s" % thing.id, false, main.player.global_position)
		return
	check("the prompt of %s tells the answer" % thing.id, await until(func() -> bool: return state in main.hud.prompt.text, 10.0), main.hud.prompt.text)
	main.inspect(true)
	check("the card of %s tells the answer" % thing.id, await until(func() -> bool: return main.hud.verdict.text == text, 10.0), main.hud.verdict.text)
	await shot(called)
	main.inspect(false)


func claim(thing: Dictionary) -> bool:
	main.hunt.inspect(thing)
	var worked: bool = await until(func() -> bool: return main.hunt.results.get(thing.id, "") == "worked", 200.0)
	check("%s is worked" % thing.id, worked, main.hunt.results)
	if worked:
		main.claim([thing.id])
	return worked


func run() -> void:
	var role: String = main.argument("role")
	check("the module is there", await until(func() -> bool: return main.link != null and main.hud.called.text != "", 60.0), main.link)
	if main.link == null or not NAMES.has(role):
		get_tree().quit(1)
		return
	main.link.send({"t": "name", "name": NAMES[role]})
	check("nobody has found the treasure yet", main.crowned == "" and main.reveal == null, main.crowned)
	watch_crown(role)
	if role == "claimer":
		await pay_and_see()
	else:
		await see_the_other()
	print("VERDICT %s %s" % [role, "FAILED" if failures else "DONE"])
	get_tree().quit(1 if failures else 0)


func pay_and_see() -> void:
	if not main.hunt.by_hash.has(main.argument("treasure")):
		check("--treasure names a thing", false, main.argument("treasure"))
		return
	var treasure: Dictionary = main.hunt.by_hash[main.argument("treasure")]
	var others: Array = main.hunt.world.items.filter(func(item: Dictionary) -> bool: return item.hash != treasure.hash and main.hunt.by_hash[item.hash].name != treasure.name)
	var wrong: Dictionary = main.hunt.by_hash[others[0].hash]
	check("the wallet is shown", await until(func() -> bool: return "Your wallet has" in main.purse, 120.0), main.purse)
	check("the other player is here", await until(func() -> bool: return met(NAMES.watcher), 600.0), main.crew.people.size())
	check("stands at the thing", await reach(treasure, AROUND), main.player.global_position)
	if not await claim(treasure) or not await claim(wrong):
		return
	for thing: Dictionary in [treasure, wrong]:
		check("%s is paid" % thing.id, await until(func() -> bool: return told("%s: claim posted, you paid" % thing.name), 900.0), main.purse)
		check("%s is final" % thing.id, await until(func() -> bool: return told("%s: your claim is final" % thing.name), 1800.0), main.hunt.results.get(thing.id))
		if thing == treasure:
			check("the banner names me", await until(func() -> bool: return crown_text != "", 600.0) and crown_text == "You found the treasure first.", crown_text)
			check("the thing is the treasure", main.hunt.results.get(thing.id) == "treasure" and main.reveal != null, main.hunt.results)
			await card(thing, "(the treasure)", "This is the treasure.", "claimer-treasure")
	check("the wrong claim is answered", await until(func() -> bool: return told(WRONG), 600.0), lines.slice(-3))
	await shot("claimer-wrong")
	check("the wrong thing is empty", main.hunt.results.get(wrong.id) == "empty", main.hunt.results)
	await card(wrong, "(not the treasure)", "Claimed. It is not the treasure.", "claimer-empty")


func see_the_other() -> void:
	check("the other player is here", await until(func() -> bool: return met(NAMES.claimer), 600.0), main.crew.people.size())
	check("the banner names the other player", await until(func() -> bool: return crown_text != "", 3000.0) and crown_text == "%s found the treasure first." % NAMES.claimer, crown_text)
	check("nothing is given away about the place", main.reveal == null and not "treasure" in main.hunt.results.values(), main.hunt.results)
