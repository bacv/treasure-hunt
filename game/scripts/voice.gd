class_name Voice
extends Node3D

signal made(stream: AudioStreamWAV)
signal began(text: String, seconds: float, from: float, to: float)

const MANY := 3
const ROOMS := 6
const WAITING := 12
const HEART := 3
const EMMA := 21
const GEORGE := 26
const MUFFLED := 900.0
const CLEAR := 12000.0
const MAC := ["Samantha", "Daniel", "Karen", "Moira", "Tessa", "Rishi", "Fred"]
const LINUX := ["en-gb+m1", "en-us+f2", "en-gb+m3", "en-gb+f4", "en-us+m7", "en-us+f3", "en-gb+m5"]

static var on := true
static var working := 0
static var turn := 0

var speaker: AudioStreamPlayer3D
var queue: Array[Dictionary] = []
var busy := false
var thread: Thread
var tool := ""
var spoke := 0
var made_so_far := 0
var kind := 0
var tone := 1.0
var natural := HEART
var line := {}
var pitch := 1.0
var look_again := 0.0
var behind := false
var echo: AudioEffectReverb
var measure_in := 0.0


func _init() -> void:
	tool = find()
	speaker = AudioStreamPlayer3D.new()
	speaker.unit_size = 6.0
	speaker.max_distance = 55.0
	speaker.max_db = 3.0
	speaker.attenuation_filter_db = -36.0
	speaker.attenuation_filter_cutoff_hz = CLEAR
	add_child(speaker)
	made.connect(play)


func choose(who: String) -> void:
	var number := absi(hash(who))
	kind = number % MAC.size()
	pitch = 0.93 + float(number / 7 % 15) * 0.01
	natural = [HEART, EMMA, GEORGE][number / 105 % 3]
	tone = 0.97 + float(number / 315 % 7) * 0.01


func find() -> String:
	var wanted := OS.get_environment("GLASSWORKS_VOICE")
	if wanted:
		return wanted
	var names := ["say"] if OS.get_name() == "macOS" else ["espeak-ng", "espeak"]
	for folder: String in OS.get_environment("PATH").split(":") + PackedStringArray(["/usr/bin", "/usr/local/bin", "/opt/homebrew/bin"]):
		for called: String in names:
			if FileAccess.file_exists(folder.path_join(called)):
				return folder.path_join(called)
	return ""


static func plain(text: String) -> String:
	for sign: String in ["[", "]", "<", ">", "|", "\\", "{", "}"]:
		text = text.replace(sign, " ")
	return text.strip_edges()


func say(text: String, aloud := true) -> void:
	var parts := sentences(text) if aloud and on and Mouth.ready_to_speak() else PackedStringArray([text])
	var from := 0
	for part in parts:
		var one := {"text": text, "part": part, "from": float(from) / text.length(), "aloud": aloud, "state": "plain"}
		from += part.length()
		one.to = float(from) / text.length()
		if aloud and on and Mouth.ready_to_speak():
			one.state = "asked"
			one.path = file()
			Mouth.one.ask(natural, plain(part), one.path, answered.bind(one))
		queue.append(one)
	while queue.size() > WAITING:
		queue.pop_front()
	next()


static func sentences(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	var part := ""
	for i in text.length():
		part += text[i]
		var ends := text[i] in ".!?" and (i + 1 == text.length() or text[i + 1] == " ")
		if part.length() > 24 and (ends or part.length() > 90 and text[i] in ",;:" or part.length() > 160 and text[i] == " "):
			out.append(part)
			part = ""
	if part:
		out.append(part)
	return out


func file() -> String:
	made_so_far += 1
	return OS.get_user_data_dir().path_join("voice-%d-%d-%d.wav" % [OS.get_process_id(), get_instance_id(), made_so_far])


func answered(fine: bool, one: Dictionary) -> void:
	one.state = "plain"
	if fine:
		var stream := AudioStreamWAV.load_from_file(one.path)
		if stream:
			one.stream = stream
			one.state = "made"
	next()


func next() -> void:
	if busy or queue.is_empty():
		return
	if queue[0].state == "asked":
		return
	line = queue.pop_front()
	busy = true
	if line.state == "made":
		sing(line.stream, tone)
		return
	if not on or not line.aloud or plain(line.part).is_empty() or working >= MANY:
		rest(clampf(line.part.length() / 14.0, 0.8, 12.0))
		return
	working += 1
	thread = Thread.new()
	thread.start(make.bind(plain(line.part), file()))


func make(text: String, path: String) -> void:
	var stream: AudioStreamWAV = null
	if tool:
		for words_for: PackedStringArray in orders(text, path):
			if OS.execute(tool, words_for) == 0 and FileAccess.file_exists(path):
				stream = AudioStreamWAV.load_from_file(path)
				break
		DirAccess.remove_absolute(path)
	if stream == null or stream.get_length() < 0.05:
		stream = mumble(text)
	(func() -> void: made.emit(stream)).call_deferred()


func orders(text: String, path: String) -> Array[PackedStringArray]:
	if tool.get_file() == "say":
		var form: PackedStringArray = ["-o", path, "--file-format=WAVE", "--data-format=LEI16@22050", "--", text]
		return [PackedStringArray(["-v", MAC[kind]]) + form, form]
	var plainly: PackedStringArray = ["-s", "160", "-w", path, "--", text]
	return [PackedStringArray(["-v", LINUX[kind]]) + plainly, plainly]


func play(stream: AudioStreamWAV) -> void:
	thread.wait_to_finish()
	working -= 1
	sing(stream, pitch)


func sing(stream: AudioStreamWAV, height: float) -> void:
	spoke += 1
	speaker.stream = stream
	speaker.pitch_scale = height
	enter_room()
	hear_walls()
	speaker.play()
	rest(stream.get_length() / height)


func enter_room() -> void:
	turn = (turn + 1) % ROOMS
	var called := "Voice%d" % turn
	var bus := AudioServer.get_bus_index(called)
	if bus < 0:
		AudioServer.add_bus()
		bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, called)
		AudioServer.set_bus_send(bus, &"Master")
		AudioServer.add_bus_effect(bus, AudioEffectReverb.new())
	echo = AudioServer.get_bus_effect(bus, 0)
	speaker.bus = called
	fit_echo()


func fit_echo() -> void:
	measure_in = 0.5
	var camera := get_viewport().get_camera_3d()
	if camera == null or echo == null:
		return
	var space := Ears.space(self, global_position)
	var size := clampf((space.size - 2.5) / 26.0, 0.0, 1.0)
	var shut := clampf((space.closed - 0.45) / 0.5, 0.0, 1.0)
	var away := clampf(camera.global_position.distance_to(global_position) / 25.0, 0.0, 1.0)
	echo.room_size = lerpf(0.2, 0.9, sqrt(size))
	echo.damping = lerpf(0.65, 0.3, size)
	echo.spread = 1.0
	echo.hipass = 0.12
	echo.predelay_msec = clampf(space.size * 4.0, 15.0, 110.0)
	echo.predelay_feedback = 0.15
	echo.wet = shut * lerpf(0.12, 0.34, sqrt(size)) * lerpf(0.8, 1.5, away)
	echo.dry = lerpf(1.0, 0.75, shut * away)


func rest(seconds: float) -> void:
	began.emit(line.text, seconds, line.from, line.to)
	await get_tree().create_timer(seconds + (0.3 if line.to >= 0.999 else 0.05)).timeout
	busy = false
	next()


func _physics_process(delta: float) -> void:
	look_again -= delta
	if speaker.playing and look_again < 0.0:
		hear_walls()
	measure_in -= delta
	if speaker.playing and measure_in < 0.0:
		fit_echo()


func hear_walls() -> void:
	look_again = 0.2
	behind = Ears.behind_wall(self, global_position)
	speaker.attenuation_filter_cutoff_hz = MUFFLED if behind else CLEAR
	speaker.volume_db = -7.0 if behind else 0.0


func mumble(text: String) -> AudioStreamWAV:
	var rate := 16000
	var data := PackedByteArray()
	for letter in text.to_lower().left(160):
		var code := letter.unicode_at(0)
		var count := int(rate * (0.055 if letter != " " else 0.045))
		var tone := 105.0 + (code * 37 % 60)
		var quiet := letter in " .,!?'"
		for i in count:
			var t := float(i) / rate
			var v := 0.0 if quiet else (sin(TAU * tone * t) + 0.6 * sin(TAU * tone * 3.0 * t) + 0.4 * sin(TAU * (500.0 + code * 13 % 900) * t)) * 0.25 * sin(PI * i / count)
			var n := int(clampf(v, -1, 1) * 30000)
			data.append(n & 0xff)
			data.append((n >> 8) & 0xff)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	return stream


func _exit_tree() -> void:
	if thread and thread.is_started():
		thread.wait_to_finish()
		working -= 1
