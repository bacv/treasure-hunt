extends RefCounted

var _key: String
var _counter := 0
var _block := PackedByteArray()
var _at := 0

static func sha(data: PackedByteArray) -> PackedByteArray:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(data)
	return context.finish()

static func sha_hex(text: String) -> String:
	return sha(text.to_utf8_buffer()).hex_encode()

func _init(seed_text: String, label: String) -> void:
	_key = "th/rng/v1|%d|%s|%s" % [seed_text.to_utf8_buffer().size(), seed_text, label]

func next_u32() -> int:
	if _at >= _block.size():
		_block = sha(("%s|%d" % [_key, _counter]).to_utf8_buffer())
		_counter += 1
		_at = 0
	var value := (_block[_at] << 24) | (_block[_at + 1] << 16) | (_block[_at + 2] << 8) | _block[_at + 3]
	_at += 4
	return value

func below(count: int) -> int:
	assert(count > 0)
	var limit := 0x100000000 - (0x100000000 % count)
	var value := next_u32()
	while value >= limit:
		value = next_u32()
	return value % count

func between(low: int, high: int) -> int:
	return low + below(high - low + 1)

func pick(list: Array) -> Variant:
	return list[below(list.size())]

func shuffled(list: Array) -> Array:
	var out := list.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j := below(i + 1)
		var swap: Variant = out[i]
		out[i] = out[j]
		out[j] = swap
	return out
