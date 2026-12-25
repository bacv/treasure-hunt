extends RefCounted

const Chain := preload("chain.gd")
const SLICE := 2000

static var _core := Mutex.new()

var _lock := Mutex.new()
var _wake := Semaphore.new()
var _thread := Thread.new()
var _queue: Array[String] = []
var _chains := {}
var _progress := {}
var _results := {}
var _stopping := false

func _init() -> void:
	_thread.start(_run, Thread.PRIORITY_LOW)

func request(item_hash: String, iterations: int) -> void:
	var key := item_hash.to_lower()
	_lock.lock()
	if not _results.has(key):
		if not _chains.has(key):
			_chains[key] = Chain.new(key, iterations)
		_queue.erase(key)
		_queue.push_front(key)
	_lock.unlock()
	_wake.post()

func cancel(item_hash: String) -> void:
	_lock.lock()
	_queue.erase(item_hash.to_lower())
	_lock.unlock()

func progress(item_hash: String) -> float:
	var key := item_hash.to_lower()
	_lock.lock()
	var value := 0.0
	if _results.has(key):
		value = 1.0
	else:
		value = _progress.get(key, 0.0)
	_lock.unlock()
	return value

func result(item_hash: String) -> String:
	_lock.lock()
	var value: String = _results.get(item_hash.to_lower(), "")
	_lock.unlock()
	return value

func busy() -> bool:
	_lock.lock()
	var value := not _queue.is_empty()
	_lock.unlock()
	return value

func stop() -> void:
	if not _thread.is_started():
		return
	_lock.lock()
	_stopping = true
	_lock.unlock()
	_wake.post()
	_thread.wait_to_finish()

func _run() -> void:
	while true:
		_lock.lock()
		var stopping := _stopping
		var key: String = "" if _queue.is_empty() else _queue[0]
		var chain: Chain = _chains.get(key)
		_lock.unlock()
		if stopping:
			return
		if chain == null:
			_wake.wait()
			continue
		_core.lock()
		var finished := chain.step(SLICE)
		_core.unlock()
		var value := chain.result() if finished else ""
		_lock.lock()
		_progress[key] = chain.progress()
		if finished:
			_results[key] = value
			_chains.erase(key)
			_queue.erase(key)
		_lock.unlock()
