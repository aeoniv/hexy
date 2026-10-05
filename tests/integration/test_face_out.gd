extends SceneTree
## OWN TEST (s6 screen; moved out of test_screen.gd by wire-s, no check weakened):
## 08 OUT, config (scripts/integration/model/out.gd, ui/out_panel.gd), headless.
##   absent    with the ring holding nothing: 'd —', the panel up, the cube hidden
##   actions   a switch with no backend says why and its value stays unknown;
##             Download and export say why; a dial tap opens its thresholds; the
##             close goes back; with a backend a refused action says the
##             backend's reason and an accepted setting is shown
##   backend   no title over the dials; the brain pack's state and reason
## (face-l5) the map of hexagons through the face's taps (cut map 08; console tests 17 to 28):
##   map       the centre, six views, eleven groups, eighteen different words; the lit view follows came_from
##   steps     step_value / fill_level; a stepped cell steps and says "label: value"; no row: dashed, does nothing
##   access    five permission cells: unasked leads to Allow all once, refused says where and opens Android's page
##   held      add-ons, downloads, wallet, Hexys near, brain, birth: drawn from their tick key, dashed without it
##   teaching  four pulses, each sentence once, restart; the touches that use a handle learn it
##   birth     the chat's next text is the birth entry only after a touch asked for it

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const OutModel = preload("res://scripts/integration/model/out.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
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
	_test_teaching()
	_test_birth()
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
		and String(m.chat_line(10000)["text"]).ends_with("not built: setting_set"), "08 a switch with no backend: reason, value stays unknown")
	m.out_act({"do": "download", "pack": "voice"}, 10100)
	check(String(m.chat_line(10100)["text"]).ends_with("not built: download"), "08 Download with no backend says why")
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
	var brain_rows: Array = (m.face_view(8)["groups"] as Array).filter(func(g): return g["title"] == "Brain")[0]["items"]
	check(String(brain_rows[1]["sub"]).contains("ffbrain-flywire-v1"), "08 Brain: the pack's state and reason from packs")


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


## A backend that records its acts, writes setting_set into the drawer and refuses what it is told to.
class Ring:
	extends RefCounted
	var calls: Array = []
	var drawer: Object = null
	var refuse: Dictionary = {}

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
	check(fv["kind"] == "settings" and fv.has("align") and fv.has("groups") and fv.has("dial_who") and (fv["groups"] as Array).size() == 7,
		"the old panel's keys stay in the view")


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
	check(String(_cell(m2, "delta")["status"]) == "dashed" and String(_cell(m2, "habitDays")["status"]) == "dashed" and String(_cell(m2, "tickS")["status"]) == "dashed",
		"no row for delta, habitDays, tickS: the three cells are dashed")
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
	check(mc.size() == 7 and String(mc[0]["status"]) == "off" and int(mc[0]["count"]) == 0 and String(mc[2]["status"]) == "dim" and String(mc[3]["status"]) == "dim"
		and mc.slice(4).all(func(c): return String(c["status"]) == "dashed"), "Memory with nothing: no records (off), export and clear dim, the wallet absent (dashed)")
	_tap(mm, {"do": "cell", "key": "act:export"}, 5100)
	check(_said(mm, 5100) == "Hexy · nothing to export — no records", "export with no records says so (%s)" % _said(mm, 5100))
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
		and String(_cell(mv, "qwen")["status"]) == "off" and String(_cell(mv, "pack:finder")["status"]) == "off",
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
	check(_said(mx, 5100) == "Hexy · hexy-c3: near, 2 hops" and rg2.calls.is_empty(), "a Hexy's touch says how it is heard and asks nothing")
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
	check(bc.size() == 8 and String(bc[0]["status"]) == "on" and String(bc[1]["status"]) == "off" and bc.slice(2).map(func(c): return String(c["word"])) == ["DA", "NPF", "OA", "5-HT", "ACh", "Fru"]
		and absf(float(bc[2]["level"]) - 0.2) < 1e-6 and String(bc[3]["status"]) == "dashed" and absf(float(bc[6]["level"]) - 1.0) < 1e-6,
		"Brain: the tier, the pack, the six needs at their levels (an absent level is dashed)")
	_tap(mb, {"do": "cell", "key": "pack:brain"}, 5100)
	check(rg4.count("download") == 1 and rg4.calls[0][1] == {"pack": "brain"}, "an absent brain pack's touch asks the act download (it answers for itself)")
	var mb2 = _model()
	_open(mb2, "Brain")
	check(_statuses(mb2).all(func(s): return s == "dashed") and _cells(mb2).size() == 8, "Brain with nothing on the tick: every cell dashed")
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
	check(m2.state == 5 and _said(m2, 5000) == "Hexy · Swipe turns Hexy between six views." and OutModel.seen_teaching(m2) == PackedStringArray(["swipe"]) and OutModel.next_teaching(m2) == "pinch",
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
