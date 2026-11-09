extends SceneTree
## OWN TEST (connect refactor, owner 2026-11-09: Connect = near, chat, compatibility; a ~1 s chirp
## each time two phones meet gives the real distance). 05 CONNECT, headless:
##   range    two-way acoustic range from the four chirp stamps (chirp_clock.gd range_m):
##            d = 343 m/s x ((t4 - t1) - (t3 - t2)) / 2; both clock offsets and both speaker
##            lags cancel; a synthetic 2 m pair round gives 2 m, and the air reading carries it
##   metric   the blip's radius on the 1 m / 3 m / 10 m scale; no distance: the unknown ring
##   compass  the blip's angle = its compass minus mine; none: its slot, the nose hollow
##   lean     a Hexy near with a distance and a compass: the creature turns and leans toward it,
##            more when closer; nobody near: no lean
##   chips    no rhythm / song / shot start chips in Connect's chat
##   icons    a touched blip offers three handles: chat, match, leave (leave = chat_leave)

const ChirpClock = preload("res://scripts/logic/mesh/chirp_clock.gd")
const Connect = preload("res://scripts/integration/model/connect.gd")
const Drive = preload("res://scripts/creature/drive.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const FaceScript = preload("res://ui/faces/face_connect.gd")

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
	for i in range(3):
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
	var c = ChirpClock.new()
	check(c.air_round(r[0], r[1], r[2], r[3], 0.2, 1000), "the pair round is taken")
	var rd: Dictionary = c.air_reading(1500)
	check(absf(float(rd.get("range_m", -1.0)) - 2.0) < 1e-6 and float(rd.get("range_err_m", 0.0)) > 0.0,
		"the air reading carries range_m 2.0 and its error (%s, %s)" % [str(rd.get("range_m")), str(rd.get("range_err_m"))])


func _metric_and_compass() -> void:
	check(Connect.metric_frac(10.0) == Connect.METRIC_FIELD and Connect.metric_frac(1.0) < Connect.metric_frac(3.0)
		and Connect.metric_frac(3.0) < Connect.metric_frac(10.0) and Connect.metric_frac(50.0) < Connect.UNKNOWN_FRAC,
		"the metric radius grows with the distance; past 10 m it stays inside the unknown ring")
	check(Connect.compass_angle(100.0, 40.0) == 60.0 and Connect.compass_angle(10.0, 350.0) == 20.0 and Connect.compass_angle(null, 40.0) == null,
		"the angle is its compass minus mine")
	var shown: Array = [{"id": "aa", "angle": 45.0, "facing": {"deg": 100.0}}, {"id": "bb", "angle": 135.0, "facing": {}}]
	var mt: Dictionary = Connect.metric(shown, {"aa": {"m": 2.5, "err_m": 0.3}}, 40.0)
	var a: Dictionary = mt.marks.aa
	var b: Dictionary = mt.marks.bb
	check(bool(a.known) and float(a.distance_m) == 2.5 and absf(float(a.frac) - Connect.metric_frac(2.5)) < 1e-6 and float(a.angle) == 60.0 and bool(a.nose),
		"a ranged Hexy with a compass: at 2.5 m, angle 60, a filled nose")
	check(not bool(b.known) and float(b.frac) == Connect.UNKNOWN_FRAC and float(b.angle) == 135.0 and not bool(b.nose),
		"no distance and no compass: on the unknown ring at its slot, the nose hollow")
	check((mt.rings as Array).map(func(r): return int(r.m)) == [1, 3, 10], "the rings are 1 m, 3 m, 10 m")


func _lean() -> void:
	var tick: Dictionary = {"radar_facing": {"deg": 40.0, "accuracy_level": 3},
		"peers": [{"id": "aa", "direct": true, "facing": {"deg": 100.0}}, {"id": "bb", "direct": true, "facing": {"deg": 300.0}}],
		"together": {"ranges": {"aa": {"m": 4.0}, "bb": {"m": 1.0}}}, "heading": 200.0}
	var d: Dictionary = Drive.of(tick, 0)
	check(d.lean_bearing == 260.0 and absf(rad_to_deg(float(d.heading)) - 260.0) < 1e-3, "the creature turns and leans toward the closest Hexy (bb, 260)")
	var far: Dictionary = tick.duplicate(true)
	far["together"]["ranges"]["bb"]["m"] = 9.0
	far["together"]["ranges"]["aa"]["m"] = 8.0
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
	check(v.get("shell") is Dictionary and ((v.shell as Dictionary).acts as Array).map(func(c): return String(c.act)) == ["chat", "match", "leave"],
		"a touched blip offers chat, match, leave")
	var face = FaceScript.new()
	face.size = Vector2(400, 400)
	face.u = 1.0
	face.view = v
	face.build(v)
	var acts: Array = face.hits.map(func(h): return String(h.action.get("act", ""))).filter(func(a): return a != "")
	check(acts.has("chat") and acts.has("match") and acts.has("leave"), "three icon handles hit %s" % str(acts))
	var words: Array = face.items.filter(func(it): return String(it.get("type", "")) == "text").map(func(it): return String(it.text))
	check(not words.has("chat") and not words.has("leave"), "the icons are geometry, not words %s" % str(words))
	m.face_tap({"do": "peer_act", "act": "leave"}, 20)
	check(rec.calls.any(func(c: Array) -> bool: return String(c[0]) == "chat_leave"), "leave ends the chat together %s" % str(rec.calls))
	face.free()
