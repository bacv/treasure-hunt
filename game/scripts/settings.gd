class_name Settings
extends RefCounted

const FILE := "user://settings.cfg"

signal changed(key: String, value: Variant)

var values := {"volume": 0.8, "mouse": 1.0, "quality": 0, "ps1": false, "fullscreen": false, "speech": true, "agent": false}
var saved := true


func _init(persistent: bool) -> void:
	saved = persistent
	if not saved:
		return
	var file := ConfigFile.new()
	if file.load(FILE) != OK:
		return
	for key: String in values:
		var value: Variant = file.get_value("game", key, values[key])
		if typeof(value) == typeof(values[key]):
			values[key] = value


func put(key: String, value: Variant) -> void:
	values[key] = value
	changed.emit(key, value)
	if not saved:
		return
	var file := ConfigFile.new()
	for each: String in values:
		file.set_value("game", each, values[each])
	file.save(FILE)


func announce() -> void:
	for key: String in values:
		changed.emit(key, values[key])
