class_name Link
extends Node

const STEP := 0.05

signal received(message: Dictionary)
signal closed

var peer := StreamPeerTCP.new()
var port := 0
var greeted := false
var buffer := PackedByteArray()


func _init(to: int) -> void:
	port = to


func _ready() -> void:
	peer.connect_to_host("127.0.0.1", port)


func send(message: Dictionary) -> void:
	if not greeted:
		return
	peer.put_data((JSON.stringify(message) + "\n").to_utf8_buffer())


func tell(at: Array, extra: Array, feed: Variant) -> void:
	var message := {"t": "pos", "at": at, "extra": extra}
	if feed is float or feed is int:
		message["feed"] = int(feed * 1000.0)
	send(message)


func _process(_delta: float) -> void:
	peer.poll()
	var status := peer.get_status()
	if status == StreamPeerTCP.STATUS_CONNECTING:
		return
	if status != StreamPeerTCP.STATUS_CONNECTED:
		set_process(false)
		closed.emit()
		return
	if not greeted:
		greeted = true
		peer.set_no_delay(true)
		send({"t": "hello", "token": OS.get_environment("TREASURE_TOKEN"), "adapter": RenderingServer.get_video_adapter_name()})
	var waiting := peer.get_available_bytes()
	if waiting > 0:
		buffer.append_array(peer.get_data(waiting)[1])
	var end := buffer.find(10)
	while end >= 0:
		var message: Variant = JSON.parse_string(buffer.slice(0, end).get_string_from_utf8())
		buffer = buffer.slice(end + 1)
		if message is Dictionary:
			received.emit(message)
		end = buffer.find(10)
