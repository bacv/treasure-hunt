class_name Hud
extends CanvasLayer

const PAPER := Color(0.82, 0.76, 0.62)
const INK := Color(0.13, 0.10, 0.08)
const PALE := Color(0.93, 0.91, 0.84)

signal resumed
signal posting_chosen(all: bool)
signal ps1_chosen(on: bool)
signal quality_chosen(index: int)
signal said(text: String)
signal name_chosen(called: String)

var prompt: Label
var paper: PanelContainer
var title: Label
var writing: Label
var bar: ProgressBar
var verdict: Label
var corner: Label
var toast: Label
var notebook: PanelContainer
var pages: Label
var menu: PanelContainer
var posting: CheckButton
var ps1: CheckButton
var called: LineEdit
var network: Label
var log_box: VBoxContainer
var entry: LineEdit
var toast_left := 0.0


func _ready() -> void:
	layer = 2
	prompt = label(20, PALE)
	prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 80)
	corner = label(15, PALE)
	corner.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 22)
	corner.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	corner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	toast = label(24, PALE)
	toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 90)
	build_paper()
	build_notebook()
	build_menu()
	build_chat()


func label(size: int, colour: Color, to: Node = self) -> Label:
	var node := Label.new()
	node.add_theme_font_size_override("font_size", size)
	node.add_theme_color_override("font_color", colour)
	if colour == PALE:
		node.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
		node.add_theme_constant_override("shadow_outline_size", 6)
	node.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	node.grow_horizontal = Control.GROW_DIRECTION_BOTH
	to.add_child(node)
	return node


func sheet(colour: Color) -> PanelContainer:
	var node := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = colour
	style.set_content_margin_all(34)
	style.shadow_color = Color(0, 0, 0, 0.55)
	style.shadow_size = 26
	node.add_theme_stylebox_override("panel", style)
	node.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	node.grow_horizontal = Control.GROW_DIRECTION_BOTH
	node.grow_vertical = Control.GROW_DIRECTION_BOTH
	node.visible = false
	add_child(node)
	return node


func column(to: Node, gap: int) -> VBoxContainer:
	var node := VBoxContainer.new()
	node.add_theme_constant_override("separation", gap)
	to.add_child(node)
	return node


func build_paper() -> void:
	paper = sheet(PAPER)
	paper.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT, Control.PRESET_MODE_MINSIZE, 60)
	paper.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var inside := column(paper, 14)
	title = label(26, INK, inside)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	writing = label(19, INK, inside)
	writing.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	writing.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	writing.custom_minimum_size = Vector2(380, 0)
	bar = ProgressBar.new()
	bar.max_value = 1.0
	bar.step = 0.001
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(380, 10)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(INK, 0.18)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.55, 0.24, 0.10)
	bar.add_theme_stylebox_override("background", back)
	bar.add_theme_stylebox_override("fill", fill)
	inside.add_child(bar)
	verdict = label(15, INK, inside)
	verdict.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	verdict.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func build_notebook() -> void:
	notebook = sheet(PAPER)
	var inside := column(notebook, 16)
	var heading := label(28, INK, inside)
	heading.text = "Notebook"
	pages = label(18, INK, inside)
	pages.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	pages.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pages.custom_minimum_size = Vector2(560, 0)


func build_menu() -> void:
	menu = sheet(Color(0.07, 0.085, 0.075, 0.94))
	var inside := column(menu, 14)
	var heading := label(38, PALE, inside)
	heading.text = "Glassworks"
	network = label(15, Color(PALE, 0.75), inside)
	network.text = "Playing alone. Start from Basecamp to play with others."
	called = LineEdit.new()
	called.placeholder_text = "Your name"
	called.max_length = 24
	called.text_submitted.connect(func(text: String) -> void: name_chosen.emit(text))
	called.focus_exited.connect(func() -> void: name_chosen.emit(called.text))
	inside.add_child(called)
	posting = CheckButton.new()
	posting.text = "Post the work for every item I inspect to the channel"
	posting.toggled.connect(func(on: bool) -> void: posting_chosen.emit(on))
	inside.add_child(posting)
	ps1 = CheckButton.new()
	ps1.text = "Old console look"
	ps1.toggled.connect(func(on: bool) -> void: ps1_chosen.emit(on))
	inside.add_child(ps1)
	var row := HBoxContainer.new()
	var caption := label(16, PALE, row)
	caption.text = "Quality"
	var quality := OptionButton.new()
	quality.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for each: String in ["Automatic", "Low", "Medium", "High"]:
		quality.add_item(each)
	quality.item_selected.connect(func(index: int) -> void: quality_chosen.emit(index))
	row.add_child(quality)
	inside.add_child(row)
	var keys := label(15, Color(PALE, 0.75), inside)
	keys.text = "WASD move     Shift run     Space jump and climb\nE inspect     Tab notebook     T talk     Esc menu"
	for pair: Array in [["Play", func() -> void: resumed.emit()], ["Leave", func() -> void: get_tree().quit()]]:
		var button := Button.new()
		button.text = pair[0]
		button.custom_minimum_size = Vector2(0, 40)
		button.pressed.connect(pair[1])
		inside.add_child(button)


func build_chat() -> void:
	var holder := column(self, 4)
	holder.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 24)
	holder.grow_vertical = Control.GROW_DIRECTION_BEGIN
	log_box = column(holder, 2)
	entry = LineEdit.new()
	entry.placeholder_text = "Say something to everyone in the factory"
	entry.max_length = 240
	entry.custom_minimum_size = Vector2(420, 0)
	entry.visible = false
	entry.text_submitted.connect(func(text: String) -> void:
		close_chat()
		if not text.strip_edges().is_empty():
			said.emit(text.strip_edges()))
	holder.add_child(entry)


func open_chat() -> void:
	entry.visible = true
	entry.grab_focus()


func close_chat() -> void:
	entry.clear()
	entry.visible = false


func add_line(who: String, text: String) -> void:
	var line := label(16, PALE, log_box)
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.custom_minimum_size = Vector2(420, 0)
	line.text = "%s: %s" % [who, text] if who else text
	if log_box.get_child_count() > 7:
		log_box.get_child(0).queue_free()
	var fade := line.create_tween()
	fade.tween_interval(14.0)
	fade.tween_property(line, "modulate:a", 0.0, 2.0)
	fade.tween_callback(line.queue_free)


func announce(text: String) -> void:
	toast.text = text
	toast_left = 5.0


func show_thing(thing: Dictionary, share: float) -> void:
	paper.visible = true
	title.text = thing.name
	writing.text = thing.text
	bar.visible = thing.type == "item"
	verdict.visible = bar.visible
	bar.value = share


func _process(delta: float) -> void:
	toast_left = maxf(0.0, toast_left - delta)
	toast.modulate.a = clampf(toast_left, 0.0, 1.0)


func busy() -> bool:
	return menu.visible or notebook.visible or entry.visible
