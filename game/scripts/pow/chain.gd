extends RefCounted

var item_hash: String
var iterations: int
var done := 0
var _state: PackedByteArray
var _context := HashingContext.new()

func _init(hash_hex: String, count: int) -> void:
	assert(hash_hex.length() == 64 and hash_hex.is_valid_hex_number() and count > 0)
	item_hash = hash_hex.to_lower()
	iterations = count
	_state = item_hash.hex_decode()

func step(budget: int) -> bool:
	var n := mini(budget, iterations - done)
	var state := _state
	for i in n:
		_context.start(HashingContext.HASH_SHA256)
		_context.update(state)
		state = _context.finish()
	_state = state
	done += n
	return done == iterations

func progress() -> float:
	return float(done) / float(iterations)

func result() -> String:
	if done < iterations:
		return ""
	var data := ("th/pow/v1|%s|%d|" % [item_hash, iterations]).to_utf8_buffer()
	data.append_array(_state)
	_context.start(HashingContext.HASH_SHA256)
	_context.update(data)
	return _context.finish().hex_encode()

func snapshot() -> Dictionary:
	return {"item_hash": item_hash, "iterations": iterations, "done": done, "state": _state.hex_encode()}

func restore(saved: Dictionary) -> bool:
	if saved.get("item_hash") != item_hash or int(saved.get("iterations", 0)) != iterations:
		return false
	var state := str(saved.get("state", ""))
	var count := int(saved.get("done", -1))
	if state.length() != 64 or not state.is_valid_hex_number() or count < 0 or count > iterations:
		return false
	_state = state.hex_decode()
	done = count
	return true
