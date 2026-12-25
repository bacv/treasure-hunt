class_name Hud
extends CanvasLayer

const PAPER := Color(0.82, 0.76, 0.62)
const INK := Color(0.13, 0.10, 0.08)
const PALE := Color(0.93, 0.91, 0.84)

signal resumed
signal freed
signal claimed(ids: Array)
signal said(text: String)
signal name_chosen(called: String)

var prompt: Label
var paper: PanelContainer
var title: Label
var writing: Label
var bar: ProgressBar
var verdict: Label
var banner: VBoxContainer
var agent_row: HBoxContainer
var agent_text: LineEdit
var corner: Label
var compass: Label
var toast: Label
var notebook: PanelContainer
var pages: Label
var roll: ScrollContainer
var menu: PanelContainer
var claims: VBoxContainer
var purse: Label
var settings: Settings
var controls := {}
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
	compass = label(18, PALE)
	compass.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 18)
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
		node.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		node.add_theme_constant_override("outline_size", 5)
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
	var leave := label(14, Color(INK, 0.7), inside)
	leave.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	leave.text = "E or walk on to close"


func build_notebook() -> void:
	notebook = sheet(PAPER)
	var inside := column(notebook, 16)
	var heading := label(28, INK, inside)
	heading.text = "Notebook"
	roll = ScrollContainer.new()
	roll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	inside.add_child(roll)
	pages = label(18, INK, roll)
	pages.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	pages.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pages.custom_minimum_size = Vector2(560, 0)
	claims = column(inside, 4)
	purse = label(14, Color(INK, 0.75), inside)
	purse.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	purse.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	purse.custom_minimum_size = Vector2(560, 0)
	var sunlight := label(15, Color(INK, 0.7), inside)
	sunlight.text = "Late afternoon. The sun stands in the south-west."


func list_claims(worked: Array) -> void:
	roll.custom_minimum_size = Vector2(580, minf(pages.get_minimum_size().y + 4.0, 200.0 if worked else 440.0))
	for old in claims.get_children():
		old.queue_free()
	if worked.is_empty():
		return
	var heading := label(20, INK, claims)
	heading.text = "Worked things"
	var about := label(14, Color(INK, 0.75), claims)
	about.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.custom_minimum_size = Vector2(560, 0)
	about.text = "Choose what to claim: some, all or none. Every claim costs gas, and only the channel shows whether you were right."
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(560, minf(30.0 * worked.size(), 210.0))
	claims.add_child(scroll)
	var rows := column(scroll, 2)
	var chosen := {}
	var send := Button.new()
	var count := func() -> void:
		send.text = "Send %d claim%s" % [chosen.size(), "" if chosen.size() == 1 else "s"]
		send.disabled = chosen.is_empty()
	for one: Dictionary in worked:
		if one.state != "worked":
			var line := label(16, INK, rows)
			line.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			line.text = "%s: %s" % [one.name, {"sent": "claim sent", "empty": "not the treasure", "treasure": "THE TREASURE"}[one.state]]
			continue
		var box := CheckBox.new()
		box.text = one.name
		for state: String in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color", "font_focus_color"]:
			box.add_theme_color_override(state, INK)
		box.toggled.connect(func(on: bool) -> void:
			if on:
				chosen[one.id] = true
			else:
				chosen.erase(one.id)
			count.call())
		rows.add_child(box)
	count.call()
	send.pressed.connect(func() -> void:
		claimed.emit(chosen.keys())
		for each: Node in rows.get_children():
			if each is CheckBox and each.button_pressed:
				each.disabled = true
				each.text += ": claim sent"
				each.set_pressed_no_signal(false)
		chosen.clear()
		count.call())
	claims.add_child(send)


func build_menu() -> void:
	menu = sheet(Color(0.07, 0.085, 0.075, 0.94))
	var inside := column(menu, 12)
	var heading := label(38, PALE, inside)
	heading.text = "Glassworks"
	var goal := label(16, PALE, inside)
	goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	goal.custom_minimum_size = Vector2(520, 0)
	goal.text = "One thing in this factory hides the treasure. A few of the notes and graffiti describe it: they begin with \"Treasure:\". The others are only scribbles. Inspect a thing, and your computer works on it. Then you decide whether to claim it. Every claim costs gas, and only then you learn whether you were right. Everyone in the factory is looking for the same one."
	network = label(15, Color(PALE, 0.75), inside)
	network.text = "Playing alone. Start from Basecamp to play with others."
	called = LineEdit.new()
	called.placeholder_text = "Your name"
	called.max_length = 24
	called.text_submitted.connect(func(text: String) -> void: name_chosen.emit(text))
	called.focus_exited.connect(func() -> void: name_chosen.emit(called.text))
	inside.add_child(called)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 8)
	inside.add_child(grid)
	var quality := OptionButton.new()
	for each: String in ["Automatic", "Low", "Medium", "High"]:
		quality.add_item(each)
	quality.item_selected.connect(func(index: int) -> void: settings.put("quality", index))
	setting(grid, "quality", "Quality", quality)
	setting(grid, "volume", "Volume", slider("volume", 0.0, 1.0))
	setting(grid, "speech", "Read chat aloud", switch("speech"))
	setting(grid, "mouse", "Mouse speed", slider("mouse", 0.3, 2.5))
	setting(grid, "fullscreen", "Full screen (F11)", switch("fullscreen"))
	setting(grid, "ps1", "Old console look", switch("ps1"))
	setting(grid, "agent", "Let my AI agent join me (MCP)", switch("agent"))
	settings.changed.connect(show_setting)
	agent_row = HBoxContainer.new()
	agent_row.visible = false
	inside.add_child(agent_row)
	agent_text = LineEdit.new()
	agent_text.editable = false
	agent_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	agent_row.add_child(agent_text)
	var copy := Button.new()
	copy.text = "Copy command"
	copy.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(agent_text.text)
		copy.text = "Copied")
	agent_row.add_child(copy)
	var keys := label(15, Color(PALE, 0.75), inside)
	keys.text = "WASD move     Shift run     Space jump and climb\nE inspect     C claim     Q pick up a stone     Left click throw     Tab notebook     F lamp     T talk     Esc menu"
	for pair: Array in [["Play", func() -> void: resumed.emit()], ["I am stuck", func() -> void: freed.emit()], ["Leave", func() -> void: get_tree().quit()]]:
		var button := Button.new()
		button.text = pair[0]
		button.custom_minimum_size = Vector2(0, 44)
		var main_one: bool = pair[0] == "Play"
		for state: String in ["normal", "hover", "pressed", "focus"]:
			var style := StyleBoxFlat.new()
			style.set_corner_radius_all(3)
			style.bg_color = Color(0.80, 0.42, 0.16) if main_one else Color(0.17, 0.20, 0.18)
			if state == "hover":
				style.bg_color = style.bg_color.lightened(0.15)
			elif state == "pressed":
				style.bg_color = style.bg_color.darkened(0.2)
			elif state == "focus":
				style.draw_center = false
				style.set_border_width_all(2)
				style.border_color = PALE
			button.add_theme_stylebox_override(state, style)
		button.add_theme_color_override("font_color", PALE)
		button.pressed.connect(pair[1])
		inside.add_child(button)


func setting(grid: Node, key: String, text: String, control: Control) -> void:
	var caption := label(16, PALE, grid)
	caption.text = text
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(control)
	controls[key] = control


func slider(key: String, least: float, most: float) -> HSlider:
	var node := HSlider.new()
	node.min_value = least
	node.max_value = most
	node.step = 0.05
	node.custom_minimum_size = Vector2(280, 24)
	node.value_changed.connect(func(value: float) -> void: settings.put(key, value))
	return node


func switch(key: String) -> CheckButton:
	var node := CheckButton.new()
	node.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	node.toggled.connect(func(on: bool) -> void: settings.put(key, on))
	return node


func show_setting(key: String, value: Variant) -> void:
	var control: Control = controls[key]
	if control is OptionButton:
		control.select(value)
	elif control is HSlider:
		control.set_value_no_signal(value)
	else:
		control.set_pressed_no_signal(value)


func build_chat() -> void:
	var holder := column(self, 4)
	holder.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 24)
	holder.grow_vertical = Control.GROW_DIRECTION_BEGIN
	log_box = column(holder, 2)
	entry = LineEdit.new()
	entry.placeholder_text = "Say something: people near you hear it, everyone can read it"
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


func crown(heading: String, text: String) -> void:
	if banner == null:
		banner = VBoxContainer.new()
		banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
		banner.position.y = 90
		add_child(banner)
		var grand := label(44, Color(1.0, 0.86, 0.56), banner)
		grand.add_theme_color_override("font_outline_color", Color(0.10, 0.05, 0.02, 0.9))
		grand.add_theme_constant_override("outline_size", 14)
		label(20, PALE, banner)
	banner.get_child(0).text = heading
	banner.get_child(1).text = text
	banner.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(banner, "modulate:a", 1.0, 1.2)
	tween.tween_interval(9.0)
	tween.tween_property(banner, "modulate:a", 0.0, 2.0)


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


func turn_compass(yaw: float, place: String) -> void:
	var names := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	var at := roundi(fposmod(-rad_to_deg(yaw), 360.0) / 45.0)
	compass.text = "%s   ·   [%s]   ·   %s\n%s" % [names[(at + 7) % 8], names[at % 8], names[(at + 1) % 8], place.left(1).to_upper() + place.substr(1)]
