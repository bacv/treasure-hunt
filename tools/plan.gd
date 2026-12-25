extends SceneTree

const WorldGen := preload("res://scripts/gen/world_gen.gd")


func _init() -> void:
	var world := WorldGen.generate(WorldGen.DEFAULT_SEED)
	var file := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	file.store_string(JSON.stringify(world, " "))
	file.close()
	print("PLAN %d rooms, %d items" % [world.rooms.size(), world.items.size()])
	quit()
