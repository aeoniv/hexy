extends SceneTree
## OWN TEST (gd3): A SAVED SKILL TRIGGERS SOMETHING (owner: "it needs to trigger
## something"), over the real skill engine (ffbrain-mb/1 on the toy pack), the live
## senses' provider seam and a controlled clock (rows at 16 Hz, ring ticks at 1 Hz).
## Synthetic motion fixtures (TESTS ONLY): a still phone, a one-second wave of the hand.
##   gate      the watcher's cut is Learn's: a still phone closes nothing, one wave is
##             ONE window of the grid (len 1..2.5 s), a gate starts at the newest row
##             (nothing before it is replayed); the fly scores it "recognized"
##   bind      skill_bind keeps "then" with the skill on disk (a reload keeps it); an
##             old record has no trigger (nothing bound); an unknown trigger and a
##             skill Hexy cannot watch for are refused; a new trigger starts the yes
##             again; the record a peer is sent carries no trigger; the proof line
##   watch     a wave: "skill_seen motion Wave score=.. confirmed=0", seen counted on
##             disk with the score; one recognition per cooldown (5 s)
##   ask       the screen asks "Fold is near, start our rhythm?" [yes] [no]; yes teaches the
##             window as one more YES (the column's yes on disk grows), counts a
##             confirmation and runs the trigger; no teaches a NO; after 5 yes the
##             wave fires directly: a buzz, "Wave → rhythm", "skill_fire .. via=direct"
##   guards    not while typing, a draft catching, a practice, an act together running,
##             off screen; a trigger fires once per 5 s
##   teach     (gd2 check D1) a caught skill is practised by the same cut: one wave is
##             one window, a pass holds the step (the step completes)
##   fix round (gd3 check): a window closed by the 8 s cap (a walk) is never a
##             recognition; a direct fire needs score >= 0.7 (under it: asked);
##             [undo] on "Wave → rhythm" teaches NO and takes one yes back (asked
##             again), gone after 8 s; an ask the chat cannot show is not counted
##             ("skill_ask_dropped"); an offered act is "in an act"; hi once per
##             60 s; a failed write leaves the brain's column as the record's
##   routing   (a fake ring, tests only) each trigger runs the chat chip's act: rhythm,
##             shot, song = act_start of that kind; cast = cast; hi = together_chat
##             (opened first); a chip not there says the cell's why and runs nothing

const Ring = preload("res://scripts/integration/ring.gd")
const PracticeScript = preload("res://scripts/logic/brain/practice.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const SkillStoreScript = preload("res://scripts/logic/journal/skill_store.gd")
const SkillExchangeScript = preload("res://scripts/logic/mesh/skill_exchange.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const MotionSeamScript = preload("res://scripts/logic/senses/motion_seam.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
const Trigger = preload("res://scripts/integration/model/trigger.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const TOY_PACK: String = "res://tests/golden/ffbrain-toy-pack"
const RECEIPTS: String = "user://test_st_receipts.json"

var failed: bool = false
var _iso: Array = []
var _mode: String = "still"
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _t: int = 0
var _wave_from: int = 0
var _buzzes: Array = []
var _skills_path: String = ""
var _gt: int = 1000
var _rows: Array = []
var _window: PackedFloat32Array = PackedFloat32Array()


## (tests only) A ring that records the acts the screen calls and the buzzes.
class FakeRing:
	extends RefCounted
	var calls: Array = []
	var buzzes: Array = []

	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args.duplicate(true)])
		return {"ok": true, "reason": ""}

	func buzz(ms: int) -> bool:
		buzzes.append(ms)
		return true


## (tests only) A screen whose chat cannot take a line (the ask is not shown).
class NoLineModel:
	extends "res://scripts/integration/screen_model.gd"
	func _append_drop(_candidate: Dictionary, _now_ms: int) -> void:
		pass


## (tests only) The mesh and the coin web a skill exchange is built on.
class FakeMesh:
	extends RefCounted
	signal wallet_heard(peer: String, msg: Dictionary)
	signal linked(peer: String)

	func my_id() -> String:
		return "me-0000"

	func set_skills(_names: Array) -> void:
		pass


class FakeWeb:
	extends RefCounted
	signal effect_changed(id: String, moves: bool)

	func status(_id: String) -> Dictionary:
		return {"moves": true}


func _initialize() -> void:
	_iso = Isolate.paths("st")
	_skills_path = ActionsScript.skills_path
	_clean()
	_rng.seed = 11
	FlyConnectomeScript.override_pack_dir = TOY_PACK
	var ring = _ring()
	ring.together.buzz = func(ms: int) -> bool:
		_buzzes.append(ms)
		return true
	_learn(ring)
	_test_gate(ring)
	_test_bind(ring)
	_test_watch(ring)
	_test_ask(ring)
	_test_guards(ring)
	_test_teach(ring)
	ring.close()
	FlyConnectomeScript.override_pack_dir = ""
	_test_routing()
	_test_share_only()
	_clean()
	Isolate.clean(_iso)
	quit(1 if failed else 0)


func _row(t: int, accel: Vector3, gyro: Vector3) -> Dictionary:
	return {"t_ms": t, "motion": [accel.x, accel.y, accel.z, gyro.x, gyro.y, gyro.z], "sound": null}


func _motion() -> Dictionary:
	var j: float = 0.08
	var accel: Vector3 = Vector3(_rng.randfn(0.0, j), -9.6 + _rng.randfn(0.0, j), _rng.randfn(0.0, j))
	var gyro: Vector3 = Vector3(_rng.randfn(0.0, j * 0.4), _rng.randfn(0.0, j * 0.4), _rng.randfn(0.0, j * 0.4))
	if _mode == "wave":
		var p: float = clampf(float(_t - _wave_from) / 1000.0, 0.0, 1.0)
		accel += Vector3(6.0 * sin(PI * p), 0.0, 0.0)
		gyro.z += 3.0 * sin(TAU * p)
	return {"accel": accel, "gyro": gyro}


func _ring() -> Object:
	var ring = Ring.new(RECEIPTS, Clock.fake(60_000_000))
	ring.config.autosave = false
	ring.actions.live.motion_provider = _motion
	ring.actions.live.has_motion_sensors = true
	_t = 60_000_000
	ring.tick(_t)
	return ring


## `seconds` of rows at 16 Hz, a ring tick each second (and the screen's update when given).
func _run(ring: Object, seconds: float, mode: String, m: Object = null) -> void:
	_mode = mode
	if mode == "wave":
		_wave_from = _t
	var end: int = _t + int(seconds * 1000.0)
	var next_tick: int = _t + 1000
	while _t < end:
		_t += 63
		Clock.the().advance_ms(63)
		ring.actions.live.poll(_t)
		if _t >= next_tick:
			ring.tick(_t)
			if m != null:
				m.update(_phone_tick(ring), _t)
			next_tick += 1000
	ring.tick(_t)
	if m != null:
		m.update(_phone_tick(ring), _t)


## One wave, then still long enough for the cut to close it and the cooldown to pass.
func _wave(ring: Object, m: Object = null) -> void:
	_run(ring, 1.0, "wave", m)
	_run(ring, 5.5, "still", m)


func _phone_tick(ring: Object) -> Dictionary:
	var tk: Dictionary = ring.tick(_t).duplicate()
	var perms: Dictionary = (tk.get("permissions", {}) as Dictionary).duplicate()
	perms["body"] = "built in"
	tk["permissions"] = perms
	var grants: Dictionary = (tk.get("grants", {}) as Dictionary).duplicate()
	grants["body"] = true
	tk["grants"] = grants
	# (gd6, owner GO 2026-10-29) a skill asks only with a Hexy near: the Fold is near
	if not (tk.get("peers") is Array) or (tk.peers as Array).is_empty():
		tk["peers"] = [{"id": "fold-1", "name": "Fold", "linked": true, "direct": true}]
	return tk


## The proof lines since the last ProofScript.tail.clear() that begin with `prefix`.
func _proof(prefix: String) -> Array:
	return ProofScript.tail.filter(func(l): return String(l).begins_with("hexy proof: " + prefix))


## Whether the screen said or logged `text` (a said line, or one on the log road).
func _heard(m: Object, text: String) -> bool:
	return m.logged.has(text) or m._said.any(func(d): return String((d as Dictionary).get("text", "")) == text)


func _rec(name: String) -> Dictionary:
	var store = SkillStoreScript.new(_skills_path)
	store.load_records()
	return store.by_name(name)


## Learn "Wave" from three caught waves (practice.gd auto capture, the gd2 road).
func _learn(ring: Object) -> void:
	_run(ring, 1.0, "still")
	check(ring.act("learn_record_start", {"senses": ["body"], "auto": true, "input": "motion"}).ok, "Learn catches motion")
	for k in range(3):
		_run(ring, 1.0, "wave")
		_run(ring, 2.5, "still")
	var r: Dictionary = ring.act("learn_record_save", {"name": "Wave"})
	check(r.ok, "Wave saved from 3 examples (%s)" % r.reason)
	_run(ring, 2.0, "still")


func _test_gate(ring: Object) -> void:
	var p = ring.actions.practice
	var rec: Dictionary = ring.actions.skill_store.by_name("Wave")
	var targets: Array = [{"id": String(rec.id), "name": "Wave", "channels": 6, "senses": ["body"]}]
	p.watch_reset()
	_rows = []
	_g_wave()
	_g_still()
	check(p.watch(_rows, targets).is_empty(), "a new gate starts at the newest row: the wave before it is not replayed")
	_rows = []
	_g_still()
	check(p.watch(_rows, targets).is_empty(), "a still phone: the watcher closes no window")
	_rows = []
	_g_wave()
	_g_still()
	var rows: Array = _rows
	var got: Array = p.watch(rows, targets)
	check(got.size() == 1 and int(got[0].len_ms) >= PracticeScript.MIN_SPAN_MS and int(got[0].len_ms) <= 2500 and (got[0].rows as Array).size() == 32,
		"one wave: ONE window, on the 32-row grid (%s)" % str(got.map(func(w): return w.len_ms)))
	var best: Dictionary = got[0].best if got.size() == 1 else {}
	if got.size() == 1:
		_window = got[0].window
	check(got.size() == 1 and got[0].capped == false, "a wave closed by its stillness: not capped")
	check(String(best.get("id", "")) == String(rec.id) and String(best.get("verdict", "")) == "recognized" and float(best.get("s", 0.0)) >= 0.5,
		"the fly scores it: Wave, recognized (%s)" % str(best))
	_rows = []
	for k in range(2):
		_g_wave()
		_g_still()
	check(p.watch(_rows, targets).size() == 2, "two waves, still between: two windows")
	check(p.watch(_rows, targets).is_empty(), "the same rows again: nothing (each row is cut once)")
	# (fix D1) 10 s of continuous motion (a walk): the cap closes it, it is never scored
	_rows = []
	var from: int = _gt
	for i in range(160):
		_gt += 63
		var f: float = float(_gt - from) / 500.0
		_rows.append(_row(_gt, Vector3(4.0 * sin(PI * f), -9.8, 0.0), Vector3(0.0, 0.0, 2.0 * sin(TAU * f))))
	_g_still()
	var walk: Array = p.watch(_rows, targets)
	check(not walk.is_empty() and bool(walk[0].capped) and (walk[0].best as Dictionary).is_empty(), "a walk: the 8 s cap closes the window, capped, not scored %s" % str(walk.map(func(w): return [w.len_ms, w.capped])))
	p.watch_reset()


func _g_still() -> void:
	for i in range(48):
		_gt += 63
		_rows.append(_row(_gt, Vector3(0.0, -9.80665, 0.0), Vector3.ZERO))


func _g_wave() -> void:
	var from: int = _gt
	for i in range(16):
		_gt += 63
		var f: float = float(_gt - from) / 1000.0
		_rows.append(_row(_gt, Vector3(6.0 * sin(PI * f), -9.8, 0.0), Vector3(0.0, 0.0, 3.0 * sin(TAU * f))))


func _test_bind(ring: Object) -> void:
	var a = ring.actions
	check(ActionsScript.trigger_of({"id": "old", "name": "old"}).then == "" and ActionsScript.trigger_of({}).seen == 0,
		"an old record without a trigger triggers nothing")
	ProofScript.tail.clear()
	var r: Dictionary = ring.act("skill_bind", {"name": "Wave", "then": "rhythm"})
	check(r.ok and r.then == "rhythm", "skill_bind Wave -> rhythm (%s)" % r.reason)
	check(_proof("skill_bind ") == ["hexy proof: skill_bind motion Wave action=rhythm"], "'hexy proof: skill_bind motion Wave action=rhythm' %s" % str(_proof("skill_bind ")))
	var rec: Dictionary = _rec("Wave")
	check(rec.get("trigger") is Dictionary and String(rec.trigger.then) == "rhythm", "the binding is kept with the skill on disk (%s)" % str(rec.get("trigger")))
	var row: Dictionary = (ring.tick(_t).skills as Array).filter(func(s): return s.name == "Wave")[0]
	check(row.then == "rhythm" and row.watch == "" and int(row.seen) == 0 and int(row.confirmed) == 0, "the skill row carries then, seen, confirmed, watch (%s)" % str(row))
	check(ring.act("skill_bind", {"name": "Wave", "then": "nap"}).ok == false, "an unknown trigger is refused")
	check(not ring.act("skill_bind", {"name": "Nobody", "then": "rhythm"}).ok, "an unknown skill is refused")
	# a skill recorded the old way (steps, no examples) cannot be watched for
	a.skill_store.add({"id": "skill-old", "name": "Sweep", "senses": ["body"], "channels": 6, "samples": 32, "steps": 2, "step_seconds": [3.0, 3.0], "at_ms": 0, "columns": []})
	var old: Dictionary = ring.act("skill_bind", {"name": "Sweep", "then": "rhythm"})
	check(not old.ok and String(old.reason).begins_with("Hexy watches only"), "a skill Hexy cannot watch for: refused (%s)" % old.reason)
	check(ring.act("skill_bind", {"name": "Sweep", "then": ""}).ok, "binding nothing is always allowed")
	# a new trigger starts the yes again
	a.skill_store.update(String(rec.id), {"trigger": {"then": "rhythm", "seen": 2, "yes": 3, "no": 0, "score": 0.8}})
	ring.act("skill_bind", {"name": "Wave", "then": "shot"})
	check(int(_rec("Wave").trigger.yes) == 0 and int(_rec("Wave").trigger.seen) == 2, "a new trigger: the yes start again, seen stays")
	ring.act("skill_bind", {"name": "Wave", "then": "rhythm"})
	a.skill_store.update(String(rec.id), {"trigger": {"then": "rhythm", "seen": 0, "yes": 0, "no": 0, "score": null}})
	# a reload keeps it
	var store = SkillStoreScript.new(_skills_path)
	check(store.load_records() and String((store.by_name("Wave").trigger as Dictionary).then) == "rhythm", "a reload keeps the binding")
	# the record a peer is sent carries no trigger
	var ex = SkillExchangeScript.new(FakeMesh.new(), FakeWeb.new(), a.skill_store, Callable())
	var sent: Dictionary = ex._record("Wave")
	check(not sent.is_empty() and not sent.has("trigger") and sent.has("columns"), "the record a peer is sent carries no trigger")
	ex.web = null  # the web's signal holds the exchange: let both go
	a.skill_store.remove("skill-old")


func _test_watch(ring: Object) -> void:
	ProofScript.tail.clear()
	_wave(ring)
	var seen: Array = _proof("skill_seen ")
	var re: RegEx = RegEx.create_from_string("^hexy proof: skill_seen motion Wave score=(0\\.\\d\\d|1\\.00) confirmed=0$")
	check(seen.size() == 1 and re.search(String(seen[0])) != null, "a wave: 'skill_seen motion Wave score=.. confirmed=0' %s" % str(seen))
	var rec: Dictionary = _rec("Wave")
	check(int(rec.trigger.seen) == 1 and float(rec.trigger.score) >= 0.5, "seen counted on disk with its score (%s)" % str(rec.trigger))
	var ev: Array = ring.tick(_t).skill_seen
	check(ev.size() == 1 and ev[0].name == "Wave" and ev[0].then == "rhythm" and ev[0].direct == false and int(ev[0].confirmed) == 0,
		"the tick's skill_seen: Wave, rhythm, asked (not direct) %s" % str(ev))
	# one recognition per cooldown: two waves 2 s apart
	ProofScript.tail.clear()
	_run(ring, 1.0, "wave")
	_run(ring, 1.0, "still")
	_run(ring, 1.0, "wave")
	_run(ring, 5.5, "still")
	check(_proof("skill_seen ").size() == 1, "two waves inside the cooldown: one recognition %s" % str(_proof("skill_seen ")))
	_run(ring, 5.0, "still")


func _yes_chip(m: Object) -> String:
	for b: Dictionary in m.chat_view(_t).bubbles:
		if String(b.text) == "Fold is near, start our rhythm?":
			for c: Dictionary in b.chips:
				if String(c.label) == "yes":
					return String(c.id)
	return ""


func _chip(m: Object, label: String) -> String:
	for b: Dictionary in m.chat_view(_t).bubbles:
		if String(b.text) == "Fold is near, start our rhythm?":
			for c: Dictionary in b.chips:
				if String(c.label) == label:
					return String(c.id)
	return ""


## (gd6, build 736: Motion 1 -> rhythm asked "hexy-65d8 is near, start our rhythm?") a hand
## skill alone has no WHO: recognised, it needs a WHO (a social skill's condition), never asks
## and never fires, even with a Hexy near.
func _test_ask(ring: Object) -> void:
	# the recognitions still learn from a yes (skill_answer, the backend's road a social
	# skill's hand condition takes): five, before the screen is up
	for k in range(5):
		_wave(ring)
		var seen: Array = ring.tick(_t).skill_seen
		check(not seen.is_empty() and ring.act("skill_answer", {"ask": String(seen[-1].ask), "yes": true}).ok, "wave %d: a yes taught by the backend" % [k + 1])
	var m = ScreenModel.new()
	m.ring = ring
	m.update(_phone_tick(ring), _t)
	for k in range(2):
		ProofScript.tail.clear()
		_wave(ring, m)
		check(_yes_chip(m) == "" and _proof("skill_ask ").is_empty() and _proof("skill_fire ").is_empty(), "wave %d: a Hexy near, no WHO: not asked, nothing fires" % [k + 1])
		check(_proof("skill_needs_who Wave action=rhythm").size() == 1, "wave %d: 'skill_needs_who Wave action=rhythm' %s" % [k + 1, str(_proof("skill_"))])
	m.update(_phone_tick(ring), _t)
	m.set_meta("sense_card", {"face": 4, "input": "motion", "section": "new", "pick": 0, "when": "", "then": ""})
	m.state = 4
	var rules: Array = Sense.view(m).get("rules", [])
	check(not rules.is_empty() and String(rules[0].why) == Trigger.NEEDS_WHO, "the rule on its card says it needs a who (%s)" % str(rules.map(func(r): return r.why)))
	m.set_meta("sense_card", {})


func _until_direct(ring: Object, m: Object) -> bool:
	for k in range(8):
		ProofScript.tail.clear()
		_wave(ring, m)
		if _proof("skill_fire ").any(func(l): return String(l).contains("via=direct")):
			return true
		var id: String = _yes_chip(m)
		if id != "":
			m.chip_pressed(id, _t)
	return false


func _undo_chips(m: Object) -> int:
	var n: int = 0
	for b: Dictionary in m.chat_view(_t).bubbles:
		if String(b.text) == "Wave → rhythm":
			n += (b.chips as Array).filter(func(c): return String(c.label) == "undo").size()
	return n


## (gd3 fix round) undo, the 0.7 bar for a direct fire, a dropped ask, a failed write.
func _test_guards(ring: Object) -> void:
	var m = ScreenModel.new()
	m.ring = ring
	m.update(_phone_tick(ring), _t)
	ring.act("skill_bind", {"name": "Wave", "then": "rhythm"})  # the same trigger: the 5 yes stay
	# typing: seen, not acted on
	m.set_typing(3)
	ProofScript.tail.clear()
	_wave(ring, m)
	check(_proof("skill_seen ").size() == 1 and _proof("skill_fire ").is_empty(),
		"while typing: seen, not fired")
	m.set_typing(0)
	# a draft catching (NEW SKILL): the watcher is off
	check(ring.act("learn_record_start", {"senses": ["body"], "auto": true, "input": "motion"}).ok, "a draft catches")
	ProofScript.tail.clear()
	_run(ring, 1.0, "wave")
	_run(ring, 1.0, "still")
	check(ring.actions.watch_why == "a skill is being caught" and _proof("skill_seen ").is_empty(), "while a skill is caught: no watching (%s)" % ring.actions.watch_why)
	ring.act("learn_record_discard")
	_run(ring, 5.0, "still")
	# a practice: off
	check(ring.act("teach_practice_start", {"skill": "Wave"}).ok, "a practice starts")
	ring.tick(_t)
	check(ring.actions.watch_why == "a skill is being practised", "while a skill is practised: no watching (%s)" % ring.actions.watch_why)
	ring.act("teach_practice_skip")
	# off screen: off
	MotionSeamScript.off_screen = true
	ring.tick(_t)
	check(ring.actions.watch_why == "off screen", "off screen: no watching (foreground only)")
	MotionSeamScript.off_screen = false
	ring.tick(_t)
	check(ring.actions.watch_why == "", "on screen again: watching")
	# the screen's own cooldown: a trigger fires once per 5 s
	ProofScript.tail.clear()
	var e: Dictionary = {"name": "Wave", "then": "rhythm"}
	Trigger.fire(m, e, "direct", _t)
	Trigger.fire(m, e, "direct", _t + 2000)
	check(_proof("skill_fire ").size() == 1, "two fires inside 5 s: one")
	_run(ring, 6.0, "still")


## (gd2 check D1) A caught skill is practised by Learn's cut: one wave is one window.
func _test_teach(ring: Object) -> void:
	_run(ring, 2.0, "still")
	var r: Dictionary = ring.act("teach_practice_start", {"skill": "Wave"})
	check(r.ok, "Teach practises Wave (%s)" % r.reason)
	_run(ring, 2.0, "still")
	var st: Dictionary = ring.tick(_t).teach
	check(st.match == null, "a still phone: no window, no score (%s)" % str(st.why))
	_run(ring, 1.0, "wave")
	_run(ring, 0.9, "still")
	st = ring.tick(_t).teach
	check(st.match is float and float(st.match) >= 0.7 and is_equal_approx(float(st.held_s), 2.0),
		"one wave: ONE window scored by the fly, a pass holds the step its window's 2 s (match %s, held %s)" % [str(st.match), str(st.held_s)])
	var done: Dictionary = ring.act("teach_practice_done")
	check(done.ok and done.get("completed") is Dictionary, "the step is done: the practice completes (%s)" % String(done.reason))


func ok_pay(m: Object) -> bool:
	return int(m.state) == 6


## (tests only: a fake ring) Each trigger by the road its chat chip takes.
func _test_routing() -> void:
	var fr := FakeRing.new()
	var m = ScreenModel.new()
	m.ring = fr
	var tk: Dictionary = _route_tick(true)
	tk["skill_seen"] = [{"n": 1, "ask": "ask-1", "name": "Wave", "then": "rhythm", "direct": true}]
	m.update(tk, 0)
	check(fr.calls.is_empty(), "the first tick takes the count: a recognition from before the screen is not replayed")
	for then in Trigger.ORDER:
		fr.calls = []
		Trigger.run(m, then, 0)
		var ids: Array = fr.calls.map(func(c): return c[0])
		match then:
			"rhythm", "shot", "song":
				check(fr.calls.size() == 1 and fr.calls[0][0] == "act_start" and fr.calls[0][1] == ({"kind": then, "args": {"peer": "fold-1", "now": true}} if then == "song" else {"kind": then, "args": {"peer": "fold-1"}}), "%s: Share's %s door with the Hexy near picked (a song now, no picker) (%s)" % [then, then, str(fr.calls)])
			"pay":
				check(ok_pay(m), "pay: Share's pay door on the Hexy near")
			"hi":
				check(ids == ["together_chat", "together_chat"] and fr.calls[0][1] == {} and fr.calls[1][1] == {"text": "hi"}, "hi: the chat together opened, then 'hi' in it (%s)" % str(fr.calls))
	check(Trigger.next("") == "rhythm" and Trigger.next("rhythm") == "shot" and Trigger.next("hi") == "pay" and Trigger.next("pay") == "" and not Trigger.ORDER.has("quiet") and not Trigger.ORDER.has("cast"),
		"(owner GO 2026-10-29) the chip cycles the shared acts only: none → rhythm → shot → song → hi → pay → none")
	# (gd5, A22 build 690) not linked: the rhythm runs on this phone alone (act_start solo)
	var m2 = ScreenModel.new()
	m2.ring = fr
	m2.update(_route_tick(false), 0)
	fr.calls = []
	var ok: bool = Trigger.run(m2, "rhythm", 0)
	check(not ok and fr.calls.is_empty() and _heard(m2, "rhythm: no Hexy near"), "not linked: a rhythm is a shared act, nothing runs alone (%s)" % str(fr.calls))
	fr.calls = []
	check(not Trigger.run(m2, "shot", 0) and fr.calls.is_empty() and _heard(m2, "shot: no Hexy near"), "not linked: a shot needs a Hexy near, nothing runs")
	# (build 736) a hand skill's recognition, direct or not: it needs a WHO, nothing runs
	fr.calls = []
	tk = _route_tick(true)
	tk["skill_seen"] = [{"n": 2, "ask": "ask-2", "name": "Wave", "then": "rhythm", "direct": true}]
	m.update(tk, 10_000)
	check(fr.calls == [["skill_answer", {"ask": "ask-2", "dropped": true}]] and fr.buzzes.is_empty(), "a hand skill alone, direct: needs a WHO, nothing runs (%s)" % str(fr.calls))
	# a social skill's ask: the yes chip answers and runs the shared act
	fr.calls = []
	tk["social_asks"] = [{"n": 1, "name": "Fold shot", "then": "shot", "peers": ["fold-1"], "names": ["Fold"]}]
	m.update(tk, 20_000)
	var yes: String = ""
	for b: Dictionary in m.chat_view(20_000).bubbles:
		if String(b.text) == "Fold is near, start our shot?":
			for c: Dictionary in b.chips:
				if c.label == "yes":
					yes = String(c.id)
	check(yes != "", "asked: 'Fold is near, start our shot?' [yes] [no]")
	check(String((m.chat_view(20_000).bubbles as Array)[-1].text) == "Fold is near, start our shot?", "the open question is the chat's newest line (the floating room keeps it whole)")
	m.chip_pressed(yes, 20_000)
	check(fr.calls.size() == 2 and fr.calls[0] == ["social_answer", {"name": "Fold shot", "yes": true}] and fr.calls[1] == ["act_start", {"kind": "shot", "args": {"peer": "fold-1"}}],
		"yes: social_answer {name, yes}, then Share's shot door with the Fold picked (%s)" % str(fr.calls))
	# no Hexy near: the social ask is not said
	var m5 = ScreenModel.new()
	m5.ring = fr
	m5.update(_route_tick(false), 0)
	fr.calls = []
	var tk5: Dictionary = _route_tick(false)
	tk5["social_asks"] = [{"n": 1, "name": "Fold shot", "then": "shot", "peers": ["fold-1"], "names": ["Fold"]}]
	m5.update(tk5, 1000)
	check(not m5.chat_view(1000).bubbles.any(func(b): return String(b.text).contains("start our")), "no Hexy near: no ask is said")
	# (fix) hi at most once a minute
	var m3 = ScreenModel.new()
	m3.ring = fr
	m3.update(_route_tick(true), 0)
	fr.calls = []
	Trigger.run(m3, "hi", 100_000)
	Trigger.run(m3, "hi", 130_000)
	var his: int = fr.calls.filter(func(c): return c[0] == "together_chat" and c[1] == {"text": "hi"}).size()
	Trigger.run(m3, "hi", 161_000)
	check(his == 1 and fr.calls.filter(func(c): return c[0] == "together_chat" and c[1] == {"text": "hi"}).size() == 2, "hi: once a minute (%d, then 2)" % his)
	# (fix D6) an ask the chat cannot show: not counted, logged
	var m4 = NoLineModel.new()
	m4.ring = fr
	m4.update(_route_tick(true), 0)
	fr.calls = []
	ProofScript.tail.clear()
	tk = _route_tick(true)
	tk["social_asks"] = [{"n": 1, "name": "Fold shot", "then": "shot", "peers": ["fold-1"], "names": ["Fold"]}]
	m4.update(tk, 1000)
	check(_proof("skill_ask_dropped ") == ["hexy proof: skill_ask_dropped Fold shot"], "an ask not shown: 'skill_ask_dropped Fold shot' (%s)" % str(_proof("skill_")))


## (2026-12-07, owner: "start our shot?" popped up on Teach) an act's ask shows on Share only:
## raised on Teach it is held (skill_ask_held), shown when Share comes; stale past the offer's
## lapse (skill_ask_stale) and then never shown.
func _test_share_only() -> void:
	var fr := FakeRing.new()
	var m = ScreenModel.new()
	m.ring = fr
	m.update(_route_tick(true), 0)
	m.state = 7
	ProofScript.tail.clear()
	var tk: Dictionary = _route_tick(true)
	tk["social_asks"] = [{"n": 1, "name": "Fold shot", "then": "shot", "peers": ["fold-1"], "names": ["Fold"]}]
	m.update(tk, 21000)
	var on: Callable = func(mm: Object, now: int) -> bool:
		return (mm.chat_view(now).bubbles as Array).any(func(b): return String(b.text) == "Fold is near, start our shot?")
	check(not on.call(m, 21000), "share only: on Reflect the shot ask is not shown")
	check(_proof("skill_ask_held ") == ["hexy proof: skill_ask_held Fold shot action=shot face=7"], "share only: held off Share (%s)" % str(_proof("skill_ask")))
	for face: int in [1, 2, 3, 4, 5]:
		m.state = face
		check(not on.call(m, 21100), "share only: not shown on face %d (Teach, the phone's report, among them)" % face)
	m.state = 6
	check(on.call(m, 21200), "share only: shown when Share is in front")
	var yes: String = ""
	for b: Dictionary in m.chat_view(21200).bubbles:
		if String(b.text) == "Fold is near, start our shot?":
			for c: Dictionary in b.chips:
				if c.label == "yes":
					yes = String(c.id)
	check(yes != "", "share only: with its [yes] on Share")
	# stale: held off Share past the offer's lapse, closed and never shown
	var m2 = ScreenModel.new()
	m2.ring = fr
	m2.update(_route_tick(true), 0)
	m2.state = 7
	ProofScript.tail.clear()
	m2.update(tk, 21000)
	m2.update(_route_tick(true), 21000 + Trigger.ASK_STALE_MS + 1)
	check(_proof("skill_ask_stale ") == ["hexy proof: skill_ask_stale Fold shot action=shot why=old"], "stale: past the offer's lapse (%s)" % str(_proof("skill_ask")))
	m2.state = 6
	check(not on.call(m2, 21000 + Trigger.ASK_STALE_MS + 2), "stale: not shown on Share any more")
	# the Hexy gone: stale too
	var m3 = ScreenModel.new()
	m3.ring = fr
	m3.update(_route_tick(true), 0)
	m3.state = 7
	ProofScript.tail.clear()
	m3.update(tk, 21000)
	m3.update(_route_tick(false), 22000)
	check(_proof("skill_ask_stale ") == ["hexy proof: skill_ask_stale Fold shot action=shot why=no_hexy_near"], "stale: its Hexy gone (%s)" % str(_proof("skill_ask")))


func _route_tick(linked: bool) -> Dictionary:
	var tk: Dictionary = Fakes.nothing()
	tk["together"] = {"phase": "idle", "kind": null, "by": null, "count": null, "go": false, "buzz": false, "roster": [], "offer": null, "results": [], "why": ""}
	tk["together_seams"] = {"song": {"ready": true}, "shot": {"ready": true}}
	tk["room_time"] = {"ready": true, "error_bound_ms": 4.0}
	tk["peers"] = [{"id": "fold-1", "name": "Fold", "linked": linked, "direct": true, "hops": 1, "band": "here", "via": "", "wedge": null, "skills": []}]
	tk["X"] = 12
	tk["cast_noise"] = true
	tk["together_chat"] = {}
	tk["skill_seen"] = []
	return tk


func _clean() -> void:
	for p in [RECEIPTS, _skills_path]:
		for f in [p, p + ".bak", p + ".tmp", p + ".feeds.json", p + ".feeds.json.bak", p + ".feeds.json.tmp", p + ".feeds.jsonl", p + ".staged", p + ".offered"]:
			if f != "" and FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
