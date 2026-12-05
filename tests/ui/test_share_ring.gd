extends SceneTree
## OWN TEST (gd6, owner-approved Share redesign): 06 SHARE through the face's own tap path.
##   ring       the six act cells around the wallet; tap = select (gold rim, purpose + chips in
##              the chat), tap again = start; nothing runs before a tap
##   peers      each near Hexy on ONE circle at its REAL angle (a measured bearing minus my
##              compass, snapped), else the radar's slot: same tick -> same place, no random
##   shot grid  the two stills sit on cells of the doors' honeycomb (ring 2)
##   one act    starting a second act stops the first (share_switch); stop chip; leaving Share
##              stops it (share_pipes.gd); no gallery on Share

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Share = preload("res://scripts/integration/model/share.gd")
const FaceScript = preload("res://ui/faces/face_share.gd")
const HexGrid = preload("res://ui/hex_grid.gd")
const Pipes = preload("res://scripts/integration/share_pipes.gd")

var failed: bool = false


class Rec:
	extends RefCounted
	var calls: Array = []

	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args])
		return {"ok": true, "reason": ""}


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _peer(id: String, geo: Variant = null) -> Dictionary:
	return {"id": id, "name": "hexy-" + id, "ring": "here", "band": "here", "bearing": null, "wedge": 0, "hexagram": null, "d": null,
		"linked": true, "hops": 1, "direct": true, "via": "", "skills": [], "near_s": 12.0, "geo": geo}


func _model(together: Variant, rec: Object, extra: Dictionary = {}) -> Object:
	var m = ScreenModel.new()
	m.ring = rec
	var tk: Dictionary = Fakes.nothing()
	tk["mesh"] = {"state": "on", "why": null, "allow": false}
	tk.merge({"peers": [_peer("b998aa"), _peer("65d8bb")], "records": [{"name": "wave"}], "events": [],
		"wallet": {"balance": 3, "entries": [], "holds": {"skills": 1, "coins": 3, "history_hours": 0}}, "exchange": null,
		"X": 5, "together": together, "together_seams": {"song": {"ready": true}, "shot": {"ready": true}}}, true)
	tk.merge(extra, true)
	m.update(tk, 0)
	m.state = 6
	m.turn_steps = []
	m.turn_until_ms = 0
	return m


func _face(v: Dictionary) -> Object:
	var f = FaceScript.new()
	f.size = Vector2(400, 400)
	f.u = 1.0
	f.view = v
	f.build(v)
	return f


func _hit_of(f: Object, act: String) -> Dictionary:
	for h: Dictionary in f.hits:
		if String((h.action as Dictionary).get("act", "")) == act:
			return h
	return {}


func _initialize() -> void:
	var idle: Dictionary = {"phase": "idle", "kind": null, "lines": []}
	var rec := Rec.new()
	var m = _model(idle, rec)
	var f = _face(m.face_view(6))
	# ring: (b205c, mock v7) the six act cells are the shell's ring cells; tap = select, again = start
	m.ring_refresh()
	var cells: Array = m.ring_cells()
	check(cells.size() == 6 and f.hits.filter(func(h: Dictionary) -> bool: return String(h.action.do) == "share_cell").is_empty(),
		"six act cells on the ring, none inside the disc (%d)" % cells.size())
	m.face_tap({"do": "ring_cell", "id": "rhythm"}, 10)
	check(rec.calls.is_empty(), "a first tap selects; nothing runs (%s)" % str(rec.calls))
	var g: Dictionary = m.guide_view()
	var labels: Array = (g.get("chips", []) as Array).map(func(c: Dictionary) -> String: return String(c.label))
	check(String(g.get("text", "")) == Share.PURPOSE["rhythm"] and labels.has("start") and labels.has("back"), "Hexy says rhythm's purpose with start / back (%s %s)" % [str(g.get("text")), str(labels)])
	m.ring_refresh()
	check(bool(m.ring_cells()[0].gold), "the selected cell is gold: tap again = start")
	m.guide_pressed("start", 20)
	check(rec.calls.any(func(c: Array) -> bool: return String(c[0]) == "act_start" and String(c[1].kind) == "rhythm"), "the start chip starts rhythm %s" % str(rec.calls))
	m.guide_pressed("back", 21)
	check(String(m.face_view(6).share_open) == "", "back clears the selection")
	# peers: deterministic slot, same twice
	var a1: Dictionary = Share.peer_angles(m)
	var a2: Dictionary = Share.peer_angles(m)
	check(a1 == a2 and a1.size() == 2 and String(a1["b998aa"].by) == "slot", "no bearing: the radar's slot, the same every frame %s" % str(a1))
	var r0: float = (f.peer_at(0.0) - f._ctr()).length()
	var on_circle: bool = true
	for id: String in a1:
		var want: Vector2 = f.peer_at(float(a1[id].angle))
		on_circle = on_circle and absf((want - f._ctr()).length() - r0) < 0.01
	check(on_circle, "every Hexy on one circle")
	# a real bearing from two GPS fixes: east of me -> 90 deg, heads-up with no compass
	var me: Dictionary = {"lat": 0.0, "lon": 0.0, "acc": 5.0}
	var east: Dictionary = {"lat": 0.0, "lon": 0.001, "acc": 5.0}
	var mg = _model(idle, Rec.new(), {"geo": me, "peers": [_peer("b998aa", east)]})
	var ag: Dictionary = Share.peer_angles(mg)
	check(ag.has("b998aa") and String(ag["b998aa"].by) == "gps" and absf(float(ag["b998aa"].angle) - 90.0) < 0.01, "a GPS bearing places it at its real angle %s" % str(ag))
	# (b205c, mock v7) on Share the Hexy sits on a seat of the stage (its real angle is Connect's radar)
	var fg = _face(mg.face_view(6))
	check(fg.hits.any(func(h: Dictionary) -> bool: return String(h.action.do) == "to" and String(h.action.id) == "b998aa"), "its seat is drawn and touched")
	# shot grid: two stills on honeycomb ring-2 cells
	var s: float = HexGrid.side_to_touch(f.side() / 2.0 * 0.5, 1)
	var grid: Array = HexGrid.cells(2, s).filter(func(c: Dictionary) -> bool: return int(c.ring) == 2).map(func(c: Dictionary) -> Vector2: return f._ctr() + Vector2(c.at))
	var ok: bool = f.shot_cell(0) != f.shot_cell(1)
	for i in range(2):
		ok = ok and grid.any(func(p: Vector2) -> bool: return p.distance_to(f.shot_cell(i)) < 0.01)
	check(ok, "the shot's two hexagons sit on the honeycomb's cells")
	check(not m.face_view(6).has("gallery"), "no gallery on Share")
	# one act: rhythm runs, a tap on song stops rhythm first
	var running: Dictionary = {"phase": "running", "kind": "rhythm", "by": "me", "count": null, "lines": [],
		"at": 100000, "end_at": 140000, "room_now": 110500, "period_ms": 1000, "t0": 97000}
	var rec2 := Rec.new()
	var m2 = _model(running, rec2)
	check(Share.active(m2) == "rhythm", "rhythm is the one act running")
	m2.face_tap({"do": "share_cell", "act": "song"}, 5)
	m2.face_tap({"do": "activity_door", "act": "song"}, 6)
	var ids: Array = rec2.calls.map(func(c: Array) -> String: return String(c[0]))
	check(ids.find("act_stop") >= 0 and ids.find("act_start") > ids.find("act_stop"), "song stops rhythm before it starts %s" % str(ids))
	var g2: Dictionary = m2.guide_view()
	check((g2.chips as Array).any(func(c: Dictionary) -> bool: return String(c.label) == "stop"), "while one runs the chat offers stop")
	# leaving Share stops it
	var rec3 := Rec.new()
	var m3 = _model(running, rec3)
	var p = Pipes.new()
	p.tick(m3, 1000)
	m3.state = 5
	p.tick(m3, 1100)
	check(rec3.calls.any(func(c: Array) -> bool: return String(c[0]) == "act_stop"), "leaving Share stops the act %s" % str(rec3.calls))
	p.free()
	quit(1 if failed else 0)
