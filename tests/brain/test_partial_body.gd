extends SceneTree
const Msg = preload("res://scripts/logic/floor/msg.gd")
const Topic = preload("res://scripts/logic/mesh/topic.gd")
const Store = preload("res://scripts/logic/journal/store.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")
const FC = preload("res://scripts/logic/brain/fly_connectome.gd")
var failed: bool = false
var seen: Array = []
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	failed = failed or not ok
func _on_body(msg: Dictionary) -> void:
	seen.append(msg)
func _initialize() -> void:
	var bus: RefCounted = Topic.new()
	var store: Node = Store.new()
	store.set_body({"bits": 42})
	var before_path: Array = store._path.duplicate()
	store.attach_bus(bus)
	bus.subscribe("/body", _on_body)
	var partial: Dictionary = Msg.body(1, 42, [0.5, 0.5, 0.5, 0.5, 0.5, 0.5],
		0.0, [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0], 0.5, "Day")
	partial["bits"] = null
	partial["heading_rad"] = null
	check(Msg.validate(partial), "partial body is a valid schema variant")
	check(bus.publish("/body", partial) and seen.size() == 1 and bus.last("/body").bits == null,
		"partial body is delivered through topic publish")
	FC.override_pack_dir = "res://packs/missing-b4x"
	CharacterScript.msg_schema = Msg
	var ch: RefCounted = CharacterScript.new()
	ch.attach_bus(bus)
	check(ch.lines() == null and ch.publish_body(2) and seen.size() == 2
		and bus.last("/body").bits == null, "character publishes a partial body through the topic")
	ch.detach_bus()
	FC.override_pack_dir = ""
	check(store.body_bits() == 42 and store._path == before_path and Msg.body_bits(partial) == null
		and Msg.body_to_wire(partial).is_empty(), "absent bits do not record or wire figure zero")
	var from_row: Dictionary = Msg.body_from_wire({"heading_rad": 0.5, "phase": "Day"}, 5)
	check(Msg.validate(from_row) and from_row.bits == null and Msg.body_bits(from_row) == null and Msg.body_to_wire(from_row).is_empty(),
		"a received row with no bits is a valid partial body: bits absent, never figure zero, and it is not re-sent as a figure")
	check(Msg.body_bits(Msg.body_from_wire({"bits": null}, 6)) == null and Msg.body_bits(Msg.body_from_wire({"bits": 0}, 7)) == 0
		and Msg.body_bits(Msg.body_from_wire({"bits": 42}, 8)) == 42, "bits null stays absent; a real 0 and a real 42 stay themselves")
	quit(1 if failed else 0)
