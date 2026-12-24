extends Node3D

var peer := StreamPeerTCP.new()
var greeted := false

func arg(name: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.get_slice("=", 1)
	return ""

func _ready() -> void:
	peer.connect_to_host("127.0.0.1", arg("port").to_int())

func _process(delta: float) -> void:
	$Box.rotate_y(delta)
	peer.poll()
	if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		if not greeted:
			greeted = true
			peer.put_data((JSON.stringify({"t": "hello", "token": OS.get_environment("TREASURE_TOKEN"), "adapter": RenderingServer.get_video_adapter_name()}) + "\n").to_utf8_buffer())
		if peer.get_available_bytes() > 0:
			$Label.text = peer.get_utf8_string(peer.get_available_bytes())
	elif greeted:
		get_tree().quit()
