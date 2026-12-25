class_name Voice
extends Node3D

signal made(stream: AudioStreamWAV)
signal began(text: String, seconds: float)

const MANY := 3
const WAITING := 4
const MUFFLED := 900.0
const CLEAR := 12000.0
const MAC := ["Samantha", "Daniel", "Karen", "Moira", "Tessa", "Rishi", "Fred"]
const LINUX := ["en-gb+m1", "en-us+f2", "en-gb+m3", "en-gb+f4", "en-us+m7", "en-us+f3", "en-gb+m5"]

static var on := true
static var working := 0

var speaker: AudioStreamPlayer3D
var queue: Array[Dictionary] = []
var busy := false
var thread: Thread
var tool := ""
var spoke := 0
var kind := 0
var pitch := 1.0
var words := ""
var look_again := 0.0
var behind := false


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
	queue.append({"text": text, "aloud": aloud})
	if queue.size() > WAITING:
		queue.pop_front()
	next()


func next() -> void:
	if busy or queue.is_empty():
		return
	var line: Dictionary = queue.pop_front()
	words = line.text
	busy = true
	if not on or not line.aloud or plain(words).is_empty() or working >= MANY:
		rest(clampf(words.length() / 14.0, 0.8, 12.0))
		return
	working += 1
	thread = Thread.new()
	thread.start(make.bind(plain(words), OS.get_user_data_dir().path_join("voice-%d-%d.wav" % [OS.get_process_id(), get_instance_id()])))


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
	spoke += 1
	speaker.stream = stream
	speaker.pitch_scale = pitch
	hear_walls()
	speaker.play()
	rest(stream.get_length() / pitch)


func rest(seconds: float) -> void:
	began.emit(words, seconds)
	await get_tree().create_timer(seconds + 0.3).timeout
	busy = false
	next()


func _physics_process(delta: float) -> void:
	look_again -= delta
	if speaker.playing and look_again < 0.0:
		hear_walls()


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
