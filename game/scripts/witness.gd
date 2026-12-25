extends Node

var main: Node3D
var heard: Array[String] = []


func _ready() -> void:
	if main.argument("role") != "Bruno":
		main.open_menu(true)
		return
	main.link.received.connect(func(message: Dictionary) -> void:
		if message.get("t") == "chat":
			heard.append("%s: %s" % [message.who, message.text]))
	run.call_deferred()


func run() -> void:
	var first := Vector3.INF
	var far := 0.0
	var end := Time.get_ticks_msec() + 200000
	while Time.get_ticks_msec() < end:
		await get_tree().create_timer(0.5).timeout
		for id: String in main.crew.people:
			var one: Dictionary = main.crew.people[id]
			if "(agent)" in one.name:
				if first == Vector3.INF:
					first = one.body.position
					print("WITNESS sees %s at %s" % [one.name, first])
				far = maxf(far, one.body.position.distance_to(first))
		if far > 5.0 and heard.any(func(t: String) -> bool: return "(agent)" in t) and main.glass.broken.size() > 0:
			break
	print("WITNESS agent walked %.1f m, broken panes %d, heard %s" % [far, main.glass.broken.size(), heard])
	print("%s  the other player sees and hears the agent and its broken window" % ("PASS" if far > 5.0 and heard and main.glass.broken.size() > 0 else "FAIL"))
