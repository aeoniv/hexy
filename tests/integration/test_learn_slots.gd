extends SceneTree
## OWN TEST (gd6, owner-approved Learn redesign: "remove the rectangle inside dashboard; six
## skill slots only"). 04 Learn = six skill slots around Hexy, driven through the FACE's own
## tap path (ui/faces/face_learn.gd hit_at -> model face_tap) and the chat's chips, over the
## real ring (light / near / baro readers' sources faked, this test only):
##   ring      six slots, 60 deg apart around the centre, one hit each, distinct ids; no card
##   idle      nothing runs before a tap: learn_pipes active=none sensors=none
##   click     a slot: its one sentence and chips (teach) in the chat; learn_slot proof
##   teach     the teach chip runs for real (one try armed), no card rectangle; the slot is
##             "teaching round 1"; the centre turns into the red stop
##   switch    teaching baro stops light first (learn_switch from=light to=baro): one active
##   stop      the centre stops it: active none
##   leave     teaching, then another face: stopped (learn_switch .. to=none)
##   rounds    three covers of light: the skill saved, the slot "learned" with a level arc

const Ring = preload("res://scripts/integration/ring.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const Face = preload("res://ui/faces/face_learn.gd")
const Pipes = preload("res://scripts/integration/learn_pipes.gd")
const TOY_PACK: String = "res://tests/golden/ffbrain-toy-pack"
const RECEIPTS: String = "user://test_ls_receipts.json"

var failed: bool = false
var _iso: Array = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _t: int = 0
var _lux: float = 300.0
var _near: bool = false
var _face: Control = null
var _pipes: Node = null
var _said: Array = []


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok


func _initialize() -> void:
	_iso = Isolate.paths("ls")
	_rng.seed = 7
	FlyConnectomeScript.override_pack_dir = TOY_PACK
	var ring = _ring()
	var m = ScreenModel.new()
	m.ring = ring
	_run(ring, 1.0, "open", m)
	_at(m, 4)
	_face = Face.new()
	root.add_child(_face)
	_face.size = Vector2(400, 400)
	_pipes = Pipes.new()
	_test(ring, m)
	_face.free()
	_pipes.free()
	ring.close()
	FlyConnectomeScript.override_pack_dir = ""
	Isolate.clean(_iso)
	quit(1 if failed else 0)


func _at(m: Object, n: int) -> void:
	m.turn_until_ms = 0
	m.go(n, _t)
	m.turn_until_ms = 0


func _motion() -> Dictionary:
	return {"accel": Vector3(_rng.randfn(0.0, 0.05), -9.8 + _rng.randfn(0.0, 0.05), _rng.randfn(0.0, 0.05)), "gyro": Vector3.ZERO}


func _ring() -> Object:
	var ring = Ring.new(RECEIPTS, Clock.fake(60_000_000))
	ring.config.autosave = false
	ring.actions.live.motion_provider = _motion
	ring.actions.live.has_motion_sensors = true
	_t = 60_000_000
	ring.tick(_t)
	var rd = ring.actions.readers
	rd.sources["light"] = func() -> Variant: return maxf(0.0, _lux + (_rng.randf_range(-3.0, 5.0) if _near else _rng.randf_range(-1.0, 1.0)))
	rd.sources["near"] = func() -> Variant: return {"cm": 0.0 if _near else 5.0, "max_cm": 5.0, "near": _near}
	rd.sources["baro"] = func() -> Variant: return 1013.0 + _rng.randf_range(-0.01, 0.01)
	for n in ["light", "near", "baro"]:
		rd.present[n] = func() -> String: return ""
	return ring


func _run(ring: Object, seconds: float, mode: String, m: Object) -> void:
	_lux = 3.0 if mode == "covered" else 300.0
	_near = mode == "covered"
	var end: int = _t + int(seconds * 1000.0)
	var next_tick: int = _t + 1000
	while _t < end:
		_t += 63
		Clock.the().advance_ms(63)
		ring.actions.live.poll(_t)
		if _t >= next_tick:
			m.update(ring.tick(_t), _t)
			var gl: String = String(m.guide_view().get("text", ""))
			if _said.is_empty() or _said[-1] != gl:
				_said.append(gl)
			if _pipes != null:
				_pipes.tick(m, _t)
			next_tick += 1000
	m.update(ring.tick(_t), _t)


func _proof(prefix: String) -> Array:
	return ProofScript.tail.filter(func(l): return String(l).begins_with("hexy proof: " + prefix))


## The face drawn from the model now; a click at slot `id` (or the centre, "") through hit_at.
func _click(m: Object, id: String) -> Dictionary:
	_face.show_view(m.face_view(4), 1.0)
	var p: Vector2 = _face.size / 2.0
	if id != "":
		var ids: Array = (m.face_view(4).slots as Array).map(func(s): return String(s.id))
		p = _face.slot_at(ids.find(id))
	var a: Dictionary = _face.hit_at(p)
	m.face_tap(a, _t)
	return a


func _slot(m: Object, id: String) -> Dictionary:
	for s in m.face_view(4).slots:
		if String(s.id) == id:
			return s
	return {}


func _test(ring: Object, m: Object) -> void:
	ProofScript.tail.clear()
	# (gd6, build 172) tilt folded into motion: no Learn line asks to tilt the phone
	var LS = load("res://scripts/integration/model/learn_slots.gd")
	check(not str(LS.SAYS).to_lower().contains("tilt") and not str(LS.DO_NOW).to_lower().contains("tilt"), "Learn motion's words never say tilt (%s)" % String(LS.SAYS["motion"]))
	# ring
	_face.show_view(m.face_view(4), 1.0)
	var slots: Array = m.face_view(4).slots
	var c0: Vector2 = _face.size / 2.0
	var angles_ok: bool = slots.size() == 6
	var r0: float = _face.slot_at(0).distance_to(c0)
	for k in range(6):
		var d: Vector2 = _face.slot_at(k) - c0
		var d0: Vector2 = _face.slot_at(0) - c0
		angles_ok = angles_ok and absf(d.length() - r0) < 0.01 and absf(fposmod(rad_to_deg(d.angle() - d0.angle()) + 0.5, 60.0) - 0.5) < 0.01
	var acts: Array = _face.hits.map(func(h): return h.action)
	check(angles_ok and acts.filter(func(a): return a.do == "learn_slot").size() == 6 and acts.filter(func(a): return a.do == "learn_stop").size() == 1
		and acts.size() == 7,
		"Teach's structure: six cells 60 deg apart around the centre, one click each, nothing else (%d hits)" % acts.size())
	check(slots.map(func(s): return String(s.id)) == ["motion", "light", "mic", "body", "baro", "loc"] and slots.all(func(s): return s.id == "body" or s.state == "empty"),
		"the six senses, all empty at first")
	check(not _face.items.any(func(it): return it.type == "rect"), "no rectangles on the face")
	# idle
	_run(ring, 1.2, "open", m)
	var pipes: Array = _proof("learn_pipes")
	check(not pipes.is_empty() and String(pipes[-1]) == "hexy proof: learn_pipes active=none sensors=none" and ring.tick(_t).learn == null,
		"nothing runs before a tap %s" % str(pipes))
	# click
	var a: Dictionary = _click(m, "light")
	var g: Dictionary = m.guide_view()
	check(a.get("id") == "light" and String(g.text) == "Cover the top of the phone and I answer it. Tap teach." and (g.chips as Array).map(func(c): return c.label) == ["teach", "rules", "more"],
		"one click on light: one sentence, teach / rules / more (%s)" % str(g))
	_face.show_view(m.face_view(4), 1.0)
	check(String(m.face_view(4).focus.id) == "light" and String(m.face_view(4).focus.target) != "" and _face.hit_at(_face.size / 2.0).get("how", "") == "teach",
		"selected: the light reading and its target in the centre area; the centre is teach (%s)" % str(m.face_view(4).focus))
	check(_proof("learn_slot id=light state=empty").size() == 1, "learn_slot id=light state=empty")
	# teach
	m.guide_pressed("teach", _t)
	var st: Variant = ring.tick(_t).learn
	check(st is Dictionary and bool(st.armed) and String(st.input) == "light", "teach runs for real: one try armed on light")
	_run(ring, 0.1, "open", m)
	check(m.sense_card_view().is_empty() and String(m.face_view(4).focus.phase) == "armed" and String(m.guide_view().text).begins_with("Cover the top of the phone now"),
		"the card stays folded; the focus counts down; Hexy: '%s'" % String(m.guide_view().text))
	check(String(_slot(m, "light").state) == "teaching" and int(_slot(m, "light").round) == 1, "the slot shows teaching round 1")
	_face.show_view(m.face_view(4), 1.0)
	check(_face.hits.any(func(h): return h.action.do == "learn_stop"), "a red stop while it runs")
	_run(ring, 1.2, "open", m)
	check(String(_proof("learn_pipes")[-1]) == "hexy proof: learn_pipes active=light sensors=light,near", "learn_pipes active=light sensors=light,near")
	# switch
	_click(m, "baro")
	m.guide_pressed("teach", _t)
	check(_proof("learn_switch from=light to=none").size() == 1 and String(m.face_view(4).active) == "baro"
		and (m.face_view(4).slots as Array).filter(func(s): return s.state == "teaching").size() == 1,
		"teaching baro stops light first: one active %s" % str(_proof("learn_switch")))
	# stop
	_click(m, "")
	check(String(m.face_view(4).active) == "" and _proof("learn_switch from=baro to=none").size() == 1, "the centre stops it")
	# leave
	_click(m, "light")
	m.guide_pressed("teach", _t)
	_at(m, 5)
	_run(ring, 1.2, "open", m)
	check(String(m.get_meta("learn_active", "")) == "" and _proof("learn_switch from=light to=none").size() >= 1, "leaving Learn stops it")
	check(String(_proof("learn_pipes")[-1]) == "hexy proof: learn_pipes active=none sensors=none", "the pipes say none after leaving")
	# rounds
	_at(m, 4)
	_click(m, "light")
	m.guide_pressed("teach", _t)
	_said.clear()
	for k in range(3):
		for w in range(20):
			var lt: Variant = ring.tick(_t).learn
			if lt is Dictionary and bool(lt.get("armed", false)):
				break
			_run(ring, 0.5, "open", m)
		_run(ring, 0.5, "open", m)
		_run(ring, 2.5, "covered", m)
		_run(ring, 3.5, "open", m)
	_run(ring, 3.0, "open", m)
	check(_said.has("Got it, 2 more.") and _said.has("Got it, 1 more.") and _proof("learn_step id=light try=2 armed=true").size() == 1,
		"Hexy says each step, the next round arms by itself %s" % str(_said))
	var light: Dictionary = _slot(m, "light")
	check(String(light.state) == "learned" and float(light.level) > 0.0 and String(m.face_view(4).active) == "",
		"three rounds: light learned, its level arc, nothing runs (%s)" % str(light))
	var g2: Dictionary = m.guide_view()
	check((g2.chips as Array).map(func(c): return c.label) == ["teach", "rules", "practise", "forget", "more"], "learned: teach / rules / practise / forget / more chips %s" % str(g2.chips))
	m.guide_pressed("rules", _t)
	var card: Dictionary = m.sense_card_view()
	check(String(card.get("input", "")) == "light" and (card.rules as Array).size() == 1 and bool(card.full), "rules opens the light card again: its rule listed (on / off, forget, practise)")
	m.face_tap({"do": "sense_close"}, _t)
	_click(m, "light")
	m.guide_pressed("forget", _t)
	_run(ring, 1.2, "open", m)
	check(String(_slot(m, "light").state) == "empty", "forget runs: the slot empty again")
	# more: the next six senses on the same six cells, back again
	m.face_tap({"do": "sense_close"}, _t)
	check(String(m.guide_view().text).begins_with("Tap a sense") and (m.guide_view().chips as Array).map(func(c): return c.label) == ["more"], "nothing selected: 'Tap a sense', the more chip")
	m.guide_pressed("more", _t)
	check((m.face_view(4).slots as Array).map(func(x): return String(x.id)) == ["near", "peer", "clock", "camera", "words"]
		and (m.guide_view().chips as Array).map(func(c): return c.label) == ["back"], "more: the next senses, a back chip")
	m.guide_pressed("back", _t)
	check(String(m.face_view(4).slots[0].id) == "motion", "back: the first six")
