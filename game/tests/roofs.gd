extends "res://scripts/walk.gd"

const Ladders := preload("res://scripts/ladders.gd")
const HIGH := 2.5
const EASY := 2.4
const HARD := 3.3
const LIMIT := 1200000
const AREA := Rect2(-45.0, -95.0, 155.0, 130.0)
const STEPS: Array[Vector3] = [Vector3(CELL, 0, 0), Vector3(-CELL, 0, 0), Vector3(0, 0, CELL), Vector3(0, 0, -CELL)]

var at: Array[Vector3] = []
var ids := {}
var tails := PackedInt32Array()
var heads := PackedInt32Array()
var tough := PackedByteArray()
var open := {}
var railed := {}
var abyss := {}
var plan: Dictionary
var ray := PhysicsRayQueryParameters3D.new()
var body := PhysicsShapeQueryParameters3D.new()
var around: Array[Vector3i] = []


func run() -> void:
	capsule.radius = RADIUS
	capsule.height = TALL + 0.12 - CLEAR
	await frames(5)
	var player: Player = main.player
	space = player.get_world_3d().direct_space_state
	plan = JSON.parse_string(FileAccess.get_file_as_string("res://world/factory.json"))
	ray.collision_mask = 1
	ray.exclude = [player.get_rid()]
	body.shape = capsule
	body.collision_mask = 1
	body.exclude = [player.get_rid()]
	for dy: int in [-1, 0, 1]:
		for flat: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			around.append(Vector3i(flat.x, dy, flat.y))
	main.ears.set_process(false)
	for sound: AudioStreamPlayer3D in main.find_children("*", "AudioStreamPlayer3D", true, false):
		sound.stop()
	var part: String = main.argument("part", "graph")
	if part == "roam":
		await roam()
	elif part == "probe":
		await probe()
	elif part == "under":
		under()
	else:
		chart()
		var cols := stacks()
		if part == "clues":
			await clues(cols)
		else:
			await measure(cols)
			await survey(cols)
	ended = true
	get_tree().quit(1 if fault.count else 0)


func drop(x: float, z: float, from: float, to: float) -> Dictionary:
	ray.from = Vector3(x, from, z)
	ray.to = Vector3(x, to, z)
	return space.intersect_ray(ray)


func room(p: Vector3) -> bool:
	body.transform = Transform3D(Basis(), p + Vector3(0, CLEAR + capsule.height / 2.0, 0))
	return space.intersect_shape(body, 1).is_empty()


func stand(q: Vector3) -> int:
	var k := key(q)
	var known: int = ids.get(k, -2)
	if known != -2:
		return known
	if not room(q):
		ids[k] = -1
		return -1
	ids[k] = at.size()
	at.append(q)
	return at.size() - 1


func floor_at(x: float, z: float, y: float) -> int:
	var hit := drop(x, z, y + 0.6, y - 0.6)
	return -1 if hit.is_empty() else stand(Vector3(x, hit.position.y, z))


func join(u: int, v: int, hard: bool) -> void:
	if v < 0 or v == u:
		return
	tails.append(u)
	heads.append(v)
	tough.append(1 if hard else 0)


func chart() -> void:
	var started := Time.get_ticks_msec()
	var first := drop(7.5, 0.5, 1.0, -1.0)
	stand(Vector3(7.5, first.position.y, 0.5))
	var head := 0
	while head < at.size() and head < LIMIT:
		explore(head)
		head += 1
	if head < at.size():
		print("BROKEN  the chart stopped at %d cells" % LIMIT)
	print("GRAPH  %d cells, %d links, %d s" % [at.size(), tails.size(), (Time.get_ticks_msec() - started) / 1000])


func explore(u: int) -> void:
	var p := at[u]
	for l: Dictionary in Ladders.all():
		if p.y > l.base - 0.4 and p.y < l.base + 0.6 and Vector2(p.x - l.x, p.z - l.z).length() < 0.6:
			join(u, floor_at(l.ex, l.ez, l.top), false)
		if absf(p.y - l.top) < 0.5 and Vector2(p.x - l.ex, p.z - l.ez).length() < 0.8:
			join(u, floor_at(l.x + l.nx * 0.4, l.z + l.nz * 0.4, l.base), false)
	for step in STEPS:
		var n := p + step
		if not AREA.has_point(Vector2(n.x, n.z)) or main.look.deep(n) > 0.001:
			continue
		var edge := false
		var hit := drop(n.x, n.z, p.y + 0.4, p.y - 45.0)
		if hit.is_empty():
			if room(Vector3(n.x, p.y, n.z)):
				abyss[u] = true
				edge = true
		elif hit.normal.y >= 0.65:
			var q := Vector3(n.x, hit.position.y, n.z)
			if q.y > p.y - 0.4:
				join(u, stand(q), false)
			elif room(Vector3(n.x, p.y, n.z)):
				edge = true
				join(u, stand(q), false)
				if p.y - q.y > HIGH:
					open[u] = maxf(open.get(u, 0.0), p.y - q.y)
			elif p.y - q.y > HIGH:
				railed[u] = true
		elif room(Vector3(n.x, p.y, n.z)):
			edge = true
		for reach: int in [2, 3]:
			var far := p + step * reach
			var up := drop(far.x, far.z, p.y + HARD, p.y + 0.4)
			if up.is_empty() or up.normal.y < 0.75:
				continue
			ray.from = p + Vector3(0, 1.0, 0)
			ray.to = Vector3(p.x, up.position.y + 0.4, p.z)
			if space.intersect_ray(ray).is_empty():
				join(u, stand(Vector3(far.x, up.position.y, far.z)), up.position.y - p.y > EASY)
		if edge and p.y > 0.5:
			leap(u, p, step)


func leap(u: int, p: Vector3, step: Vector3) -> void:
	for d in range(3, 15):
		var far := p + step * d
		var t := d * CELL / Player.RUN
		var arc := p.y + Player.JUMP * t - 0.5 * Player.GRAVITY * t * t
		var hit := drop(far.x, far.z, arc + 0.3, p.y - 45.0)
		if not hit.is_empty() and hit.normal.y >= 0.65:
			join(u, stand(Vector3(far.x, hit.position.y, far.z)), hit.position.y > p.y - 1.0)
			return
		if not room(Vector3(far.x, arc, far.z)):
			return


func table(from: PackedInt32Array) -> Array:
	var first := PackedInt32Array()
	first.resize(at.size() + 1)
	for e in from.size():
		first[from[e] + 1] += 1
	for i in at.size():
		first[i + 1] += first[i]
	var slot := first.duplicate()
	var list := PackedInt32Array()
	list.resize(from.size())
	for e in from.size():
		list[slot[from[e]]] = e
		slot[from[e]] += 1
	return [first, list]


func spread(tab: Array, ends: PackedInt32Array, hard_too: bool) -> PackedByteArray:
	var seen := PackedByteArray()
	seen.resize(at.size())
	seen[0] = 1
	var queue := PackedInt32Array([0])
	var head := 0
	var first: PackedInt32Array = tab[0]
	var list: PackedInt32Array = tab[1]
	while head < queue.size():
		var u := queue[head]
		head += 1
		for i in range(first[u], first[u + 1]):
			var e := list[i]
			if tough[e] and not hard_too:
				continue
			var v := ends[e]
			if not seen[v]:
				seen[v] = 1
				queue.append(v)
	return seen


func groups(pick: PackedByteArray) -> Array:
	var done := PackedByteArray()
	done.resize(at.size())
	var out := []
	for i in at.size():
		if not pick[i] or done[i]:
			continue
		var group := PackedInt32Array([i])
		done[i] = 1
		var head := 0
		while head < group.size():
			var c := group[head]
			head += 1
			var k := key(at[c])
			for off in around:
				var j: int = ids.get(k + off, -1)
				if j >= 0 and pick[j] and not done[j] and absf(at[j].y - at[c].y) < 0.45:
					done[j] = 1
					group.append(j)
		out.append(group)
	out.sort_custom(func(a: PackedInt32Array, b: PackedInt32Array) -> bool: return a.size() > b.size())
	return out


func stacks() -> Dictionary:
	var out := {}
	for i in at.size():
		var c := Vector2i(roundi(at[i].x / CELL), roundi(at[i].z / CELL))
		if not out.has(c):
			out[c] = PackedInt32Array()
		out[c].append(i)
	return out


func label(p: Vector3) -> String:
	var best := ""
	var nearest := 7.0
	for nook: Dictionary in plan.nooks:
		var d := p.distance_to(Vector3(nook.pos[0], nook.pos[1], nook.pos[2]))
		if d < nearest:
			nearest = d
			best = "by '%s'" % nook.name
	var under: String = main.place_at(p)
	return "%s%s %s" % ["over " if p.y >= HIGH else "in ", under, best]


func brief(group: PackedInt32Array) -> String:
	var middle := Vector3.ZERO
	var low := 1000.0
	var high := -1000.0
	var span := Rect2(at[group[0]].x, at[group[0]].z, 0, 0)
	for i in group:
		middle += at[i] / group.size()
		low = minf(low, at[i].y)
		high = maxf(high, at[i].y)
		span = span.expand(Vector2(at[i].x, at[i].z))
	var nearest := group[0]
	for i in group:
		if at[i].distance_to(middle) < at[nearest].distance_to(middle):
			nearest = i
	return "%.1f m2, %.1f x %.1f m, height %.2f to %.2f, around (%.1f, %.1f, %.1f) %s" % [group.size() * CELL * CELL, span.size.x + CELL, span.size.y + CELL, low, high, at[nearest].x, at[nearest].y, at[nearest].z, label(at[nearest])]


func narrow(group: PackedInt32Array) -> bool:
	var span := Rect2(at[group[0]].x, at[group[0]].z, 0, 0)
	for i in group:
		span = span.expand(Vector2(at[i].x, at[i].z))
	return minf(span.size.x, span.size.y) < 0.9


func measure(cols: Dictionary) -> void:
	await frames(1)
	var count := at.size()
	var forth := table(tails)
	var easy := spread(forth, heads, false)
	var hind := table(heads)
	var back := spread(hind, tails, true)
	var back_easy := spread(hind, tails, false)
	var missed := 0
	for nook: Dictionary in plan.nooks:
		var spot := Vector3(nook.pos[0], nook.pos[1], nook.pos[2])
		var best := -1
		var c := Vector2i(roundi(spot.x / CELL), roundi(spot.z / CELL))
		for dx in range(-4, 5):
			for dz in range(-4, 5):
				for i: int in cols.get(c + Vector2i(dx, dz), PackedInt32Array()):
					if absf(at[i].y - spot.y) < 0.6 and (best < 0 or at[i].distance_to(spot) < at[best].distance_to(spot)):
						best = i
		if best < 0 or not back[best] or not easy[best]:
			missed += 1
			print("NOOK  '%s' at %s: %s" % [nook.name, spot, "no reached floor within 1 m" if best < 0 else ("reached, no way back" if not back[best] else "reached only by a hard move")])
	print("NOOKS  %d of %d hiding places are reached without a hard move and have a way back" % [plan.nooks.size() - missed, plan.nooks.size()])
	var entry := {}
	for e in tails.size():
		if back[tails[e]] and not back[heads[e]] and not entry.has(heads[e]):
			entry[heads[e]] = tails[e]
	var pick := PackedByteArray()
	pick.resize(count)
	var total := 0
	for i in count:
		pick[i] = 0 if back[i] else 1
		total += pick[i]
	print("TRAPS  %d cells, %.1f m2, that the player reaches and has no way back from without the menu" % [total, total * CELL * CELL])
	var shown := 0
	var real := 0
	for group: PackedInt32Array in groups(pick):
		if group.size() < 4 or shown >= 45:
			continue
		shown += 1
		var from := -1
		var into := group[0]
		for i in group:
			if entry.has(i):
				from = entry[i]
				into = i
				break
		var way := ""
		if from >= 0:
			way = await enter(at[from], at[into])
		var out := await escape(at[into], back, cols)
		if not out:
			real += 1
			out = "the player did not get out in 16 tries, %s" % await struggle(at[into])
		print("TRAP  %s  %s, %s, %s" % ["leaks" if out.begins_with("the player got out") else "CONFIRMED", brief(group),
			"no entry found" if from < 0 else "entry from (%.1f, %.1f, %.1f) %s" % [at[from].x, at[from].y, at[from].z, way if way else "not reproduced by walking or jumping straight in"], out])
	print("TRAPS  %d of %d tested held the real player" % [real, shown])
	total = 0
	for i in count:
		pick[i] = 1 if back[i] and not back_easy[i] else 0
		total += pick[i]
	print("HARDBACK  %d cells, %.1f m2, where the only way back is a running jump over a gap or a jump-and-climb above %.1f m" % [total, total * CELL * CELL, EASY])
	shown = 0
	for group: PackedInt32Array in groups(pick):
		if group.size() >= 8 and shown < 40:
			shown += 1
			print("HARDBACK  %s" % brief(group))
	total = 0
	for i in count:
		pick[i] = 0 if easy[i] else 1
		total += pick[i]
	print("HARDREACH  %d cells, %.1f m2, reached only by a running jump over a gap or a jump-and-climb above %.1f m" % [total, total * CELL * CELL, EASY])
	shown = 0
	for group: PackedInt32Array in groups(pick):
		if group.size() >= 8 and shown < 40:
			shown += 1
			print("HARDREACH  %s" % brief(group))
	for i in count:
		pick[i] = 1 if at[i].y >= HIGH else 0
	var first: PackedInt32Array = forth[0]
	var list: PackedInt32Array = forth[1]
	var small := 0
	for group: PackedInt32Array in groups(pick):
		if group.size() < 64:
			small += 1
			continue
		var unfenced := 0
		var fenced := 0
		var deep := 0.0
		var void_edge := 0
		var lost := 0
		for u in group:
			if open.has(u):
				unfenced += 1
				deep = maxf(deep, open[u])
			if railed.has(u):
				fenced += 1
			if abyss.has(u):
				void_edge += 1
			for i in range(first[u], first[u + 1]):
				var v := heads[list[i]]
				if at[u].y - at[v].y > HIGH and not back[v]:
					lost += 1
		print("ROOF  %s: open edge %.0f m with drops up to %.1f m, closed edge %.0f m, %d cells over nothing within 45 m, %d drops end with no way back, %s" % [brief(group), unfenced * CELL, deep, fenced * CELL, void_edge, lost,
			"easy to reach" if easy[group[0]] else "reached only by a hard move"])
	print("ROOFS  %d more raised patches under 4 m2" % small)
	var slots := {}
	for u in count:
		var p := at[u]
		if p.y < HIGH:
			continue
		for step in STEPS:
			if level(cols, p + step, p.y, 0.4) or not (level(cols, p + step * 2.0, p.y, 0.3) or level(cols, p + step * 3.0, p.y, 0.3)):
				continue
			var n := p + step
			if not room(Vector3(n.x, p.y, n.z)):
				continue
			var hit := drop(n.x, n.z, p.y + 0.4, p.y - 45.0)
			var depth: float = 45.0 if hit.is_empty() else p.y - hit.position.y
			if depth >= 0.5:
				var k := Vector3i(roundi(n.x), roundi(p.y), roundi(n.z))
				if not slots.has(k) or slots[k][0] < depth:
					slots[k] = [depth, n.x, p.y, n.z, p.x, p.z]
	var merged := {}
	for k: Vector3i in slots:
		var wide := Vector3i(roundi(k.x / 4.0), roundi(k.y / 2.0), roundi(k.z / 4.0))
		if not merged.has(wide) or merged[wide][0] < slots[k][0]:
			merged[wide] = slots[k] + [merged.get(wide, [0, 0, 0, 0, 0, 0, 0])[6] + 1]
		else:
			merged[wide][6] += 1
	var found := merged.values()
	found.sort()
	found.reverse()
	print("SLOTS  %d places in %d areas on raised floors with a hole under 0.75 m wide that the capsule fits into" % [slots.size(), found.size()])
	real = 0
	for slot: Array in found.slice(0, 40):
		var hole := Vector3(slot[1], slot[2], slot[3])
		var side := Vector3(slot[4], slot[2], slot[5])
		var walk: Array = await cross(side, hole - side, 1.25)
		var end: Vector3 = walk[1]
		var fell: bool = walk[0].y - end.y > 0.45
		var out := ""
		if fell:
			real += 1
			out = await escape(end, back, cols)
			out = ", then %s" % out if out else ", then the player did not get out in 16 tries, %s" % await struggle(end)
		print("SLOT  %s  %.1f m deep at (%.2f, %.2f, %.2f) %s, %d places, walking 1.25 m across from (%.2f, %.2f) the player left the floor at %s and ended at %s%s" % ["CONFIRMED" if fell else "held", slot[0], slot[1], slot[2], slot[3], label(hole), slot[6], side.x, side.z, walk[0].snappedf(0.01), end.snappedf(0.01), out])
	print("SLOTS  the real player dropped into %d of %d tested" % [real, mini(found.size(), 40)])


func level(cols: Dictionary, p: Vector3, y: float, slack: float) -> bool:
	var stack: PackedInt32Array = cols.get(Vector2i(roundi(p.x / CELL), roundi(p.z / CELL)), PackedInt32Array())
	for i in stack:
		if absf(at[i].y - y) < slack:
			return true
	return false


func survey(cols: Dictionary) -> void:
	await frames(1)
	var started := Time.get_ticks_msec()
	var known := at.size()
	var panes := {}
	var glass := PhysicsRayQueryParameters3D.new()
	glass.collision_mask = Glass.LAYER
	glass.hit_back_faces = true
	for x in range(roundi(AREA.position.x / CELL), roundi(AREA.end.x / CELL)):
		for z in range(roundi(AREA.position.y / CELL), roundi(AREA.end.y / CELL)):
			var px := x * CELL
			var pz := z * CELL
			if main.look.deep(Vector3(px, 0, pz)) > 0.001:
				continue
			var y := 60.0
			for layer in 8:
				var hit := drop(px, pz, y, -1.0)
				if hit.is_empty():
					break
				y = hit.position.y - 0.1
				if hit.normal.y < 0.65:
					continue
				var q := Vector3(px, hit.position.y, pz)
				if level(cols, q, q.y, 0.45) or not room(q):
					continue
				ids[key(q)] = at.size()
				at.append(q)
			glass.from = Vector3(px, 60.0, pz)
			glass.to = Vector3(px, HIGH, pz)
			var pane := space.intersect_ray(glass)
			if pane.is_empty() or absf(pane.normal.y) < 0.3:
				continue
			var under := drop(px, pz, pane.position.y - 0.05, pane.position.y - 30.0)
			var fall: float = 30.0 if under.is_empty() else pane.position.y - under.position.y
			var beside := Vector3.ZERO
			for step in STEPS:
				var side := Vector3(px, 0, pz) + step
				for i: int in cols.get(Vector2i(roundi(side.x / CELL), roundi(side.z / CELL)), PackedInt32Array()):
					if absf(at[i].y - pane.position.y) < 0.9:
						beside = at[i]
			if fall >= HIGH and beside != Vector3.ZERO:
				var k := Vector3i(roundi(px / 3.0), roundi(pane.position.y / 3.0), roundi(pz / 3.0))
				if not panes.has(k):
					panes[k] = [0, px, pane.position.y, pz, fall, beside]
				panes[k][0] += 1
	var pick := PackedByteArray()
	pick.resize(at.size())
	for i in range(known, at.size()):
		pick[i] = 1
	print("SURVEY  %d standable cells the player never reaches, %.0f m2, %d s" % [at.size() - known, (at.size() - known) * CELL * CELL, (Time.get_ticks_msec() - started) / 1000])
	var shown := 0
	var sealed := 0
	for group: PackedInt32Array in groups(pick):
		if group.size() < 24 or narrow(group):
			continue
		var top := -1000.0
		for i in group:
			top = maxf(top, at[i].y)
		if top < 2.0:
			if group.size() >= 64 and sealed < 25:
				sealed += 1
				print("SEALED  %s" % brief(group))
			continue
		if shown >= 60:
			continue
		shown += 1
		var gap := 1000.0
		var rise := 0.0
		var whence := Vector3.ZERO
		for n in range(0, group.size(), maxi(1, group.size() / 150)):
			var p := at[group[n]]
			var c := Vector2i(roundi(p.x / CELL), roundi(p.z / CELL))
			for dx in range(-24, 25, 2):
				for dz in range(-24, 25, 2):
					for i: int in cols.get(c + Vector2i(dx, dz), PackedInt32Array()):
						var d := Vector2(dx, dz).length() * CELL
						var cost := d + absf(at[i].y - p.y) * 0.5
						if cost < gap:
							gap = cost
							rise = p.y - at[i].y
							whence = at[i]
		print("UNREACHED  %s, %s" % [brief(group), "nothing reached within 6 m" if gap > 999.0 else "nearest reached floor (%.1f, %.1f, %.1f) is %.1f m aside and %.1f m %s" % [whence.x, whence.y, whence.z, gap - absf(rise) * 0.5, absf(rise), "below it" if rise > 0 else "above it"]])
	var found := panes.values()
	found.sort()
	found.reverse()
	print("GLASS  %d patches of glass beside reached floor that the player passes through and falls %.1f m or more" % [found.size(), HIGH])
	var real := 0
	for pane: Array in found.slice(0, 40):
		var from: Vector3 = pane[5]
		var onto := Vector3(pane[1], pane[2], pane[3])
		var walk: Array = await cross(from, Vector3(onto.x - from.x, 0, onto.z - from.z), 3.0)
		var end: Vector3 = walk[1]
		var through: bool = walk[0].y - end.y > HIGH and sky(walk[0]) and not sky(end)
		real += 1 if through else 0
		print("GLASS  %s  %.1f m2 near (%.1f, %.1f, %.1f), %.1f m fall, %s, walking 3 m on from (%.2f, %.2f, %.2f) the player left the floor at %s and ended at %s" % ["CONFIRMED" if through else ("off the roof" if walk[0].y - end.y > HIGH else "held"), pane[0] * CELL * CELL, pane[1], pane[2], pane[3], pane[4], label(onto), from.x, from.y, from.z, walk[0].snappedf(0.01), end.snappedf(0.01)])
	print("GLASS  the real player fell through %d of %d tested" % [real, mini(found.size(), 40)])


func clues(cols: Dictionary) -> void:
	var player: Player = main.player
	var things: Array = main.hunt.things
	var raised := 0
	var housed := {}
	for place: Dictionary in plan.get("places", []):
		housed[place.name] = 0
	for thing: Dictionary in things:
		var middle: Vector3 = (thing.low + thing.high) / 2.0
		if middle.y >= HIGH:
			raised += 1
		for place: Dictionary in plan.get("places", []):
			var low := Vector3(place.low[0], place.low[1], place.low[2])
			if AABB(low, Vector3(place.high[0], place.high[1], place.high[2]) - low).has_point(middle):
				housed[place.name] += 1
	var empty: PackedStringArray = []
	for nook: Dictionary in plan.nooks:
		var spot := Vector3(nook.pos[0], nook.pos[1], nook.pos[2])
		if not things.any(func(thing: Dictionary) -> bool: return spot.distance_to((thing.low + thing.high) / 2.0) < 4.0):
			empty.append(String(nook.name))
	print("CLUES  %d items and notes: %d lie above %.1f m, in the new places %s, %d of %d hiding places have none within 4 m" % [things.size(), raised, HIGH, housed, empty.size(), plan.nooks.size()])
	var counts := {"fine": 0, "nospot": 0, "never": 0, "noprompt": 0, "hidden": 0, "body": 0, "offscreen": 0}
	for thing: Dictionary in things:
		var low: Vector3 = thing.low
		var high: Vector3 = thing.high
		var middle := (low + high) / 2.0
		var reach := Player.REACH + (0.4 if thing.type == "hint" else 0.0)
		var found: Array = []
		for x in range(floori((low.x - 2.2) / CELL), ceili((high.x + 2.2) / CELL) + 1):
			for z in range(floori((low.z - 2.2) / CELL), ceili((high.z + 2.2) / CELL) + 1):
				for i: int in cols.get(Vector2i(x, z), PackedInt32Array()):
					var eye := at[i] + Vector3(0, 1.2, 0)
					var d := (eye.clamp(low, high) - eye).length()
					if d <= reach and player.seen(eye, thing):
						found.append([d, i])
		if found.is_empty():
			counts.nospot += 1
			print("CLUE  %s: no reached spot within reach and sight" % describe(thing))
			continue
		found.sort()
		var tries := {}
		for share: float in [0.0, 0.3, 0.6, 1.0]:
			tries[found[roundi(share * (found.size() - 1))][1]] = true
		var worst := {"noprompt": 0, "hidden": 0, "body": 0, "offscreen": 0}
		var good := 0
		var blocker := ""
		for i: int in tries:
			var p := at[i]
			var way := middle - p
			player.state = "ground"
			player.velocity = Vector3.ZERO
			player.place(p + Vector3(0, 0.03, 0), atan2(-way.x, -way.z))
			player.pitch = -0.12
			player.wish = Vector2.ZERO
			await aim(middle)
			var eye := player.camera.global_position
			ray.from = eye
			ray.to = middle
			var hit := space.intersect_ray(ray)
			var feet := player.global_position
			var near := Geometry3D.get_closest_points_between_segments(eye, middle, feet + Vector3(0, 0.3, 0), feet + Vector3(0, 1.6, 0))
			if player.target.get("id", "") != thing.id:
				worst.noprompt += 1
			elif not hit.is_empty() and not AABB(low, high - low).grow(0.3).has_point(hit.position):
				worst.hidden += 1
				blocker = "%s at %s" % [hit.collider.get_parent().name, hit.position.snappedf(0.01)]
			elif not player.camera.is_position_in_frustum(middle):
				worst.offscreen += 1
			else:
				good += 1
				if near[0].distance_to(near[1]) < 0.24:
					worst.body += 1
		if good:
			counts.fine += 1
			counts.body += 1 if worst.body == tries.size() else 0
			continue
		var why: String = worst.keys().filter(func(k: String) -> bool: return worst[k] > 0)[0]
		var winners := {}
		var got := false
		for n in range(0, found.size(), maxi(1, found.size() / 90)):
			player.global_position = at[found[n][1]] + Vector3(0, 0.03, 0)
			for turn in 16:
				player.yaw = turn * TAU / 16.0
				player.look_for_items()
				var id: String = player.target.get("id", "")
				if id == thing.id:
					got = true
					break
				if id:
					winners[id] = true
			if got:
				break
		for n in range(0, found.size(), maxi(1, found.size() / 30)):
			if got:
				break
			var from := at[found[n][1]]
			player.velocity = Vector3.ZERO
			player.place(from + Vector3(0, 0.03, 0), atan2(from.x - middle.x, from.z - middle.z))
			await aim(middle)
			var id: String = player.target.get("id", "")
			got = id == thing.id
			if id and not got:
				winners[id] = true
		if got and why == "noprompt":
			counts.fine += 1
			continue
		if not got:
			why = "never"
		counts[why] += 1
		print("CLUE  %s  %s: of %d spots tried from %d, %s%s%s" % [why, describe(thing), tries.size(), found.size(), worst, ", blocked by %s" % blocker if blocker else "",
			", from no spot does it get the prompt, turned 16 ways or with the camera aimed at it, which goes to %s" % [winners.keys()] if not got else ""])
	print("CLUEVIEW  %s" % counts)


func roam() -> void:
	var player: Player = main.player
	var random := RandomNumberGenerator.new()
	var sow: String = main.argument("seed", "1")
	var rounds: int = String(main.argument("rounds", "3")).to_int()
	random.seed = sow.to_int()
	var probe := SphereShape3D.new()
	probe.radius = 0.06
	var lens := PhysicsShapeQueryParameters3D.new()
	lens.shape = probe
	lens.collision_mask = 1
	lens.exclude = [player.get_rid()]
	var starts: Array = []
	for l: Dictionary in Ladders.all():
		if l.top >= HIGH:
			starts.append(["top of the ladder at (%.1f, %.1f)" % [l.x, l.z], Vector3(l.ex, l.top + 0.15, l.ez)])
	for nook: Dictionary in plan.nooks:
		if nook.pos[1] >= HIGH:
			starts.append([String(nook.name), Vector3(nook.pos[0], nook.pos[1] + 0.15, nook.pos[2])])
	var total := {"seconds": 0, "fell": 0, "inside": 0, "lost": 0, "stuck": 0, "rescued": 0, "samples": 0, "eye_in_wall": 0, "blind": 0, "in_head": 0}
	for start: Array in starts:
		var own := {"fell": 0, "inside": 0, "stuck": 0, "eye_in_wall": 0, "blind": 0, "in_head": 0, "samples": 0}
		for turn in rounds:
			var before := player.rescued
			player.state = "ground"
			player.velocity = Vector3.ZERO
			player.trail.clear()
			player.place(start[1], random.randf_range(-PI, PI))
			await frames(20)
			var ground := player.global_position
			var anchor := ground
			var idle := 0
			var blind := 0
			var flying := false
			var over := false
			var freed := player.rescued
			var held := ground
			for second in 60:
				for choice in 6:
					player.yaw += random.randf_range(-1.4, 1.4)
					if random.randf() < 0.12 or firm(player.global_position, player.yaw):
						break
				player.pitch = random.randf_range(-1.0, 0.6)
				player.wish = Vector2(random.randf_range(-0.5, 0.5), -1.0)
				player.want_run = random.randf() < 0.5
				player.want_jump = random.randf() < 0.4
				for k in 60:
					await get_tree().physics_frame
					if k == 5:
						player.want_jump = false
					var now := player.global_position
					if player.rescued > freed:
						freed = player.rescued
						flying = false
						ground = now
						print("WEDGED  %s: the game's own rescue took the player from %s to %s" % [start[0], held.snappedf(0.01), now.snappedf(0.01)])
					held = now
					if player.grounded or player.state != "ground":
						if flying and player.state == "ground" and ground.y - now.y > HIGH:
							var through := sky(ground) and not sky(now)
							own.fell += 1
							own.inside += 1 if through else 0
							print("FELL  %s: %.1f m from %s to %s%s" % [start[0], ground.y - now.y, ground.snappedf(0.01), now.snappedf(0.01), ", from open roof to under cover" if through else ""])
							over = true
						flying = false
						ground = now
					else:
						flying = true
					if k % 10 != 9:
						continue
					own.samples += 1
					var eye := player.camera.global_position
					lens.transform = Transform3D(Basis(), eye)
					var hits := space.intersect_shape(lens, 1)
					if hits:
						own.eye_in_wall += 1
						if own.eye_in_wall == 1:
							print("EYE  %s: camera %s inside %s, player at %s" % [start[0], eye.snappedf(0.01), hits[0].collider.get_parent().name, now.snappedf(0.01)])
					ray.from = eye
					ray.to = now + Vector3(0, 1.4, 0)
					var wall := space.intersect_ray(ray)
					blind = blind + 1 if not wall.is_empty() else 0
					if blind >= 3:
						own.blind += 1
						if own.blind == 1:
							print("BLIND  %s: %s hides the player at %s from the camera at %s" % [start[0], wall.collider.get_parent().name, now.snappedf(0.01), eye.snappedf(0.01)])
					var length: float = player.reach if "reach" in player else player.arm.get_hit_length()
					if length < 0.55:
						own.in_head += 1
				total.seconds += 1
				var here := player.global_position
				if here.y < -7.5 or not here.is_finite():
					total.lost += 1
					print("LOST  %s: left the world from %s" % [start[0], ground.snappedf(0.01)])
					break
				if over:
					break
				idle = idle + 1 if here.distance_to(anchor) < 0.6 else 0
				if idle == 0:
					anchor = here
				if idle > 12:
					own.stuck += 1
					print("STUCK  %s: at %s, %d ways out, %s" % [start[0], here.snappedf(0.01), player.exits(), player.state])
					break
			total.rescued += player.rescued - before
		print("START  %s: %s" % [start[0], own])
		for k: String in own:
			total[k] += own[k]
	print("ROAM  seed %s, %d starts, %s" % [sow, starts.size(), total])


func firm(p: Vector3, yaw: float) -> bool:
	var ahead := -Basis(Vector3.UP, yaw).z
	for d: float in [0.8, 1.6, 2.4]:
		var spot := p + ahead * d
		if drop(spot.x, spot.z, p.y + 1.0, p.y - 1.2).is_empty():
			return false
	return true


func sky(p: Vector3) -> bool:
	ray.from = p + Vector3(0, 1.9, 0)
	ray.to = p + Vector3(0, 60.0, 0)
	return space.intersect_ray(ray).is_empty()


func home(p: Vector3, back: PackedByteArray, cols: Dictionary) -> bool:
	var c := Vector2i(roundi(p.x / CELL), roundi(p.z / CELL))
	var best := -1
	for dx: int in [0, -1, 1]:
		for dz: int in [0, -1, 1]:
			for i: int in cols.get(c + Vector2i(dx, dz), PackedInt32Array()):
				if absf(at[i].y - p.y) < 0.5 and (best < 0 or at[i].distance_to(p) < at[best].distance_to(p)):
					best = i
	return best >= 0 and best < back.size() and back[best] == 1


func enter(from: Vector3, to: Vector3) -> String:
	var player: Player = main.player
	var way := to - from
	for style in 3:
		player.state = "ground"
		player.velocity = Vector3.ZERO
		player.trail.clear()
		player.place(from + Vector3(0, 0.05, 0), atan2(-way.x, -way.z))
		await frames(10)
		player.wish = Vector2(0, -1)
		player.want_run = style == 2
		for k in 150:
			player.want_jump = style > 0 and k % 50 == 5
			await get_tree().physics_frame
			var now := player.global_position
			if player.state == "ground" and player.grounded and (Vector2(now.x - to.x, now.z - to.z).length() < 0.2 or now.y < from.y - 0.45):
				break
		player.want_jump = false
		player.wish = Vector2.ZERO
		await frames(40)
		var end := player.global_position
		if Vector2(end.x - to.x, end.z - to.z).length() < 0.9 and absf(end.y - to.y) < 0.6:
			return ["by walking", "by jumping", "by a running jump"][style]
	return ""


func escape(spot: Vector3, back: PackedByteArray, cols: Dictionary) -> String:
	var player: Player = main.player
	for heading in 8:
		for style in 2:
			var before := player.rescued
			player.state = "ground"
			player.velocity = Vector3.ZERO
			player.trail.clear()
			player.place(spot + Vector3(0, 0.05, 0), heading * TAU / 8.0)
			await frames(5)
			player.wish = Vector2(0, -1)
			player.want_run = style == 1
			for k in 170:
				player.want_jump = style == 1 and k % 45 == 10
				await get_tree().physics_frame
			player.want_jump = false
			player.wish = Vector2.ZERO
			await frames(40)
			var end := player.global_position
			if player.rescued > before:
				return "the game's own rescue moved the player"
			if player.grounded and (home(end, back, cols) or Vector2(end.x - spot.x, end.z - spot.z).length() > 3.0):
				return "the player got out at %s heading %d%s" % [end.snappedf(0.01), heading * 45, " with a run and jumps" if style else " at a walk"]
	return ""


func probe() -> void:
	var player: Player = main.player
	var numbers := String(main.argument("at", "0,0,0")).split_floats(",")
	var spot := Vector3(numbers[0], numbers[1], numbers[2])
	for heading in 8:
		for style in 2:
			var before := player.rescued
			player.state = "ground"
			player.velocity = Vector3.ZERO
			player.trail.clear()
			player.place(spot + Vector3(0, 0.05, 0), heading * TAU / 8.0)
			await frames(5)
			var settled := player.global_position
			var bump := KinematicCollision3D.new()
			var ahead := -Basis(Vector3.UP, player.yaw).z
			var barred := "nothing within 0.5 m ahead"
			if player.test_move(player.global_transform, ahead * 0.5, bump):
				barred = "%s ahead after %.2f m at %s facing %s" % [bump.get_collider().get_parent().name, bump.get_travel().length(), bump.get_position().snappedf(0.01), bump.get_normal().snappedf(0.01)]
			player.wish = Vector2(0, -1)
			player.want_run = style == 1
			var states := {}
			var walls := {}
			for k in 170:
				player.want_jump = style == 1 and k % 45 == 10
				await get_tree().physics_frame
				states[player.state] = true
				for n in player.get_slide_collision_count():
					var wall := player.get_slide_collision(n)
					if absf(wall.get_normal().y) < 0.7:
						walls["%s %s at %s" % [wall.get_collider().get_parent().name, wall.get_normal().snappedf(0.1), wall.get_position().snappedf(0.1)]] = true
			player.want_jump = false
			player.wish = Vector2.ZERO
			await frames(40)
			var against := ""
			for n in player.get_slide_collision_count():
				var hit := player.get_slide_collision(n)
				against += " %s %s" % [hit.get_collider().get_parent().name, hit.get_normal().snappedf(0.01)]
			print("PROBE  heading %d%s: settled %s, ended %s, floor %s, states %s, rescued %d, touching%s, pushed against %s, %s" % [heading * 45, " run and jump" if style else " walk", settled.snappedf(0.01), player.global_position.snappedf(0.01), player.grounded, states.keys(), player.rescued - before, against, walls.keys().slice(0, 4), barred])


func struggle(spot: Vector3) -> String:
	var player: Player = main.player
	var before := player.rescued
	player.state = "ground"
	player.velocity = Vector3.ZERO
	player.trail.clear()
	player.place(spot + Vector3(0, 0.05, 0), 0.0)
	await frames(5)
	player.want_run = false
	for k in 900:
		player.yaw = (k / 90) * PI / 2.0
		player.wish = Vector2(0, -1)
		await get_tree().physics_frame
		if player.rescued > before:
			player.wish = Vector2.ZERO
			return "the game's own rescue fired after %.1f s of pushing" % (k / 60.0)
	player.wish = Vector2.ZERO
	return "and the game's own rescue did not fire in 15 s of pushing, the player ended at %s" % player.global_position.snappedf(0.01)


func cross(from: Vector3, way: Vector3, far: float) -> Array:
	var player: Player = main.player
	player.state = "ground"
	player.velocity = Vector3.ZERO
	player.trail.clear()
	player.place(from + Vector3(0, 0.05, 0), atan2(-way.x, -way.z))
	await frames(10)
	var start := player.global_position
	var last := start
	player.want_run = false
	player.want_jump = false
	player.wish = Vector2(0, -1)
	for k in 300:
		await get_tree().physics_frame
		var now := player.global_position
		if not player.grounded:
			continue
		if last.y - now.y > 0.45 or Vector2(now.x - start.x, now.z - start.z).length() >= far:
			break
		last = now
	player.wish = Vector2.ZERO
	await frames(30)
	return [last, player.global_position]


func under() -> void:
	var glass := PhysicsRayQueryParameters3D.new()
	glass.collision_mask = Glass.LAYER
	glass.hit_back_faces = true
	for text: String in String(main.argument("at", "0,0,0")).split(";"):
		var numbers := text.split_floats(",")
		var spot := Vector3(numbers[0], numbers[1], numbers[2])
		print("UNDER  %s, rows from north to south, columns from west to east, 0.25 m apart: # solid within 0.6 m below, G glass first, . nothing within 2.5 m, - solid lower" % spot)
		for dz in range(-6, 7):
			var row := ""
			for dx in range(-6, 7):
				var x := spot.x + dx * CELL
				var z := spot.z + dz * CELL
				var solid := drop(x, z, spot.y + 0.5, spot.y - 2.5)
				glass.from = Vector3(x, spot.y + 0.5, z)
				glass.to = Vector3(x, spot.y - 2.5, z)
				var pane := space.intersect_ray(glass)
				if not pane.is_empty() and (solid.is_empty() or pane.position.y > solid.position.y + 0.02):
					row += "G"
				elif solid.is_empty():
					row += "."
				else:
					row += "#" if solid.position.y > spot.y - 0.6 else "-"
			print("UNDER  %s" % row)


func aim(middle: Vector3) -> void:
	var player: Player = main.player
	for k in 36:
		var to := middle - player.camera.global_position
		player.yaw = lerp_angle(player.yaw, atan2(-to.x, -to.z), 0.6)
		player.pitch = clampf(lerpf(player.pitch, atan2(to.y, Vector2(to.x, to.z).length()), 0.6), -1.2, 0.9)
		await get_tree().physics_frame
		await get_tree().process_frame
