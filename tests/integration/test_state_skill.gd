extends SceneTree
## OWN TEST (gd4): STATE SKILLS AND HEXY QUIET (owner: "cover the phone -> Hexy goes
## quiet"), over the real skill engine (ffbrain-mb/1 on the toy pack), the readers'
## sources (fakes in this test only: a light sensor and a proximity sensor) and a
## controlled clock (rows at 16 Hz, ring ticks at 1 Hz).
##   level     practice.gd's level gate: a held change is a STATE (enter edge after
##             1.5 s steady, its 32-row window from the pre-roll, the plateau and the
##             baseline left), its EXIT when the readings come back; a hand passing
##             over the sensor is a GESTURE; 8 s of drifting change is capped; a slow
##             drift opens nothing; kind_of picks the kind most examples were cut as
##   learn     the light cell catches "covered" (light + its partner proximity) from 3
##             covers of 2 s: 3 examples, kind state; saved with kind and plateau
##   watch     covered: "state_enter Covered", once, the skill seen; uncovered:
##             "state_exit Covered"; a plateau unlike the learnt one is not it
##   quiet     bound to quiet: the ask "Covered? → go quiet", yes -> "quiet on via=yes"
##             (the Master bus muted, the line "Hexy is quiet" [loud], the title mark),
##             uncover -> "quiet off via=exit"; after 5 yes a cover goes quiet directly,
##             the uncover ends it; [loud] ends it; a second trigger ends it; a yes
##             after the state ended is refused; while quiet the asks are held back
##             (not counted) and Hexy's thoughts and asks stay off the chat
##   coin      (gd4 coin check) a rhythm whose roster at its start held one phone says why

const Ring = preload("res://scripts/integration/ring.gd")
const PracticeScript = preload("res://scripts/logic/brain/practice.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const SkillStoreScript = preload("res://scripts/logic/journal/skill_store.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
const Trigger = preload("res://scripts/integration/model/trigger.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const TOY_PACK: String = "res://tests/golden/ffbrain-toy-pack"
const RECEIPTS: String = "user://test_ss_receipts.json"

var failed: bool = false
var _iso: Array = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _t: int = 0
var _skills_path: String = ""
## The fake sensors: lux and whether the proximity sensor reads near.
var _lux: float = 300.0
var _near: bool = false


func _initialize() -> void:
	_iso = Isolate.paths("ss")
	_skills_path = ActionsScript.skills_path
	_clean()
	_rng.seed = 7
	_test_level()
	_test_cq4()
	FlyConnectomeScript.override_pack_dir = TOY_PACK
	var ring = _ring()
	_test_readers(ring)
	_learn(ring)
	_test_watch(ring)
	_test_moving(ring)
	_test_quiet(ring)
	_test_fix(ring)
	_test_cq2(ring)
	_test_cq3(ring)
	_test_coin(ring)
	ring.close()
	FlyConnectomeScript.override_pack_dir = ""
	_test_quiet_screen()
	_clean()
	Isolate.clean(_iso)
	quit(1 if failed else 0)


# -- the level gate (pure) -------------------------------------------------------

func _lrow(t: int, light: float, near: float) -> Dictionary:
	return {"t_ms": t, "motion": null, "sound": null, "light": light, "near": near}


func _cut(g: Dictionary, rows: Array) -> Array:
	var out: Array = []
	for r in rows:
		var w: Dictionary = PracticeScript.cut_row(g, r, ["light", "near"])
		if not w.is_empty():
			out.append(w)
	return out


func _span(rows: Array, from_t: int, seconds: float, light: float, near: float) -> int:
	var t: int = from_t
	for i in range(int(seconds * 16.0)):
		t += 63
		rows.append(_lrow(t, light + _rng.randf_range(-0.004, 0.004), near))
	return t


func _test_level() -> void:
	var g: Dictionary = PracticeScript.new_gate()
	var rows: Array = []
	var t: int = _span(rows, 0, 3.0, 0.62, 0.0)
	check(_cut(g, rows).is_empty(), "level: an open phone, steady: nothing cut")
	rows = []
	t = _span(rows, t, 3.0, 0.15, 1.0)
	var got: Array = _cut(g, rows)
	check(got.size() == 1 and String(got[0].edge) == "enter" and String(got[0].kind) == "state", "level: covered and held: ONE state enter edge %s" % str(got.map(func(w): return [w.edge, w.kind])))
	if got.size() == 1:
		var w: Dictionary = got[0]
		check((w.rows as Array).size() == 32 and int(w.len_ms) >= PracticeScript.STATE_AFTER_MS and int(w.len_ms) <= 2600,
			"level: the enter comes 1.5 s in, its window the 32 rows from the pre-roll (len %d)" % int(w.len_ms))
		var first: Array = PracticeScript.values_of((w.rows as Array)[0], "near")
		var last: Array = PracticeScript.values_of((w.rows as Array)[31], "near")
		check(first == [0.0] and last == [1.0], "level: the window holds the change into the plateau (near %s -> %s)" % [str(first), str(last)])
		check(absf(float(w.plateau[0]) - 0.15) < 0.02 and float(w.plateau[1]) == 1.0 and absf(float(w.base[0]) - 0.62) < 0.02 and float(w.base[1]) == 0.0,
			"level: the plateau and the baseline it left (%s, %s)" % [str(w.plateau), str(w.base)])
	check(String(g.gate) == PracticeScript.GATE_HOLDING, "level: the state holds")
	rows = []
	t = _span(rows, t, 2.0, 0.62, 0.0)
	got = _cut(g, rows)
	check(got.size() == 1 and String(got[0].edge) == "exit", "level: uncovered: its exit edge %s" % str(got.map(func(w): return w.edge)))
	rows = []
	t = _span(rows, t, 1.5, 0.62, 0.0)
	t = _span(rows, t, 0.4, 0.55, 1.0)
	t = _span(rows, t, 2.0, 0.62, 0.0)
	got = _cut(g, rows)
	check(got.size() == 1 and String(got[0].kind) == "gesture" and String(got[0].edge) == "window" and not bool(got[0].capped),
		"level: a hand passing over the sensor: a gesture %s" % str(got.map(func(w): return [w.edge, w.kind])))
	rows = []
	for i in range(160):
		t += 63
		rows.append(_lrow(t, 0.62 + 0.3 * sin(float(i) * 0.4), 0.0))
	got = _cut(g, rows)
	check(not got.is_empty() and bool(got[0].capped), "level: 10 s of change that neither came back nor settled: capped")
	var g2: Dictionary = PracticeScript.new_gate()
	rows = []
	for i in range(320):
		t += 63
		rows.append(_lrow(t, 0.62 - 0.0004 * float(i), 0.0))
	check(_cut(g2, rows).is_empty(), "level: a slow drift (dusk, 20 s) moves the baseline, opens nothing")
	# a phone with no proximity sensor: the light alone, its dark steps (0..8 lx) a steady plateau
	var g3: Dictionary = PracticeScript.new_gate()
	var lrows: Array = []
	for i in range(48):
		t += 63
		lrows.append({"t_ms": t, "light": 0.373 + _rng.randf_range(-0.003, 0.003)})
	for i in range(48):
		t += 63
		lrows.append({"t_ms": t, "light": _rng.randf_range(0.0, 0.064)})
	var lo: Array = []
	for r in lrows:
		var w3: Dictionary = PracticeScript.cut_row(g3, r, ["light"])
		if not w3.is_empty():
			lo.append(w3)
	check(lo.size() == 1 and String(lo[0].edge) == "enter", "level: the light alone, covered with the sensor stepping 0..8 lx: a state %s" % str(lo.map(func(w): return w.edge)))
	check(PracticeScript.kind_of([{"kind": "state"}, {"kind": "state"}, {"kind": "gesture"}]) == "state" and PracticeScript.kind_of([{"kind": "gesture"}, {"kind": "state"}, {}]) == "gesture",
		"kind: the kind most examples were cut as")
	check(PracticeScript.plateau_fits([0.15, 1.0], {"plateau": [0.16, 1.0], "base": [0.6, 0.0]}) and not PracticeScript.plateau_fits([0.6, 0.0], {"plateau": [0.16, 1.0], "base": [0.6, 0.0]}),
		"plateau: covered fits the learnt cover, an open phone does not")
	var learnt: Dictionary = {"plateau": [0.16, 1.0], "base": [0.5, 0.0], "spread": [0.03, 0.0]}
	check(not PracticeScript.plateau_fits([0.50, 1.0], learnt), "cq2: near alone in a bright room (x [0.50, 1.00]) is not the learnt cover")
	check(not PracticeScript.plateau_fits([0.14, 0.0], learnt), "dark alone (near 0) is not the learnt cover either: a single channel is never the state")
	check(PracticeScript.plateau_fits([0.136, 1.0], learnt) and PracticeScript.plateau_fits([0.26, 1.0], learnt) and not PracticeScript.plateau_fits([0.30, 1.0], learnt),
		"every channel inside its band: a 25 lx cover fits, the band stops before half way back (%s)" % str(PracticeScript.band_of(learnt)))
	check(PracticeScript.band_of({"plateau": [0.16, 1.0], "base": [0.5, 0.0], "spread": [0.1, 0.0]})[0] <= 0.17 + 1e-6, "a wide spread widens the band, never past half way to the baseline")
	check(PracticeScript.channels_of(["light", "near"]) == 2 and PracticeScript.channels_of(["tilt"]) == 3 and PracticeScript.channels_of(["pose"]) == 2 and PracticeScript.is_level(["light", "near"]) and not PracticeScript.is_level(["body"]),
		"senses: widths and which are cut on their level")
	var p = PracticeScript.new()
	check(not bool(p.learn_record_start("", ["body", "light"], ["body", "light"], 0).ok), "a skill is movement or the held senses, not both")


# -- the ring ------------------------------------------------------------------------

var _moving: bool = false


func _motion() -> Dictionary:
	var a: Vector3 = Vector3(_rng.randfn(0.0, 0.05), -9.8 + _rng.randfn(0.0, 0.05), _rng.randfn(0.0, 0.05))
	if _moving:
		a += Vector3(8.0 * sin(float(_t) / 1000.0 * TAU), 0.0, 0.0)  # (gd6) the phone waved
	return {"accel": a, "gyro": Vector3.ZERO}


func _ring() -> Object:
	var ring = Ring.new(RECEIPTS, Clock.fake(60_000_000))
	ring.config.autosave = false
	ring.actions.live.motion_provider = _motion
	ring.actions.live.has_motion_sensors = true
	_t = 60_000_000
	ring.tick(_t)
	var rd = ring.actions.readers
	# a covered light sensor steps between 0 and 8 lx; an open one wobbles a lux
	rd.sources["light"] = func() -> Variant: return maxf(0.0, _lux + (_rng.randf_range(-3.0, 5.0) if _near else _rng.randf_range(-1.0, 1.0)))
	rd.sources["near"] = func() -> Variant: return {"cm": 0.0 if _near else 5.0, "max_cm": 5.0, "near": _near}
	rd.present["light"] = func() -> String: return ""
	rd.present["near"] = func() -> String: return ""
	return ring


func _mode_to(mode: String) -> void:
	# covered: dark and near; finger: a finger by the sensor in a bright room (cq2: near
	# alone, 1000 lx); dim_cover: a cover where some light leaks (cq2's real cover, 25 lx)
	_lux = {"covered": 3.0, "finger": 1000.0, "dim_cover": 25.0}.get(mode, 300.0)
	_near = mode in ["covered", "finger", "dim_cover"]


## `seconds` of rows at 16 Hz, a ring tick each second (and the screen's update when given).
func _run(ring: Object, seconds: float, mode: String, m: Object = null) -> void:
	_mode_to(mode)
	var end: int = _t + int(seconds * 1000.0)
	var next_tick: int = _t + 1000
	while _t < end:
		_t += 63
		Clock.the().advance_ms(63)
		ring.actions.live.poll(_t)
		if _t >= next_tick:
			ring.tick(_t)
			if m != null:
				m.update(ring.tick(_t), _t)
			next_tick += 1000
	ring.tick(_t)
	if m != null:
		m.update(ring.tick(_t), _t)


func _proof(prefix: String) -> Array:
	return ProofScript.tail.filter(func(l): return String(l).begins_with("hexy proof: " + prefix))


func _rec(name: String) -> Dictionary:
	var store = SkillStoreScript.new(_skills_path)
	store.load_records()
	return store.by_name(name)


func _test_readers(ring: Object) -> void:
	_run(ring, 1.0, "open")
	var row: Dictionary = (ring.actions.live.rows_between(_t - 200, _t) as Array)[-1]
	check(absf(float(row.light) - 0.373) < 0.01 and row.near == 0.0, "the live rows carry the readers' light and near (%s)" % str([row.light, row.near]))
	check(PracticeScript.row_senses(row).has("light") and PracticeScript.row_senses(row).has("near") and PracticeScript.row_senses(row).has("body"), "the row's senses: body, light, near (%s)" % str(PracticeScript.row_senses(row)))
	var rv: Dictionary = ring.tick(_t).readers
	check(rv.size() == 11 and bool(rv.light.ok) and String(rv.light.text).ends_with(" lx") and String(rv.near.text) == "far · 5 cm", "the tick's readers: every sense, light in lx, near far (%s)" % str(rv.near))
	check(not bool(rv.baro.ok) and String(rv.baro.why) != "", "a reader the phone lacks: not ok, its why (%s)" % String(rv.baro.why))


## Learn "Covered" from three covers on the light cell (the light and its partner).
func _learn(ring: Object) -> void:
	ProofScript.tail.clear()
	var r: Dictionary = ring.act("learn_record_start", {"senses": ["light", "near"], "auto": true, "input": "light"})
	check(r.ok, "Learn catches on the light cell (%s)" % r.reason)
	check(ring.actions.practice._draft.senses == ["light", "near"], "the light cell records light and its partner near")
	_run(ring, 1.0, "open")  # the card opens on an open phone: the baseline
	for k in range(3):
		_run(ring, 2.5, "covered")
		_run(ring, 2.5, "open")
	var ex: Array = _proof("learn_example light")
	check(ex.size() == 3, "3 covers: 3 examples %s" % str(ex))
	var st: Dictionary = ring.tick(_t).learn
	check(String(st.get("state", "")) == "finished" and String(st.get("kind", "")) == "state", "the kind picked from the signal: state (%s)" % str([st.get("state"), st.get("kind")]))
	var m = ScreenModel.new()
	m.ring = ring
	m.update(ring.tick(_t), _t)
	m.set_meta("sense_card", {"face": 4, "input": "light", "section": "new", "pick": 0})
	m.state = 4
	# (gd5) the card's WHEN names the change by the kind caught: a held light is a cover
	check(Sense.when_name(m, "light") == "cover", "the card's WHEN follows the kind: cover (%s)" % Sense.when_name(m, "light"))
	r = ring.act("learn_record_save", {"name": "Covered"})
	check(r.ok, "Covered saved (%s)" % r.reason)
	var rec: Dictionary = _rec("Covered")
	check(String(rec.get("kind", "")) == "state" and rec.senses == ["light", "near"] and int(rec.channels) == 2 and String(rec.input) == "light", "the record: kind state, light + near, 2 channels, on the light cell")
	var sp: Variant = rec.get("state")
	check(sp is Dictionary and float(sp.plateau[0]) < 0.08 and absf(float(sp.base[0]) - 0.373) < 0.02 and float(sp.plateau[1]) == 1.0 and float(sp.base[1]) == 0.0, "the record keeps where it was learnt (%s)" % str(sp))
	_run(ring, 2.0, "open")


func _test_watch(ring: Object) -> void:
	_run(ring, 3.0, "open")  # the watcher reads the live room first (cq4: no state without it)
	ProofScript.tail.clear()
	_run(ring, 3.0, "covered")
	check(_proof("state_enter ").size() == 1 and String(_proof("state_enter ")[0]).begins_with("hexy proof: state_enter Covered held_ms="), "covered: 'state_enter Covered', once, after its 2 s hold %s" % str(_proof("state_")))
	check(_proof("skill_seen light Covered").size() == 1, "the skill is seen at its enter edge %s" % str(_proof("skill_seen")))
	check(_proof("watch light,near lux=").size() >= 1 and _proof("watch light,near lux=").size() <= 2, "(st1 debug) the watcher's line every 2 s: lux, readings, gate %s" % str(_proof("watch light")))
	check(_proof("watch_window light,near state enter fit=1 s=").size() == 1 and String(_proof("watch_window light,near state enter")[0]).contains("live=[0.37,0.00]"), "(st1 debug) each closed level window said with its fit and score %s" % str(_proof("watch_window")))
	var row: Dictionary = (ring.tick(_t).skills as Array).filter(func(s): return s.name == "Covered")[0]
	check(bool(row.held) and String(row.kind) == "state", "its row: a state, held now")
	_run(ring, 3.0, "covered")
	check(_proof("state_enter ").size() == 1, "held 6 s: still one enter (fires once when the state starts)")
	_run(ring, 2.0, "open")
	check(_proof("state_exit ") == ["hexy proof: state_exit Covered"], "uncovered: 'state_exit Covered' %s" % str(_proof("state_exit")))
	check(not bool((ring.tick(_t).skills as Array).filter(func(s): return s.name == "Covered")[0].held), "its row: no longer held")
	_run(ring, 4.0, "open")


## (gd6 fix, A22 21:16:27: a wave also asked "cover 2? -> go quiet") the light changed by a
## wave is no state: held back while the phone moves, gone by its exit when it stops;
## a cover that stays after the movement enters MOTION_QUIET_MS + its 2 s hold later.
func _test_moving(ring: Object) -> void:
	ProofScript.tail.clear()
	_moving = true
	_run(ring, 2.5, "covered")
	_moving = false
	_run(ring, 0.4, "covered")
	_run(ring, 3.0, "open")
	check(_proof("state_enter ").is_empty() and _proof("skill_seen light").is_empty(), "a wave that darkens the sensor: no state entered, nothing asked %s" % str(_proof("state_")))
	check(_proof("state_wait Covered why=movement").size() == 1, "the state held back: 'state_wait Covered why=movement' %s" % str(_proof("state_wait")))
	_run(ring, 3.0, "open")
	ProofScript.tail.clear()
	_moving = true
	_run(ring, 1.0, "covered")
	_moving = false
	_run(ring, 2.5, "covered")
	check(_proof("state_enter ").is_empty(), "covered, the phone just stopped: not yet (1.5 s quiet + 2 s hold)")
	_run(ring, 2.0, "covered")
	check(_proof("state_enter ").size() == 1, "the cover that stays after the movement enters once %s" % str(_proof("state_")))
	_run(ring, 3.0, "open")
	_run(ring, 3.0, "open")


func _ask_chip(m: Object, label: String) -> String:
	for b: Dictionary in m.chat_view(_t).bubbles:
		if String(b.text) == "Covered? → go quiet" or (label == "loud" and String(b.text) == Trigger.QUIET_LINE):
			for c: Dictionary in b.chips:
				if String(c.label) == label:
					return String(c.id)
	return ""


func _master_muted() -> bool:
	return AudioServer.is_bus_mute(AudioServer.get_bus_index("Master"))


func _test_quiet(ring: Object) -> void:
	var a = ring.actions
	check(ring.act("skill_bind", {"name": "Covered", "then": "quiet"}).ok, "Covered -> quiet (the then-action list has quiet)")
	var m = ScreenModel.new()
	m.ring = ring
	m.update(ring.tick(_t), _t)
	for k in range(5):
		ProofScript.tail.clear()
		_run(ring, 3.0, "covered", m)
		var yes: String = _ask_chip(m, "yes")
		check(yes != "" and _proof("skill_ask Covered action=quiet").size() == 1, "cover %d: 'Covered? → go quiet' [yes] [no]" % (k + 1))
		m.chip_pressed(yes, _t)
		check(_proof("quiet on via=yes").size() == 1 and a.is_quiet() and _master_muted(), "cover %d: yes -> 'quiet on via=yes', the Master bus muted %s" % [k + 1, str(_proof("quiet"))])
		m.update(ring.tick(_t), _t)
		if k == 0:
			check(_ask_chip(m, "loud") != "", "the line 'Hexy is quiet' with [loud]")
			check(m.chat_view(_t).bubbles[-1].text == Trigger.QUIET_LINE, "the quiet line is the chat's newest")
		_run(ring, 2.5, "open", m)
		check(_proof("quiet off via=exit").size() == 1 and not a.is_quiet() and not _master_muted(), "cover %d: uncovered -> 'quiet off via=exit', sound back %s" % [k + 1, str(_proof("quiet"))])
		check(_ask_chip(m, "loud") == "", "cover %d: loud again, the [loud] chip is gone" % (k + 1))
		_run(ring, 3.0, "open", m)
	check(int(_rec("Covered").trigger.yes) == 5, "5 yes on disk")
	# the sixth: quiet directly, the uncover ends it
	ProofScript.tail.clear()
	_run(ring, 3.0, "covered", m)
	var direct: Array = _proof("skill_fire Covered action=quiet via=direct")
	check(direct.size() == 1 and _proof("quiet on via=direct").size() == 1 and _proof("skill_ask ").is_empty(), "after 5 yes a cover goes quiet directly %s" % str(_proof("")))
	_run(ring, 2.5, "open", m)
	check(_proof("quiet off via=exit").size() == 1 and not a.is_quiet(), "the uncover ends it")
	_run(ring, 3.0, "open", m)
	# [loud]
	ProofScript.tail.clear()
	_run(ring, 3.0, "covered", m)
	m.update(ring.tick(_t), _t)
	var loud: String = _ask_chip(m, "loud")
	check(a.is_quiet() and loud != "", "quiet again, [loud] on its line")
	m.chip_pressed(loud, _t)
	check(_proof("quiet off via=loud").size() == 1 and not a.is_quiet() and not _master_muted(), "[loud]: 'quiet off via=loud'")
	_run(ring, 2.5, "open", m)
	check(_proof("quiet off").size() == 1, "the exit after [loud] changes nothing")
	_run(ring, 3.0, "open", m)
	# a second trigger ends it
	ProofScript.tail.clear()
	a._quiet_to(true, "test", "")
	m.update(ring.tick(_t), _t)
	check(Trigger.run(m, "quiet", _t) and not a.is_quiet() and _proof("quiet off via=again").size() == 1, "a second trigger: 'quiet off via=again'")
	# a yes given after the state ended is refused
	check(not ring.act("quiet_set", {"on": true, "via": "yes", "by": String(_rec("Covered").id)}).ok and not a.is_quiet(), "a state's quiet after the state ended is refused")
	# while quiet, an ask is held back and not counted
	ProofScript.tail.clear()
	a._quiet_to(true, "test", "")
	m.update(ring.tick(_t), _t)
	var seen0: int = int(_rec("Covered").trigger.seen)
	Trigger._handle(m, {"n": 999, "ask": "ask-x", "name": "Covered", "then": "quiet", "direct": false}, _t)
	check(_proof("skill_ask_quiet Covered").size() == 1 and _proof("skill_ask ").is_empty(), "quiet: the ask is held back")
	a._quiet_to(false, "test", "")
	check(int(_rec("Covered").trigger.seen) <= seen0, "and not counted")


## (gd4 fix round) D1: a state enter inside the gestures' cooldown is not lost; D3: the
## watcher stopping ends the quiet its held state set, and a state still held when the
## watcher comes back enters again (via=resume).
func _test_fix(ring: Object) -> void:
	var a = ring.actions
	var m = ScreenModel.new()
	m.ring = ring
	m.update(ring.tick(_t), _t)
	_run(ring, 3.0, "open", m)
	ProofScript.tail.clear()
	a._watch_quiet_until = _t + 60_000  # a gesture was just seen
	_run(ring, 3.0, "covered", m)
	check(_proof("state_enter Covered").size() == 1 and _proof("quiet on via=direct").size() == 1 and a.is_quiet(), "D1: an enter inside the cooldown still enters and fires %s" % str(_proof("")))
	a._watch_quiet_until = -1
	# the watcher stops while the state is held: a draft opens
	ProofScript.tail.clear()
	check(ring.act("learn_record_start", {"senses": ["body"], "auto": true, "input": "motion"}).ok, "a draft opens (the watcher stops)")
	_run(ring, 1.0, "covered", m)
	check(_proof("state_exit Covered why=").size() == 1 and _proof("quiet off via=unwatch").size() == 1 and not a.is_quiet() and not _master_muted(),
		"D3: the watcher stopped: 'state_exit Covered why=..', 'quiet off via=unwatch' %s" % str(_proof("")))
	ring.act("learn_record_discard", {})
	ProofScript.tail.clear()
	_run(ring, 3.5, "covered", m)
	check(_proof("state_enter").is_empty() and not a.is_quiet(),
		"cq4: back, still covered: no transition seen from a live room, no state (no resume) %s" % str(_proof("watch_window")))
	_run(ring, 3.0, "open", m)
	_run(ring, 3.5, "covered", m)
	check(_proof("state_enter Covered").size() == 1 and _proof("quiet on via=direct").size() == 1 and a.is_quiet(), "cq4: uncovered then covered: the state enters and goes quiet")
	_run(ring, 2.5, "open", m)
	check(_proof("state_exit Covered").size() == 1 and _proof("quiet off via=exit").size() == 1 and not a.is_quiet(), "D3: the uncover ends it")
	# back on an open phone: nothing is entered
	ring.act("learn_record_start", {"senses": ["body"], "auto": true, "input": "motion"})
	_run(ring, 1.0, "open", m)
	ring.act("learn_record_discard", {})
	ProofScript.tail.clear()
	_run(ring, 3.0, "open", m)
	check(_proof("state_enter").is_empty(), "D3: back on an open phone: no state entered")
	_run(ring, 3.0, "covered", m)
	check(_proof("state_enter Covered").size() == 1, "D3: and a cover after it enters as before %s" % str(_proof("state_")))
	_run(ring, 2.5, "open", m)
	_run(ring, 3.0, "open", m)


## (cq2 fix) near alone in a bright room is never the cover; a real cover after it is.
func _test_cq2(ring: Object) -> void:
	var a = ring.actions
	var m = ScreenModel.new()
	m.ring = ring
	m.update(ring.tick(_t), _t)
	_run(ring, 3.0, "open", m)
	ProofScript.tail.clear()
	_run(ring, 6.0, "finger", m)
	check(_proof("state_enter").is_empty() and not a.is_quiet(), "cq2: a finger by the sensor in a bright room (near 1, 1000 lx): no state %s" % str(_proof("watch_window")))
	_run(ring, 4.0, "dim_cover", m)
	check(_proof("state_enter Covered").size() == 1 and a.is_quiet(), "cq2: then the real cover (25 lx, near): the state enters and goes quiet %s" % str(_proof("watch_window")))
	_run(ring, 3.0, "open", m)
	check(not a.is_quiet(), "and the uncover ends it")
	# resume: the watcher comes back while near alone reads in a bright room
	ring.act("learn_record_start", {"senses": ["body"], "auto": true, "input": "motion"})
	_run(ring, 1.0, "finger", m)
	ring.act("learn_record_discard", {})
	ProofScript.tail.clear()
	_run(ring, 4.0, "finger", m)
	check(_proof("state_enter").is_empty() and not a.is_quiet(), "cq2: back while near alone reads bright: no via=resume %s" % str(_proof("watch_window")))
	_run(ring, 3.0, "open", m)
	_run(ring, 3.0, "open", m)


## (cq3) A state fires by its band and a 2 s hold, whatever the fly scored (logged only);
## a gesture keeps the fly's 0.7.
func _test_cq3(ring: Object) -> void:
	var a = ring.actions
	var m = ScreenModel.new()
	m.ring = ring
	m.update(ring.tick(_t), _t)
	_run(ring, 3.0, "open", m)
	var rec: Dictionary = _rec("Covered")
	check(int(rec.trigger.yes) >= 5, "Covered is confirmed (%d yes)" % int(rec.trigger.yes))
	var key: String = "light,near"
	var w: Dictionary = {"edge": "enter", "kind": "state", "key": key, "window": PackedFloat32Array(), "channels": 2, "resumed": false}
	var best: Dictionary = {"id": String(rec.id), "name": "Covered", "s": 0.55, "verdict": "recognized", "fly": "recognized", "by": "band"}
	ProofScript.tail.clear()
	a._pending_states[key] = {"best": best, "w": w, "t_on": _t}
	a._state_holds(_t + 1000)
	check(_proof("state_enter").is_empty() and _proof("skill_seen").is_empty(), "cq3: a state in its band held 1 s: nothing fires yet")
	a._state_holds(_t + 2000)
	check(_proof("state_enter Covered held_ms=2000 fly=0.55").size() == 1, "cq3: held 2 s: 'state_enter Covered held_ms=2000 fly=0.55' %s" % str(_proof("state_")))
	var seen: Array = a.skill_seen()
	check(not seen.is_empty() and bool(seen[-1].direct), "cq3: fly 0.55, every channel in band, confirmed 5: direct (%s)" % str(seen[-1] if not seen.is_empty() else {}))
	m.update(ring.tick(_t), _t)
	check(_proof("skill_fire Covered action=quiet via=direct").size() == 1 and _proof("quiet on via=direct").size() == 1 and a.is_quiet(),
		"cq3: skill_fire via=direct and quiet on %s" % str(_proof("")))
	a._quiet_to(false, "test", "")
	a._held.clear()
	# a state that ends before its 2 s fires nothing
	ProofScript.tail.clear()
	a._pending_states[key] = {"best": best, "w": w, "t_on": _t}
	a._pending_states.erase(key)  # its exit edge came first (as _watch_step does)
	a._state_holds(_t + 3000)
	check(_proof("state_enter").is_empty(), "cq3: a state ended before 2 s: nothing")
	# a gesture at 0.55 after 5 yes is still asked, never fired directly
	a._recognised({"id": String(rec.id), "name": "Covered", "s": 0.55, "verdict": "recognized"}, {"edge": "window", "kind": "gesture", "window": PackedFloat32Array(), "channels": 2})
	check(not bool(a.skill_seen()[-1].direct), "cq3: a gesture scored 0.55 after 5 yes: asked, not fired directly (it keeps s >= 0.7)")
	# a real cover: the band decides, the fly is only logged
	ProofScript.tail.clear()
	_run(ring, 4.0, "covered", m)
	check(_proof("state_enter Covered held_ms=").size() == 1 and _proof("quiet on via=direct").size() == 1, "cq3: a real cover fires after its 2 s hold %s" % str(_proof("state_enter")))
	_run(ring, 3.0, "open", m)
	_run(ring, 3.0, "open", m)


## (cq4) THE STATE IS THE LEARNT CHANGE FROM THE LIVE ROOM (pure): the learnt cover is
## light 300 -> 3 lx and near 0 -> 1 (the fixtures' Covered), checked in other rooms.
func _ch(lux: float) -> float:
	return log(10.0 + lux) / log(10.0) / 4.0 - 0.25


func _feed(g: Dictionary, seconds: float, lux: float, near: float) -> Array:
	var out: Array = []
	for i in range(int(seconds * 16.0)):
		_gt2 += 63
		var w: Dictionary = PracticeScript.cut_row(g, {"t_ms": _gt2, "light": _ch(maxf(0.0, lux + _rng.randf_range(-1.0, 1.0))), "near": near}, ["light", "near"])
		if not w.is_empty():
			out.append(w)
	return out


var _gt2: int = 0


func _enters(ws: Array, learnt: Dictionary) -> int:
	var n: int = 0
	for w in ws:
		if String(w.get("edge", "")) == "enter" and PracticeScript.state_fits(w.plateau, w.live, bool(w.based), learnt, ["light", "near"]):
			n += 1
	return n


func _test_cq4() -> void:
	var learnt: Dictionary = {"plateau": [_ch(3.0), 1.0], "base": [_ch(300.0), 0.0], "spread": [0.02, 0.0]}
	# cq4: at rest next to the PC from the start: near 1, 271 lx: never a state
	var g: Dictionary = PracticeScript.new_gate()
	var ws: Array = _feed(g, 20.0, 271.0, 1.0)
	check(_enters(ws, learnt) == 0, "cq4: at rest with near 1 and 271 lx from the start: no state ever (%d windows)" % ws.size())
	# then near stays 1 and the light drops 271 -> 40: the learnt change on light, near already at its plateau
	ws = _feed(g, 3.0, 40.0, 1.0)
	check(_enters(ws, learnt) == 1, "cq4: near stays 1, light 271 -> 40 lx: enters %s" % str(ws.map(func(w): return [w.edge, w.get("live")])))
	# a cover in a bright 1000 lx room
	g = PracticeScript.new_gate()
	_feed(g, 3.0, 1000.0, 0.0)
	check(_enters(_feed(g, 3.0, 5.0, 1.0), learnt) == 1, "cq4: a cover in a bright 1000 lx room enters")
	# a cover in a dim 60 lx room, the light dropping to 10 lx
	g = PracticeScript.new_gate()
	_feed(g, 3.0, 60.0, 0.0)
	check(_enters(_feed(g, 3.0, 10.0, 1.0), learnt) == 1, "cq4: a cover in a dim 60 lx room dropping to 10 lx enters")
	# bright with near only (a finger): no
	g = PracticeScript.new_gate()
	_feed(g, 3.0, 1000.0, 0.0)
	check(_enters(_feed(g, 3.0, 1000.0, 1.0), learnt) == 0, "cq4: bright 1000 lx with near only: no state")
	# a reading present at the start (covered from the first row): no live room, no state
	g = PracticeScript.new_gate()
	ws = _feed(g, 6.0, 3.0, 1.0)
	check(_enters(ws, learnt) == 0, "cq4: covered from the first row: no transition, no state")
	# the pure rule
	check(not PracticeScript.state_fits([0.36, 1.0], [0.36, 1.0], true, learnt, ["light", "near"]), "cq4: x [0.36, 1] in a live room [0.36, 1]: no change, no state")
	check(not PracticeScript.state_fits([0.04, 1.0], [0.37, 0.0], false, learnt, ["light", "near"]), "cq4: unbased (no live room): never a state")


func _test_coin(ring: Object) -> void:
	var r: Dictionary = ring.actions.commit({"kind": "sensed", "act": "together rhythm", "line": 6, "addon": "people", "source": "mesh",
		"evidence": {"act": "a1", "roster": ["me"], "result": {"on_beat": true}}, "completion_id": "together:t1"}, _t)
	check(not bool(r.ok) and String(r.reason).begins_with("the rhythm began with 1 phone"), "coin: a rhythm that began with one phone says so (%s)" % String(r.reason))


## (tests only: a fake ring) The screen while quiet: thoughts and asks stay off the chat.
class FakeRing:
	extends RefCounted
	var calls: Array = []
	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args.duplicate(true)])
		return {"ok": true, "reason": ""}


func _test_quiet_screen() -> void:
	var m = ScreenModel.new()
	m.ring = FakeRing.new()
	m.update({"quiet": {"on": true}, "chat": {"said": [{"n": 1, "kind": "thought", "text": "The light is low."}]}, "ask": {"text": "Feed me?"}}, 1000)
	check(not m._said.any(func(d): return String((d as Dictionary).get("text", "")) == "The light is low."), "quiet: Hexy's thought is not said")
	check(not m._said.any(func(d): return String((d as Dictionary).get("text", "")) == "Feed me?"), "quiet: Hexy's own ask is not said")
	check(m._said.any(func(d): return String((d as Dictionary).get("text", "")) == Trigger.QUIET_LINE), "quiet: the one line 'Hexy is quiet'")
	m.update({"quiet": {"on": false}, "chat": {"said": []}, "ask": {"text": "Feed me?"}}, 2000)
	check(m._said.any(func(d): return String((d as Dictionary).get("text", "")).contains("Feed me")), "loud again: the ask is said")


func _clean() -> void:
	for p in [RECEIPTS, _skills_path]:
		for f in [p, p + ".bak", p + ".tmp", p + ".feeds.json", p + ".feeds.json.bak", p + ".feeds.json.tmp", p + ".feeds.jsonl", p + ".staged", p + ".offered"]:
			if f != "" and FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
