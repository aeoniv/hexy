extends SceneTree
## OWN TEST:
## 02 LIVE, the second face (scripts/integration/model/live.gd), headless.

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Live = preload("res://scripts/integration/model/live.gd")
const SIZE: Vector2 = Vector2(400, 890)
const NO_VOICE: String = "Hexy · no voice yet — download the pack"

var failed: bool = false

func _initialize() -> void:
	_test_absent()
	_test_actions()
	_test_backend()
	_test_readings_and_permission()
	_test_download_words()
	_test_habits()
	quit(1 if failed else 0)

func _screen(m: Object, sz: Vector2) -> Control:
	var s: Control = ScreenScript.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.position = Vector2.ZERO
	s.size = sz
	s.call("bind", m)
	return s

func _at(m: Object, n: int) -> void:
	m.turn_until_ms = 0
	m.go(n, 0)
	m.turn_until_ms = 0

func _feed(m: Object, fb: Object, t: int) -> void:
	var tk: Dictionary = Fakes.nothing()
	tk.merge(fb.call("tick_fields", 0.7), true)
	m.update(tk, t)

## The tick's habits reach 02 as one value per line (D61): null absent, else
## the run's fraction of settings.k, 1.0 held; JSON string keys read alike.
func _test_habits() -> void:
	var m = ScreenModel.new()
	m.settings["k"] = 4
	var tk: Dictionary = Fakes.nothing()
	tk["habits"] = {"lines": {"1": {"run": 1, "habit": false}, "2": {"run": 4, "habit": true}, "3": {"run": null, "habit": false}}, "count": 1}
	m.update(tk, 1000)
	_at(m, 2)
	check(m.face_view()["habits"] == [0.25, 1.0, null, null, null, null], "02 habits from the tick %s" % str(m.face_view()["habits"]))
	tk["habits"] = null
	m.update(tk, 2000)
	check(m.face_view(2)["habits"] == [null, null, null, null, null, null], "02 habits absent with no measure")
	for n in [1, 3, 4, 5, 6, 7, 8]:
		check(not m.face_view(n).has("habits"), "habits only on 02: face %d has none" % n)
	tk["habits"] = {"lines": {"1": {"run": 1, "habit": false}}, "count": 0}
	m.settings["k"] = 2
	m.update(tk, 3000)
	check(m.face_view(2)["habits"][0] == 0.5, "02 fraction follows a changed threshold %s" % str(m.face_view(2)["habits"][0]))

func _test_absent() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 1000)
	var s: Control = _screen(m, SIZE)
	var want: Array = [ScreenModel.NO_SENSE_READING]
	var n: int = 2
	_at(m, n)
	s.call("refresh", 2000)
	var cards: Array = m.stream_view().filter(func(d): return String(d.id).begins_with("card:"))
	check(cards.is_empty(), "absent %02d: no card" % n)
	s.free()

func _test_actions() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	_at(m, 2)
	
	m.face_tap({"do": "jump", "n": 1}, 8000)
	check(m.state == 1, "02 jump 1 -> goes to 01")
	_at(m, 2)
	
	m.face_tap({"do": "source", "i": 0}, 9000)
	var v: Dictionary = m.face_view(2)
	check(v["open_source"] == 0, "02 source tap opens honeycomb")
	
	m.face_tap({"do": "close_source"}, 9200)
	var v3: Dictionary = m.face_view(2)
	check(v3["open_source"] == -1, "02 close_source resets honeycomb")

	var tk: Dictionary = Fakes.nothing()
	tk["addons"] = [{"id": "hexy_test", "source": "sight", "on": false, "missing": [], "why": "switched off"}]
	m.update(tk, 9250)
	m.face_tap({"do": "source", "i": 0}, 9260)
	m.face_tap({"do": "addon", "name": "hexy_test"}, 9300)
	check(String(m.chat_line(9300)["text"]).contains("hexy_test: off") and String(m.chat_line(9300)["text"]).contains("switched off"), "02 addon tap says its name")

func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	var tk: Dictionary = Fakes.nothing()
	tk.merge(fb.call("tick_fields", 0.7), true)
	tk["addons"] = [{"id": "hexy_sight", "source": "sight"}]
	tk["download"] = {"state": "downloading", "got": 100, "total": 200}
	m.update(tk, 0)
	_at(m, 2)
	var v2: Dictionary = m.face_view(2)
	var tiles: Array = v2["tiles"]
	check(tiles[0]["has_addon"] == true, "02 tiles: sight has addon")
	check(tiles[1]["has_addon"] == false, "02 tiles: sound has no addon")
	check(v2["download"]["state"] == "downloading", "02 view holds download info")

func _test_readings_and_permission() -> void:
	var m = ScreenModel.new()
	var tk: Dictionary = Fakes.nothing()
	tk["human_signals"] = [null, null, {"value": 0.6, "source": "body"}, null, null, null]
	tk["addons"] = []
	m.update(tk, 0)
	_at(m, 2)
	var tiles: Array = m.face_view(2)["tiles"]
	check(tiles[2]["value"] != null and absf(float(tiles[2]["level"]) - 0.6) < 0.001 and not tiles[2]["has_addon"], "02 own body reading without add-on")
	check(tiles[0]["value"] == null and tiles[0]["level"] == 0.0, "02 absent reading stays absent")
	tk["addons"] = [{"id": "eye", "source": "sight", "on": false, "missing": ["permission"], "why": "permission missing"}]
	m.update(tk, 100)
	tiles = m.face_view(2)["tiles"]
	check(tiles[0]["has_addon"] and tiles[0]["value"] == null, "02 listed off add-on does not create a reading")
	var fb := Fakes.FakeBackend.new()
	m.ring = fb
	tk["permissions"] = {"sight": "no reader", "sound": "denied", "body": "built in", "place": "no reader", "people": "unknown", "prompt": "built in"}
	m.update(tk, 200)
	_at(m, 2)
	var before: int = fb.calls.size()
	m.face_tap({"do": "source", "i": 1}, 300)
	check(fb.calls.size() == before and m.allow_due(), "02 missing permission opens Allow all without asking yet")
	var drop: Dictionary = m.stream_view().filter(func(d): return d.kind == "permission")[0]
	tk["allow_all"] = {"due": false}
	m.update(tk, 301)
	var offered: Array = m.stream_view().filter(func(d): return d.kind == "permission")
	check(offered.size() == 1 and offered[0].id == drop.id and offered[0].text != "", "02 source offer survives a backend tick before its answer")
	m.drop_pressed(drop.id, "Allow all", 302)
	check(not m.allow_due() and m.stream_view().all(func(d): return d.kind != "permission"), "02 answered offer leaves the stream")
	var asks: int = 0
	for call in fb.calls.slice(before):
		if call[0] == "allow_all": asks += 1
	check(asks == 1 and Live.STATE["open_source"] != 1, "02 source permission asks the one shared requester")
	m.face_tap({"do": "source", "i": 1}, 400)
	drop = m.stream_view().filter(func(d): return d.kind == "permission")[0]
	m.drop_folded(drop.id, 401)
	m.update(tk, 402)
	check(not m.allow_due() and not m.allow_offered, "02 folded source offer stays folded after a tick")

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true

func _test_download_words() -> void:
	var m = ScreenModel.new()
	var n: int = 0
	for state in ["idle", "downloading", "verifying", "failed", "downloading", "done"]:
		var tk: Dictionary = {"download": {"pack": "voice", "state": state, "got": 10, "total": 100, "reason": "wrong_hash" if state == "failed" else null}}
		m.update(tk, n * 1000)
		var before: Array = m.stream_view()
		tk.download.got = 50
		m.update(tk, n * 1000 + 1)
		check(m.stream_view() == before, "02 download %s is said once despite byte progress" % state)
		if state != "idle":
			var last: String = String(m.logged[-1]) if not m.logged.is_empty() else ""
			check(last.contains("started" if state == "downloading" else state) and (state != "failed" or last.contains("wrong_hash"))
				and not before.any(func(d): return String(d.text).contains(" download: ")), "(bg2) 02 download %s words and reason go to the log, not the stream" % state)
		n += 1

	var unnamed = ScreenModel.new()
	unnamed.update({"download": {"state": "verifying"}}, 0)
	check(unnamed.logged[-1] == "verifying", "unnamed download logs only its stage, never Model")
