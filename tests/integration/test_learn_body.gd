extends SceneTree
## OWN TEST (gd6, owner: "why tilt if this is motion???" + "BODY slot = gesture remote
## configuration"). Through the FACE's own tap path (ui/faces/face_learn.gd hit_at -> model
## face_tap) and the chat's chips:
##   slots     page one: motion light mic body baro loc (no tilt); page two has no steps
##   tilt      a saved tilt skill shows on motion (and a tilt card opens motion's)
##   body      tap Body: 16 gestures drawn on the face, no sense card, centre = back
##   gesture   tap peace: its chips (this phone's actions, turn on, friend's phone, back)
##   change    chip torch: saved to the map file, Hexy says one line; friend's phone: only
##             friend actions offered; turn off: off and said; back, back: Body closed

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

	# tap Body through the face
	var a: Dictionary = _tap_at(m, _face.slot_at(3))
	check(String(a.get("do", "")) == "learn_slot" and String(a.get("id", "")) == "body", "the Body slot tapped (%s)" % str(a))
	# (b204, owner) Body opens the board of the 64 sign poses; "gestures" turns to the remote's map
	check((m.face_view(4).get("board", {}).get("cells", []) as Array).size() == 64, "Body opens the board of the 64 sign poses")
	m.face_tap({"do": "learn_board", "set": "gestures"}, 0)
	var rv: Dictionary = m.face_view(4).get("remote", {})
	# (b176) the "+ pose" cell follows the "+ new" one
	check((rv.get("gestures", []) as Array).size() == 18 and String((rv.gestures as Array)[-2].id) == "new" and String((rv.gestures as Array)[-1].id) == LearnSlots.NEW_POSE and m.sense_card_view().is_empty(), "Body: 16 gestures + the new and the pose cells, no sense card (%d %s)" % [(rv.get("gestures", []) as Array).size(), str(m.sense_card_view().keys())])
	check(String(m.guide_view().text).begins_with("Tap a gesture") and (m.guide_view().chips as Array).map(func(c): return c.label) == ["back"],
		"Body: 'Tap a gesture', a back chip")
	_face.show_view(m.face_view(4), 1.0)
	check(String(_face.hit_at(_face.size / 2.0).get("set", "")) == "back", "the centre is back")

	# tap peace (index 4) through the face
	var gi: int = RemoteMap.ids().find("peace")
	a = _tap_at(m, _face.gesture_at(gi))
	check(String(a.get("id", "")) == "peace" and String(m.face_view(4).remote.pick) == "peace", "peace picked on the face")
	var labels: Array = (m.guide_view().chips as Array).map(func(c): return c.label)
	check(labels == ["sound", "vibrate", "torch", "photo", "song", "rest", "cast", "find", "turn on", "friend's phone", "back"],
		"peace: this phone's actions, turn on, friend's phone, back (%s)" % str(labels))
	m.guide_pressed("torch", _t)
	check(bool(RemoteMap.load_map().peace.on) and String(RemoteMap.load_map().peace.action) == "torch", "torch: on and saved to the file")
	check(String(m.guide_view().text) == "Peace: torch on this phone.", "the line (%s)" % m.guide_view().text)
	check(_proof("learn_remote id=peace set=action v=torch ok=true").size() == 1, "learn_remote proof")
	m.guide_pressed("friend's phone", _t)
	labels = (m.guide_view().chips as Array).map(func(c): return c.label)
	check(labels == ["sound", "vibrate", "torch", "photo", "turn off", "this phone", "back"] and String(RemoteMap.load_map().peace.target) == "friend",
		"friend's phone: only the friend's actions (%s)" % str(labels))
	m.guide_pressed("turn off", _t)
	check(not bool(RemoteMap.load_map().peace.on) and String(m.guide_view().text) == "Peace is off.", "turn off: off, said")
	var cell: Dictionary = (m.face_view(4).remote.gestures as Array)[gi]
	check(not bool(cell.on), "the face's peace cell is off")
	m.guide_pressed("back", _t)
	check(String(m.face_view(4).remote.pick) == "", "back: the gesture list")
	m.guide_pressed("back", _t)
	check((m.face_view(4).get("remote", {}) as Dictionary).is_empty() and (m.face_view(4).slots as Array).size() == 6, "back again: the six slots")
	var body: Dictionary = (m.face_view(4).slots as Array)[3]
	check(String(body.state) == "learned" and int(body.skills) == 6, "the Body slot shows the gestures on (%s)" % str(body))
