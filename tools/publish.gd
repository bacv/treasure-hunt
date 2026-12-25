extends SceneTree

const WorldGen := preload("res://scripts/gen/world_gen.gd")
const Hints := preload("res://scripts/gen/hints.gd")


func _init() -> void:
	var secret := OS.get_environment("HUNT_SECRET")
	if secret.length() < 32:
		printerr("HUNT_SECRET must be at least 32 characters")
		quit(1)
		return
	var world := WorldGen.generate(WorldGen.DEFAULT_SEED)
	var treasure := Hints.choose_treasure(world, secret)
	var texts: Dictionary = Hints.build(world, treasure, secret).pack.texts
	var lines: PackedStringArray = [world.seed, WorldGen.digest(world), WorldGen.item_by_id(world, treasure).hash]
	for spot: Dictionary in world.spots:
		lines.append(texts[spot.id])
	var file := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	file.store_string("\n".join(lines) + "\n")
	file.close()
	quit()
