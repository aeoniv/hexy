extends SceneTree
## OWN TEST (connect refactor, owner 2026-11-09: Connect = near, chat, compatibility; a ~1 s chirp
## each time two phones meet gives the real distance). 05 CONNECT, headless:
##   range    two-way acoustic range from the four chirp stamps (chirp_clock.gd range_m):
##            d = 343 m/s x ((t4 - t1) - (t3 - t2)) / 2; both clock offsets and both speaker
##            lags cancel; a synthetic 2 m pair round gives 2 m, and the air reading carries it
##   metric   the blip's radius on the 1 m / 3 m / 10 m scale; no distance: the unknown ring
##   compass  (gd6 connect) the blip's angle = its MEASURED bearing against my compass; none: its
##            slot; its compass minus mine is only its nose
##   lean     (gd6 connect) a measured goal: the creature turns and leans by the brain's steering,
##            more when closer; no goal: no lean
##   chips    no rhythm / song / shot start chips in Connect's chat
##   icons    a touched blip offers four handles: chat, match, together, leave (leave = chat_leave)

const ChirpClock = preload("res://scripts/logic/mesh/wire_clock.gd")
const Connect = preload("res://scripts/integration/model/connect.gd")
const Drive = preload("res://scripts/creature/drive.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const FaceScript = preload("res://ui/faces/face_connect.gd")
const Radar = preload("res://ui/radar_draw.gd")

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


func _initialize() -> void:
	_meet()
	_labels_and_radar()
	_offers()
	_range()
	_metric_and_compass()
	_lean()
	_chips_and_icons()
	quit(1 if failed else 0)


## A pair round 2 m apart: B's clock 5 ms ahead, speaker lags 100 ms (A) and 180 ms (B), in us.
func _round(d_m: float) -> Array:
	var flight: float = d_m / 343.0 * 1000000.0
	var off: float = 5000.0
	var lag_a: float = 100000.0
	var lag_b: float = 180000.0
	var a_self: Array = []
	var a_other: Array = []
	var b_self: Array = []
	var b_other: Array = []
	for i in range(ChirpClock.AIR_SAMPLES):
		var ea: float = 1000000.0 + 200000.0 * i  # A's train, A clock
		var eb: float = 3000000.0 + 200000.0 * i  # B's train, B clock
		a_self.append(ea + lag_a)
		b_other.append(ea + lag_a + flight + off)
		b_self.append(eb + lag_b)
		a_other.append(eb + lag_b + flight - off)
	return [a_self, a_other, b_self, b_other]


func _range() -> void:
	var r: Array = _round(2.0)
	check(absf(ChirpClock.range_m(r[0][0], r[3][0], r[2][0], r[1][0]) - 2.0) < 1e-6, "range_m: 2 m from the four stamps, offsets and lags cancelled")
	var c = WireClock.new()
	check(c.air_round(r[0], r[1], r[2], r[3], 0.2, 1000), "the pair round is taken")
	var rd: Dictionary = c.air_reading(1500)
	check(absf(float(rd.get("range_m", -1.0)) - 2.0) < 1e-6 and float(rd.get("range_err_m", 0.0)) > 0.0,
		"the air reading carries range_m 2.0 and its error (%s, %s)" % [str(rd.get("range_m")), str(rd.get("range_err_m"))])


func _metric_and_compass() -> void:
	check(absf(Connect.metric_frac(10.0) - Connect.METRIC_OUT) < 1e-6 and Connect.metric_frac(1.0) < Connect.metric_frac(3.0)
		and Connect.metric_frac(3.0) < Connect.metric_frac(10.0) and Connect.metric_frac(50.0) < Connect.UNKNOWN_FRAC,
		"the metric radius grows with the distance; past 10 m it stays inside the unknown ring")
	check(Connect.compass_angle(100.0, 40.0) == 60.0 and Connect.compass_angle(10.0, 350.0) == 20.0 and Connect.compass_angle(null, 40.0) == null,
		"the angle is its compass minus mine")
	var shown: Array = [{"id": "aa", "angle": 45.0, "facing": {"deg": 100.0}}, {"id": "bb", "angle": 135.0, "facing": {}}]
	var mt: Dictionary = Connect.metric(shown, {"aa": {"m": 2.5, "err_m": 0.3}}, 40.0)
	var a: Dictionary = mt.marks.aa
	var b: Dictionary = mt.marks.bb
	check(bool(a.known) and float(a.distance_m) == 2.5 and absf(float(a.frac) - Connect.metric_frac(2.5)) < 1e-6 and float(a.angle) == 45.0
		and bool(a.nose) and float(a.nose_deg) == 60.0 and a.bearing == null and a.by == "slot",
		"a ranged Hexy with a compass but no measured bearing: at 2.5 m on its slot (45), its nose at 60")
	var mb: Dictionary = Connect.metric(shown, {}, 40.0, {}, {"aa": {"deg": 130.0, "src": "gps"}})
	check(float(mb.marks.aa.angle) == 90.0 and float(mb.marks.aa.bearing) == 130.0 and mb.marks.aa.by == "gps",
		"a measured bearing (130) against my compass (40) places the blip at 90")
	var mn: Dictionary = Connect.metric(shown, {}, null, {}, {"aa": {"deg": 130.0, "src": "gps"}})
	check(float(mn.marks.aa.angle) == 45.0, "without my compass a bearing cannot land on the rose: the slot holds")
	check(not bool(b.known) and float(b.frac) == Connect.UNKNOWN_FRAC and float(b.angle) == 135.0 and not bool(b.nose),
		"no distance and no compass: on the unknown ring at its slot, the nose hollow")
	check((mt.rings as Array).map(func(r): return int(r.m)) == [1, 3, 10], "the rings are 1 m, 3 m, 10 m")


func _lean() -> void:
	var tick: Dictionary = {"radar_facing": {"deg": 40.0, "accuracy_level": 3},
		"peers": [{"id": "aa", "direct": true, "facing": {"deg": 100.0}}, {"id": "bb", "direct": true, "facing": {"deg": 300.0}}],
		"goal": {"id": "bb", "deg": 300.0, "src": "gps", "m": 1.0, "steer": -0.8, "err_deg": 260.0}, "heading": 200.0}
	var d: Dictionary = Drive.of(tick, 0)
	check(d.lean_bearing == 260.0 and absf(rad_to_deg(float(d.heading)) - 260.0) < 1e-3, "the creature turns and leans by the brain's steering toward the goal (260)")
	var far: Dictionary = tick.duplicate(true)
	far["goal"]["m"] = 9.0
	var nogoal: Dictionary = tick.duplicate(true)
	nogoal["goal"] = {"id": "bb", "deg": null, "src": "none"}
	check(Drive.of(nogoal, 0).lean_bearing == null, "a peer's compass is no direction: with no measured goal, no lean")
	var g_near: Vector3 = Drive.of(tick, 0).gravity
	var g_far: Vector3 = Drive.of(far, 0).gravity
	check(Vector2(g_near.x, g_near.z).length() > Vector2(g_far.x, g_far.z).length(), "closer leans more")
	var none: Dictionary = Drive.of({"heading": 200.0, "radar_facing": {"deg": 40.0, "accuracy_level": 3}, "peers": []}, 0)
	check(none.lean_bearing == null and absf(rad_to_deg(float(none.heading)) - 200.0) < 1e-3, "nobody near: its own brain heading, no lean")


func _chips_and_icons() -> void:
	var rec := Rec.new()
	var m = ScreenModel.new()
	m.ring = rec
	var tk: Dictionary = Fakes.nothing()
	tk["mesh"] = {"state": "on", "why": null, "allow": false}
	tk.merge({"peers": [{"id": "aa11", "name": "hexy-aa11", "band": "here", "ring": "here", "wedge": 0, "hops": 1, "direct": true, "linked": true,
		"via": "", "skills": [], "facing": {"deg": 90.0, "accuracy_level": 3}, "last_seen_ms": 0}],
		"together": {"phase": "idle", "kind": null, "lines": [], "ranges": {"aa11": {"m": 1.5, "err_m": 0.2}}},
		"together_seams": {"song": {"ready": true}, "shot": {"ready": true}}}, true)
	m.update(tk, 0)
	m.state = 5
	m.turn_steps = []
	m.turn_until_ms = 0
	var chips: Array = m.chips_now().map(func(c): return String(c.key))
	check(not chips.any(func(k: String) -> bool: return k.begins_with("act_start:")), "no act start chips in Connect's chat %s" % str(chips))
	m.face_tap({"do": "peer", "id": "aa11", "name": "hexy-aa11"}, 10)
	var v: Dictionary = m.face_view(5)
	check(v.get("shell") is Dictionary and ((v.shell as Dictionary).acts as Array).map(func(c): return String(c.act)) == ["chat", "match", "together", "leave"],
		"(owner build 139) a touched blip offers chat, match, together, leave")
	var face = FaceScript.new()
	face.size = Vector2(400, 400)
	face.u = 1.0
	face.view = v
	face.build(v)
	# (gd6 fix, owner 2026-11-17) the acts are no longer drawn over the radar: they are the chat's chips
	var acts: Array = face.hits.map(func(h): return String(h.action.get("act", ""))).filter(func(a): return a != "")
	check(acts.is_empty(), "the radar stays free: no act handle over it %s" % str(acts))
	var chip_ids: Array = []
	for bb: Dictionary in m.chat_view(10).bubbles:
		for c: Dictionary in bb.chips:
			chip_ids.append(String(c.id))
	var want: Array = ["match", "together"]
	var tails: Array = chip_ids.filter(func(i: String) -> bool: return i.begins_with("guide|") or i.begins_with("peer|")).map(func(i: String) -> String: return i.get_slice("|", 1))
	check(want.all(func(w): return tails.has(w)) and not chip_ids.has("peer|chat") and not chip_ids.has("peer|leave"),
		"(mock v7) match and together are Hexy's chips; chat is the ring's hi, no leave chip %s" % str(chip_ids))
	check(not face.hits.any(func(h): return String(h.action.get("do", "")) == "peer_close"), "no centre handle on the card")
	m.face_tap({"do": "peer_act", "act": "leave"}, 20)
	check(rec.calls.any(func(c: Array) -> bool: return String(c[0]) == "chat_leave"), "leave ends the chat together %s" % str(rec.calls))
	face.free()


const Together = preload("res://scripts/integration/together.gd")
const Pair = preload("res://tests/integration/test_song_pair.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const Live = preload("res://scripts/integration/model/live.gd")
const Trigger = preload("res://scripts/integration/model/trigger.gd")
const RangeProof = preload("res://scripts/logic/floor/proof.gd")


class DirectWire:
	extends "res://tests/integration/test_song_pair.gd".Wire

	func is_direct(peer: String) -> bool:
		return peers.has(peer)


## (build 114: no meet_chirp on either phone) the meeting's round is planned on both phones from
## the tick, its failure is asked again up to 3 times 5 s apart, the blip says what happens.
func _meet() -> void:
	var air = Pair.Air.new()
	var dir: String = Keys.isolate("connect_meet")
	var phones: Array = []
	for i in range(2):
		var mesh := DirectWire.new()
		mesh.key = Keys.key(i + 2)
		mesh.air = air
		mesh.now = 100000
		var host = Pair.Host.new()
		host.dir = dir.path_join("songs_%d" % i)
		var hold = Together.new(mesh, dir.path_join("p%d.json" % i), host)
		hold.tick(mesh.now)
		mesh.id = hold.session.my_id()
		air.by_id[mesh.id] = mesh
		phones.append({"mesh": mesh, "hold": hold})
	var a: Dictionary = phones[0]
	var b: Dictionary = phones[1]
	for ph: Dictionary in phones:
		var other: Dictionary = b if ph == a else a
		ph.mesh.who = [a.mesh.id, b.mesh.id]
		ph.mesh.peers[other.mesh.id] = true
	var small: Dictionary = a if String(a.mesh.id) < String(b.mesh.id) else b
	var big: Dictionary = b if small == a else a
	var rounds: Array = [[], []]
	for t in range(100000, 140000, 250):
		for ph: Dictionary in phones:
			ph.mesh.now = t
			ph.hold.tick(t)
		air.flush(64)
		for k in range(2):
			var r: String = String((phones[k].hold._air as Dictionary).get("round", ""))
			if r != "" and not rounds[k].has(r):
				rounds[k].append(r)
	check(not rounds[0].is_empty() and rounds[0] == rounds[1], "both phones plan the same meeting rounds %s" % str(rounds))
	check(String(rounds[0][0]).begins_with("meet") if not rounds[0].is_empty() else false, "the round is the meeting's")
	check(rounds[0].size() == 1 + Together.MEET_TRIES, "a failed round is asked again %d times (%d rounds)" % [Together.MEET_TRIES, rounds[0].size()])
	check(String(small.hold.range_state.get(String(big.mesh.id), "")) == "failed" and String(big.hold.range_state.get(String(small.mesh.id), "")) == "failed",
		"after the last try both blips read failed")
	# (build 71f9eda, Fold: "distance unknown" all session) a Hexy linked directly with no range is
	# not given up: RANGE_REMEASURE_MS after the last try the meeting is asked again, on its own
	var asked: bool = false
	var n0: int = rounds[0].size()
	for t in range(140000, 140000 + Together.RANGE_REMEASURE_MS + 15000, 250):
		for ph: Dictionary in phones:
			ph.mesh.now = t
			ph.hold.tick(t)
		air.flush(64)
		for l: String in RangeProof.tail:
			asked = asked or (l.contains("range_wait peer=") and l.contains("why=asked"))
		for k in range(2):
			var r: String = String((phones[k].hold._air as Dictionary).get("round", ""))
			if r != "" and not rounds[k].has(r):
				rounds[k].append(r)
	check(rounds[0].size() > n0 and rounds[0] == rounds[1] and String(rounds[0][-1]).begins_with("meet"),
		"no range: the meeting is asked again on its own, both phones on one round (%d -> %d)" % [n0, rounds[0].size()])
	check(asked, "proof: range_wait ... why=asked")
	small.hold.retry_range(String(big.mesh.id))
	check(String(small.hold.range_state.get(String(big.mesh.id), "")) == "measuring", "the retry tap measures again")


func _labels_and_radar() -> void:
	check(Connect.range_label(true, 2.34, "ok") == "2.3 m" and Connect.range_label(false, null, "measuring") == ""
		and Connect.range_label(false, null, "failed") == "?" and Connect.range_label(false, null, "") == "",
		"the blip's label: <x> m only after a landed round; a failed one is one ? (no sentence)")
	var mt: Dictionary = Connect.metric([{"id": "aa", "angle": 0.0, "facing": {}}], {}, null, {"aa": "failed"})
	check(bool(mt.marks.aa.retry), "a failed round's label is a retry handle")
	var m = ScreenModel.new()
	var tk: Dictionary = Fakes.nothing()
	tk.merge({"radar": [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8], "heading": 30.0, "radar_facing": {"deg": 45.0, "accuracy_level": 3}}, true)
	m.update(tk, 0)
	var lv: Dictionary = m.face_view(2)
	# (owner 2026-11-09) the calcium radar is drawn nowhere for now (its code kept, Radar.calcium);
	# its place comes with the Live / brain refactor: no new radar on Live
	check(not lv.has("radar") and load("res://ui/radar_draw.gd").get_script_method_list().any(func(md): return String(md.name) == "calcium"),
		"no calcium radar on Live; its drawer is kept (radar_draw.gd calcium)")
	m.state = 5
	var cv: Dictionary = m.face_view(5)
	var face = FaceScript.new()
	face.size = Vector2(400, 400)
	face.u = 1.0
	face.view = cv
	face.build(cv)
	# (owner 2026-11-09) the rose stays on Connect, fixed to north: my compass 45 turns wedge 0
	# to -45 on screen; (gd6 connect) no needle: the brain's heading is the rim's lit bump
	var rim: Array = face.items.filter(func(it): return String(it.get("type", "")) == "polyline")
	var first: Vector2 = (rim[0].pts as PackedVector2Array)[0] if not rim.is_empty() else Vector2.ZERO
	var c: Vector2 = face.size / 2.0
	var start_deg: float = rad_to_deg(atan2(first.x - c.x, -(first.y - c.y)))
	check(rim.size() == 8 and absf(wrapf(start_deg - (-45.0 - 22.5), -180.0, 180.0)) < 4.0,
		"the wedges are fixed to north, turned by my compass (wedge 0 starts at %.1f)" % start_deg)
	var dots: Array = face.items.filter(func(it): return String(it.get("type", "")) == "circle" and bool(it.get("filled", false)) and absf(rad_to_deg(atan2((it.c as Vector2).x - c.x, -((it.c as Vector2).y - c.y))) - (-15.0)) < 1.0)
	check(dots.is_empty(), "no needle: no white bar and no tip dot for the brain's heading")
	var lit: Array = rim.map(func(it): return float(it.color.a))
	check(rim.size() == 8 and lit.find(lit.max()) == 7, "the rim's brightest arc is the brain's most active compass cell (7)")
	face.free()
	# the goal: the brain's central complex steered toward a fed goal converges in a few seconds
	var CC = load("res://scripts/logic/brain/fly_central_complex.gd")
	var cc = CC.new()
	cc.current_heading = 0.0
	cc.set_target_heading(deg_to_rad(120.0))
	var t: float = 0.0
	while t < 5.0 and absf(rad_to_deg(cc.steering_error())) > 5.0:
		cc.steer_toward_target(0.1)
		t += 0.1
	check(absf(rad_to_deg(cc.steering_error())) <= 5.0 and t <= 5.0, "a fed goal turns the brain's heading to it within a few seconds (%.1f s)" % t)


func _offers() -> void:
	var m = ScreenModel.new()
	var tk: Dictionary = Fakes.nothing()
	m.update(tk, 0)
	m._first_minute = false
	m.state = 5
	m._append_drop({"kind": "line", "text": "hexy-65d8 is near, start our rhythm?", "buttons": ["yes", "no"]}, 10)
	var id: String = "said:%d" % int(m._drop_serial)
	m.set_meta("trigger_asks", {id: {"then": "rhythm", "ask": "a", "name": "n", "id": "x"}})
	var on5: Array = (m.chat_view(20).bubbles as Array).map(func(b): return String(b.id))
	m.state = 6
	var on6: Array = (m.chat_view(20).bubbles as Array).map(func(b): return String(b.id))
	check(Trigger.ask_is_act(m, id) and not on5.has(id) and on6.has(id), "the act's ask is not shown on Connect, it is on Share (%s / %s)" % [str(on5), str(on6)])
