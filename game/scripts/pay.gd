extends Node

var main: Node3D
var failed := false


func _ready() -> void:
	main.player.driven = true
	run.call_deferred()


func check(what: String, good: bool, seen: Variant) -> void:
	failed = failed or not good
	print("%s  %s (%s)" % ["PASS" if good else "FAIL", what, seen])


func until(test: Callable, limit: float) -> bool:
	var end := Time.get_ticks_msec() + limit * 1000.0
	while Time.get_ticks_msec() < end:
		if test.call():
			return true
		await get_tree().create_timer(0.2).timeout
	return test.call()


func told(text: String) -> bool:
	return main.hud.log_box.get_children().any(func(line: Node) -> bool: return line is Label and text in line.text)


func run() -> void:
	check("the module is there", await until(func() -> bool: return main.link != null, 20.0), main.link)
	if main.link == null:
		get_tree().quit(1)
		return
	check("the wallet is shown", await until(func() -> bool: return "Your wallet has" in main.purse, 40.0), main.purse)
	var thing: Dictionary = main.hunt.world.items[0]
	main.link.send({"t": "inspect", "item": main.hunt.by_id[thing.id].hash})
	check("the item is worked", await until(func() -> bool: return main.hunt.results.get(thing.id, "") == "worked", 90.0), thing.id)
	main.claim([thing.id])
	check("the claim is paid", await until(func() -> bool: return told("you paid"), 60.0), main.purse)
	check("the claim is final", await until(func() -> bool: return told("final on the chain"), 150.0), main.hunt.results.get(thing.id, ""))
	await until(func() -> bool: return "The last one cost" in main.purse, 20.0)
	check("the fee is known afterwards", "The last one cost" in main.purse, main.purse)
	print("PAY %s" % ("FAILED" if failed else "DONE"))
	get_tree().quit(1 if failed else 0)
