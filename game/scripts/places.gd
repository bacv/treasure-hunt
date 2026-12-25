extends RefCounted

const GALLERIES := {
	"west gallery of the Great Hall": Vector3(-32.3, 8.0, -64.0),
	"north gallery of the Great Hall": Vector3(-20.0, 8.0, -75.1),
	"east gallery of the Great Hall": Vector3(-8.6, 8.0, -65.0),
	"upper west gallery of the Great Hall": Vector3(-32.3, 13.6, -60.0),
	"upper east gallery of the Great Hall": Vector3(-7.8, 13.6, -55.0),
	"landing between the Sheet Hall and the Great Hall": Vector3(-28.0, 3.9, -45.2),
	"loft of the Sheet Hall": Vector3(-24.0, 3.9, -36.0),
	"gantry of the Sheet Hall": Vector3(-16.0, 6.0, -28.9),
	"mezzanine of the Furnace Hall": Vector3(-17.85, 3.5, 6.1),
	"roof of the Furnace Hall": Vector3(16.5, 9.35, 9.0),
}
const NEAR := 1.6

static var known: Array[Dictionary] = []


static func all() -> Array[Dictionary]:
	if not known.is_empty():
		return known
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://world/factory.json"))
	for place: Dictionary in data.places:
		if known.any(func(one: Dictionary) -> bool: return one.name == place.name):
			continue
		var low := Vector3(place.low[0], place.low[1], place.low[2])
		var high := Vector3(place.high[0], place.high[1], place.high[2])
		add(place.name, Vector3((low.x + high.x) / 2.0, low.y + (0.4 if low.y > 1.0 else 0.6), (low.z + high.z) / 2.0), AABB(low, high - low))
	for called: String in GALLERIES:
		add(called, GALLERIES[called], AABB())
	for nook: Dictionary in data.nooks:
		add(nook.name, Vector3(nook.pos[0], nook.pos[1], nook.pos[2]), AABB())
	return known


static func add(called: String, at: Vector3, box: AABB) -> void:
	known.append({"id": "p%02d" % known.size(), "name": called, "at": at, "box": box})


static func stand(mate: Mate, place: Dictionary) -> Vector3:
	if not place.has("stand"):
		place.stand = search(mate, place)
	return place.stand


static func search(mate: Mate, place: Dictionary) -> Vector3:
	if not place.box.has_volume():
		var spot := mate.floor_at(place.at)
		return spot if off(spot, place.at) < NEAR and absf(spot.y - place.at.y) < 0.7 else Vector3.INF
	var tries: Array[Vector3] = []
	for x in range(1, 8):
		for z in range(1, 8):
			tries.append(Vector3(place.box.position.x + place.box.size.x * x / 8.0, place.at.y, place.box.position.z + place.box.size.z * z / 8.0))
	tries.sort_custom(func(p: Vector3, q: Vector3) -> bool: return off(p, place.at) < off(q, place.at))
	for p in tries:
		var found := mate.floor_at(p)
		if off(found, p) < NEAR and absf(found.y - p.y) < 0.7 and place.box.has_point(found):
			return found
	return Vector3.INF


static func off(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length() if a.is_finite() else INF


static func find(target: String, from: Vector3) -> Dictionary:
	var wanted := target.strip_edges().to_lower()
	var best := {}
	var least := INF
	for place in all():
		var called: String = place.name.to_lower()
		var rank := 0.0 if wanted in [place.id, called] else (1000.0 if wanted.length() > 3 and called.begins_with(wanted) else (2000.0 if wanted.length() > 3 and wanted in called else INF))
		var score: float = rank + place.at.distance_to(from)
		if score < least:
			least = score
			best = place
	return best


static func beside(p: Vector3) -> String:
	var best := ""
	var least := 3.0
	for place in all():
		if not place.box.has_volume() and absf(place.at.y - p.y) < 1.5 and place.at.distance_to(p) < least:
			least = place.at.distance_to(p)
			best = place.name
	return best
