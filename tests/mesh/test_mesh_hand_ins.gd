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

var failed: bool = false


func _initialize() -> void:
	_schema_out()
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


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
