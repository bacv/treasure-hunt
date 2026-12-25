extends Node

var main: Node3D


func _ready() -> void:
	run.call_deferred()


func run() -> void:
	var mesh := NavigationMesh.new()
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	mesh.geometry_collision_mask = 1
	mesh.cell_size = 0.15
	mesh.cell_height = 0.05
	mesh.agent_radius = 0.3
	mesh.agent_height = 1.7
	mesh.agent_max_climb = 0.3
	mesh.agent_max_slope = 45.0
	mesh.region_min_size = 40.0
	mesh.filter_baking_aabb = AABB(Vector3(-92, -3, -146), Vector3(256, 7, 232))
	var source := NavigationMeshSourceGeometryData3D.new()
	var begun := Time.get_ticks_msec()
	NavigationServer3D.parse_source_geometry_data(mesh, source, main.look)
	NavigationServer3D.bake_from_source_geometry_data(mesh, source)
	print("NAV %d polygons in %.1f s" % [mesh.get_polygon_count(), (Time.get_ticks_msec() - begun) / 1000.0])
	ResourceSaver.save(mesh, "res://world/nav.res", ResourceSaver.FLAG_COMPRESS)
	get_tree().quit(0 if mesh.get_polygon_count() > 100 else 1)
