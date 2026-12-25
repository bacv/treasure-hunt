class_name Voice
extends Node

signal spoken(path: String)

const SPACE := 200

var speaker: AudioStreamPlayer3D
var queue: Array[String] = []
var busy := false
var thread: Thread
var tool := ""
var spoke := 0


func _ready() -> void:
	speaker = AudioStreamPlayer3D.new()
	speaker.unit_size = 7.0
	speaker.max_distance = 60.0
	speaker.max_db = 3.0
	speaker.position = Vector3(0, 1.6, 0)
	get_parent().add_child.call_deferred(speaker)
	tool = find()
	spoken.connect(play)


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


func say(text: String) -> void:
	queue.append(text.replace("\n", " ").left(400))
	if queue.size() > 5:
		queue.pop_front()
	next()


func next() -> void:
	if busy or queue.is_empty():
		return
	var text: String = queue.pop_front()
	busy = true
	if tool.is_empty():
		mumble(text)
		return
	var path := OS.get_user_data_dir().path_join("voice.wav")
	thread = Thread.new()
	thread.start(speak.bind(tool, text, path))


func speak(program: String, text: String, path: String) -> void:
	var words: PackedStringArray
	if program.get_file() == "say":
		words = ["-o", path, "--file-format=WAVE", "--data-format=LEI16@22050", "--", text]
	else:
		words = ["-v", "en-gb", "-s", "155", "-p", "38", "-w", path, "--", text]
	var result := OS.execute(program, words)
	(func() -> void: spoken.emit(path if result == 0 else "")).call_deferred()


func play(path: String) -> void:
	thread.wait_to_finish()
	var stream: AudioStreamWAV = AudioStreamWAV.load_from_file(path) if path else null
	if stream == null:
		busy = false
		next.call_deferred()
		return
	start(stream)


func start(stream: AudioStream) -> void:
	spoke += 1
	speaker.stream = stream
	speaker.play()
	await get_tree().create_timer(stream.get_length() + 0.3).timeout
	busy = false
	next()


func mumble(text: String) -> void:
	var rate := 16000
	var data := PackedByteArray()
	for letter in text.to_lower().left(160):
		var code := letter.unicode_at(0)
		var count := int(rate * (0.055 if letter != " " else 0.045))
		var pitch := 105.0 + (code * 37 % 60)
		for i in count:
			var t := float(i) / rate
			var shape := sin(PI * i / count)
			var v := 0.0 if letter in " .,!?'" else (sin(TAU * pitch * t) + 0.6 * sin(TAU * pitch * 3.0 * t) + 0.4 * sin(TAU * (500.0 + code * 13 % 900) * t)) * 0.25 * shape
			var n := int(clampf(v, -1, 1) * 30000)
			data.append(n & 0xff)
			data.append((n >> 8) & 0xff)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	start(stream)


func _exit_tree() -> void:
	if thread and thread.is_started():
		thread.wait_to_finish()
