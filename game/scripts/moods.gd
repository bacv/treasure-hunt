class_name Moods

const NONE := {"low": Color(0.92, 0.98, 1.08), "high": Color(1.04, 1.0, 0.94), "colour": 1.16, "punch": 0.28, "haze": 1.0, "light": 1.0}
const BY_ROOM := {
	"furnace_hall": {"low": Color(0.81, 1.03, 1.05), "high": Color(1.07, 1.00, 0.89), "colour": 1.23, "punch": 0.40, "haze": 0.80, "light": 1.12},
	"warehouse": {"low": Color(0.88, 0.96, 1.12), "high": Color(1.08, 1.00, 0.88), "colour": 1.20, "punch": 0.38, "haze": 0.62, "light": 0.88},
	"canteen": {"low": Color(0.88, 1.07, 0.98), "high": Color(1.05, 1.01, 0.90), "colour": 1.22, "punch": 0.34, "haze": 0.55, "light": 1.15},
	"boiler_room": {"low": Color(1.08, 0.92, 0.88), "high": Color(1.12, 0.98, 0.81), "colour": 1.26, "punch": 0.42, "haze": 0.95, "light": 1.10},
	"locker_room": {"low": Color(0.83, 1.00, 1.14), "high": Color(1.02, 1.01, 0.96), "colour": 1.14, "punch": 0.37, "haze": 0.50, "light": 1.12},
	"batch_house": {"low": Color(0.92, 1.05, 0.90), "high": Color(1.06, 1.01, 0.88), "colour": 1.24, "punch": 0.38, "haze": 0.80, "light": 1.05},
	"annealing_gallery": {"low": Color(0.81, 1.12, 0.83), "high": Color(1.00, 1.06, 0.86), "colour": 1.27, "punch": 0.35, "haze": 0.70, "light": 1.20},
	"cutting_shop": {"low": Color(0.83, 1.03, 1.07), "high": Color(1.06, 1.01, 0.90), "colour": 1.20, "punch": 0.37, "haze": 0.55, "light": 1.08},
	"workshop": {"low": Color(0.88, 0.95, 1.15), "high": Color(1.10, 1.00, 0.85), "colour": 1.22, "punch": 0.37, "haze": 0.70, "light": 0.95},
	"packing_room": {"low": Color(1.10, 0.90, 0.88), "high": Color(1.14, 0.97, 0.80), "colour": 1.30, "punch": 0.40, "haze": 0.75, "light": 1.22},
	"foreman_office": {"low": Color(1.05, 0.95, 0.86), "high": Color(1.10, 1.00, 0.84), "colour": 1.22, "punch": 0.37, "haze": 0.60, "light": 1.10},
	"showroom": {"low": Color(1.00, 0.93, 1.10), "high": Color(1.07, 1.00, 0.89), "colour": 1.23, "punch": 0.35, "haze": 0.60, "light": 0.95},
	"engraving_studio": {"low": Color(0.92, 1.03, 0.92), "high": Color(1.10, 1.01, 0.83), "colour": 1.24, "punch": 0.37, "haze": 0.65, "light": 1.05},
}


static func at(world: Dictionary, p: Vector3) -> Dictionary:
	for room: Dictionary in world.rooms:
		var r: Array = room.rect
		if not room.outdoor and p.x * 10.0 > r[0] and p.x * 10.0 < r[2] and p.z * 10.0 > r[1] and p.z * 10.0 < r[3] and p.y * 10.0 < room.height:
			return BY_ROOM[room.type]
	return NONE


static func blend(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var out := {}
	for key: String in a:
		out[key] = a[key].lerp(b[key], t) if a[key] is Color else lerpf(a[key], b[key], t)
	return out
