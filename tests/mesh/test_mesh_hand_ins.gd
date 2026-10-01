extends SceneTree
## THE MESH'S HAND-INS (this repo's own test, not a frozen one).
##
## Two directions cross the layer table here, both through the shell
## (scripts/integration/hand_ins.gd):
##   OUT  the bus schema HexyMsg lives in mesh now, and brain (Character) and
##        journal (HexyStore) may not load mesh -- so the shell hands it to them;
##   IN   what the frozen mesh files loaded from techs mesh may not load is
##        handed in to the mesh receivers below.
## Each receiver is checked twice: with nothing handed in (and what it does
## then), and after HandIns.wire().

const HandIns = preload("res://scripts/integration/hand_ins.gd")
const HexyMsgScript = preload("res://scripts/logic/mesh/msg.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")
const HexyStoreScript = preload("res://scripts/logic/journal/store.gd")
const MeshPeerScript = preload("res://scripts/logic/mesh/mesh_peer.gd")

var failed: bool = false


func _initialize() -> void:
	_schema_out()
	_mesh_peer_door()
	quit(1 if failed else 0)


## OUT: the schema handed to brain and journal.
func _schema_out() -> void:
	CharacterScript.msg_schema = null
	HexyStoreScript.msg_schema = null
	var bare: RefCounted = CharacterScript.new()
	check(bare.body_msg(1000).is_empty() and bare.phase_msg(1000).is_empty(),
		"no schema: a Character's body_msg/phase_msg answer {}")
	HandIns.wire()
	check(CharacterScript.msg_schema == HexyMsgScript, "HandIns.wire() hands HexyMsg (mesh) to Character.msg_schema")
	check(HexyStoreScript.msg_schema == HexyMsgScript, "HandIns.wire() hands HexyMsg (mesh) to HexyStore.msg_schema")
	var ch: RefCounted = CharacterScript.new()
	var body: Dictionary = ch.body_msg(1000)
	check(HexyMsgScript.validate(body) and String(body.get("kind", "")) == "body",
		"a wired Character's body_msg is a valid HexyMsg Body")
	check(HexyMsgScript.validate(ch.phase_msg(1000)), "and its phase_msg a valid HexyMsg Phase")


## IN: MeshPeer.adapter_script, the add-on door to IxMesh (senses).
class FakeIxMesh extends Object:
	signal peer_found(id: String, peer_name: String)
	signal peer_lost(id: String)
	signal event_received(id: String, json: String)
	var started_as: String = ""
	func start(n: String) -> void:
		started_as = n
	func stop() -> void:
		pass
	func broadcast(_json: String) -> void:
		pass


class FakeDoor extends RefCounted:
	static var plugin: Object = null
	static var made: int = 0
	func _init(_needs: String = "", _tag: String = "", _real: String = "", _mock: String = "") -> void:
		made += 1
	func present() -> bool:
		return true
	func attach(_absent_line: String = "") -> Object:
		return plugin


func _mesh_peer_door() -> void:
	MeshPeerScript.adapter_script = null
	var bare: Node = MeshPeerScript.new()
	root.add_child(bare)
	var err: int = bare.start("hexy-handin", "handin-%d" % Time.get_ticks_usec())
	check(err == OK and bare.backend_name() == "lan",
		"no door handed in: MeshPeer.start takes the LAN backend (frozen desktop)")
	bare.stop()
	bare.queue_free()

	# Built BEFORE the hand-in: the door is read in start(), not at construction.
	var early: Node = MeshPeerScript.new()
	root.add_child(early)
	var plugin := FakeIxMesh.new()
	FakeDoor.plugin = plugin
	MeshPeerScript.adapter_script = FakeDoor
	check(FakeDoor.made == 0, "handing a door in builds nothing by itself")
	err = early.start("hexy-handin")
	check(err == OK and early.backend_name() == "nearby" and plugin.started_as == "hexy-handin",
		"a peer built before the hand-in still starts through the handed-in door (nearby)")
	check(early.peer_count() == -1, "and, as frozen, reports -1 peers on Nearby rather than a guessed 0")
	early.stop()
	early.queue_free()
	FakeDoor.plugin = null
	MeshPeerScript.adapter_script = null
	plugin.free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
