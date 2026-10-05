extends SceneTree
## OWN TEST (s6 screen; moved out of test_screen.gd by wire-s, no check weakened):
## 02 LIVE, the second face (scripts/integration/model/live.gd), headless.
##   absent    with the ring holding nothing: the empty drawing's words, no card
##             (row kept), the frame text in the chat line
##   actions   Allow all with no backend says its reason and changes nothing;
##             with a backend it is act('allow_all'); install, tile and bar taps
##   backend   (B3) no Allow all here; each tile's foot is its state; a tile tap
##             asks nothing and says where Allow all is; what the face draws

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const SIZE: Vector2 = Vector2(400, 890)
const NO_VOICE: String = "Hexy · no voice yet — download the pack"

var failed: bool = false


func _initialize() -> void:
	_test_absent()
	_test_actions()
	_test_backend()
	quit(1 if failed else 0)


func _screen(m: Object, sz: Vector2) -> Control:
	var s: Control = ScreenScript.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.position = Vector2.ZERO
	s.size = sz
	s.call("bind", m)
	return s


## Put the model at state n with no turn running.
func _at(m: Object, n: int) -> void:
	m.turn_until_ms = 0
	m.go(n, 0)
	m.turn_until_ms = 0


func _feed(m: Object, fb: Object, t: int) -> void:
	var tk: Dictionary = Fakes.nothing()
	tk.merge(fb.call("tick_fields", 0.7), true)
	m.update(tk, t)


func _test_absent() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 1000)
	var s: Control = _screen(m, SIZE)
	var want: Array = [ScreenModel.NO_SENSE_READING]
	var n: int = 2
	_at(m, n)
	s.call("refresh", 2000)
	var cube: Control = s.get("cube")
	var f: Control = cube.get("core_face") if n == 1 else cube.get("face")
	var texts: String = " ".join(PackedStringArray((f.get("items") as Array).filter(func(it): return it["type"] == "text").map(func(it): return String(it["text"]))))
	var ok: bool = true
	for w in want:
		ok = ok and texts.replace(" ", "").contains(String(w).replace(" ", ""))
	check(ok, "absent %02d draws %s (%s)" % [n, str(want), texts.left(90)])
	var card: Dictionary = m.card_view()
	check(not card["visible"] and not (s.get("chat").get("accept_button") as Button).visible,
		"absent %02d: no model, no card -- the row stays reserved" % n)
	var line: String = m.chat_line(2000)["text"]
	check(line == (NO_VOICE if n == 1 else "Hexy · " + String(ScreenModel.STATES[n - 1]["line"])),
		"absent %02d: the chat line is the frame text (%s)" % [n, line])
	s.free()


func _test_actions() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	# No backend: the button says its reason and changes nothing.
	var buttons: Array = [[2, {"do": "allow"}, "not built: allow_all"]]
	for b in buttons:
		_at(m, int(b[0]))
		var before: Dictionary = m.tick.duplicate(true)
		m.face_tap(b[1], 5000)
		check(String(m.chat_line(5000)["text"]).ends_with(String(b[2])) and m.state == int(b[0]) and m.tick == before,
			"%02d %s with no backend: '%s', nothing changes" % [int(b[0]), b[1]["do"], b[2]])
	_at(m, 2)
	m.face_tap({"do": "install", "i": 0}, 8000)
	check(m.state == 6 and String(m.chat_line(8000)["text"]).contains("no Hexy near to give an add-on"), "02 + install -> 06, says why")
	_at(m, 2)
	check(m.face_tap({"do": "tile", "i": 5}, 9000).get("focus_prompt", false), "02 Prompt tile focuses the prompt")
	m.face_tap({"do": "tile", "i": 0}, 9000)
	check(String(m.chat_line(9000)["text"]).begins_with("Hexy · camera: no reading · feeds"), "02 tile with nothing on the tick: 'no reading' (%s)" % m.chat_line(9000)["text"])
	m.face_tap({"do": "bar", "i": 1}, 9100)
	check(m.chat_line(9100)["text"] == "Hexy · sound: — (no reading)", "02 bar with nothing on the tick")
	# With a backend.
	var fr := Fakes.FakeRing.new()
	m.ring = fr
	_at(m, 2)
	m.face_tap({"do": "allow"}, 11100)
	check(fr.calls[-1] == ["allow_all", {}], "with a backend: Allow all -> act('allow_all')")
	m.ring = null


func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	# 02 (B3): no Allow all here (it lives on 01); each tile's foot is its state.
	_at(m, 2)
	var v2: Dictionary = m.face_view(2)
	var tiles: Array = v2["tiles"]
	check(String(v2["button"]) == "" and (v2["not_granted"] as PackedStringArray).has("sound") and not bool(v2["absent"]),
		"02: body live and the mic unknown (no Allow all tap on record) -> no Allow all on 02")
	check(tiles[2]["status"] == "live" and tiles[2]["hint"] == "0.7" and tiles[1]["hint"] == "unknown" and tiles[0]["hint"] == "no reader in this build"
		and tiles[4]["hint"] == "unknown" and not tiles.any(func(t): return t["hint"] == "+ install"),
		"02 tiles: body 0.7, sound 'unknown', sight 'no reader in this build', people 'unknown' (b6w: no Connect); no '+ install' where it is not the reason")
	var n_calls: int = fb.calls.size()
	m.face_tap({"do": "tile", "i": 1}, 1000)
	check(fb.calls.size() == n_calls and String(m.chat_line(1000)["text"]) == "Hexy · sound: unknown · Allow all is on 01",
		"02: tapping the mic tile with no Allow all tap on record asks nothing and says Allow all is on 01 (%s)" % m.chat_line(1000)["text"])
	m.face_tap({"do": "tile", "i": 0}, 1100)
	check(String(m.chat_line(1100)["text"]) == "Hexy · camera: no reader in this build · feeds no line · only during a shared shot",
		"02: a tile with no reader says so, and when it would read (%s)" % m.chat_line(1100)["text"])
	var s: Control = _screen(m, SIZE)
	# Model-level calls below: Save runs at once (the deferred, screen-driven
	# Save is tests/integration/test_teach_save.gd's).
	m.defer_save = false
	s.call("refresh", 1200)
	var texts: String = " ".join(PackedStringArray((s.get("cube").get("face").get("items") as Array).filter(func(it): return it["type"] == "text").map(func(it): return String(it["text"]))))
	check(not texts.contains("Allow all") and texts.contains("0.7") and not texts.contains("+ install"), "02 drawn: no Allow all, the body reading, no '+ install'")
	s.free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
