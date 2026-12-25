extends SceneTree

const Rng := preload("../scripts/gen/rng.gd")
const Catalog := preload("../scripts/gen/catalog.gd")
const WorldGen := preload("../scripts/gen/world_gen.gd")
const Hints := preload("../scripts/gen/hints.gd")
const Chain := preload("../scripts/pow/chain.gd")
const Worker := preload("../scripts/pow/worker.gd")

const GOLDEN_DIGEST := "0f18ba9752d793064c8f1c3ee49a88916582aaefe03688499d7460ccfff65350"
const VECTOR_HASH := "b0d51c58c8b9c1f458fadf16c7d375630ef51da4df81915893b05c0fa4ed8bc6"
const VECTOR_RESULT := "beaf0e6e4466de913821150d17ad3672c1eb7b8020bd40d1a135bd4a150fe8db"
const VECTOR_WORDS := [4194189086, 2888374477, 3701357944, 2400920893, 3204701290, 2416220266, 233882277, 255476761, 2009385317, 2965621252]
const SECRET := "test-secret-0123456789abcdef-0123456789"

var failures := 0
var checks := 0

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures <= 30:
			printerr("FAIL ", what)

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--digest" in args:
		print("DIGEST ", WorldGen.digest(WorldGen.generate(WorldGen.DEFAULT_SEED)))
		quit()
		return
	test_rng()
	test_world()
	test_seeds(200)
	test_hints()
	test_pow()
	test_worker()
	print("%d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func test_rng() -> void:
	var rng := Rng.new("seed", "label")
	for word in VECTOR_WORDS:
		check(rng.next_u32() == word, "rng vector")
	for i in 1000:
		var v := rng.between(-3, 3)
		check(v >= -3 and v <= 3, "rng range")

func test_world() -> void:
	var a := WorldGen.generate(WorldGen.DEFAULT_SEED)
	var b := WorldGen.generate(WorldGen.DEFAULT_SEED)
	check(WorldGen.digest(a) == WorldGen.digest(b), "same seed, same world")
	check(WorldGen.digest(a) == GOLDEN_DIGEST, "golden digest " + WorldGen.digest(a))
	check(WorldGen.digest(a) != WorldGen.digest(WorldGen.generate("other")), "seed changes world")
	check(WorldGen.generate(WorldGen.DEFAULT_SEED, 5).items[0].hash != a.items[0].hash, "iterations bound into hash")
	print("default world: %d rooms, %d items, %d spots, %d greenery" % [a.rooms.size(), a.items.size(), a.spots.size(), a.greenery.size()])

func test_seeds(count: int) -> void:
	var least_rooms := 999
	var least_items := 999999
	var most_items := 0
	var start := Time.get_ticks_msec()
	for n in count:
		var world := WorldGen.generate("seed-%d" % n)
		var tag := "seed-%d " % n
		least_rooms = mini(least_rooms, world.rooms.size())
		least_items = mini(least_items, world.items.size())
		most_items = maxi(most_items, world.items.size())
		check(world.rooms.size() >= 10, tag + "rooms %d" % world.rooms.size())
		var types := {}
		for i in world.rooms.size():
			var room: Dictionary = world.rooms[i]
			check(room.id == i, tag + "room id")
			check(not types.has(room.type), tag + "unique room type")
			types[room.type] = true
			for j in i:
				check(not WorldGen.overlaps(room.rect, world.rooms[j].rect), tag + "rooms overlap %d %d" % [i, j])
		var reached := {0: true}
		for pass_index in world.rooms.size():
			for door in world.doors:
				if reached.has(door.a) or reached.has(door.b):
					reached[door.a] = true
					reached[door.b] = true
		check(reached.size() == world.rooms.size(), tag + "all rooms reachable")
		for door in world.doors:
			if door.kind != "door":
				continue
			var half: int = door.width / 2
			var along := 2 if door.axis == "z" else 0
			var across := 0 if door.axis == "z" else 1
			for id in [door.a, door.b]:
				var rect: Array = world.rooms[id].rect
				var wall: int = door.pos[0 if door.axis == "z" else 2]
				check(wall == rect[across] or wall == rect[across + 2], tag + "door on wall")
				var low: int = rect[1 if along == 2 else 0]
				var high: int = rect[3 if along == 2 else 2]
				check(door.pos[along] - half >= low and door.pos[along] + half <= high, tag + "door inside wall")
		var ids := {}
		var hashes := {}
		for item in world.items:
			check(not ids.has(item.id) and not hashes.has(item.hash), tag + "unique item")
			ids[item.id] = item
			hashes[item.hash] = true
			check(Catalog.KINDS.has(item.kind), tag + "kind")
			var room: Dictionary = world.rooms[item.room]
			var rect := WorldGen.footprint(item)
			check(rect[0] >= room.rect[0] and rect[1] >= room.rect[1] and rect[2] <= room.rect[2] and rect[3] <= room.rect[3], tag + "item inside room " + item.id)
			for clear in WorldGen.door_clearances(world, item.room):
				check(not WorldGen.overlaps(rect, clear), tag + "item blocks door " + item.id)
			if item.room == 0:
				for reserved in WorldGen.HALL_RESERVED:
					check(not WorldGen.overlaps(rect, reserved), tag + "item in reserved hall space " + item.id)
		for i in world.items.size():
			for j in i:
				var a: Dictionary = world.items[i]
				var b: Dictionary = world.items[j]
				if a.room != b.room or a.on == b.id or b.on == a.id:
					continue
				var gap := WorldGen.GAP if a.on == "" and b.on == "" else 0
				check(not WorldGen.overlaps(WorldGen.footprint(a), WorldGen.footprint(b), gap), tag + "items collide %s %s" % [a.id, b.id])
		for spot in world.spots:
			var rect: Array = world.rooms[spot.room].rect
			check(spot.pos[0] >= rect[0] and spot.pos[0] <= rect[2] and spot.pos[2] >= rect[1] and spot.pos[2] <= rect[3], tag + "spot inside room")
		check(world.spots.size() >= 12, tag + "spots %d" % world.spots.size())
	print("%d seeds: min rooms %d, items %d..%d, %.1f ms per seed with checks" % [count, least_rooms, least_items, most_items, float(Time.get_ticks_msec() - start) / count])

func test_hints() -> void:
	var ordered := 0
	for n in 100:
		var world := WorldGen.generate("seed-%d" % n)
		var secret := "%s-%d" % [SECRET, n]
		var treasure := Hints.choose_treasure(world, secret)
		var built := Hints.build(world, treasure, secret)
		check(Hints.candidates(world, built.clues) == [treasure], "seed-%d clues identify one item" % n)
		var distinct := {}
		for text: String in built.pack.texts.values():
			distinct[text] = true
		check(distinct.size() == mini(built.pack.texts.size(), built.clues.size() + Hints.FLAVOUR.size()), "seed-%d no line repeats early" % n)
		check(built.pack.texts.size() == world.spots.size(), "every spot has text")
		var texts: Array = built.pack.texts.values()
		for clue in built.clues:
			check(texts.has(clue.text), "clue is placed")
			if clue.on == "order":
				ordered += 1
		check(not JSON.stringify(built.pack).contains(treasure), "pack hides item id")
		check(JSON.stringify(built) == JSON.stringify(Hints.build(world, treasure, secret)), "hints deterministic")
	print("100 hunts: %d needed the ordinal clue" % ordered)
	var small := WorldGen.generate(WorldGen.DEFAULT_SEED, 1000)
	var published := Hints.publish(small, SECRET)
	var item := WorldGen.item_by_id(small, Hints.choose_treasure(small, SECRET))
	var chain := Chain.new(item.hash, 1000)
	chain.step(1000)
	check(Hints.is_treasure(published.world, published.commitment, chain.result()), "commitment accepts treasure")
	var wrong: Dictionary = small.items[0] if small.items[0].id != item.id else small.items[1]
	var other := Chain.new(wrong.hash, 1000)
	other.step(1000)
	check(not Hints.is_treasure(published.world, published.commitment, other.result()), "commitment rejects other item")
	check(not JSON.stringify(published).contains(chain.result()) and not JSON.stringify(published).contains(item.hash), "publication hides result")

func test_pow() -> void:
	var whole := Chain.new(VECTOR_HASH, 12345)
	check(whole.result() == "", "no result early")
	check(whole.step(1000000), "finishes")
	check(whole.result() == VECTOR_RESULT, "matches independent vector " + whole.result())
	var sliced := Chain.new(VECTOR_HASH, 12345)
	while not sliced.step(77):
		pass
	check(sliced.result() == VECTOR_RESULT, "slicing does not change result")
	var first := Chain.new(VECTOR_HASH, 12345)
	first.step(5000)
	var second := Chain.new(VECTOR_HASH, 12345)
	check(second.restore(JSON.parse_string(JSON.stringify(first.snapshot()))), "restore accepts snapshot")
	second.step(12345)
	check(second.result() == VECTOR_RESULT, "resume matches")
	check(not Chain.new(VECTOR_HASH, 99).restore(first.snapshot()), "restore rejects other iterations")

func cpu_ticks() -> int:
	var file := FileAccess.open("/proc/self/stat", FileAccess.READ)
	if file == null:
		return -1
	var line := file.get_line()
	var fields := line.substr(line.rfind(")") + 2).split(" ")
	return fields[11].to_int() + fields[12].to_int()

func wait_for(worker: Worker, keys: Array) -> bool:
	var deadline := Time.get_ticks_msec() + 120000
	while Time.get_ticks_msec() < deadline:
		if keys.all(func(k): return worker.result(k) != ""):
			return true
		OS.delay_msec(20)
	return false

func test_worker() -> void:
	var first := Worker.new()
	var second := Worker.new()
	first.request(VECTOR_HASH, 12345)
	check(wait_for(first, [VECTOR_HASH]), "worker finishes")
	check(first.result(VECTOR_HASH) == VECTOR_RESULT, "worker matches vector")
	check(first.progress(VECTOR_HASH) == 1.0, "progress complete")
	var hashes := [Rng.sha_hex("a"), Rng.sha_hex("b"), Rng.sha_hex("c")]
	var ticks := cpu_ticks()
	var start := Time.get_ticks_usec()
	first.request(hashes[0], 3000000)
	first.request(hashes[1], 3000000)
	second.request(hashes[2], 3000000)
	var done := wait_for(first, [hashes[0], hashes[1]]) and wait_for(second, [hashes[2]])
	var wall := (Time.get_ticks_usec() - start) / 1e6
	check(done, "queued work finishes")
	if ticks >= 0:
		var cores := (cpu_ticks() - ticks) / 100.0 / wall
		print("two workers, 9M iterations: %.2f s wall, %.2f cores" % [wall, cores])
		check(cores < 1.25, "one core cap")
	first.request(Rng.sha_hex("long"), 100000000)
	OS.delay_msec(200)
	var seen := first.progress(Rng.sha_hex("long"))
	check(seen > 0.0 and seen < 1.0, "progress moves")
	first.cancel(Rng.sha_hex("long"))
	OS.delay_msec(100)
	var held := first.progress(Rng.sha_hex("long"))
	OS.delay_msec(200)
	check(first.progress(Rng.sha_hex("long")) == held and not first.busy(), "cancel pauses")
	var before := Time.get_ticks_msec()
	first.stop()
	second.stop()
	check(Time.get_ticks_msec() - before < 1000, "stop is prompt")
