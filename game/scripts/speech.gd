class_name Speech
extends Node3D

const HEAD := 1.62
const WORDS := 2.18
const NEAR := 45.0
const SIGHT := 34.0
const HOLD := 2.6
const LONGEST := 240

var voice: Voice
var paper: PanelContainer
var words: Label
var fade: Tween
var shine := 0.0
var talking := false


static func of(body: Node3D, who: String) -> Speech:
	var found := body.get_node_or_null("Speech")
	if found:
		return found
	var made := Speech.new()
	made.name = "Speech"
	body.add_child(made)
	made.voice.choose(who)
	return made


static func clean(text: String) -> String:
	var out := ""
	for letter in text.left(LONGEST):
		var code := letter.unicode_at(0)
		out += " " if code < 32 or code == 127 else letter
	while "  " in out:
		out = out.replace("  ", " ")
	return out.strip_edges()


func _init() -> void:
	voice = Voice.new()
	voice.position = Vector3(0, HEAD, 0)
	voice.began.connect(show_words)
	ready.connect(func() -> void: Mouth.wake(self))
	add_child(voice)
	paper = Bubbles.card()
	paper.visible = false
	words = paper.get_child(0)


func _ready() -> void:
	var over := Bubbles.over(self)
	over.add_child(paper)
	over.shown.append(self)


func _exit_tree() -> void:
	if is_instance_valid(paper):
		paper.queue_free()


func say(text: String) -> void:
	text = clean(text)
	if text:
		voice.say(text, audible())


func audible() -> bool:
	var camera := get_viewport().get_camera_3d()
	return camera != null and camera.global_position.distance_to(global_position) < NEAR


func show_words(text: String, seconds: float, from: float, to: float) -> void:
	if fade:
		fade.kill()
	var font := words.get_theme_font("font")
	var wide := minf(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, Bubbles.LETTER).x + 2.0, Bubbles.WIDE)
	var lines := ceilf(font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, wide, Bubbles.LETTER).y / font.get_height(Bubbles.LETTER) - 0.05)
	words.custom_minimum_size = Vector2(wide, lines * (font.get_height(Bubbles.LETTER) + words.get_theme_constant("line_spacing")))
	words.text = text
	reveal(from)
	talking = true
	shine = 1.0
	fade = create_tween()
	fade.tween_method(reveal, from, to, maxf(0.2, seconds * 0.92))
	fade.tween_interval(HOLD + text.length() * 0.025)
	fade.tween_property(self, "shine", 0.0, 0.6)
	fade.tween_callback(func() -> void: talking = false)


func reveal(share: float) -> void:
	var end := words.text.find(" ", int(share * words.text.length()))
	words.visible_characters = -1 if end < 0 or share >= 1.0 else end
