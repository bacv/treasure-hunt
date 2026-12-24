class_name Hunt
extends Node3D

const WorldGen := preload("res://scripts/gen/world_gen.gd")
const Hints := preload("res://scripts/gen/hints.gd")
const Catalog := preload("res://scripts/gen/catalog.gd")
const Worker := preload("res://scripts/pow/worker.gd")
const SAVE := "user://hunt.json"
const INKS := [Color(0.80, 0.16, 0.30), Color(0.88, 0.86, 0.78), Color(0.90, 0.62, 0.10), Color(0.25, 0.62, 0.66)]

signal worked(item: Dictionary, result: String, treasure: bool)
signal learned(text: String)

var world: Dictionary
var pack: Dictionary
var worker: Worker
var things: Array[Dictionary] = []
var by_id := {}
var results := {}
var read := {}
var active := ""


func _ready() -> void:
	world = WorldGen.generate(WorldGen.DEFAULT_SEED)
	pack = JSON.parse_string(FileAccess.get_file_as_string("res://hunt.json"))
	if pack.world != WorldGen.digest(world):
		push_error("the hunt pack belongs to another world")
	worker = Worker.new()
	for item: Dictionary in world.items:
		add_item(item)
	for spot: Dictionary in world.spots:
		add_spot(spot)
	restore()


func _exit_tree() -> void:
	worker.stop()


func add_item(item: Dictionary) -> void:
	var a: Array = WorldGen.footprint(item)
	var low := Vector3(a[0], item.pos[1], a[1]) / 10.0
	var high := Vector3(a[2], item.pos[1] + item.size[1], a[3]) / 10.0
	var thing := {
		"id": item.id, "type": "item", "low": low, "high": high, "hash": item.hash,
		"name": "%s %s" % [String(item.colour).capitalize(), Catalog.KINDS[item.kind].noun],
		"text": "%s. A chalk %s is drawn on it." % [String(Catalog.KINDS[item.kind].riddle).capitalize().left(1) + String(Catalog.KINDS[item.kind].riddle).substr(1), item.mark],
		"room": world.rooms[item.room].name,
	}
	things.append(thing)
	by_id[item.id] = thing


func add_spot(spot: Dictionary) -> void:
	var text: String = pack.hints.texts[spot.id]
	var outdoor: bool = world.rooms[spot.room].outdoor
	var at := WorldGen.metres(spot.pos)
	var turn: float = spot.yaw * PI / 2.0
	var out := Vector3(sin(turn), 0, cos(turn))
	var holder := Node3D.new()
	holder.rotation.y = turn
	add_child(holder)
	if outdoor:
		holder.position = at
		board(holder, Vector3(0, 0.55, 0), Vector3(0.10, 1.1, 0.10), Color(0.30, 0.22, 0.14))
		board(holder, Vector3(0, 1.25, 0), Vector3(1.5, 0.85, 0.05), Color(0.46, 0.36, 0.24))
		write(holder, text, Vector3(0, 1.25, 0.034), 1.35, 0.0028, INKS[1])
	elif spot.kind == "note":
		holder.position = at + out * 0.085
		board(holder, Vector3.ZERO, Vector3(0.46, 0.34, 0.006), Color(0.82, 0.76, 0.60))
		write(holder, text, Vector3(0, 0, 0.005), 0.40, 0.0011, Color(0.10, 0.08, 0.10))
	else:
		var big: bool = spot.kind == "graffiti"
		holder.position = at + out * 0.075 + Vector3(0, 0.35 if big else 0.1, 0)
		holder.rotation.z = (hash(spot.id) % 100 - 50) * 0.0012
		write(holder, text, Vector3.ZERO, 2.0 if big else 1.2, 0.0052 if big else 0.0030, INKS[hash(spot.id) % INKS.size()])
	var middle := at + (Vector3(0, 1.2, 0) if outdoor else Vector3.ZERO)
	var thing := {"id": spot.id, "type": "hint", "low": middle - Vector3(0.5, 0.4, 0.5), "high": middle + Vector3(0.5, 0.4, 0.5),
		"name": {"note": "Pinned note", "graffiti": "Graffiti", "tag": "Scrawl"}[spot.kind], "text": text, "room": world.rooms[spot.room].name}
	things.append(thing)
	by_id[spot.id] = thing


func paint(colour: Color) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/actor.gdshader")
	material.set_shader_parameter("tint", colour)
	return material


func board(to: Node3D, at: Vector3, size: Vector3, colour: Color) -> void:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.position = at
	node.material_override = paint(colour)
	to.add_child(node)


func write(to: Node3D, text: String, at: Vector3, width: float, pixel: float, colour: Color) -> void:
	var node := MeshInstance3D.new()
	var mesh := TextMesh.new()
	mesh.text = text
	mesh.depth = 0.0
	mesh.pixel_size = pixel
	mesh.font_size = 32
	mesh.width = width / pixel
	mesh.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	node.mesh = mesh
	node.position = at
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.material_override = paint(colour)
	to.add_child(node)


func inspect(thing: Dictionary) -> void:
	if thing.type == "hint":
		if not read.has(thing.id):
			read[thing.id] = true
			learned.emit(thing.text)
			save()
	elif not results.has(thing.id):
		active = thing.id
		worker.request(thing.hash, world.pow_iterations)


func progress(id: String) -> float:
	return 1.0 if results.has(id) else worker.progress(by_id[id].hash)


func is_treasure(result: String) -> bool:
	return Hints.is_treasure(pack.world, pack.commitment, result)


func _process(_delta: float) -> void:
	if active.is_empty():
		return
	var result := worker.result(by_id[active].hash)
	if result.is_empty():
		return
	var id := active
	active = ""
	results[id] = result
	save()
	worked.emit(by_id[id], result, is_treasure(result))
	for thing in things:
		if thing.type == "item" and not results.has(thing.id) and worker.progress(thing.hash) > 0.0:
			active = thing.id
			break


func save() -> void:
	var file := FileAccess.open(SAVE, FileAccess.WRITE)
	file.store_string(JSON.stringify({"world": pack.world, "results": results, "read": read.keys()}))


func restore() -> void:
	if not FileAccess.file_exists(SAVE):
		return
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	if saved is Dictionary and saved.get("world") == pack.world:
		results = saved.results
		for id: String in saved.read:
			read[id] = true
