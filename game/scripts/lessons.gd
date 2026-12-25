class_name Lessons
extends Node

const ALL := [
	["walk", "Walk with W A S D and look round with the mouse."],
	["run", "Hold Shift to run."],
	["read", "Stand before a note, graffiti or scrawl on a wall and press E to read it. It goes into the notebook."],
	["notebook", "Press Tab to open the notebook with everything the team has read."],
	["jump", "Press Space to jump."],
	["climb", "Jump at a crate, a bench or a window sill to climb onto it. There is also a ladder in the Furnace Hall."],
	["inspect", "Stand before a thing and press E. The computer then works on it with one core for about ten seconds, and shows whether it hides the treasure. The work goes on while you walk away."],
	["lamp", "Press F for the hand lamp. Some corners are dark."],
	["pick", "Press Q beside a stone on the floor to pick it up. You can hold six."],
	["throw", "Click the left mouse button to throw a stone. Every window pane breaks, and all players see and hear it."],
	["talk", "Press T, type and press Enter to talk. You hear it, and so does everyone in the factory."],
	["post", "In the menu (Esc) you can choose to post your work. Then the results of all things you worked on are sent as claims, never only some of them."],
]
const STORY := """Glassworks is a treasure hunt for several people in an abandoned glass factory, with an old forest around it.

THE GOAL. One of the 217 things in the factory hides the treasure, the heart of the glassworks. Find out which one, inspect it, and be the first to claim it.

THE CLUES. There are 30 notes, graffiti and scrawls on the walls. About six are true and describe the thing: the room it is in, what kind of thing it is, its colour, the chalk mark on it, and in which half of the room it stands. They are riddles. The rest are nonsense, left by workers. Several true clues together leave only one thing. The sun rises in the east; now, late in the afternoon, it stands in the south-west.

THE WORK. Nobody can tell from outside whether a thing hides the treasure, and the program does not know it either. Inspecting a thing starts a calculation that takes one processor core about ten seconds or more. Only the result shows it. So reading the clues saves time against working through all 217 things.

THE CLAIMS. The result of the work is a key. A player who has it can sign a claim that nobody can copy. A player posts the claims for all things they worked on, or for none, so failed tries are visible too. The switch is in the menu and is off at first.

LOGOS. The game starts from Logos Basecamp, an app that runs small programs called modules on your own computer. There is no game server. Positions, chat and claims travel between the players through Logos messaging. Claims are meant to be written to a channel on the Logos blockchain, where everyone can check them; that last step is still being built.

THE PLACE. The Furnace Hall is in the west, twelve more rooms are to the east and north, and a yard with rails and a creek is to the south. Workers left a table by the creek. Someone has put up a tent in the far north-west corner. The forest beyond the fence is dark, and nothing of the hunt is hidden there."""

var main: Node3D
var done := {}
var walked := 0.0
var last := Vector3.INF
var marker: Node3D
var beam: MeshInstance3D
var marked := {}
var left := 0.0


func did(what: String) -> void:
	if done.has(what):
		return
	done[what] = true
	if main.mate:
		main.mate.note({"text": "Your teammate did this for the first time: %s" % what})


func _process(delta: float) -> void:
	var player: Player = main.player
	if last == Vector3.INF:
		last = player.global_position
	var step := player.global_position.distance_to(last)
	last = player.global_position
	if step < 1.0:
		walked += step
	if walked > 4.0:
		did("walk")
	if player.want_run and player.velocity.length() > 3.5:
		did("run")
	if player.state == "mantle" or player.state == "ladder":
		did("climb")
	elif player.shown == "air" and player.velocity.y > 1.0:
		did("jump")
	if marker:
		left -= delta
		marker.rotate_y(delta * 1.4)
		beam.position.y = 0.35 + 0.08 * sin(left * 3.0)
		if left < 0.0 or player.target.get("id", "") == marked.get("id", "-"):
			marker.queue_free()
			marker = null


func show_to_player(thing: Dictionary) -> void:
	if marker:
		marker.queue_free()
	marked = thing
	left = 90.0
	marker = Node3D.new()
	beam = MeshInstance3D.new()
	var shape := PrismMesh.new()
	shape.size = Vector3(0.24, 0.30, 0.24)
	beam.mesh = shape
	beam.rotation.x = PI
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.5, 1.6, 1.9)
	material.no_depth_test = true
	material.render_priority = 110
	beam.material_override = material
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.add_child(beam)
	var middle: Vector3 = (thing.low + thing.high) / 2.0
	marker.position = Vector3(middle.x, thing.high.y, middle.z)
	main.add_child(marker)


func report() -> String:
	var out: PackedStringArray = ["What your teammate has done and not done yet. Teach what is missing when it fits the moment, one thing at a time:"]
	for one: Array in ALL:
		out.append("[%s] %s: %s" % ["done" if done.has(one[0]) else "NOT YET", one[0], one[1]])
	return "\n".join(out)
