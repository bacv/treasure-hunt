extends SceneTree


func _initialize() -> void:
	var main: Node3D = load("res://main.tscn").instantiate()
	root.add_child(main)
	while not main.is_node_ready():
		await process_frame
	var check: Node = load("res://tests/roofs.gd").new()
	check.main = main
	main.add_child(check)
