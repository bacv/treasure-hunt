extends SceneTree

const FRAME := 1.0 / 60.0
const PACE := 2.6


func _init() -> void:
	run.call_deferred()


func place(t: float) -> float:
	return PACE * t


func trial(name: String, rate: float, every: float, stamped: bool, delays: Callable) -> Dictionary:
	var crew: Node3D = load(OS.get_environment("CREW") if OS.get_environment("CREW") else "res://scripts/crew.gd").new()
	root.add_child(crew)
	crew.set_process(false)
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var arrivals := []
	var batch := []
	var sent := 0.0
	var last := 0.0
	for i in int(60.0 * rate):
		var t := i / rate
		var one := [place(t), 0.0, 0.0, 0.0, 0, PACE]
		batch.append([one, (t + 5000.0) * 1000.0])
		if t - sent >= every - 0.001:
			last = maxf(last, t + delays.call(random))
			arrivals.append([last, batch])
			batch = []
			sent = t
	var next := 0
	var previous := 0.0
	var frames := 0
	var stalls := 0
	var run_of := 0
	var longest := 0
	var jump := 0.0
	var behind := 0.0
	var now := 0.0
	while now < 58.0:
		now += FRAME
		while next < arrivals.size() and arrivals[next][0] <= now:
			var sent_now: Array = arrivals[next][1].slice(-16)
			var message := {"id": "a", "name": "A", "path": sent_now.map(func(s: Array) -> Array: return s[0])}
			if stamped:
				message.times = sent_now.map(func(s: Array) -> float: return s[1])
			crew.hear(message)
			next += 1
		crew._process(FRAME)
		if crew.people.is_empty():
			continue
		var at: float = crew.people.a.body.position.x
		if now > 10.0:
			frames += 1
			var moved := at - previous
			if moved < PACE * FRAME * 0.25:
				stalls += 1
				run_of += 1
				longest = maxi(longest, run_of)
			else:
				run_of = 0
			jump = maxf(jump, absf(moved))
			behind += now - at / PACE
		previous = at
	crew.free()
	var out := {"stalled": 100.0 * stalls / frames, "longest": longest * FRAME, "step": jump, "behind": behind / frames}
	print("%-34s stalled %5.1f %%  longest %.2f s  biggest frame step %.3f m  behind %.2f s" % [name, out.stalled, out.longest, out.step, out.behind])
	return out


func stops() -> float:
	var crew: Node3D = load("res://scripts/crew.gd").new()
	root.add_child(crew)
	crew.set_process(false)
	var x := 0.0
	var over := 0.0
	var wrong := 0.0
	for i in 60 * 40:
		var now := i * FRAME
		var walking := fmod(now, 10.0) < 3.0
		if walking:
			x += PACE * FRAME
		if i % 4 == 0 and (walking or fmod(now, 10.0) < 3.2):
			crew.hear({"id": "a", "name": "A", "path": [[x, 0.0, 0.0, 0.0, 0, PACE if walking else 0.0]], "times": [now * 1000.0]})
		crew._process(FRAME)
		var at: float = crew.people.a.body.position.x
		over = maxf(over, at - x)
		if fmod(now, 10.0) > 6.0:
			wrong = maxf(wrong, absf(at - x))
	crew.free()
	print("walk and stop: overshoot %.3f m, rest error %.3f m" % [over, wrong])
	return over + wrong


func run() -> void:
	var lan := func(r: RandomNumberGenerator) -> float: return 0.005 + r.randf() * 0.02
	var rough := func(r: RandomNumberGenerator) -> float: return 0.05 + (r.randf() * 1.2 if r.randf() < 0.08 else r.randf() * 0.1)
	var failures := 0
	var a := trial("lan 20 Hz stamped", 20.0, 0.05, true, lan)
	var b := trial("lan 10 Hz stamped", 10.0, 0.1, true, lan)
	trial("lan 5 Hz unstamped, no batching", 5.0, 0.2, false, lan)
	trial("today: 5 Hz in 1.4 s batches", 5.0, 1.4, false, rough)
	trial("jittery 15 Hz stamped", 15.0, 0.066, true, rough)
	for one: Dictionary in [a, b]:
		if one.stalled > 1.0 or one.behind > 0.25 or one.step > 0.1:
			failures += 1
	if a.behind > 0.16:
		failures += 1
	if stops() > 0.3:
		failures += 1
	print("MOTION %s" % ("FAILED" if failures else "PASSED"))
	quit(1 if failures else 0)
