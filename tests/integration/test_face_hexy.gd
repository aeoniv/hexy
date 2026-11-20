extends SceneTree
## OWN TEST (s6 screen; moved out of test_screen.gd by wire-s, no check weakened):
## 01 HEXY, the first face (scripts/integration/model/hexy.gd), headless.
##   absent    with the ring holding nothing: no word and no button on the
##             face (the view keeps the missing pack line for the chat), no
##             card (row kept), the frame text in the chat line, the struts dashed
##   actions   Download pack with no backend says its reason and changes nothing;
##             with a backend it is act('download', {pack}); a strut tap, raise
##             with no model, an anchor tap leaving the core
##   backend   the receipts so far
##   real      a real ring tick: dashed exactly while the brain tier is not real

const Ring = preload("res://scripts/integration/ring.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const RECEIPTS: String = "user://test_face_hexy_receipts.json"
const SIZE: Vector2 = Vector2(400, 890)
const NO_VOICE: String = "Hexy · no voice yet — download the pack"

var failed: bool = false


func _initialize() -> void:
	_clean()
	_test_absent()
	_test_actions()
	_test_backend()
	_test_real_ring()
	_test_glance()
	_clean()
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
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth ask on opening has its own test (test_connect_compat)
	m.update(Fakes.nothing(), 1000)
	var s: Control = _screen(m, SIZE)
	var n: int = 1
	_at(m, n)
	s.call("refresh", 2000)
	var cube: Control = s.get("cube")
	var f: Control = cube.get("core_face") if n == 1 else cube.get("face")
	check((f.get("items") as Array).is_empty() and (f.get("hits") as Array).is_empty(),
		"absent 01: no word and no button on the face (the console's core is an empty span) [31]")
	var v1: Dictionary = m.face_view(1)
	check(bool(v1["absent"]) and String(v1["line"]) == ScreenModel.NO_BRAIN and String(v1["button"]) == "Download pack",
		"absent 01: the view still says why (no brain pack) for the chat, not for the face")
	var card: Dictionary = m.card_view()
	check(not card["visible"] and (s.get("model").call("stream_view") as Array).is_empty(),
		"absent %02d: no model, no card -- the row stays reserved" % n)
	var line: String = m.chat_line(2000)["text"]
	check(line == ("" if n == 1 else "Hexy · " + String(ScreenModel.STATES[n - 1]["line"])),
		"absent %02d: the chat line is the frame text; (cl2) on 01 with no voice it says nothing (%s)" % [n, line])
	_at(m, 1)
	s.call("refresh", 4000)
	var tens: Dictionary = s.get("cube").get("core_view")
	check((tens["struts"] as Array).all(func(st): return st["absent"]), "absent 01: the struts dashed (no brain pack)")
	s.free()


func _test_actions() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	# No backend: the button says its reason and changes nothing.
	var buttons: Array = [[1, {"do": "download", "pack": "brain"}, "not built: download"]]
	for b in buttons:
		_at(m, int(b[0]))
		var before: Dictionary = m.tick.duplicate(true)
		m.face_tap(b[1], 5000)
		check(m.logged.has(String(b[2])) and m.state == int(b[0]) and m.tick == before,
			"%02d %s with no backend: '%s', nothing changes" % [int(b[0]), b[1]["do"], b[2]])
	_at(m, 1)
	m.face_tap({"do": "strut", "i": 3}, 9800)
	check(m.chat_line(9800)["text"] == "Hexy · calm: — (no brain pack)", "01 strut tap: '{need}: — (no brain pack)'")
	m.raise_card(9900)
	check(m.chat_line(9900)["text"] == "Hexy · " + String(ScreenModel.PLAIN[ScreenModel.NO_VOICE_TEXT]), "raise with no model: the no-voice line in plain words (ui1)")
	var under: int = m.pos + 2
	m.face_tap({"do": "anchor"}, 9950)
	check(m.state == under, "01 an anchor tap leaves the core to the current face (engine.ts toggleCore)")
	# With a backend.
	var fr := Fakes.FakeRing.new()
	m.ring = fr
	_at(m, 1)
	m.face_tap({"do": "download", "pack": "brain"}, 11000)
	check(fr.calls.size() == 1 and fr.calls[0] == ["download", {"pack": "brain"}] and String(m.chat_line(11000)["text"]).contains("downloading"),
		"with a backend: Download pack -> act('download', {pack: brain})")
	m.ring = null


func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	# 01: notes.
	_at(m, 1)
	_feed(m, fb, 8000)
	check((m.face_view(1)["notes"] as PackedStringArray).has("receipts 2"), "01: the receipts so far")


func _test_real_ring() -> void:
	preload("res://scripts/logic/brain/fly_connectome.gd").override_pack_dir = "res://packs/ffbrain-flywire-v2"
	var ring = Ring.new(RECEIPTS)
	var out: Dictionary = ring.tick(7_000_000)
	var m = ScreenModel.new()
	m.config = ring.config
	m.ring = ring
	m.update(out, 0)
	var v1: Dictionary = m.face_view(1)
	check(bool(v1["absent"]) == (out.tier != "real"), "01: dashed with 'no brain yet' exactly while the brain tier is not real (%s)" % str(out.tier))
	m.ring = null
	ring.close()


func _test_glance() -> void:
	var m = ScreenModel.new()
	var tk: Dictionary = Fakes.nothing()
	m.update(tk, 0)
	check((m.face_view(1)["glance"] as Array).is_empty(), "glance: no peer on the tick, no blip")
	tk["peers"] = [
		{"id": "a", "name": "A", "band": "here", "wedge": 2, "hops": 1, "direct": true, "linked": true, "last_seen_ms": 20000},
		{"id": "b", "name": "B", "band": "near", "wedge": null, "hops": 3, "direct": false, "linked": true, "via": "a", "last_seen_ms": 14000},
		{"id": "c", "name": "C", "band": "here", "wedge": 4, "hops": 1, "direct": true, "linked": false, "last_seen_ms": 20000},
		{"id": "d", "name": "D", "band": "gone", "wedge": 4, "hops": 1, "direct": true, "linked": true, "last_seen_ms": 0},
		{"id": "unheard", "name": "Unheard", "band": "here", "wedge": 4, "hops": 1, "direct": true, "linked": true}]
	m.update(tk, 20000)
	var g: Array = m.face_view(1)["glance"]
	check(g.size() == 3 and g[0]["id"] == "a" and g[1]["id"] == "b" and g[2]["id"] == "c", "(ds1, D112) radar: observed Hexys draw, linked or not; expired and unheard peers do not")
	check(String(g[0]["name"]) == "A" and String(g[2]["name"]) == "C", "(ds1) radar: a name the person gave is the blip's name")
	check(is_equal_approx(float(g[0]["angle"]), 90.0) and float(g[0]["blur"]) == 0.0 and float(g[0]["light"]) == 1.0, "glance: a direct one at its wedge, sharp, light 1")
	check(float(g[1]["blur"]) == 1.0 and is_equal_approx(float(g[1]["light"]), 0.55) and int(g[1]["hops"]) == 3 and not g[1].has("dim"), "glance: no facing is the most blurred; a six-second-old advert is light .55")
	var keep: Array = tk["peers"]
	# Old identities have aged out before testing the next set of observations.
	tk["peers"] = [{"id": "r", "name": "R", "band": "near", "wedge": 1, "hops": 2, "direct": false, "linked": true, "via": "a", "last_seen_ms": 34000}]
	m.update(tk, 40000)
	var r: Array = m.face_view(1)["glance"]
	check(r.size() == 1 and float(r[0]["blur"]) == 0.5 and is_equal_approx(float(r[0]["light"]), 0.55) and is_equal_approx(float(r[0]["angle"]), 45.0), "glance: heard through another is blur .5, light .55, at its wedge")
	tk["peers"] = keep
	for p: Dictionary in keep:
		if p.id in ["a", "b", "c"]:
			p.last_seen_ms += 40000
	m.update(tk, 60000)
	check(m.face_view(5)["marks"].size() == 3 and not m.face_view(2).has("glance"), "glance: 05 keeps its marks; only 01 carries the glance")
	# (ds1) ix4's said name, never the mesh id; 08's radar.visible hides the blips (on by default).
	tk["peers"] = [{"id": "x1", "name": "hexy-65d8", "band": "here", "wedge": 0, "hops": 1, "direct": true, "last_seen_ms": 80000},
		{"id": "x2", "name": "hexy-9a01", "band": "near", "wedge": 4, "hops": 2, "direct": true, "last_seen_ms": 74000}]
	m.update(tk, 80000)
	var n: Array = m.face_view(1)["glance"]
	check(n.size() == 2 and String(n[0]["name"]) == "the first Hexy near" and String(n[1]["name"]) == "the second Hexy near", "(ds1) radar: a minted name is said by order, no id (%s)" % str(n.map(func(e): return e["name"])))
	check(m.radar_visible(), "(ds1) radar.visible on by default")
	m.settings["radar.visible"] = false
	m.update(tk, 81000)
	check((m.face_view(1)["glance"] as Array).is_empty() and m.face_view(5)["marks"].size() == 2, "(ds1) radar.visible off: 01's blips hidden, 05 still lists the Hexys near")
	m.settings.erase("radar.visible")

func _clean() -> void:
	for p in [RECEIPTS]:
		for f in [p, p + ".bak", p + ".tmp"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
