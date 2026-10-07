extends SceneTree
## 08 OUT DRAWN (face-l5, ui/out_panel.gd), headless, off-screen, at the two sizes of the scene the
## panel is handed: the column between the large dials and the chat band, 412 x 488 (screen 412 x 840)
## and 360 x 388 (screen 360 x 740), u = 1, plus one scaled screen. The panel is built from the model's
## own view, and a state is reached the way a person reaches it: through the panel's hits and the
## model's taps (hit_at -> face_tap), never by setting a state by hand.
##   numbers   console 17 to 19 at both phones: o, cell, pitches, outer, side clearance, the 19 cells apart,
##             opposite faces on opposite cells, the two rings' neighbours
##   closed    two guide circles, the 01 hexagon, six views, eleven groups: positions, words, modes, hits
##   opened    each group through its hit: the name in the centre, the cells on the kit's honeycomb
##   cases     the cut map's 08 cases: empty, allowed, denied, group, step, done, again
##   pulse     one hexagon brighter at a time: the 01 hexagon (pinch), Reflect (swipe), none for seat and dial
##   frame     every mark inside the circle of radius 158 o and inside the panel; no two hexagons touch; no text;
##             every hit has a tap id the model lists, and its whole rectangle lies
##             inside the scene without overlapping another; the size is what the real screen hands 08, read from it
##   numbers   the honeycomb's places are written in the test from the cut map (cell k at honeycombCell(k) x 1.85), not read from out_cell
##   (face-l5b) a lit flag or a status the view does not give is a dashed hexagon; out and in with the teaching file

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const OutModel = preload("res://scripts/integration/model/out.gd")
const OutPanel = preload("res://ui/out_panel.gd")
const Frame = preload("res://ui/frame_geometry.gd")
const Hex = preload("res://ui/hex_handle.gd")
const Kit = preload("res://ui/kit.gd")
## The console's two phones (screen width, screen height). The panel's size is what the screen hands 08 at each: its column
## between the large dials band and the chat band, both 176 high (u = 1: a screen smaller than the design phone is laid out 1:1).
const PHONES: Array = [[412.0, 840.0], [360.0, 740.0]]
## The honeycomb's places, cell 0 to 18, in the screen model's px at o = 1: the cut map's cell k = honeycombCell(k) x 1.85, worked out
## by hand from out.ts / honeycomb.ts (x = 30 q, y = 20 sqrt3 (r + q / 2), the shells' walks) and written here, not read from out_cell.
const HONEY: Array = [Vector2(0.0, 0.0),
	Vector2(55.50, 32.04), Vector2(0.0, 64.09), Vector2(-55.50, 32.04), Vector2(-55.50, -32.04), Vector2(0.0, -64.09), Vector2(55.50, -32.04),
	Vector2(111.0, 64.09), Vector2(55.50, 96.13), Vector2(0.0, 128.17), Vector2(-55.50, 96.13), Vector2(-111.0, 64.09), Vector2(-111.0, 0.0),
	Vector2(-111.0, -64.09), Vector2(-55.50, -96.13), Vector2(0.0, -128.17), Vector2(55.50, -96.13), Vector2(111.0, -64.09), Vector2(111.0, 0.0)]

var failed: bool = false
var audited: int = 0
var bad: Array = []


## What a ring's receipts hold for the screen model: where they are kept (the teaching file lies beside it).
class Receipts:
	extends RefCounted
	var path: String = ""


## A backend that records its acts and writes setting_set into the drawer.
class Ring:
	extends RefCounted
	var calls: Array = []
	var drawer: Object = null
	var receipts: Object = null

	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args])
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


class Drawer:
	extends RefCounted
	var rows: Dictionary = {
		"delta": {"type": "float", "min": 0.0, "max": 0.2, "step": 0.01},
		"habitDays": {"type": "int", "min": 1.0, "max": 8.0, "step": 1.0},
		"voice": {"type": "bool"},
	}
	var values: Dictionary = {"delta": 0.15, "habitDays": 3, "voice": true}

	func row(key: String) -> Dictionary:
		return rows.get(key, {})

	func get_value(key: String) -> Variant:
		return values.get(key)

	func set_value(key: String, v: Variant) -> void:
		values[key] = v


func _initialize() -> void:
	_numbers()
	for ph in PHONES:
		var handed: Vector2 = _handed(float(ph[0]), float(ph[1]))
		check(handed.is_equal_approx(Vector2(float(ph[0]), float(ph[1]) - 2.0 * Frame.CHAT_BAND)),
			"the screen hands 08 the column between the large dials and the chat band: %s at %dx%d" % [str(handed), int(ph[0]), int(ph[1])])
		_run(handed.x, handed.y, 1.0)
		_joined_readings(handed)
	_run(533.6, 700.0, 1.295)
	_screen_run()
	_input_run()
	_missing_run()
	check(bad.is_empty() and audited > 150, "every mark lies inside the circle of radius 158 o and the panel, no two hexagons touch, there is no text, and every hit (whole rectangle) has a tap id the model lists (%d views, %s)" % [audited, str(bad.slice(0, 4))])
	quit(1 if failed else 0)


## What the real screen hands 08 at a phone's size: the panel's size.
func _handed(sw: float, sh: float) -> Vector2:
	var m = _model()
	var s: Control = ScreenScript.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.position = Vector2.ZERO
	s.size = Vector2(sw, sh)
	s.call("bind", m)
	var size_now: Vector2 = (s.get("out") as Control).size
	s.free()
	return size_now


# --- helpers -------------------------------------------------------------------------------------

func _model(extra: Dictionary = {}, rec: Object = null) -> Object:
	var m = ScreenModel.new()
	if rec != null:
		m.ring = rec
	var tk: Dictionary = Fakes.nothing()
	tk.merge(extra, true)
	m.update(tk, 0)
	m.turn_until_ms = 0
	m.go(8, 0)
	m.turn_until_ms = 0
	return m


func _panel(m: Object, w: float, h: float, u: float, tag: String):
	var f = OutPanel.new()
	root.add_child(f)
	f.size = Vector2(w, h)
	f.show_view(m.face_view(8), u)
	_audit(f, tag)
	return f


## A person's touch: the action under `p`, said to the model, the panel drawn again.
func _press(m: Object, f, p: Vector2, now: int, tag: String) -> Dictionary:
	var a: Dictionary = f.hit_at(p)
	if not a.is_empty():
		m.face_tap(a, now)
	f.show_view(m.face_view(8), f.u)
	_audit(f, tag)
	return a


func _hexes(f) -> Array:
	return (f.items as Array).filter(func(it): return String(it["type"]) == "hex")


func _circles(f) -> Array:
	return (f.items as Array).filter(func(it): return String(it["type"]) == "circle")


func _pulses(f) -> Array:
	return _hexes(f).filter(func(it): return bool(it["pulse"]))


func _centre_of(f, i: int) -> Vector2:
	return (_hexes(f)[i]["hex"]).centre


func _near(a: Vector2, b: Vector2, tol: float = 0.03) -> bool:
	return a.distance_to(b) <= tol


## Every mark inside the circle of radius 158 o and the panel, no text, no two hexagons touching, every hit
## with an id of the model that lands on itself.
func _audit(f, tag: String) -> void:
	audited += 1
	var k: float = f.map_scale()
	var c: Vector2 = f.size / 2.0
	var reach: float = OutPanel.REACH * k + 0.001
	var box: Rect2 = Rect2(Vector2.ZERO, f.size).grow(0.5)
	for it: Dictionary in f.items:
		match String(it["type"]):
			"circle":
				if (it["c"] as Vector2).distance_to(c) + float(it["r"]) + float(it["width"]) / 2.0 > reach:
					bad.append("%s circle" % tag)
			"hex":
				for p: Vector2 in (it["hex"].points() as PackedVector2Array):
					if p.distance_to(c) > reach or not box.has_point(p):
						bad.append("%s hex %s" % [tag, str(p)])
						break
				for reading: Dictionary in it.get("readings", []):
					if not box.encloses(reading.rect):
						bad.append("%s numeric mark outside scene" % tag)
			_:
				bad.append("%s item %s" % [tag, it["type"]])
	var hx: Array = _hexes(f)
	for i in range(hx.size()):
		for j in range(i + 1, hx.size()):
			if not Geometry2D.intersect_polygons(hx[i]["hex"].points(), hx[j]["hex"].points()).is_empty():
				bad.append("%s hexes %d and %d touch" % [tag, i, j])
	var scene: Rect2 = Rect2(Vector2.ZERO, f.size).grow(0.5)
	for h: Dictionary in f.hits:
		var a: Dictionary = h["action"]
		var r: Rect2 = h["rect"]
		# (rd2) rd_build is the panel's own (it opens the RD build sheet), not a model tap.
		if not OutModel.TAPS.has(String(a.get("do", ""))) and String(a.get("do", "")) != "rd_build":
			bad.append("%s hit %s" % [tag, str(a)])
		if not scene.encloses(r):
			bad.append("%s touch outside scene %s" % [tag, r])
		if f.hit_at((h["rect"] as Rect2).get_center()) != a:
			bad.append("%s hit does not land on itself %s" % [tag, str(a)])
	for i in range(f.hits.size()):
		for j in range(i + 1, f.hits.size()):
			if f.hits[i].rect.intersects(f.hits[j].rect):
				bad.append("%s overlapping targets %d / %d" % [tag, i, j])


func _joined_readings(sz: Vector2) -> void:
	var m = _model({"growth": {"phase": 5, "cells": 30, "gates": {"skills": "passed", "tendency_days": "not passed", "reply_rate": "absent"}},
		"habits": {"lines": {1: {"habit": true}, 2: {"habit": false}}, "count": 1}, "corners": [1, 12], "reply_rate": 0.5,
		"peers": [{"id": "p", "linked": true, "hops": 1}], "match": {"p": {"mine": false, "theirs": false, "result": {"sun_figure_distance": 0, "sun_line_distance": 5}}}})
	var expected: Dictionary = {"Brain": ["5", "30"], "Dials": ["1"], "Memory": [], "Corners": [], "Connect": ["0", "5"], "Voice and words": ["0.5"]}
	for group: String in expected:
		m.face_tap({"do": "group", "group": "Memory" if group == "Corners" else group}, 0)
		if group == "Corners": m.face_tap({"do": "cell", "key": "sub:corners"}, 0)
		var f = _panel(m, sz.x, sz.y, 1, "joined " + group)
		var readings: Array = []
		for it: Dictionary in _hexes(f):
			for reading: Dictionary in it.readings:
				readings.append(reading.text)
		check(readings == expected[group] and _hexes(f).size() <= 19, "%s draws the held counts only, within two shells at %s" % [group, sz])
		f.free()


# --- the console's numbers ------------------------------------------------------------------------

func _numbers() -> void:
	for wh in [[412.0, 840.0, 0.924, 146.0, 142.0, 88.8, 177.7, 55.4, 48.0], [360.0, 740.0, 0.759, 120.0, 118.0, 73.0, 146.0, 45.6, 39.5]]:
		var w: float = float(wh[0])
		var r: Dictionary = OutPanel.out_metrics(w, float(wh[1]))
		var tag: String = "%dx%d" % [int(w), int(wh[1])]
		check(absf(float(r["scale"]) - float(wh[2])) < 0.001 and absf(float(r["outer"]) - float(wh[3])) < 0.6 and absf(float(r["dial_gap"]) - float(wh[4])) < 1.0
			and absf(float(r["shell1"]) - float(wh[5])) < 0.1 and absf(float(r["shell2"]) - float(wh[6])) < 0.15, "console 17: out_metrics at %s equals the cut map's table (%s)" % [tag, str(r)])
		check(float(r["dial_gap"]) > 100.0 and w / 2.0 - 37.0 - 20.0 - float(r["outer"]) > 2.0, "console 17: the dial gap is over 100 and the side clearance over 2 at %s" % tag)
		check(absf(float(r["shell1"]) - sqrt(3.0) * 30.0 * 1.85 * float(r["scale"])) < 1e-6 and absf(float(r["shell2"]) - 2.0 * float(r["shell1"])) < 1e-6,
			"console 17: shell1 = sqrt3 x 30 x 1.85 x o and shell2 = 2 x shell1 at %s" % tag)
		check(absf(OutPanel.CELL.x * float(r["scale"]) - float(wh[7])) < 0.1 and absf(OutPanel.CELL.y * float(r["scale"]) - float(wh[8])) < 0.1, "console 17: the hexagon is 60 x 52 times o: %.1f x %.1f at %s" % [OutPanel.CELL.x * float(r["scale"]), OutPanel.CELL.y * float(r["scale"]), tag])
	# The 19 cells (0..18) are more than 60 apart; one edge normal separates any two by more than 4 o.
	var verts: Array = [Vector2(-15, -26), Vector2(15, -26), Vector2(30, 0), Vector2(15, 26), Vector2(-15, 26), Vector2(-30, 0)]
	var apart: bool = true
	var gap: bool = true
	for s in [0.924, 0.759]:
		for i in range(19):
			for j in range(i + 1, 19):
				var a: Vector2 = OutPanel.out_cell(i)
				var b: Vector2 = OutPanel.out_cell(j)
				if a.distance_to(b) <= 60.0:
					apart = false
				var best: float = -INF
				for q in range(6):
					var v: Vector2 = verts[q]
					var u2: Vector2 = verts[(q + 1) % 6]
					var e: Vector2 = u2 - v
					var n: Vector2 = Vector2(-e.y, e.x).normalized()
					var av: Array = verts.map(func(p): return (p + a).dot(n))
					var bv: Array = verts.map(func(p): return (p + b).dot(n))
					best = maxf(best, maxf(float(av.min()) - float(bv.max()), float(bv.min()) - float(av.max())))
				if best * s <= 4.0:
					gap = false
	check(apart and gap, "console 17: all 19 cells are more than 60 apart and a gap over 4 o separates any two hexagons")
	# The honeycomb's places are the cut map's, written out above (cell 0..18), at the drawing's pitch 64.09.
	var honey_ok: bool = HONEY.size() == 19
	for j in range(19):
		if not _near(OutPanel.out_cell(j), HONEY[j], 0.02):
			honey_ok = false
	check(honey_ok and absf(HONEY[1].distance_to(HONEY[2]) - 64.09) < 0.02 and absf(HONEY[9].length() - 128.17) < 0.02,
		"the honeycomb's 19 places equal the cut map's numbers written in the test (pitch 64.09, the farthest cell 128.17)")
	# Opposite cube faces occupy opposite cells; the first view lies above the centre... (console 18).
	var opp: bool = true
	for pr in [[0, 5], [1, 3], [2, 4]]:
		var p: Vector2 = OutPanel.out_cell(OutPanel.VIEW_CELLS[pr[0]])
		var q: Vector2 = OutPanel.out_cell(OutPanel.VIEW_CELLS[pr[1]])
		if not _near(p + q, Vector2.ZERO, 0.001):
			opp = false
	check(opp and OutPanel.out_cell(OutPanel.VIEW_CELLS[0]).y < 0.0, "console 18: opposite cube faces occupy opposite honeycomb cells, the first above the centre")
	# The rings: neighbours more than 60 apart, the drawing's places.
	var live: Vector2 = OutPanel.out_ring(0, 6)
	check(_near(live, Vector2(-65.0, 0.0), 0.01) and _near(OutPanel.out_ring(1, 6), Vector2(-32.5, -56.29), 0.01) and _near(OutPanel.out_ring(2, 6), Vector2(32.5, -56.29), 0.01)
		and _near(OutPanel.out_ring(3, 6), Vector2(65.0, 0.0), 0.01) and _near(OutPanel.out_ring(4, 6), Vector2(32.5, 56.29), 0.01) and _near(OutPanel.out_ring(5, 6), Vector2(-32.5, 56.29), 0.01),
		"console 19: the six views at Live (-65, 0), Learn, Teach, Connect, Share, Reflect clockwise")
	var six_ok: bool = true
	var twelve_ok: bool = true
	for i in range(6):
		if OutPanel.out_ring(i, 6).distance_to(OutPanel.out_ring((i + 1) % 6, 6)) <= 60.0:
			six_ok = false
	for i in range(12):
		var d: float = OutPanel.out_ring(i, 12).distance_to(OutPanel.out_ring((i + 1) % 12, 12))
		if d <= 60.0 or absf(d - 66.2) > 0.1:
			twelve_ok = false
	check(six_ok and twelve_ok and _near(OutPanel.out_ring(0, 12), Vector2(-128.0, 0.0), 0.01) and _near(OutPanel.out_ring(3, 12), Vector2(0.0, -128.0), 0.01),
		"console 19: neighbours on the ring of six (65) and of twelve (66.2) are more than 60 apart; the twelve start at the left")
	var six_to_twelve: float = INF
	for i in range(6):
		for j in range(12):
			six_to_twelve = minf(six_to_twelve, OutPanel.out_ring(i, 6).distance_to(OutPanel.out_ring(j, 12)))
	check(six_to_twelve > 60.0, "the two rings' cells are more than 60 apart (%.1f)" % six_to_twelve)
	# The word: at least 8 px drawn, at most 8 characters, five when the eight do not fit.
	var px_ok: bool = true
	for k in [0.759, 0.924, 1.0, 1.295, 2.2]:
		if int(round(float(OutPanel.word_px(k)) * k)) < 8:
			px_ok = false
	check(px_ok and OutPanel.fit_word("Microphone", 8, 54.0) == "Micropho" and OutPanel.fit_word("Microphone", 8, 20.0) == "Micro" and OutPanel.fit_word("Hexy", 8, 54.0) == "Hexy",
		"the word is drawn at 8 px or more, at most eight characters, the first five when they do not fit")


# --- the panel ----------------------------------------------------------------------------------------

func _run(w: float, h: float, u: float) -> void:
	var tag: String = "%d x %d u %.3f" % [int(w), int(h), u]
	var k: float = OutPanel.out_scale(w / u) * u
	var c: Vector2 = Vector2(w, h) / 2.0
	var m = _model()
	var f = _panel(m, w, h, u, tag)
	check(absf(f.map_scale() - k) < 1e-4 and k <= u + 1e-9, "the map's scale is o x u at %s" % tag)
	check(h / 2.0 - OutPanel.REACH * k > 70.0 * minf(1.0, u) - 0.001 or u > 1.0, "the map keeps over 70 from the dials and the chat band at %s" % tag)
	# Fresh: two guides, the 01 hexagon, six views, eleven groups; nothing else, no word that is not a cell's.
	var cs: Array = _circles(f)
	check(cs.size() == 2 and absf(float(cs[0]["r"]) - 65.0 * k) < 0.01 and absf(float(cs[1]["r"]) - 128.0 * k) < 0.01 and (cs[0]["c"] as Vector2).distance_to(c) < 0.01,
		"two guide circles of diameter 130 and 256 o about the centre at %s" % tag)
	var hx: Array = _hexes(f)
	check(hx.size() == 19 and f.hits.size() == 19 and f.items.size() == 21, "the centre, six views, eleven groups and (rd2) the RD build cell: 19 hexagons, 19 touches at %s" % tag)
	check(_near(_centre_of(f, 0), c), "the 01 hexagon is at the centre at %s" % tag)
	var views_ok: bool = true
	var slots_ok: bool = true
	var views: Array = ["Live", "Learn", "Teach", "Connect", "Share", "Reflect"]
	var groups: Array = ["Dials", "Senses", "Add-ons", "Mesh", "Voice", "Memory", "Screen", "Leave", "Brain", "Access", "Guide"]
	for i in range(6):
		views_ok = views_ok and _near(_centre_of(f, 1 + i), c + OutPanel.out_ring(i, 6) * k) and String(hx[1 + i]["word"]) == views[i]
	for i in range(11):
		slots_ok = slots_ok and _near(_centre_of(f, 7 + i), c + OutPanel.out_ring(i, 12) * k) and String(hx[7 + i]["word"]) == groups[i]
	check(views_ok and slots_ok, "the six views and the eleven groups stand on the two rings, with the drawing's words at %s" % tag)
	var modes_ok: bool = int(hx[0]["mode"]) == Hex.Mode.FILLED
	for i in range(1, 18):
		modes_ok = modes_ok and int(hx[i]["mode"]) == Hex.Mode.OUTLINED
	check(modes_ok, "entered from 01: its hexagon is solid, every other outlined at %s" % tag)
	var pl: Array = _pulses(f)
	check(pl.size() == 1 and String(pl[0]["word"]) == "Hexy", "the first teaching pulse is on the 01 hexagon, and only there at %s" % tag)
	# (rd2) The 12th slot, after Guide, holds the RD build cell: outlined like the groups, its hit opens the sheet.
	var twelfth: Vector2 = c + OutPanel.out_ring(11, 12) * k
	var rd_cells: Array = hx.filter(func(it): return _near((it["hex"]).centre, twelfth, 1.0))
	check(rd_cells.size() == 1 and int(rd_cells[0]["mode"]) == Hex.Mode.OUTLINED and String(rd_cells[0]["word"]) == OutPanel.fit_word(OutPanel.RD_WORD, OutPanel.WORD_PX, 54.0 * k)
		and f.hit_at(twelfth) == {"do": "rd_build"}, "the twelfth slot holds the RD build cell (word %s) at %s" % [String(rd_cells[0]["word"]) if rd_cells.size() > 0 else "", tag])
	f.free()
	# Entered from 07: Reflect is lit and the others are not (console 26).
	var m7 = ScreenModel.new()
	m7.update(Fakes.nothing(), 0)
	m7.go(7, 0)
	m7.turn_until_ms = 0
	m7.go(8, 100)
	var f7 = _panel(m7, w, h, u, tag)
	var hx7: Array = _hexes(f7)
	var lit: Array = []
	for i in range(1, 18):
		if int(hx7[i]["mode"]) == Hex.Mode.FILLED:
			lit.append(String(hx7[i]["word"]))
	check(lit == ["Reflect"] and int(hx7[0]["mode"]) == Hex.Mode.OUTLINED, "console 26: entered from 07, only Reflect is solid at %s" % tag)
	# A touch on Learn goes to 03 and the centre to 01 (through the hits).
	var a: Dictionary = _press(m7, f7, c + OutPanel.out_ring(1, 6) * k, 5000, tag)
	check(a == {"do": "view", "n": 3} and m7.state == 3, "console 26: the hit on Learn is view 3 and goes to 03 at %s" % tag)
	f7.free()
	var m1 = _model()
	var f1 = _panel(m1, w, h, u, tag)
	_press(m1, f1, c, 5000, tag)
	check(m1.state == 1, "console 26: the hit at the centre goes to 01 at %s" % tag)
	f1.free()
	_open_groups(w, h, u, tag)
	_cases(w, h, u, tag)
	_pulse_run(w, h, u, tag)
	_out_in_run(w, h, u, tag)


## Each group through its hit: the name in the centre, the cells on the honeycomb, the centre closes it.
func _open_groups(w: float, h: float, u: float, tag: String) -> void:
	var k: float = OutPanel.out_scale(w / u) * u
	var c: Vector2 = Vector2(w, h) / 2.0
	var fb := Fakes.FakeBackend.new()
	var rich: Dictionary = fb.tick_fields(0.7)
	rich["addons"] = [{"id": "hexy_sight", "source": "sight", "doors": ["eye"], "version": "1", "on": true, "missing": [], "why": null}]
	rich["wallet"] = {"balance": 2, "entries": [], "holds": {"skills": 1, "coins": 2, "history_hours": 5}}
	rich["levels"] = [0.2, 0.4, 0.6, 0.8, 1.0, 0.0]
	rich["tier"] = "real"
	rich["download"] = {"pack": "voice", "state": "downloading", "got": 30, "total": 100, "reason": null}
	rich["peers"] = [{"id": "a1", "name": "hexy-b2", "band": "here", "linked": true, "hops": 1, "direct": true, "via": "", "wedge": 1, "skills": []}]
	rich["mesh"] = {"state": "on", "why": null, "allow": false}
	var rg := Ring.new()
	var m = _model(rich, rg)
	var f = _panel(m, w, h, u, tag)
	var slots: Array = OutModel.RING
	var opened: int = 0
	var total: int = 0
	for i in range(slots.size()):
		var slot: Vector2 = c + OutPanel.out_ring(i, 12) * k
		var a: Dictionary = _press(m, f, slot, 6000 + i, tag)
		if bool(slots[i].get("teach", false)):
			check(a == {"do": "teach"} and f.hits.size() == 19, "the Guide hit restarts the teaching and opens nothing at %s" % tag)
			continue
		check(a == {"do": "group", "group": String(slots[i]["group"])} and String(m.face_view(8)["map"]["open"]) == String(slots[i]["group"]), "the hit on %s opens it at %s" % [String(slots[i]["word"]), tag])
		var hx: Array = _hexes(f)
		var cells: Array = m.face_view(8)["map"]["cells"]
		check(hx.size() == 1 + cells.size() and f.hits.size() == hx.size() and _circles(f).size() == 2, "%s opened: the name and its %d cells in place of the two rings at %s" % [String(slots[i]["word"]), cells.size(), tag])
		var pos_ok: bool = _near(_centre_of(f, 0), c) and int(hx[0]["mode"]) == Hex.Mode.FILLED and String(hx[0]["word"]) == String(slots[i]["word"]).substr(0, 8)
		for j in range(cells.size()):
			pos_ok = pos_ok and _near(_centre_of(f, 1 + j), c + HONEY[j + 1] * k)
		check(pos_ok, "%s opened: its name solid in the centre, cell j on the kit's honeycomb at %s" % [String(slots[i]["word"]), tag])
		check(_pulses(f).is_empty(), "no pulse inside an opened group at %s" % tag)
		# Every cell through its hit: a tap id the model lists, the map still audited after it.
		for j in range(cells.size()):
			var key: String = String(cells[j]["key"])
			var cell_hit: Dictionary = _press(m, f, c + HONEY[j + 1] * k, 7000 + 10 * i + j, tag)
			total += 1
			if cell_hit != {"do": "cell", "key": key}:
				bad.append("%s %s cell %s hit %s" % [tag, String(slots[i]["word"]), key, str(cell_hit)])
			if String(m.face_view(8)["map"]["open"]) == "":
				# A cell that leaves 08 (Back, Close) or closes the group: open it again for the next.
				if m.state != 8:
					m.go(8, 9000)
				m.turn_until_ms = 0
				_press(m, f, slot, 9100 + i, tag)
			elif String(m.face_view(8)["map"]["open"]) != String(slots[i]["group"]):
				# A sub-group opened (Dials): close it to the group.
				_press(m, f, c, 9200 + i, tag)
		check(f.hit_at(c) == {"do": "back"} or m.state != 8, "the centre of %s is its way out at %s" % [String(slots[i]["word"]), tag])
		if m.state != 8:
			m.go(8, 9300)
			m.turn_until_ms = 0
		_press(m, f, c, 9400 + i, tag)
		check(String(m.face_view(8)["map"]["open"]) == "" and _hexes(f).size() == 19, "the centre closes %s back to the map at %s" % [String(slots[i]["word"]), tag])
		opened += 1
	check(opened == 10 and total >= 40, "ten groups opened and every cell touched through its hit (%d cells) at %s" % [total, tag])
	f.free()


## The cut map's section 6 cases for 08, each reached through the panel's hits.
func _cases(w: float, h: float, u: float, tag: String) -> void:
	var k: float = OutPanel.out_scale(w / u) * u
	var c: Vector2 = Vector2(w, h) / 2.0
	var slot_of: Callable = func(g: String) -> Vector2:
		for i in range(OutModel.RING.size()):
			if String(OutModel.RING[i]["group"]) == g:
				return c + OutPanel.out_ring(i, 12) * k
		return c
	var unknown: Dictionary = {"sight": "no reader", "sound": "unknown", "body": "built in", "place": "no reader", "people": "unknown", "prompt": "built in"}
	# empty: nothing allowed, every teaching pulse still to do.
	var rg := Ring.new()
	var m = _model({"permissions": unknown, "allow_all": {"due": true}}, rg)
	var f = _panel(m, w, h, u, tag)
	check(_pulses(f).size() == 1, "case empty: every pulse still to do (the first shows) at %s" % tag)
	_press(m, f, slot_of.call("Permissions"), 6000, tag)
	var modes: Array = _hexes(f).map(func(it): return int(it["mode"]))
	check(modes == [Hex.Mode.FILLED, Hex.Mode.DASHED, Hex.Mode.OUTLINED, Hex.Mode.FILLED, Hex.Mode.DASHED, Hex.Mode.OUTLINED, Hex.Mode.OUTLINED],
		"case empty: Permissions opens with nothing allowed: no reader dashed, unasked outlined, built in solid, Allow all outlined at %s" % tag)
	_press(m, f, c + HONEY[2] * k, 6100, tag)
	check(rg.count("allow_all") == 1 and rg.calls.size() == 1, "case empty: the hit on an unasked permission leads to the one Allow all at %s" % tag)
	f.free()
	# allowed: five granted.
	var granted: Dictionary = {"sight": "granted", "sound": "granted", "body": "granted", "place": "granted", "people": "granted", "prompt": "built in"}
	var ma = _model({"permissions": granted, "allow_all": {"due": false}})
	var fa = _panel(ma, w, h, u, tag)
	_press(ma, fa, slot_of.call("Permissions"), 6000, tag)
	check(_hexes(fa).slice(1).all(func(it): return int(it["mode"]) == Hex.Mode.FILLED), "case allowed: the five permissions and Allow all are solid at %s" % tag)
	fa.free()
	# denied: Camera refused: dim; the hit says where to grant it, opens Android's page, stays dim.
	var denied: Dictionary = unknown.duplicate()
	denied["sight"] = "denied"
	var rd := Ring.new()
	var md = _model({"permissions": denied, "allow_all": {"due": false}}, rd)
	var fd = _panel(md, w, h, u, tag)
	_press(md, fd, slot_of.call("Permissions"), 6000, tag)
	check(int(_hexes(fd)[1]["mode"]) == Hex.Mode.DIM, "case denied: Camera is dim at %s" % tag)
	_press(md, fd, c + HONEY[1] * k, 6100, tag)
	check(String(md.chat_line(6100)["text"]).contains("Android Settings > Apps > Hexy > Permissions") and rd.count("open_settings") == 1 and int(_hexes(fd)[1]["mode"]) == Hex.Mode.DIM,
		"case denied: the hit says where to grant it, opens Android's page and Camera stays dim at %s" % tag)
	fd.free()
	# group: Screen open: two cells, the app holds no value for either: dashed, and a touch does nothing.
	var rs := Ring.new()
	var mg = _model({}, rs)
	var fg = _panel(mg, w, h, u, tag)
	_press(mg, fg, slot_of.call("Screen"), 6000, tag)
	var gh: Array = _hexes(fg)
	check(gh.size() == 3 and int(gh[1]["mode"]) == Hex.Mode.DASHED and int(gh[2]["mode"]) == Hex.Mode.DASHED and String(gh[1]["word"]) == "Motion" and String(gh[2]["word"]) == "Reduce",
		"case group: Screen opens with Motion and Reduce, dashed (no row) at %s" % tag)
	_press(mg, fg, c + HONEY[1] * k, 6100, tag)
	_press(mg, fg, c + HONEY[2] * k, 6200, tag)
	check(rs.calls.is_empty() and mg.settings.is_empty(), "case group: a touch on a dashed cell does nothing at %s" % tag)
	fg.free()
	# step: Dials, delta .15 -> .16 on a drawer that has the row (the real drawer has none: dashed).
	var dr := Drawer.new()
	var rt := Ring.new()
	rt.drawer = dr
	var mt = _model({}, rt)
	mt.config = dr
	var ft = _panel(mt, w, h, u, tag)
	_press(mt, ft, slot_of.call("Dials"), 6000, tag)
	var cell_k: int = 4
	var level0: float = float(_hexes(ft)[cell_k]["level"])
	_press(mt, ft, c + HONEY[cell_k] * k, 6100, tag)
	var level1: float = float(_hexes(ft)[cell_k]["level"])
	check(absf(level0 - 0.75) < 1e-6 and absf(level1 - 0.8) < 1e-6 and absf(float(dr.values["delta"]) - 0.16) < 1e-9 and String(mt.chat_line(6100)["text"]) == "Hexy · delta: 0.16",
		"case step: Dials -> delta .15 -> .16, the hexagon filled to 75%% then 80%%, chat \"delta: 0.16\" at %s" % tag)
	ft.free()
	var mn = _model()
	var fn = _panel(mn, w, h, u, tag)
	_press(mn, fn, slot_of.call("Dials"), 6000, tag)
	check(int(_hexes(fn)[4]["mode"]) == Hex.Mode.DASHED and float(_hexes(fn)[4]["level"]) < 0.0, "case step: with the real drawer (no delta row) delta is dashed, no level at %s" % tag)
	fn.free()
	# done / again: all four seen leaves no pulse; the Guide starts them again.
	var mo = _model()
	for t in OutModel.TEACHING:
		OutModel.learned(mo, t)
	var fo = _panel(mo, w, h, u, tag)
	check(_pulses(fo).is_empty(), "case done: all four seen, no pulse at %s" % tag)
	_press(mo, fo, slot_of.call("Teach"), 6000, tag)
	var pa: Array = _pulses(fo)
	check(pa.size() == 1 and String(pa[0]["word"]) == "Hexy" and OutModel.next_teaching(mo) == "pinch", "case again: the Guide hit brings the pinch pulse back at %s" % tag)
	fo.free()
	# Nothing held: Brain is all dashed, no demonstration data.
	var mb = _model()
	var fbn = _panel(mb, w, h, u, tag)
	_press(mb, fbn, slot_of.call("Brain"), 6000, tag)
	check(_hexes(fbn).slice(1).all(func(it): return int(it["mode"]) == Hex.Mode.DASHED and float(it["level"]) < 0.0), "a ring that holds nothing: every Brain cell is dashed, none filled at %s" % tag)
	fbn.free()


## One pulse at a time: the 01 hexagon (pinch), Reflect (swipe), none for seat and dial or inside a group.
func _pulse_run(w: float, h: float, u: float, tag: String) -> void:
	var m = _model()
	var f = _panel(m, w, h, u, tag)
	check(_pulses(f).size() == 1 and String(_pulses(f)[0]["word"]) == "Hexy", "pulse: pinch brightens the 01 hexagon at %s" % tag)
	var glow: bool = (_pulses(f)[0]["hex"]).glow.a > 0.0
	check(glow and _hexes(f).filter(func(it): return it["hex"].glow.a > 0.0).size() == 1, "pulse: one hexagon with a glow, the rest without at %s" % tag)
	OutModel.learned(m, "pinch")
	f.show_view(m.face_view(8), f.u)
	var ps: Array = _pulses(f)
	check(ps.size() == 1 and String(ps[0]["word"]) == "Reflect", "pulse: after the pinch the swipe brightens Reflect, only it at %s" % tag)
	OutModel.learned(m, "swipe")
	f.show_view(m.face_view(8), f.u)
	check(_pulses(f).is_empty() and String(m.face_view(8)["map"]["teach"]) == "seat" and not OutModel.seen_teaching(m).has("seat"),
		"pulse: seat and dial have no handle on 08 and are not next while nothing draws them: no pulse, nothing recorded as next at %s" % tag)
	OutModel.learned(m, "seat")
	OutModel.learned(m, "dial")
	f.show_view(m.face_view(8), f.u)
	check(_pulses(f).is_empty() and OutModel.seen_teaching(m).size() == 4, "pulse: seat and dial learned where their handle is (the frame's taps) are kept; no pulse on 08 at %s" % tag)
	f.free()
	# Used once, it ends: the touch on the pulsing hexagon.
	var m2 = _model()
	var f2 = _panel(m2, w, h, u, tag)
	_press(m2, f2, Vector2(w, h) / 2.0, 5000, tag)
	check(m2.state == 1 and OutModel.next_teaching(m2) == "swipe" and String(m2.chat_line(5000)["text"]) == "Hexy · Pinch moves in and out.", "pulse: a touch on the pulsing 01 hexagon ends it for good, with its sentence once at %s" % tag)
	f2.free()
	# A pulse does not animate: the panel has no process and no timer.
	var f3 = _panel(_model(), w, h, u, tag)
	check(not f3.is_processing() and f3.get_children().is_empty(), "console 28: no idle loop, no child, no timer on the panel at %s" % tag)
	f3.free()


func _ring_at(path: String) -> Object:
	var r := Receipts.new()
	r.path = path
	var rg := Ring.new()
	rg.receipts = r
	return rg


func _forget(path: String) -> void:
	for suffix in ["", ".bak", ".tmp"]:
		var f: String = ProjectSettings.globalize_path(path + OutModel.TEACHING_SUFFIX + suffix)
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(f)


## Out and in with the teaching file: a pinch out on 01 opens 08 with the pinch pulse on the 01 hexagon; a pinch in leaves; the
## touch on the lit hexagon (the move in) ends the pinch pulse for good and the swipe pulse lights Reflect; a restart keeps both.
func _out_in_run(w: float, h: float, u: float, tag: String) -> void:
	var path: String = "user://face_l5b_draw_teaching"
	_forget(path)
	var c: Vector2 = Vector2(w, h) / 2.0
	var k: float = OutPanel.out_scale(w / u) * u
	var m = ScreenModel.new()
	m.ring = _ring_at(path)
	m.update(Fakes.nothing(), 0)
	check(m.state == 1 and m.pinch("out", 100) and m.state == 8, "out: a pinch out on 01 opens 08 at %s" % tag)
	var f = _panel(m, w, h, u, tag)
	check(_pulses(f).size() == 1 and String(_pulses(f)[0]["word"]) == "Reflect" and _near(_centre_of(f, 0), c), "out: the pinch pulse is on the 01 hexagon at the centre at %s" % tag)
	check(m.pinch("in", 200) and m.state == 1, "in: a pinch in returns to 01 at %s" % tag)
	m.pinch("out", 300)
	f.show_view(m.face_view(8), f.u)
	check(_pulses(f).size() == 1 and String(_pulses(f)[0]["word"]) == "Reflect", "out again: real pinch stays learned and the swipe pulse remains at %s" % tag)
	var a: Dictionary = _press(m, f, c, 400, tag)
	check(a == {"do": "view", "n": 1} and m.state == 1, "in, by the 01 hexagon: returns home with pinch already learned at %s" % tag)
	m.pinch("out", 500)
	f.show_view(m.face_view(8), f.u)
	var ps: Array = _pulses(f)
	check(m.state == 8 and ps.size() == 1 and String(ps[0]["word"]) == "Reflect" and _near((ps[0]["hex"]).centre, c + Vector2(-32.5, 56.29) * k, 0.05), "out once more: the swipe pulse is on Reflect, lower left of the centre at %s" % tag)
	f.free()
	# A restart (a new model and ring on the same receipts): the pinch is not asked again, out, in and out.
	var m2 = ScreenModel.new()
	m2.ring = _ring_at(path)
	m2.update(Fakes.nothing(), 0)
	m2.pinch("out", 100)
	var f2 = _panel(m2, w, h, u, tag)
	var ps2: Array = _pulses(f2)
	check(ps2.size() == 1 and String(ps2[0]["word"]) == "Reflect", "restart, out: the swipe pulse is on Reflect, the pinch is kept as seen at %s" % tag)
	m2.pinch("in", 200)
	m2.pinch("out", 300)
	f2.show_view(m2.face_view(8), f2.u)
	check(_pulses(f2).size() == 1 and String(_pulses(f2)[0]["word"]) == "Reflect", "restart, in and out again: the same at %s" % tag)
	var b: Dictionary = _press(m2, f2, c + Vector2(-32.5, 56.29) * k, 400, tag)
	check(b == {"do": "view", "n": 7} and m2.state == 7 and String(m2.chat_line(400)["text"]) == "Hexy · Swipe sideways turns the cube; down from the top goes in, up from the bottom comes out.", "the touch on the lit Reflect is the swipe's move: its sentence once at %s" % tag)
	f2.free()
	var m3 = ScreenModel.new()
	m3.ring = _ring_at(path)
	m3.update(Fakes.nothing(), 0)
	m3.pinch("out", 100)
	var f3 = _panel(m3, w, h, u, tag)
	check(_pulses(f3).is_empty() and m3.state == 8, "restart again: both seen, no pulse on 08 (the seat and dial wait for their own handles) at %s" % tag)
	f3.free()
	_forget(path)


# --- the real screen ----------------------------------------------------------------------------------------

## The screen hands the panel the scene's size, and a touch on the panel is the model's.
func _screen_run() -> void:
	for ph in PHONES:
		var m = _model()
		var s: Control = ScreenScript.new()
		root.add_child(s)
		s.set_anchors_preset(Control.PRESET_TOP_LEFT)
		s.position = Vector2.ZERO
		s.size = Vector2(float(ph[0]), float(ph[1]))
		s.call("bind", m)
		var out: Control = s.get("out")
		var tag: String = "screen %dx%d" % [int(ph[0]), int(ph[1])]
		check(out.visible and out.size.is_equal_approx(Vector2(float(ph[0]), float(ph[1]) - 2.0 * Frame.CHAT_BAND)) and out.position.is_equal_approx(Vector2(0.0, Frame.CHAT_BAND)),
			"the screen hands 08 the scene between the large dials and the chat band: %s at %s" % [str(out.size), tag])
		var k: float = out.call("map_scale")
		var c: Vector2 = out.size / 2.0
		_audit(out, tag)
		out.call("tap", c + OutPanel.out_ring(0, 12) * k)
		check(String(m.face_view(8)["map"]["open"]) == "Dials" and _hexes(out).size() == 14, "a touch on the panel opens Dials through the screen at %s" % tag)
		_audit(out, tag)
		out.call("tap", c)
		check(String(m.face_view(8)["map"]["open"]) == "" and _hexes(out).size() == 19, "the centre closes it at %s" % tag)
		out.call("tap", c + OutPanel.out_ring(1, 6) * k)
		check(m.state == 3 and not out.visible, "a touch on Learn leaves 08 for 03 and hides the panel at %s" % tag)
		s.free()


## The panel's own input: a tap is a press and a release in place; a drag is not a tap.
func _input_run() -> void:
	var m = _model()
	var f = _panel(m, 412, 488, 1.0, "map input")
	var got: Array = []
	f.on_gesture = func(kind: String, arg: Variant): got.append([kind, arg])
	f.tap(f.size / 2)
	check(got == [["face", {"do": "view", "n": 1}]], "a map tap forwards its face action")
	got.clear()
	f.tap(Vector2(2, 2))
	check(got.is_empty() and f.mouse_filter == Control.MOUSE_FILTER_IGNORE, "the map leaves gesture ownership to the scene host")
	f.free()


func _missing_run() -> void:
	for wh in [[412.0, 488.0], [360.0, 388.0]]:
		var tag: String = "missing %dx%d" % [int(wh[0]), int(wh[1])]
		var f = OutPanel.new()
		root.add_child(f)
		f.size = Vector2(float(wh[0]), float(wh[1]))
		var m = _model()
		var v: Dictionary = (m.face_view(8) as Dictionary).duplicate(true)
		(v["map"]["centre"] as Dictionary).erase("lit")
		(v["map"]["views"][0] as Dictionary).erase("lit")
		f.show_view(v, 1.0)
		_audit(f, tag)
		var hx: Array = _hexes(f)
		check(int(hx[0]["mode"]) == Hex.Mode.DASHED and int(hx[1]["mode"]) == Hex.Mode.DASHED and int(hx[2]["mode"]) == Hex.Mode.OUTLINED,
			"a view with no lit flag draws that hexagon dashed, the others as they are at %s" % tag)
		var v2: Dictionary = (_model({"records": []}).face_view(8) as Dictionary).duplicate(true)
		v2["map"]["open"] = "Memory"
		v2["map"]["centre"] = {"word": "Memory", "lit": true}
		v2["map"]["cells"] = [{"key": "x", "label": "X", "word": "X"}, {"key": "y", "label": "Y", "word": "Y", "status": "bogus"}]
		f.show_view(v2, 1.0)
		_audit(f, tag)
		var hy: Array = _hexes(f)
		check(hy.size() == 3 and int(hy[1]["mode"]) == Hex.Mode.DASHED and int(hy[2]["mode"]) == Hex.Mode.DASHED, "a cell with no status, or one the panel does not know, is dashed at %s" % tag)
		var v3: Dictionary = {"kind": "settings", "map": {}}
		f.show_view(v3, 1.0)
		check(f.items.is_empty() and f.hits.is_empty(), "a view with no map draws nothing at %s" % tag)
		var v4: Dictionary = {"kind": "settings", "map": {"views": [], "slots": []}}
		f.show_view(v4, 1.0)
		check(f.items.is_empty() and f.hits.is_empty(), "a map that does not say whether a group is open draws nothing at %s" % tag)
		f.free()



func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
