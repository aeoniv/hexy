extends SceneTree
## OWN TEST (gd6, owner: "why tilt if this is motion???" + "BODY slot = gesture remote
## configuration"). Through the FACE's own tap path (ui/faces/face_learn.gd hit_at -> model
## face_tap) and the chat's chips:
##   slots     page one: motion light mic body baro loc (no tilt); page two has no steps
##   tilt      a saved tilt skill shows on motion (and a tilt card opens motion's)
##   (b205b, mock v7: the Body slot and its gesture list left the cube)
##   board     Learn's + -> sign: the board of the 64 sign poses, a capture running
##   gesture   peace found on Live: its ring cell's chips are this phone's actions; torch saved

const Ring = preload("res://scripts/integration/ring.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const Face = preload("res://ui/faces/face_learn.gd")
const RemoteMap = preload("res://scripts/logic/body/remote_map.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
const LearnSlots = preload("res://scripts/integration/model/learn_slots.gd")
const TOY_PACK: String = "res://tests/golden/ffbrain-toy-pack"
const RECEIPTS: String = "user://test_lb_receipts.json"
const MAP: String = "user://test_lb_remote.json"

var failed: bool = false
var _t: int = 60_000_000
var _face: Control = null


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok


func _initialize() -> void:
	var iso: Array = Isolate.paths("lb")
	RemoteMap.path = MAP
	if FileAccess.file_exists(MAP):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(MAP))
	RemoteMap.reset_cache()
	FlyConnectomeScript.override_pack_dir = TOY_PACK
	var ring = Ring.new(RECEIPTS, Clock.fake(_t))
	ring.config.autosave = false
	ring.tick(_t)
	var m = ScreenModel.new()
	m.ring = ring
	m.update(ring.tick(_t), _t)
	m.turn_until_ms = 0
	m.go(4, _t)
	m.turn_until_ms = 0
	m.update(ring.tick(_t), _t)
	_face = Face.new()
	root.add_child(_face)
	_face.size = Vector2(400, 400)
	_test(m)
	_face.free()
	ring.close()
	FlyConnectomeScript.override_pack_dir = ""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(MAP))
	RemoteMap.path = RemoteMap.DEFAULT_PATH
	RemoteMap.reset_cache()
	Isolate.clean(iso)
	quit(1 if failed else 0)


func _proof(prefix: String) -> Array:
	return ProofScript.tail.filter(func(l): return String(l).begins_with("hexy proof: " + prefix))


func _tap_at(m: Object, p: Vector2) -> Dictionary:
	_face.show_view(m.face_view(4), 1.0)
	var a: Dictionary = _face.hit_at(p)
	m.face_tap(a, _t)
	return a


func _said() -> String:
	var l: Array = _proof("say")
	return String(l[-1]) if not l.is_empty() else ""


func _test(m: Object) -> void:
	ProofScript.tail.clear()
	var ids: Array = (m.face_view(4).slots as Array).map(func(s): return String(s.id))
	check(ids == ["motion", "light", "mic", "body", "baro", "loc"], "page one: body took tilt's slot (%s)" % str(ids))
	m.guide_pressed("more", _t)
	var ids2: Array = (m.face_view(4).slots as Array).map(func(s): return String(s.id))
	check(not ids2.has("steps") and not ids2.has("tilt"), "page two: steps folded into motion (%s)" % str(ids2))
	m.guide_pressed("back", _t)

	# a saved tilt skill lives on motion now
	check(Sense.input_of({"input": "tilt", "name": "tip"}) == "motion" and String(Sense.CARD_OF.get("tilt", "")) == "motion",
		"tilt skills and the tilt card are motion's")

	# (b205b, mock v7) no Body slot inside the cube. The board of the 64 sign poses: Learn's "+" ->
	# sign starts the capture of a sign; what a shape does is set where it is found, on Live's ring.
	m.set_meta("learn_slot_open", "")
	m.ring_refresh()
	check(not (m.face_view(4).get("v7", {}) as Dictionary).is_empty() and (m.ring_cells() as Array).map(func(c): return c.id) == ["+"],
		"Learn: the capture, the ring's + (%s)" % str(m.ring_cells()))
	m.face_tap({"do": "ring_cell", "id": "+"}, _t)
	m.guide_pressed("sign", _t)
	var bv: Dictionary = m.face_view(4).get("board", {})
	check((bv.get("cells", []) as Array).size() == 64 and not (bv.get("practice", {}) as Dictionary).is_empty(),
		"+, sign: the board of the 64 sign poses, a sign's capture running")
	# peace, found on Live: its ring cell's chips are this phone's actions; one saves to the map file
	var Commands = load("res://scripts/logic/body/commands.gd")
	var keep_c: String = Commands.path
	Commands.path = "user://test_lb_commands.json"
	Commands.reset_cache()
	m.turn_until_ms = 0
	var tk: Dictionary = m.ring.tick(_t)
	tk["permissions"] = {load("res://scripts/logic/floor/spine.gd").SENSE_SIGHT: "granted"}
	m.update(tk, _t)
	m.go(2, _t)
	m.turn_until_ms = 0
	m.command_found("peace")
	m.face_tap({"do": "ring_cell", "id": "peace"}, _t)
	var labels: Array = (m.guide_view().chips as Array).map(func(c): return c.label)
	check(labels.has("torch") and labels.has("buzz") and labels.has("sound"), "peace on Live's ring: this phone's actions (%s)" % str(labels))
	m.guide_pressed("torch", _t)
	check(bool(RemoteMap.load_map().peace.on) and String(RemoteMap.load_map().peace.action) == "torch", "torch: on and saved to the file")
	check(_proof("ring_set id=peace action=torch ok=true").size() == 1, "ring_set proof")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Commands.path))
	Commands.path = keep_c
	Commands.reset_cache()
