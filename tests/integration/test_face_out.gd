extends SceneTree
## OWN TEST (s6 screen; moved out of test_screen.gd by wire-s, no check weakened):
## 08 OUT, config (scripts/integration/model/out.gd, ui/out_panel.gd), headless.
##   absent    with the ring holding nothing: 'd —', the panel up, the cube hidden
##   actions   a switch with no backend says why and its value stays unknown;
##             Download and export say why; a dial tap opens its thresholds; the
##             close goes back; with a backend a refused action says the
##             backend's reason and an accepted setting is shown
##   backend   no title over the dials; the brain pack's state and reason
## (face-l5b) a field the tick does not hold is a dashed cell or no cell, never a 0 or a 1 (one case per field);
##   the teaching memory survives a restart (a file beside the ring's receipts), out and in; a step is next only where drawn
## (face-l5) the map of hexagons through the face's taps (cut map 08; console tests 17 to 28):
##   map       the centre, six views, eleven groups, eighteen different words; the lit view follows came_from
##   steps     step_value / fill_level; a stepped cell steps and says "label: value"; no row: dashed, does nothing
##   access    five permission cells: unasked leads to Allow all once, refused says where and opens Android's page
##   held      add-ons, downloads, wallet, Hexys near, brain, birth: drawn from their tick key, dashed without it
##   teaching  four pulses, each sentence once, restart; the touches that use a handle learn it
##   habit     (o8) habitDays reads the actions' habit days (settings.k) and steps it through setting_set k
##   together  (o8) the three acts together read 05's together / together_seams and tap the same act_* acts
##   birth     the chat's next text is the birth entry only after a touch asked for it

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const OutModel = preload("res://scripts/integration/model/out.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const ActSessionScript = preload("res://scripts/logic/mesh/act_session.gd")
const SIZE: Vector2 = Vector2(400, 890)

var failed: bool = false


func _initialize() -> void:
	_test_absent()
	_test_actions()
	_test_backend()
	_test_map()
	_test_steps()
	_test_access()
	_test_held()
	_test_together()
	_test_habit_days()
	_test_teaching()
	_test_birth()
	_test_absent_fields()
	_test_teaching_file()
	_test_joined_values()
	_test_real_lessons()
	_test_birth_drop()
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
	_at(m, 8)
	s.call("refresh", 3000)
	check(String(m.face_view(8)["align"]) == "d —" and (s.get("out") as Control).visible and not bool(s.get("cube").call("element_rects").size()),
		"absent 08: 'd —', the panel up, the cube hidden")
	s.free()


func _test_actions() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	# 08: settings through setting_set, a value shown only when accepted.
	_at(m, 1)
	_at(m, 8)
	m.tap_fold("Connect")
	check(m.set_setting("discoverable on the mesh", true, 10000) == false and m.setting("discoverable on the mesh") == null
		and m.logged.has("not built: setting_set"), "08 a switch with no backend: reason (to the log, ui1), value stays unknown")
	m.out_act({"do": "download", "pack": "voice"}, 10100)
	check(m.logged.has("not built: download"), "08 Download with no backend: why, to the log (ui1)")
	m.out_act({"do": "export"}, 10200)
	check(m.chat_line(10200)["text"] == "Hexy · nothing to export — no records", "08 export with no records")
	m.tap_dial(0, 10300)
	check(m.out_open == "Screen" and m.dial_who == "user", "08 a dial tap opens its thresholds (Screen · Dials)")
	m.close_config(10400)
	check(m.state == 1, "08 ✕ closes back to where it came from (01)")
	# With a backend.
	var fr := Fakes.FakeRing.new()
	m.ring = fr
	fr.ok = false
	_at(m, 8)
	check(not m.set_setting("reduce motion", true, 11200) and String(m.chat_line(11200)["text"]).ends_with("busy: setting_set"),
		"a refused action says the backend's reason")
	fr.ok = true
	check(m.set_setting("reduce motion", true, 11300) and m.setting("reduce motion") == true and fr.calls[-1] == ["setting_set", {"key": "reduce motion", "value": true}],
		"an accepted setting is shown")
	m.ring = null


func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	# 08: no title over the dials; the pack's state.
	_at(m, 8)
	check(m.title() == "", "08: no state title over the dials")
	m.tap_fold("Brain")
	var brain_rows: Array = m.face_view(8).map.cells
	check(String(brain_rows[1]["line"]).contains("ffbrain-flywire-v1"), "08 Brain: the pack's state and reason from packs")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


# --- (face-l5) the map of hexagons ---------------------------------------------------------------

## A drawer with the rows of the drawing's steps and a toggle (the real drawer has no delta,
## habitDays, tickS or voice row) and two of its own; set_value writes it.
class Drawer:
	extends RefCounted
	var rows: Dictionary = {
		"delta": {"type": "float", "min": 0.0, "max": 0.2, "step": 0.01},
		"habitDays": {"type": "int", "min": 1.0, "max": 8.0, "step": 1.0},
		"tickS": {"type": "float", "min": 0.5, "max": 5.0, "step": 0.5},
		"voice": {"type": "bool"},
		"acts.body_hold_s": {"type": "int", "min": 30.0, "max": 7200.0, "step": 30.0},
		"mesh.link_after_s": {"type": "int", "min": 1.0, "max": 600.0, "step": 1.0},
	}
	var values: Dictionary = {"delta": 0.15, "habitDays": 3, "tickS": 1.0, "voice": true, "acts.body_hold_s": 600, "mesh.link_after_s": 10}

	func row(key: String) -> Dictionary:
		return rows.get(key, {})

	func get_value(key: String) -> Variant:
		return values.get(key)

	func set_value(key: String, v: Variant) -> void:
		values[key] = v


## What a ring's receipts hold for the screen model: where they are kept.
class Receipts:
	extends RefCounted
	var path: String = ""


## A backend that records its acts, writes setting_set into the drawer and refuses what it is told to.
class Ring:
	extends RefCounted
	var calls: Array = []
	var drawer: Object = null
	var refuse: Dictionary = {}
	## Where the ring keeps its receipts (the teaching file lies beside it); null: no receipts.
	var receipts: Object = null

	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args])
		if refuse.has(id):
			return {"ok": false, "reason": String(refuse[id])}
		if id == "setting_set" and drawer != null:
			drawer.call("set_value", String(args["key"]), args["value"])
			return {"ok": true, "reason": "%s = %s" % [String(args["key"]), str(args["value"])]}
		return {"ok": true, "reason": ""}

	func count(id: String) -> int:
		var n: int = 0
		for c in calls:
			if String(c[0]) == id:
				n += 1
		return n


func _model(extra: Dictionary = {}) -> Object:
	var m = ScreenModel.new()
	var tk: Dictionary = Fakes.nothing()
	tk.merge(extra, true)
	m.update(tk, 0)
	_at(m, 8)
	return m


func _map(m: Object) -> Dictionary:
	return m.face_view(8)["map"]


func _tap(m: Object, a: Dictionary, now: int = 5000) -> void:
	m.face_tap(a, now)


func _open(m: Object, group: String, now: int = 5000) -> void:
	if group == "Corners":
		m.face_tap({"do": "group", "group": "Memory"}, now)
		m.face_tap({"do": "cell", "key": "sub:corners"}, now)
		return
	m.face_tap({"do": "group", "group": group}, now)


func _cells(m: Object) -> Array:
	return _map(m)["cells"]


func _cell(m: Object, key: String) -> Dictionary:
	for c in _cells(m):
		if String(c["key"]) == key:
			return c
	return {}


func _statuses(m: Object) -> Array:
	return _cells(m).map(func(c): return String(c["status"]))


func _said(m: Object, now: int) -> String:
	return String(m.chat_line(now)["text"])


func _test_map() -> void:
	var m = _model()
	var map: Dictionary = _map(m)
	var words: Array = [String(map["centre"]["word"])]
	for v in map["views"]:
		words.append(String(v["word"]))
	for s in map["slots"]:
		words.append(String(s["word"]))
	var distinct: Dictionary = {}
	for w in words:
		distinct[w] = true
	check(map["open"] == "" and (map["views"] as Array).size() == 6 and (map["slots"] as Array).size() == 11 and (map["cells"] as Array).is_empty(),
		"console 19: the closed map holds the centre, six views and eleven groups (the twelfth slot is empty)")
	check(words.size() == 18 and distinct.size() == 18 and words.slice(1, 7) == ["Live", "Learn", "Teach", "Connect", "Share", "Reflect"]
		and words.slice(7) == ["Dials", "Senses", "Add-ons", "Mesh", "Voice", "Memory", "Screen", "Leave", "Brain", "Access", "Guide"],
		"console 19: the eighteen words are all different, the drawing's (%s)" % str(words))
	var guides: int = (map["slots"] as Array).filter(func(s): return bool(s["teach"])).size()
	check(guides == 1 and (map["slots"] as Array).size() - guides == 10, "console 19: ten group cells (nine and Permissions) and one Teach cell")
	check(bool(map["centre"]["lit"]) and int(map["from"]) == 1 and (map["views"] as Array).all(func(v): return not bool(v["lit"])),
		"entered from 01: the 01 hexagon is lit, no view")
	# Entered from 07: Reflect is lit (console 26).
	var m7 = ScreenModel.new()
	m7.update(Fakes.nothing(), 0)
	_at(m7, 7)
	m7.turn_until_ms = 0
	m7.go(8, 100)
	var map7: Dictionary = _map(m7)
	check(int(map7["from"]) == 7 and not bool(map7["centre"]["lit"]) and bool(map7["views"][5]["lit"]) and (map7["views"] as Array).filter(func(v): return bool(v["lit"])).size() == 1,
		"console 26: entering 08 from 07 lights Reflect, and only it")
	_tap(m7, {"do": "view", "n": 3}, 6000)
	check(m7.state == 3 and m7.state_key() == "learn", "console 26: a touch on Learn goes to 03")
	var m1 = _model()
	_tap(m1, {"do": "view", "n": 1}, 6000)
	check(m1.state == 1, "console 26: the centre goes to 01")
	# A group opens and closes through the same taps; a dial tap opens the thresholds.
	var mg = _model()
	_open(mg, "Screen")
	check(_map(mg)["open"] == "Screen" and _map(mg)["centre"]["word"] == "Screen" and mg.out_open == "Screen", "a group opens: its name in the centre")
	_tap(mg, {"do": "back"})
	check(_map(mg)["open"] == "" and mg.out_open == "", "the centre of an opened group closes it")
	var md = _model()
	md.tap_dial(0, 6000)
	var cd: Array = _cells(md)
	check(_map(md)["open"] == "human" and cd.size() == 6 and cd.all(func(c): return String(c["status"]) == "dashed") and String(cd[0]["word"]) == "H1",
		"a dial tapped in 08 opens its thresholds: six cells, none set by the app (dashed)")
	_tap(md, {"do": "back"})
	check(_map(md)["open"] == "Dials" and md.dial_who == "", "closing the thresholds goes to Dials")
	_tap(md, {"do": "back"})
	check(_map(md)["open"] == "", "and Dials closes to the map")
	# Every group opens in at most two shells (console 20) and the old keys stay.
	var mall = _model(Fakes.FakeBackend.new().tick_fields(0.7))
	var most: int = 0
	for g in OutModel.RING:
		if not bool(g.get("teach", false)):
			_open(mall, String(g["group"]))
			most = maxi(most, _cells(mall).size())
			check(_cells(mall).size() >= 1, "group %s opens with cells" % String(g["group"]))
	for sub in ["human", "hexy", "remap"]:
		mall.out_open = sub
		most = maxi(most, _cells(mall).size())
	check(most <= 18, "console 20: every group opens in at most 18 cells (%d)" % most)
	var fv: Dictionary = mall.face_view(8)
	check(fv["kind"] == "settings" and fv.has("align") and not fv.has("groups") and fv.has("dial_who") and fv.has("map"),
		"the map is the sole description of held cells")


func _test_steps() -> void:
	check(OutModel.step_value(0.95, 0.0, 1.0, 0.05) == 1.0 and OutModel.step_value(1.0, 0.0, 1.0, 0.05) == 0.0 and OutModel.fill_level(4.0, 1.0, 7.0) == 0.5,
		"console 21: step_value goes round to the minimum, fill_level is where a value lies")
	check(OutModel.eff_step(0.0, 0.2, 0.01) == 0.01 and OutModel.eff_step(1.0, 8.0, 1.0) == 1.0 and OutModel.eff_step(30.0, 7200.0, 30.0) == 360.0,
		"a row's step stands while the round is 20 touches or fewer; else a whole multiple of it")
	var dr := Drawer.new()
	var rg := Ring.new()
	rg.drawer = dr
	var m = _model()
	m.config = dr
	m.ring = rg
	_open(m, "Dials")
	var c: Dictionary = _cell(m, "delta")
	check(String(c["kind"]) == "step" and absf(float(c["level"]) - 0.75) < 1e-6 and String(c["status"]) == "off", "Dials: delta is a stepped cell at .15 of .2 (level .75)")
	_tap(m, {"do": "cell", "key": "delta"}, 6000)
	c = _cell(m, "delta")
	check(absf(float(dr.values["delta"]) - 0.16) < 1e-9 and absf(float(c["level"]) - 0.8) < 1e-6 and _said(m, 6000) == "Hexy · delta: 0.16" and rg.count("setting_set") == 1,
		"console 21: Dials -> delta steps .15 -> .16, fill 80%%, chat \"delta: 0.16\" (%s)" % _said(m, 6000))
	_tap(m, {"do": "cell", "key": "habitDays"}, 6100)
	check(int(dr.values["habitDays"]) == 4 and _said(m, 6100) == "Hexy · habitDays: 4", "console 21: habit days 3 -> 4, chat \"habitDays: 4\" (%s)" % _said(m, 6100))
	dr.values["delta"] = 0.2
	_tap(m, {"do": "cell", "key": "delta"}, 6200)
	check(absf(float(dr.values["delta"])) < 1e-9, "a step past the maximum goes back to the minimum")
	# A big range goes round in at most 21 touches.
	_open(m, "Senses", 6300)
	var big: Dictionary = _cell(m, "acts.body_hold_s")
	var touches: int = 0
	var seen_min: bool = false
	while touches < 40 and not seen_min:
		_tap(m, {"do": "cell", "key": "acts.body_hold_s"}, 6400 + touches)
		touches += 1
		seen_min = int(dr.values["acts.body_hold_s"]) == 30
	check(String(big["kind"]) == "step" and float(big["step"]) == 360.0 and seen_min and touches <= 21, "a 30..7200 row goes round in %d touches (at most 21)" % touches)
	# No row: dashed, no line, and a touch does nothing (console 21: remap needs a row the app has not).
	var m2 = _model()
	var rg2 := Ring.new()
	m2.ring = rg2
	_open(m2, "Dials")
	check(String(_cell(m2, "delta")["status"]) == "dashed" and _cell(m2, "habitDays").is_empty() and String(_cell(m2, "tickS")["status"]) == "dashed",
		"no row for delta, tickS: dashed; habitDays held nowhere: absent")
	_tap(m2, {"do": "cell", "key": "sub:remap"}, 7000)
	var cr: Array = _cells(m2)
	check(_map(m2)["open"] == "remap" and cr.size() == 6 and cr.all(func(x): return String(x["status"]) == "dashed") and String(cr[0]["word"]) == "L1",
		"the remap group: six cells L1..L6, dashed (the app has no remap setting)")
	var said_before: String = _said(m2, 7000)
	_tap(m2, {"do": "cell", "key": "remap 1"}, 7200)
	_tap(m2, {"do": "back"}, 7250)
	_tap(m2, {"do": "cell", "key": "delta"}, 7100)
	_tap(m2, {"do": "cell", "key": "user θ1"}, 7300)
	check(rg2.calls.is_empty() and m2.settings.is_empty() and _said(m2, 7000) == said_before, "a dashed cell does nothing: no act, no setting, no line")
	# A real row with a toggle (Voice): on, a touch says "Voice: off" (console 24).
	var m3 = _model()
	var dr3 := Drawer.new()
	var rg3 := Ring.new()
	rg3.drawer = dr3
	m3.config = dr3
	m3.ring = rg3
	_open(m3, "Voice and words")
	check(String(_cell(m3, "voice")["status"]) == "on", "console 24: Voice and words: the first setting is on")
	_tap(m3, {"do": "cell", "key": "voice"}, 8000)
	check(dr3.values["voice"] == false and _said(m3, 8000) == "Hexy · Voice: off" and String(_cell(m3, "voice")["status"]) == "off", "console 24: a touch says \"Voice: off\" (%s)" % _said(m3, 8000))
	# A refused setting keeps its value and says why.
	rg3.refuse = {"setting_set": "busy: setting_set"}
	_tap(m3, {"do": "cell", "key": "voice"}, 8100)
	check(dr3.values["voice"] == false and _said(m3, 8100) == "Hexy · busy: setting_set", "a refused setting keeps its value and says the backend's reason")


func _test_access() -> void:
	var unknown: Dictionary = {"sight": "no reader", "sound": "unknown", "body": "built in", "place": "no reader", "people": "unknown", "prompt": "built in"}
	var rg := Ring.new()
	var m = _model({"permissions": unknown, "allow_all": {"due": true}})
	m.ring = rg
	_open(m, "Permissions")
	check(_cells(m).size() == 6 and _statuses(m) == ["dashed", "off", "on", "dashed", "off", "off"] and _cells(m).slice(0, 5).map(func(c): return String(c["word"])) == ["Camera", "Micropho", "Motion", "Location", "Nearby"],
		"console 22: the Permissions group holds the five permissions and the state of Allow all (%s)" % str(_statuses(m)))
	_tap(m, {"do": "cell", "key": "permission:sound"}, 5100)
	check(rg.count("allow_all") == 1 and rg.calls.size() == 1, "an unasked permission leads to Allow all, the one requester, once")
	_tap(m, {"do": "cell", "key": "permission:sight"}, 5200)
	check(rg.calls.size() == 1 and _said(m, 5200).contains("no reader"), "a permission with no reader asks nothing and says so")
	_tap(m, {"do": "cell", "key": "allow"}, 5300)
	check(rg.count("allow_all") == 2 and rg.calls.size() == 2, "the Allow all cell is the same one requester")
	# Refused: dim, says where to grant it, opens Android's page, stays refused (console 22).
	var denied: Dictionary = unknown.duplicate()
	denied["sight"] = "denied"
	var rg2 := Ring.new()
	var m2 = _model({"permissions": denied, "allow_all": {"due": false}})
	m2.ring = rg2
	_open(m2, "Permissions")
	check(String(_cell(m2, "permission:sight")["status"]) == "dim", "a refused permission is dim")
	_tap(m2, {"do": "cell", "key": "permission:sight"}, 5100)
	check(_said(m2, 5100).contains("Android Settings > Apps > Hexy > Permissions") and rg2.count("open_settings") == 1 and rg2.count("allow_all") == 0
		and String(_cell(m2, "permission:sight")["status"]) == "dim", "console 22: a touch on a refused Camera says where to grant it and opens Android's page (%s)" % _said(m2, 5100))
	# Everything allowed (cut map case allowed): five on, Allow all on.
	var granted: Dictionary = {"sight": "granted", "sound": "granted", "body": "granted", "place": "granted", "people": "granted", "prompt": "built in"}
	var m3 = _model({"permissions": granted, "allow_all": {"due": false}})
	_open(m3, "Permissions")
	check(_statuses(m3) == ["on", "on", "on", "on", "on", "on"], "everything allowed: five permissions on, and Allow all on")
	# Nothing held: dashed, a touch does nothing.
	var rg4 := Ring.new()
	var m4 = _model()
	m4.ring = rg4
	_open(m4, "Permissions")
	_tap(m4, {"do": "cell", "key": "permission:sound"}, 5100)
	check(_statuses(m4).all(func(s): return s == "dashed") and rg4.calls.is_empty(), "the tick holds no permission: all dashed, nothing asked")
	# Asked: the dialog is open.
	var asked: Dictionary = unknown.duplicate()
	asked["sound"] = "asked"
	var m5 = _model({"permissions": asked})
	_open(m5, "Permissions")
	_tap(m5, {"do": "cell", "key": "permission:sound"}, 5100)
	check(_said(m5, 5100).contains("Android's dialog"), "an asked permission says its dialog is open")
	# Senses: six cells and the walk's hold; unasked leads to Allow all, the rest say the tile's line.
	var rg6 := Ring.new()
	var m6 = _model(Fakes.FakeBackend.new().tick_fields(0.7))
	m6.ring = rg6
	_open(m6, "Senses")
	var sc: Array = _cells(m6)
	check(sc.size() == 7 and sc.slice(0, 6).map(func(c): return String(c["word"])) == ["Sight", "Sound", "Body", "Place", "People", "Prompt"] and String(sc[6]["status"]) == "dashed",
		"console 22: Senses holds six cells and the walk's hold (dashed without a drawer row)")
	_tap(m6, {"do": "cell", "key": "sense:sound"}, 5100)
	check(rg6.count("allow_all") == 1, "an unasked sense leads to Allow all")
	_tap(m6, {"do": "cell", "key": "sense:prompt"}, 5200)
	check(rg6.calls.size() == 1 and _said(m6, 5200) != "", "a sense that is on says its tile's line and asks nothing")


func _test_held() -> void:
	# Add-ons: the three done together are not built (console 23), the installed ones read their state, no key is dashed.
	var m = _model()
	_open(m, "Add-ons · together")
	check(_statuses(m) == ["dim", "dim", "dim", "dashed"], "no add-on list on the tick: the three together are dim, one dashed cell for the list")
	_tap(m, {"do": "cell", "key": "together:Motion"}, 5100)
	check(_said(m, 5100) == "Hexy · Motion: not built in this build.", "console 23: a touch on a dim cell says why (%s)" % _said(m, 5100))
	var rows: Array = [
		{"id": "hexy_sight", "source": "sight", "doors": ["eye"], "version": "1", "on": true, "missing": [], "why": null},
		{"id": "hexy_baro", "source": "place", "doors": ["barometer"], "version": "1", "on": false, "missing": ["permission"], "why": "permission missing: place unknown"},
		{"id": "hexy_ecoloc", "source": "people", "doors": ["gps"], "version": "1", "on": false, "missing": [], "why": "switched off"},
	]
	var ma = _model({"addons": rows})
	_open(ma, "Add-ons · together")
	var ac: Array = _cells(ma)
	check(_statuses(ma) == ["dim", "dim", "dim", "on", "dashed", "off"] and ac.slice(3).map(func(c): return String(c["word"])) == ["sight", "baro", "ecoloc"],
		"installed add-ons: on, dashed (a missing permission) and off, after the three together (%s)" % str(_statuses(ma)))
	_tap(ma, {"do": "cell", "key": "addon:hexy_baro"}, 5100)
	check(_said(ma, 5100).contains("hexy_baro: off") and _said(ma, 5100).contains("permission missing"), "an add-on's touch says its state and why")
	var mn = _model({"addons": []})
	_open(mn, "Add-ons · together")
	check(_cells(mn).size() == 3, "an empty list of add-ons adds no cell")
	# Memory: records, receipts, export, clear, then the wallet.
	var mm = _model()
	_open(mm, "Memory")
	var mc: Array = _cells(mm)
	check(mc.size() == 8 and String(mc[0]["status"]) == "dashed" and int(mc[0]["count"]) == 0 and String(mc[2]["status"]) == "dashed" and String(mc[3]["status"]) == "dashed"
		and mc.slice(4, 7).all(func(c): return String(c["status"]) == "dashed"), "Memory with nothing: no list of records (dashed, not a zero), export and clear dashed, the wallet absent (dashed)")
	var rgm := Ring.new()
	mm.ring = rgm
	_tap(mm, {"do": "cell", "key": "act:export"}, 5100)
	check(rgm.calls.is_empty() and mm.override.is_empty() and _said(mm, 5100) != "Hexy · nothing to export — no records", "export while the records are not held does nothing")
	var me = _model({"records": []})
	_open(me, "Memory")
	check(String(_cell(me, "records")["status"]) == "off" and String(_cell(me, "act:export")["status"]) == "dim" and String(_cell(me, "act:clear")["status"]) == "dim",
		"an empty list of records is held: off, with export and clear dim")
	_tap(me, {"do": "cell", "key": "act:export"}, 5100)
	check(_said(me, 5100) == "Hexy · nothing to export — no records", "export with no records says so (%s)" % _said(me, 5100))
	var wallet: Dictionary = {"balance": 3, "entries": [], "holds": {"skills": 1, "coins": 3, "history_hours": 12}}
	var mw = _model({"records": [{"id": "s1", "name": "wave"}], "wallet": wallet, "receipts_count": 2})
	_open(mw, "Memory")
	check(int(_cell(mw, "records")["count"]) == 1 and int(_cell(mw, "receipts")["count"]) == 2 and int(_cell(mw, "coins")["count"]) == 3
		and int(_cell(mw, "skills")["count"]) == 1 and int(_cell(mw, "hours")["count"]) == 12 and String(_cell(mw, "act:export")["status"]) == "on",
		"Memory with records and a wallet: the counts are the tick's")
	_tap(mw, {"do": "cell", "key": "coins"}, 5100)
	check(_said(mw, 5100) == "Hexy · Coins: 3", "a touch on the coins says the exact count")
	_tap(mw, {"do": "cell", "key": "act:clear"}, 5200)
	check(String(mw.override.get("text", "")) == "Clear all records?", "clear asks first (the shell's confirm card)")
	wallet["balance"] = 40
	var mw2 = _model({"wallet": wallet})
	_open(mw2, "Memory")
	check(int(_cell(mw2, "coins")["count"]) == 16, "a count shows at most 16 marks")
	# Voice and words: the pack, its download and the finder.
	var rg := Ring.new()
	var packs: Dictionary = {"voice": "absent: no voice pack on this device (none)", "brain": "present"}
	var mv = _model({"packs": packs, "voice_available": false, "voice_why": "no runtime"})
	mv.ring = rg
	_open(mv, "Voice and words")
	var vw: Dictionary = _cell(mv, "pack:voice")
	check(String(vw["status"]) == "off" and bool(vw["start"]) and float(vw["level"]) < 0.0 and String(_cell(mv, "voice")["status"]) == "dashed"
		and String(_cell(mv, "qwen")["status"]) == "off" and String(_cell(mv, "pack:finder")["status"]) == "dashed",
		"Voice and words: the pack is a handle to download, Voice has no row (dashed), Qwen is off")
	_tap(mv, {"do": "cell", "key": "pack:voice"}, 5100)
	check(rg.count("download") == 1 and rg.calls[0][1] == {"pack": "voice"}, "a touch on the absent word pack starts the download, once, through the act")
	var md = _model({"packs": packs, "download": {"pack": "voice", "tier": "mid", "state": "downloading", "got": 50, "total": 100, "reason": null, "need": null, "free": null}})
	md.ring = rg
	_open(md, "Voice and words")
	check(absf(float(_cell(md, "pack:voice")["level"]) - 0.5) < 1e-6 and not bool(_cell(md, "pack:voice")["start"]), "downloading: the level is bytes got of total")
	_tap(md, {"do": "cell", "key": "pack:voice"}, 5200)
	check(rg.count("download") == 1 and _said(md, 5200) == "Hexy · voice: downloading 50%", "a touch while it downloads starts nothing and says the share (%s)" % _said(md, 5200))
	var mf = _model({"packs": packs, "download": {"pack": "voice", "state": "failed", "got": 10, "total": 100, "reason": "cut"}})
	_open(mf, "Voice and words")
	check(String(_cell(mf, "pack:voice")["status"]) == "dim" and bool(_cell(mf, "pack:voice")["start"]), "a failed download is dim and a touch tries again")
	var mp = _model({"packs": {"voice": "present", "brain": "present"}, "voice_available": true})
	_open(mp, "Voice and words")
	check(String(_cell(mp, "pack:voice")["status"]) == "on" and String(_cell(mp, "qwen")["status"]) == "on" and not bool(_cell(mp, "pack:voice")["start"]), "the pack present and Qwen loaded are on")
	# Mesh: the link, the Hexys near.
	var peers: Array = [
		{"id": "a1", "name": "hexy-b2", "ring": "here", "band": "here", "bearing": null, "wedge": 1, "hexagram": null, "d": null, "linked": true, "hops": 1, "direct": true, "via": "", "skills": [], "near_s": 12.0},
		{"id": "c3", "name": "hexy-c3", "ring": "near", "band": "near", "bearing": null, "wedge": null, "hexagram": null, "d": null, "linked": false, "hops": 2, "direct": false, "via": "a1", "skills": [], "near_s": 5.0},
	]
	var rg2 := Ring.new()
	var mx = _model({"peers": peers, "mesh": {"state": "on", "why": null, "allow": false}})
	mx.ring = rg2
	_open(mx, "Connect")
	var xc: Array = _cells(mx)
	check(xc.size() == 9 and String(_cell(mx, "mesh")["status"]) == "on" and String(_cell(mx, "peer:a1")["status"]) == "on" and String(_cell(mx, "peer:c3")["status"]) == "off"
		and String(xc[0]["status"]) == "dashed" and String(xc[2]["status"]) == "dashed" and String(xc[3]["status"]) == "dashed",
		"Mesh: the link, one cell for each Hexy near; discover, name and radar frame have no row (dashed) (%s)" % str(_statuses(mx)))
	_tap(mx, {"do": "cell", "key": "peer:c3"}, 5100)
	check(_said(mx, 5100) == "Hexy · a Hexy near: near, 2 hops" and rg2.calls.is_empty(), "a Hexy's touch says how it is heard and asks nothing")
	var mq = _model({"peers": null, "mesh": {"state": "absent", "why": "unknown: not granted", "allow": true}})
	var rg3 := Ring.new()
	mq.ring = rg3
	_open(mq, "Connect")
	check(_cells(mq).size() == 7 and String(_cell(mq, "mesh")["status"]) == "off", "no list of Hexys: no cell for them")
	_tap(mq, {"do": "cell", "key": "mesh"}, 5100)
	check(rg3.count("allow_all") == 1, "a mesh that needs the permission leads to Allow all, once")
	# Brain: tier, pack, the six needs.
	var rg4 := Ring.new()
	var mb = _model({"tier": "real", "packs": {"brain": "absent: no pack", "voice": "present"}, "levels": [0.2, null, 0.5, 0.0, 1.0, 0.7]})
	mb.ring = rg4
	_open(mb, "Brain")
	var bc: Array = _cells(mb)
	check(bc.size() == 14 and String(bc[0]["status"]) == "on" and String(bc[1]["status"]) == "off" and bc.slice(2, 8).map(func(c): return String(c["word"])) == ["DA", "NPF", "OA", "5-HT", "ACh", "Fru"]
		and absf(float(bc[2]["level"]) - 0.2) < 1e-6 and String(bc[3]["status"]) == "dashed" and absf(float(bc[6]["level"]) - 1.0) < 1e-6,
		"Brain: the tier, the pack, the six needs at their levels (an absent level is dashed)")
	_tap(mb, {"do": "cell", "key": "pack:brain"}, 5100)
	check(rg4.count("download") == 1 and rg4.calls[0][1] == {"pack": "brain"}, "an absent brain pack's touch asks the act download (it answers for itself)")
	var mb2 = _model()
	_open(mb2, "Brain")
	check(_statuses(mb2).all(func(s): return s == "dashed") and _cells(mb2).size() == 14, "Brain with nothing on the tick: every cell dashed")
	# Leave: Back and Close keep what leaving saves today (the act leave).
	var rg5 := Ring.new()
	var ml = _model()
	ml.ring = rg5
	_open(ml, "Leave")
	check(_cells(ml).size() == 2 and _statuses(ml) == ["on", "on"], "Leave: Back and Close")
	_tap(ml, {"do": "cell", "key": "act:back"}, 5100)
	check(rg5.count("leave") == 1 and ml.state == 1, "Back: the act leave, and the person is back where they came from")
	var ml2 = _model()
	var rg6 := Ring.new()
	ml2.ring = rg6
	_open(ml2, "Leave")
	_tap(ml2, {"do": "cell", "key": "act:close"}, 5100)
	check(rg6.count("leave") == 1 and ml2.state != 8, "Close: the act leave, 08 closed")
	# Screen: motion and reduce motion have no row: dashed.
	var ms = _model()
	_open(ms, "Screen")
	check(_cells(ms).size() == 2 and _statuses(ms) == ["dashed", "dashed"], "Screen: motion and reduce motion are dashed (no row)")


func _test_teaching() -> void:
	var m = _model()
	check(OutModel.next_teaching(m) == "pinch" and _map(m)["teach"] == "pinch", "console 25: the first pulse is the pinch")
	check(OutModel.learned(m, "pinch") == "Pinch moves in and out." and OutModel.learned(m, "pinch") == "", "console 25: learned says its sentence once")
	check(OutModel.next_teaching(m) == "swipe" and m.settings["teaching"] == ["pinch"], "console 25: the next pulse is the swipe, and the names seen are kept on the model")
	check(OutModel.learned(m, "nothing") == "" and OutModel.next_teaching(m) == "swipe", "a name that is not taught learns nothing")
	for t in ["swipe", "seat", "dial"]:
		OutModel.learned(m, t)
	check(OutModel.next_teaching(m) == "" and _map(m)["teach"] == "", "console 25: all four seen leaves no pulse")
	_tap(m, {"do": "teach"}, 5000)
	check(OutModel.next_teaching(m) == "pinch" and _said(m, 5000) == "Hexy · Teaching started again.", "console 25: the guide starts all four again")
	# The touches that use a handle learn it, and say the sentence in the same touch.
	var m1 = _model()
	_tap(m1, {"do": "view", "n": 1}, 5000)
	check(m1.state == 1 and _said(m1, 5000) == "Hexy · Pinch moves in and out." and OutModel.next_teaching(m1) == "swipe", "a touch on the 01 hexagon is the pinch's move: it says the pinch's sentence once")
	var m2 = _model()
	_tap(m2, {"do": "view", "n": 5}, 5000)
	check(m2.state == 5 and _said(m2, 5000) == "Hexy · Swipe sideways turns the cube; down from the top goes in, up from the bottom comes out." and OutModel.seen_teaching(m2) == PackedStringArray(["swipe"]) and OutModel.next_teaching(m2) == "pinch",
		"a touch on a view hexagon is the swipe's move: it says the swipe's sentence once")
	# Nothing in the model says a sentence by itself on a tick.
	var m3 = _model()
	m3.update(Fakes.nothing(), 9000)
	check(_said(m3, 9000).begins_with("Hexy · ") and not _said(m3, 9000).contains("Pinch"), "a tick says no teaching sentence")


func _test_birth() -> void:
	var rg := Ring.new()
	var m = _model()
	m.ring = rg
	_open(m, "Dials")
	var b: Dictionary = _cell(m, "birth")
	check(String(b["status"]) == "dashed" and String(b["kind"]) == "birth" and not bool(b["held"]), "no birth on the tick: the Birth cell is dashed")
	check(not OutModel.entry(m, "1990-05-17 14:30 -03:00", 7000) and rg.calls.is_empty(), "a chat text is not a birth entry until a touch asked for it")
	_tap(m, {"do": "cell", "key": "birth"}, 7100)
	check(_said(m, 7100).contains("in the chat") and m.has_meta(OutModel.META), "a touch on Birth asks for it in the chat")
	check(OutModel.entry(m, "hello", 7200) and rg.count("birth_set") == 0 and _said(m, 7200).contains("YYYY-MM-DD") and m.has_meta(OutModel.META), "a text that is not one says what is missing and waits")
	check(OutModel.entry(m, "1990-05-17 14:30 -03:00", 7300) and rg.count("birth_set") == 1 and rg.calls[-1][1] == {"date": "1990-05-17", "hour": "14:30", "place": "-03:00"}
		and not m.has_meta(OutModel.META), "the entry goes to the act birth_set as the date, the hour and the place, and the wait ends")
	check(not OutModel.entry(m, "again", 7400), "after it, the chat's text is the chat's")
	var rg2 := Ring.new()
	rg2.refuse = {"birth_set": "a birth hour is HH:MM"}
	var m2 = _model()
	m2.ring = rg2
	_open(m2, "Dials")
	_tap(m2, {"do": "cell", "key": "birth"}, 7100)
	check(OutModel.entry(m2, "1990-05-17 25:99 -03:00", 7200) and _said(m2, 7200) == "Hexy · a birth hour is HH:MM" and m2.has_meta(OutModel.META), "a refused entry says the act's reason and waits for another")
	_tap(m2, {"do": "back"}, 7300)
	check(not m2.has_meta(OutModel.META), "leaving the group ends the wait")
	check(OutModel.parse_birth("2000-1-5 7:05 UTC+5:30") == {"date": "2000-1-5", "hour": "7:05", "place": "UTC+5:30"}
		and OutModel.parse_birth("1990-05-17, 14:30, Z") == {"date": "1990-05-17", "hour": "14:30", "place": "Z"}
		and OutModel.parse_birth("1990-05-17 14:30").is_empty() and OutModel.parse_birth("1990-05-17 -03:00").is_empty() and OutModel.parse_birth("14:30 -03:00").is_empty(),
		"parse_birth takes the date, the hour and the offset in any order; one missing is nothing")
	var held: Dictionary = {"figure": 17, "king_wen": 18, "line": 3, "design": {"figure": 42, "king_wen": 5, "line": 1, "unix": 0, "days_before": 88.0}, "profile": "3/5", "given": {"date": "1990-05-17", "time": "14:30", "utc_offset_minutes": -180}}
	var m3 = _model({"birth": held})
	_open(m3, "Dials")
	_tap(m3, {"do": "cell", "key": "birth"}, 7000)
	check(String(_cell(m3, "birth")["status"]) == "on" and _said(m3, 7000).contains("figure 18") and _said(m3, 7000).contains("design figure 5") and not m3.has_meta(OutModel.META),
		"a birth on the tick: the Birth cell is on and says its figure and the design's (%s)" % _said(m3, 7000))


# --- (face-l5b) a field the tick does not hold is absent, never a number --------------------------

## One case per field: the field is missing (or is not a number the app can hold) and the cell is
## dashed, or there is no cell, never a 0 or a 1.
func _test_absent_fields() -> void:
	# The wallet: the balance, the holds, each hold.
	var mw = _model({"wallet": {"entries": [], "holds": {"skills": 1, "coins": 3, "history_hours": 12}}})
	_open(mw, "Memory")
	check(String(_cell(mw, "coins")["status"]) == "dashed" and int(_cell(mw, "coins")["count"]) == 0 and not String(_cell(mw, "coins")["line"]).contains("Coins: 0")
		and int(_cell(mw, "skills")["count"]) == 1 and int(_cell(mw, "hours")["count"]) == 12, "a wallet without its balance: Coins dashed (no zero), the holds still drawn")
	var mh = _model({"wallet": {"balance": 3, "entries": []}})
	_open(mh, "Memory")
	check(int(_cell(mh, "coins")["count"]) == 3 and String(_cell(mh, "skills")["status"]) == "dashed" and String(_cell(mh, "hours")["status"]) == "dashed"
		and not String(_cell(mh, "skills")["line"]).contains("0") and not String(_cell(mh, "hours")["line"]).contains("0"), "a wallet without its holds: Skills and Hours dashed, no zero")
	var ms = _model({"wallet": {"balance": 3, "holds": {"coins": 3, "history_hours": 12}}})
	_open(ms, "Memory")
	check(String(_cell(ms, "skills")["status"]) == "dashed" and int(_cell(ms, "hours")["count"]) == 12 and int(_cell(ms, "coins")["count"]) == 3, "a hold without skills: Skills dashed, the others drawn")
	var mt = _model({"wallet": {"balance": 3, "holds": {"skills": 1, "coins": 3}}})
	_open(mt, "Memory")
	check(String(_cell(mt, "hours")["status"]) == "dashed" and int(_cell(mt, "skills")["count"]) == 1, "a hold without history_hours: Hours dashed, the others drawn")
	var mb = _model({"wallet": {"balance": -2, "holds": {"skills": 1.5, "history_hours": "12"}}})
	_open(mb, "Memory")
	check(["coins", "skills", "hours"].all(func(k): return String(_cell(mb, k)["status"]) == "dashed"), "a negative, a fractional and a text count are not counts the app holds: dashed")
	var mn = _model({"wallet": {}})
	_open(mn, "Memory")
	check(["coins", "skills", "hours"].all(func(k): return String(_cell(mn, k)["status"]) == "dashed"), "an empty wallet dictionary: all three dashed")
	# The records and the receipts.
	var mr = _model({"records": null, "receipts_count": null})
	_open(mr, "Memory")
	check(String(_cell(mr, "records")["status"]) == "dashed" and String(_cell(mr, "receipts")["status"]) == "dashed" and int(_cell(mr, "records")["count"]) == 0
		and not String(_cell(mr, "records")["line"]).contains("0") and not String(_cell(mr, "receipts")["line"]).contains("0"), "no list of records and no receipts count: dashed, no zero")
	# The birth: the figure, the line, the design's.
	var full: Dictionary = {"king_wen": 18, "line": 3, "design": {"king_wen": 5, "line": 1}}
	for gone in ["king_wen", "line"]:
		var b: Dictionary = full.duplicate(true)
		b.erase(gone)
		var mbirth = _model({"birth": b})
		_open(mbirth, "Dials")
		check(String(_cell(mbirth, "birth")["status"]) == "dashed" and not bool(_cell(mbirth, "birth")["held"]) and not String(_cell(mbirth, "birth")["line"]).contains("figure 0")
			and not String(_cell(mbirth, "birth")["line"]).contains("line 0"), "a birth without its %s: the Birth cell is dashed, no zero" % gone)
	for gone in ["king_wen", "line"]:
		var b2: Dictionary = full.duplicate(true)
		(b2["design"] as Dictionary).erase(gone)
		var md = _model({"birth": b2})
		_open(md, "Dials")
		_tap(md, {"do": "cell", "key": "birth"}, 7000)
		check(String(_cell(md, "birth")["status"]) == "on" and _said(md, 7000) == "Hexy · Birth: figure 18, line 3", "a design without its %s: the birth says its own figure only (%s)" % [gone, _said(md, 7000)])
	var mrange = _model({"birth": {"king_wen": 0, "line": 7}})
	_open(mrange, "Dials")
	check(String(_cell(mrange, "birth")["status"]) == "dashed", "a figure 0 and a line 7 are not a birth the app holds: dashed")
	# The Hexys near: id, hops, linked, name.
	var peers: Array = [
		{"id": "a1", "name": "hexy-a", "linked": true},
		{"id": "b2", "name": "hexy-b", "hops": 0, "linked": true},
		{"id": "c3", "name": "hexy-c", "hops": 2},
		{"id": "d4", "name": "hexy-d", "hops": "2", "linked": false},
		{"name": "no-id", "hops": 1, "linked": true},
		{"id": "e5", "hops": 1, "linked": false},
		{"id": "f6", "name": "hexy-f", "hops": 1, "linked": true},
	]
	var mp = _model({"peers": peers})
	_open(mp, "Connect")
	check(_cells(mp).size() == 7 + 6 and _cell(mp, "peer:").is_empty(), "a Hexy with no id is no cell; the other six are")
	for k in ["peer:a1", "peer:b2", "peer:c3", "peer:d4"]:
		check(String(_cell(mp, k)["status"]) == "dashed" and not String(_cell(mp, k)["line"]).contains("1 hop") and not String(_cell(mp, k)["line"]).contains("0 hop"),
			"%s: a missing or bad hops or linked is a dashed cell, never one hop" % k)
	_tap(mp, {"do": "cell", "key": "peer:a1"}, 5100)
	check(_said(mp, 5100) == "Hexy · hexy-a: hops not held", "the dashed Hexy says what is not held (%s)" % _said(mp, 5100))
	check(String(_cell(mp, "peer:e5")["status"]) == "off" and String(_cell(mp, "peer:e5")["label"]) == "e5" and String(_cell(mp, "peer:f6")["status"]) == "on",
		"a Hexy with no name is drawn by its id (a held value); one that is complete is on")
	# The mesh: no state, no allow.
	var rgq := Ring.new()
	var mq = _model({"mesh": {"why": "waiting"}})
	mq.ring = rgq
	_open(mq, "Connect")
	check(String(_cell(mq, "mesh")["status"]) == "dashed", "a mesh with no state is dashed")
	_tap(mq, {"do": "cell", "key": "mesh"}, 5100)
	check(rgq.calls.is_empty(), "and a touch on it asks nothing")
	var mq2 = _model({"mesh": {"state": "absent", "why": "unknown"}})
	mq2.ring = rgq
	_open(mq2, "Connect")
	_tap(mq2, {"do": "cell", "key": "mesh"}, 5100)
	check(rgq.calls.is_empty() and String(_cell(mq2, "mesh")["status"]) == "off", "a mesh that does not say it needs the permission does not lead to Allow all")
	# The add-ons: id, on, missing.
	var mad = _model({"addons": [{"source": "sight", "on": true}, {"id": "hexy_a", "missing": []}, {"id": "hexy_b", "on": false}, {"id": "hexy_c", "on": false, "missing": []}, {"id": "hexy_d", "on": true}]})
	_open(mad, "Add-ons · together")
	var ac: Array = _cells(mad)
	check(ac.size() == 3 + 4 and _statuses(mad) == ["dim", "dim", "dim", "dashed", "dashed", "off", "on"], "add-ons: none without an id; none that does not say on is lit; one that is off without a missing list is dashed (%s)" % str(_statuses(mad)))
	# The downloads: got and total.
	var packs: Dictionary = {"voice": "absent: none", "brain": "present"}
	for d in [{"pack": "voice", "state": "downloading", "total": 100}, {"pack": "voice", "state": "downloading", "got": 50}, {"pack": "voice", "state": "downloading", "got": 50, "total": 0},
			{"pack": "voice", "state": "downloading", "got": "50", "total": 100}]:
		var mdl = _model({"packs": packs, "download": d})
		_open(mdl, "Voice and words")
		check(float(_cell(mdl, "pack:voice")["level"]) < 0.0 and not String(_cell(mdl, "pack:voice")["line"]).contains("%"), "a download with got or total missing, zero or a text has no level and no share (%s)" % str(d))
	var mdn = _model({"packs": packs, "download": {"state": "downloading", "got": 5, "total": 10}})
	_open(mdn, "Voice and words")
	check(float(_cell(mdn, "pack:voice")["level"]) < 0.0 and bool(_cell(mdn, "pack:voice")["start"]), "a download that does not name its pack is nobody's: no level")
	# The brain: tier, levels, pack.
	var mbr = _model({"tier": "", "levels": [0.5, NAN, "0.5", null, 2.0, -1.0], "packs": {"brain": ""}})
	_open(mbr, "Brain")
	var bc: Array = _cells(mbr)
	check(_statuses(mbr).slice(0, 8) == ["dashed", "dashed", "off", "dashed", "dashed", "dashed", "off", "off"] and absf(float(bc[6]["level"]) - 1.0) < 1e-6 and absf(float(bc[7]["level"])) < 1e-6,
		"brain: a tier that is empty, a level that is NaN, a text or null are dashed; the others are drawn (%s)" % str(_statuses(mbr)))
	# A row without a step is not a stepped cell.
	var dr := Drawer.new()
	dr.rows["delta"] = {"type": "float", "min": 0.0, "max": 0.2}
	dr.rows["habitDays"] = {"type": "int", "step": 1.0}
	var mdr = _model()
	mdr.config = dr
	_open(mdr, "Dials")
	check(String(_cell(mdr, "delta")["status"]) == "dashed" and _cell(mdr, "habitDays").is_empty(), "a drawer row without its step, or without its bounds, is not a stepped cell: delta dashed, habitDays absent")


# --- (face-l5b) the teaching memory survives a restart, out and in ----------------------------------

func _receipts_at(path: String) -> Object:
	var r := Receipts.new()
	r.path = path
	return r


func _forget(path: String) -> void:
	for suffix in ["", ".bak", ".tmp"]:
		var f: String = ProjectSettings.globalize_path(path + OutModel.TEACHING_SUFFIX + suffix)
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(f)


func _test_teaching_file() -> void:
	var path: String = "user://face_l5b_teaching_test"
	_forget(path)
	# No ring, no receipts: nothing is written (a test, the first frames): the names stay on the model.
	var m0 = _model()
	check(OutModel.teaching_path(m0) == "" and OutModel.learned(m0, "pinch") != "" and not FileAccess.file_exists(path + OutModel.TEACHING_SUFFIX), "without a ring nothing is written")
	var rg0 := Ring.new()
	var m00 = _model()
	m00.ring = rg0
	check(OutModel.teaching_path(m00) == "", "a ring with no receipts keeps no file either")
	# A ring with receipts: the names are kept beside them.
	var rg := Ring.new()
	rg.receipts = _receipts_at(path)
	var m = _model()
	m.ring = rg
	check(OutModel.teaching_path(m) == path + OutModel.TEACHING_SUFFIX and OutModel.next_teaching(m) == "pinch", "the file lies beside the ring's receipts; the first pulse is the pinch")
	check(OutModel.learned(m, "pinch") == "Pinch moves in and out." and FileAccess.file_exists(path + OutModel.TEACHING_SUFFIX), "a name learned is written")
	# A restart: a new model, a new ring, the same receipts.
	var rg2 := Ring.new()
	rg2.receipts = _receipts_at(path)
	var m2 = _model()
	m2.ring = rg2
	check(OutModel.seen_teaching(m2) == PackedStringArray(["pinch"]) and OutModel.next_teaching(m2) == "swipe" and OutModel.learned(m2, "pinch") == "" and _map(m2)["teach"] == "swipe",
		"after a restart the pinch is still seen: the swipe is next, and the pinch's sentence is not said again")
	check(OutModel.learned(m2, "swipe") == "Swipe sideways turns the cube; down from the top goes in, up from the bottom comes out.", "the swipe is learned and written")
	var rg3 := Ring.new()
	rg3.receipts = _receipts_at(path)
	var m3 = _model()
	m3.ring = rg3
	check(OutModel.seen_teaching(m3) == PackedStringArray(["pinch", "swipe"]) and OutModel.next_teaching(m3) == "seat", "another restart keeps both")
	# The seat and the dial: learned where their handle is (the frame calls learned), kept too; next only when drawn.
	check(OutModel.next_teaching(m3) == "seat" and OutModel.DRAWN.has("seat") and OutModel.DRAWN.has("dial"), "the seat and dial are taught on the frame")
	check(OutModel.learned(m3, "seat") == "A seat reads the human and Hexy senses." and OutModel.learned(m3, "dial") == "A dial reads the distance between two figures.", "a seat and a dial learned (by the frame's taps) say their sentences once")
	var rg4 := Ring.new()
	rg4.receipts = _receipts_at(path)
	var m4 = _model()
	m4.ring = rg4
	check(OutModel.seen_teaching(m4).size() == 4 and OutModel.next_teaching(m4) == "", "all four seen are kept: no pulse after a restart")
	# The guide starts them again, and the file says so.
	_tap(m4, {"do": "teach"}, 5000)
	var rg5 := Ring.new()
	rg5.receipts = _receipts_at(path)
	var m5 = _model()
	m5.ring = rg5
	check(OutModel.seen_teaching(m5).is_empty() and OutModel.next_teaching(m5) == "pinch" and _said(m4, 5000) == "Hexy · Teaching started again.", "the guide empties the file: the pinch is next after a restart")
	# A file that does not read is no names; a wrong kind is none either; neither stops the guide.
	var f: FileAccess = FileAccess.open(path + OutModel.TEACHING_SUFFIX, FileAccess.WRITE)
	f.store_string("{ not json")
	f.close()
	var f2: FileAccess = FileAccess.open(path + OutModel.TEACHING_SUFFIX + ".bak", FileAccess.WRITE)
	f2.store_string("{\"kind\": \"something else\", \"seen\": [\"pinch\"]}")
	f2.close()
	var rg6 := Ring.new()
	rg6.receipts = _receipts_at(path)
	var m6 = _model()
	m6.ring = rg6
	check(OutModel.seen_teaching(m6).is_empty() and OutModel.next_teaching(m6) == "pinch", "a corrupt file and a file of another kind are no names")
	check(OutModel.learned(m6, "pinch") != "", "and the guide goes on")
	var rg7 := Ring.new()
	rg7.receipts = _receipts_at(path)
	var m7 = _model()
	m7.ring = rg7
	check(OutModel.seen_teaching(m7) == PackedStringArray(["pinch"]), "the next write mends the file")
	# Names in the file that are not taught are dropped.
	var f3: FileAccess = FileAccess.open(path + OutModel.TEACHING_SUFFIX, FileAccess.WRITE)
	f3.store_string("{\"kind\": \"hexy.teaching\", \"v\": 1, \"seen\": [\"pinch\", \"nothing\", \"pinch\", 4]}")
	f3.close()
	var rg8 := Ring.new()
	rg8.receipts = _receipts_at(path)
	var m8 = _model()
	m8.ring = rg8
	check(OutModel.seen_teaching(m8) == PackedStringArray(["pinch"]), "a name the guide does not teach, twice or not a text is dropped")
	# Out and in: a real pinch learns its name; subsequent pinches and the home hexagon keep that lesson learned.
	_forget(path)
	var rg9 := Ring.new()
	rg9.receipts = _receipts_at(path)
	var m9 = ScreenModel.new()
	m9.ring = rg9
	m9.update(Fakes.nothing(), 0)
	check(m9.state == 1 and m9.pinch("out", 100) and m9.state == 8 and _map(m9)["teach"] == "swipe", "out: a real pinch opens 08 and advances to swipe")
	check(m9.pinch("in", 200) and m9.state == 1 and OutModel.next_teaching(m9) == "swipe", "in: a real pinch returns to 01 and keeps pinch learned")
	m9.pinch("out", 300)
	m9.turn_until_ms = 0
	_tap(m9, {"do": "view", "n": 1}, 400)
	check(m9.state == 1 and OutModel.next_teaching(m9) == "swipe", "the 01 hexagon returns home and keeps pinch learned")
	m9.pinch("out", 500)
	check(m9.state == 8 and _map(m9)["teach"] == "swipe", "out again: the swipe pulse, on Reflect")
	var rg10 := Ring.new()
	rg10.receipts = _receipts_at(path)
	var m10 = ScreenModel.new()
	m10.ring = rg10
	m10.update(Fakes.nothing(), 0)
	m10.pinch("out", 100)
	check(m10.state == 8 and _map(m10)["teach"] == "swipe", "restart, out: the swipe pulse, the pinch is not asked again")
	m10.pinch("in", 200)
	m10.pinch("out", 300)
	check(m10.state == 8 and _map(m10)["teach"] == "swipe", "restart, in and out again: the same")
	_forget(path)


func _test_joined_values() -> void:
	var tk: Dictionary = {"growth": {"phase": 3, "cells": 5, "gates": {"skills": "passed", "tendency_days": "not passed", "reply_rate": "passed", "surprise_falling_weeks": "absent"}},
		"skills": [{"steps": 2}], "tendency_days": 4, "reply_rate": 0.5, "corners": [1, 9, 12],
		"habits": {"lines": {1: {"habit": true}, 2: {"habit": false}, 3: {"habit": true}, 4: {"habit": false}, 5: {"habit": false}, 6: {"habit": false}}, "count": 2},
		"peers": [{"id": "p", "linked": true, "hops": 1}], "match": {"p": {"mine": false, "theirs": false, "result": {"sun_figure_distance": 0, "sun_line_distance": 5}}}}
	var m = _model(tk)
	_open(m, "Brain")
	check(_cell(m, "growth:phase").number == 3 and _cell(m, "growth:cells").number == 5, "growth phase and cells retain their counts")
	check(_cells(m).slice(10).map(func(c): return c.status) == ["on", "off", "on", "dashed"], "four gates: passed lit, not passed outlined, absent dashed")
	_tap(m, {"do": "cell", "key": "growth:tendency_days"}, 8000)
	check(_said(m, 8000).contains("Observed tendency days: 4"), "gate touch names its measurement and held evidence in chat")
	_open(m, "Dials")
	check(_cell(m, "habits:count").number == 2 and _cell(m, "habit:1").status == "on" and _cell(m, "habit:2").status == "off", "six habits and their count in Dials")
	_open(m, "Corners")
	check(_cells(m).size() == 12 and _cells(m).filter(func(c): return c.status == "on").map(func(c): return c.key) == ["corner:1", "corner:9", "corner:12"], "all twelve journey corners, in order and lit only when kept")
	_tap(m, {"do": "back"}, 8100)
	check(m.out_open == "Memory", "corners back returns to Memory in the same map")
	_open(m, "Connect")
	check(_cell(m, "peer:p").counts == [0, 5], "peer cell holds both kept match counts, including zero")
	_open(m, "Voice and words")
	check(_cell(m, "reply_rate").number == 0.5, "reply rate reads the held ratio")
	for missing in ["growth", "habits", "corners", "match", "reply_rate"]:
		for null_value in [false, true]:
			var absent: Dictionary = tk.duplicate(true)
			absent.erase(missing)
			if null_value: absent[missing] = null
			var am = _model(absent)
			var group: String = {"growth": "Brain", "habits": "Dials", "corners": "Corners", "match": "Connect", "reply_rate": "Voice and words"}[missing]
			_open(am, group)
			var cells: Array = _cells(am).filter(func(c): return c.key.begins_with(missing.trim_suffix("s") + ":") or c.key == "habits:count" or c.key == missing)
			if missing == "match":
				check(not _cell(am, "peer:p").has("counts"), "absent match makes no result numbers (%s)" % null_value)
			else:
				check(not cells.is_empty() and cells.all(func(c): return c.status == "dashed" and not c.has("number")), "absent %s gives dashed cells, no number (%s)" % [missing, null_value])
	for invalid in ["unrecognised", "off"]:
		var unknown = _model({"mesh": {"state": invalid, "allow": true}})
		_open(unknown, "Connect")
		check(_cell(unknown, "mesh").status == "dashed" and not _cell(unknown, "mesh").allow, "mesh state outside on/waiting/absent is dashed and inert: " + invalid)
	var pack = _model()
	var backend = Ring.new()
	pack.ring = backend
	_open(pack, "Voice and words")
	_tap(pack, {"do": "cell", "key": "pack:voice"}, 8200)
	check(_cell(pack, "pack:voice").status == "dashed" and backend.calls.is_empty(), "voice without a pack or matching download is dashed and inert")


func _test_real_lessons() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	m.wheel(1, 100)
	check(not OutModel.seen_teaching(m).has("swipe"), "wheel turning does not teach swipe")
	m.turn_until_ms = 0
	m.swipe(80, 0, 200)
	check(OutModel.seen_teaching(m).has("swipe"), "real swipe teaches swipe")
	m.turn_until_ms = 0
	m.go(1, 300)
	m.pinch("out", 400)
	check(OutModel.seen_teaching(m).has("pinch") and m.frame_view(400).teach == "seat", "pinch is learned and frame asks for seat")
	m.tap_seat(0, 500)
	check(m.frame_view(500).teach == "dial" and m.stream_view(500).filter(func(d): return d.get("text", "").contains(OutModel.TEACHING_LINES.seat)).size() == 1, "seat learns once and advances the frame pulse")
	m.tap_dial(0, 600)
	check(m.frame_view(600).teach == "" and m.stream_view(600).filter(func(d): return d.get("text", "").contains(OutModel.TEACHING_LINES.dial)).size() == 1, "dial learns once and ends the guide")
	m.tap_dial(0, 700)
	check(m.stream_view(700).filter(func(d): return d.get("text", "").contains(OutModel.TEACHING_LINES.dial)).size() == 1, "dial lesson is said exactly once")


func _test_birth_drop() -> void:
	var m = _model()
	var backend = Ring.new()
	m.ring = backend
	_open(m, "Dials")
	_tap(m, {"do": "cell", "key": "birth"}, 1000)
	var drops: Array = m.stream_view(1000).filter(func(d): return d.kind == "name")
	check(drops.size() == 1 and drops[0].has("field"), "birth prompt is a field-bearing stream drop")
	var id: Variant = drops[0].id
	m.drop_field(id, "2000-01-02 03:04 Z")
	backend.refuse["birth_set"] = "birth refused by fixture"
	m.drop_pressed(id, "Save", 1100)
	check(backend.calls[-1][0] == "birth_set" and not OutModel.card(m).is_empty(), "birth field reaches birth_set and refusal waits")
	check(_said(m, 1100).contains("birth refused by fixture"), "birth refusal says the act's own reason")
	backend.refuse.clear()
	m.send("2000-01-02 03:04 Z", 1200)
	check(OutModel.card(m).is_empty() and backend.count("prompt") == 0 and backend.count("birth_set") == 2, "next chat text retries birth and completion removes the drop without prompt")
	_tap(m, {"do": "cell", "key": "birth"}, 1300)
	var next: Variant = m.stream_view(1300).filter(func(d): return d.kind == "name")[0].id
	m.drop_folded(next, 1400)
	_tap(m, {"do": "cell", "key": "birth"}, 1500)
	check(m.stream_view(1500).any(func(d): return d.kind == "name" and d.id != next), "a folded birth request does not hide a new birth request")


# --- (o8) the acts together on 08 -------------------------------------------------------------

## The three cells of Add-ons · together, from the tick `extra`, opened, with a backend that records.
func _together(extra: Dictionary) -> Object:
	var m = _model(extra)
	m.ring = Fakes.FakeBackend.new()
	_open(m, "Add-ons · together")
	return m


func _test_together() -> void:
	var seams: Dictionary = {"song": {"ready": false, "why": "not built"}, "shot": {"ready": false, "why": "not built"}}
	var ana: Array = [{"id": "p1", "name": "Ana", "band": 0, "hops": 1, "linked": true}]
	var clock: Dictionary = {"ready": true, "instant_ms": 100000}
	# Built, nobody linked: each dim with its own reason; a touch says it and acts nothing.
	var m0 = _together({"together": {"phase": "idle"}, "together_seams": seams})
	check(_statuses(m0).slice(0, 3) == ["dim", "dim", "dim"], "o8: no Hexy linked: the three dim (%s)" % str(_statuses(m0)))
	_tap(m0, {"do": "cell", "key": "together:Motion"}, 5100)
	check(_said(m0, 5100) == "Hexy · rhythm: not linked yet" and m0.ring.calls.is_empty(), "o8: a dim cell says its reason, asks nothing (%s)" % _said(m0, 5100))
	_tap(m0, {"do": "cell", "key": "together:Speakers"}, 5200)
	check(_said(m0, 5200) == "Hexy · song: not built", "o8: the song's seam reason (%s)" % _said(m0, 5200))
	# Linked, no room clock: the session's own reason.
	var mc = _together({"together": {"phase": "idle"}, "together_seams": seams, "peers": ana})
	check(String(_cell(mc, "together:Motion")["status"]) == "dim" and String(_cell(mc, "together:Motion")["line"]).ends_with(ActSessionScript.REASON_CLOCK),
		"o8: no room clock: the rhythm dim with the session's reason")
	# Linked and the clock ready: the rhythm is lit and a touch starts it; the song stays dim.
	var ms = _together({"together": {"phase": "idle"}, "together_seams": seams, "peers": ana, "room_time": clock})
	check(_statuses(ms).slice(0, 3) == ["on", "dim", "dim"], "o8: the rhythm lit, song and shot dim (%s)" % str(_statuses(ms)))
	_tap(ms, {"do": "cell", "key": "together:Motion"}, 5100)
	_tap(ms, {"do": "cell", "key": "together:Camera"}, 5200)
	check(ms.ring.calls.size() == 1 and ms.ring.calls[0][0] == "act_start" and ms.ring.calls[0][1] == {"kind": "rhythm"}, "o8: one touch, one act_start rhythm; a dim shot acts nothing (%s)" % str(ms.ring.calls))
	# An ally's offer: its kind outline (joinable), a touch joins its starter.
	var mo = _together({"together": {"phase": "offered", "kind": "rhythm", "by": "p1", "offer": {"act": "rhythm", "kind": "rhythm", "by": "p1"}}, "together_seams": seams, "peers": ana, "room_time": clock})
	check(String(_cell(mo, "together:Motion")["status"]) == "off" and String(_cell(mo, "together:Motion")["handle"]) == "join", "o8: the offer's cell is joinable (outline)")
	_tap(mo, {"do": "cell", "key": "together:Motion"}, 5100)
	check(mo.ring.calls == [["act_join", {"by": "p1"}]], "o8: a touch on the offer joins its starter (%s)" % str(mo.ring.calls))
	# In an act I started: its cell counts the roster and leaves, the next cell stops.
	var nodes: Array = [{"id": "me1", "me": true}]
	var run: Dictionary = {"phase": "running", "kind": "rhythm", "by": "me1", "roster": ["me1", "p1"]}
	var mr = _together({"together": run, "together_seams": seams, "peers": ana, "room_time": clock, "nodes": nodes})
	var rc: Dictionary = _cell(mr, "together:Motion")
	check(String(rc["status"]) == "on" and int(rc["count"]) == 2 and String(_cell(mr, "together:Speakers")["handle"]) == "stop"
		and String(_cell(mr, "together:Camera")["status"]) == "dim", "o8: running: the rhythm counts two joined, the song's cell stops, the shot dim")
	_tap(mr, {"do": "cell", "key": "together:Motion"}, 5100)
	_tap(mr, {"do": "cell", "key": "together:Speakers"}, 5200)
	check(mr.ring.calls == [["act_leave", {}], ["act_stop", {}]], "o8: leave on the act's cell, stop on the next (%s)" % str(mr.ring.calls))
	# In an act an ally started: no stop; no other start while it runs.
	run["by"] = "p1"
	var mj = _together({"together": run, "together_seams": seams, "peers": ana, "room_time": clock, "nodes": nodes})
	check(_statuses(mj).slice(0, 3) == ["on", "dim", "dim"] and String(_cell(mj, "together:Speakers")["handle"]) == "", "o8: joined, not the starter: leave only (%s)" % str(_statuses(mj)))


func _test_habit_days() -> void:
	# No drawer row, no settings.k: the phone holds no value, dashed, a touch asks nothing.
	var rg := Ring.new()
	var m0 = _model()
	m0.ring = rg
	_open(m0, "Dials")
	_tap(m0, {"do": "cell", "key": "habitDays"}, 5100)
	check(_cell(m0, "habitDays").is_empty() and rg.calls.is_empty(), "o8: habit days not held: no cell, a touch asks nothing")
	# settings.k (the actions' habit_days): a step 1..8; a touch sets k through setting_set.
	var m = _model()
	m.ring = rg
	m.settings["k"] = 8
	_open(m, "Dials")
	var c: Dictionary = _cell(m, "habitDays")
	check(String(c["kind"]) == "step" and int(c["value"]) == 8 and absf(float(c["level"]) - 1.0) < 1e-6, "o8: habit days 8 of 1..8 is a full stepped cell")
	_tap(m, {"do": "cell", "key": "habitDays"}, 5200)
	check(rg.calls == [["setting_set", {"key": "k", "value": 1}]] and int(m.settings["k"]) == 1 and _said(m, 5200) == "Hexy · habitDays: 1",
		"o8: a touch steps 8 round to 1 through setting_set k (%s, %s)" % [str(rg.calls), _said(m, 5200)])
	rg.refuse["setting_set"] = "habit days is 1 to 8"
	_tap(m, {"do": "cell", "key": "habitDays"}, 5300)
	check(int(m.settings["k"]) == 1, "o8: a refused step keeps the held value")
