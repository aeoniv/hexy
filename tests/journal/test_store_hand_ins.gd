extends SceneTree
## THE STORE'S HAND-INS (this repo's own test, not a frozen one).
##
## The frozen store (scripts/core/store.gd) preloaded scripts/brain/character.gd
## and called HexyMsg.sense. Journal may not load brain or the bus schema, so
## the ported store takes both as statics the shell hands in
## (scripts/integration/hand_ins.gd). This proves:
##   1. with nothing handed in, a store has no Character and note_cast puts
##      nothing on a bus (0.0), but the cast still lands in the body;
##   2. a handed-in schema is what note_cast publishes with (1.0, one Sense);
##   3. HandIns.wire() hands the brain's Character in, and the store hears its
##      line flips exactly as the frozen store did.

const HexyStoreScript = preload("res://scripts/logic/journal/store.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")
const HandIns = preload("res://scripts/integration/hand_ins.gd")

var failed: bool = false


class BusStub extends RefCounted:
	var sent: Array = []
	func publish(topic: String, msg: Variant) -> bool:
		sent.append([topic, msg])
		return true
	func subscribe(_topic: String, _cb: Callable) -> int:
		return 1
	func unsubscribe(_id: int) -> void:
		pass
	func last(_topic: String) -> Dictionary:
		return {}


class SchemaStub extends RefCounted:
	func sense(organ: String, door: String, t_ns: int, value: Variant, meta: Dictionary = {}) -> Dictionary:
		return {"kind": "sense", "organ": organ, "door": door, "t_ns": t_ns, "value": value, "meta": meta}


func _initialize() -> void:
	HexyStoreScript.character_script = null
	HexyStoreScript.msg_schema = null

	# 1. Nothing handed in.
	var bare: Node = HexyStoreScript.new()
	check(bare.character == null and bare.get_character() == null,
		"no hand-in: the store has no Character (frozen always built one)")
	var bus := BusStub.new()
	bare.attach_bus(bus)
	var got: float = bare.note_cast("cast_confirmed", {"bits": 42, "moving": 0, "when": 1000, "source": "tap"})
	check(got == 0.0 and bus.sent.is_empty(), "no schema: note_cast puts nothing on the bus and returns 0.0")
	check(bare.body_bits() == 42, "and the cast still landed in the body")
	bare.detach_bus()
	bare.free()

	# 2. A schema handed in.
	HexyStoreScript.msg_schema = SchemaStub.new()
	var with_schema: Node = HexyStoreScript.new()
	var bus2 := BusStub.new()
	with_schema.attach_bus(bus2)
	got = with_schema.note_cast("cast_confirmed")
	check(got == 1.0 and bus2.sent.size() == 1 and bus2.sent[0][0] == "/sense"
		and String(bus2.sent[0][1].get("door", "")) == "cast"
		and String(bus2.sent[0][1].get("organ", "")) == "words",
		"with a schema: note_cast publishes one words/cast Sense on /sense and returns 1.0")
	with_schema.detach_bus()
	with_schema.free()
	HexyStoreScript.msg_schema = null

	# 3. The shell's wiring.
	HandIns.wire()
	check(HexyStoreScript.character_script == CharacterScript,
		"HandIns.wire() hands Character (brain) to HexyStore.character_script")
	var wired: Node = HexyStoreScript.new()
	check(wired.character != null and wired.character.get_script() == CharacterScript
		and wired.get_character() == wired.character,
		"a wired store owns one Character, and get_character returns it")
	wired.character.line_opened.emit(3)
	check(int(wired.last_flip["line"]) == 2 and bool(wired.last_flip["to_yang"])
		and String(wired.last_flip["reason"]) == String(wired.character.fly_neuromodulator(2).get("transmitter", "open")),
		"the store hears the Character's line_opened as a flip (line 3 -> index 2, its transmitter)")
	wired.character.line_closed.emit(3)
	check(int(wired.last_flip["line"]) == 2 and not bool(wired.last_flip["to_yang"]),
		"and line_closed as the flip back")
	wired.free()

	HexyStoreScript.character_script = null
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
