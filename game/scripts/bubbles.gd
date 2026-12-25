class_name Bubbles
extends CanvasLayer

const GAP := 6.0
const WIDE := 300.0
const EDGE := 8.0
const LETTER := 17

var shown: Array[Speech] = []


static func over(node: Node) -> Bubbles:
	var root := node.get_tree().root
	var found := root.get_node_or_null("Bubbles")
	if found:
		return found
	var made := Bubbles.new()
	made.name = "Bubbles"
	root.add_child(made)
	return made


static func card() -> PanelContainer:
	var paper := PanelContainer.new()
	paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.07, 0.06, 0.72)
	style.set_corner_radius_all(7)
	style.content_margin_left = 11
	style.content_margin_right = 11
	style.content_margin_top = 5
	style.content_margin_bottom = 6
	paper.add_theme_stylebox_override("panel", style)
	var text := Label.new()
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_theme_font_size_override("font_size", LETTER)
	text.add_theme_color_override("font_color", Color(1.0, 0.97, 0.88))
	paper.add_child(text)
	return paper


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	shown = shown.filter(func(one: Variant) -> bool: return is_instance_valid(one))
	if camera == null:
		return
	var from := camera.global_position
	var order := shown.duplicate()
	order.sort_custom(func(a: Speech, b: Speech) -> bool: return a.global_position.distance_squared_to(from) < b.global_position.distance_squared_to(from))
	var taken: Array[Rect2] = []
	var screen := get_viewport().get_visible_rect().size
	for one: Speech in order:
		var top: Vector3 = one.global_position + Vector3(0, Speech.WORDS, 0)
		var far := top.distance_to(from)
		one.paper.visible = one.talking and far < Speech.SIGHT and not camera.is_position_behind(top)
		if not one.paper.visible:
			continue
		var size: Vector2 = one.words.custom_minimum_size + Vector2(22, 11)
		one.paper.size = size
		var foot := camera.unproject_position(top)
		var box := Rect2(foot - Vector2(size.x / 2.0, size.y), size)
		for i in taken.size():
			for other in taken:
				if box.grow(GAP).intersects(other):
					box.position.y = other.position.y - size.y - GAP
		box.position = box.position.clamp(Vector2.ONE * EDGE, (screen - size - Vector2.ONE * EDGE).max(Vector2.ONE * EDGE))
		taken.append(box)
		one.paper.position = box.position
		one.paper.modulate.a = one.shine * clampf((Speech.SIGHT - far) / 6.0, 0.0, 1.0) * (0.45 if one.voice.behind else 1.0)
