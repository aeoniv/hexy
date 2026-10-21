extends SceneTree
## OWN TEST (gd2): LEARN BY AUTO CAPTURE, over the real skill engine (ffbrain-mb/1
## on the toy pack) and the live senses' provider seam, on a controlled clock (rows
## at 16 Hz, ring ticks at 1 Hz). Synthetic motion fixtures (TESTS ONLY): a still
## phone, and a one-second wave of the hand.
##   gate      the activity of a row (the original's motion level); a wave crosses
##             the onset, a still phone rests; an example opens at the onset with
##             its pre-roll and closes after the rest hold; its span is clamped and
##             put on the 32-row grid (native when it fits, resampled when longer)
##   capture   a draft started {auto, input} catches three waves by itself (pause
##             refused: Hexy cuts), one proof line each, the third closes it
##             (finished, through learn_record_finish); a still phone catches nothing
##   save      the three examples are ONE step (one column), the record keeps its
##             examples and its input; the skill row carries them; it can be
##             practised; "learn_saved motion <name> examples=3" is printed
##   card      the sense card's SKILLS lists the real saved skill of its cell (mine,
##             seen 3x), and the motion cell's summary has one known slot

const Ring = preload("res://scripts/integration/ring.gd")
const PracticeScript = preload("res://scripts/logic/brain/practice.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const SkillStoreScript = preload("res://scripts/logic/journal/skill_store.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
const TOY_PACK: String = "res://tests/golden/ffbrain-toy-pack"
const RECEIPTS: String = "user://test_la_receipts.json"
const SKILLS: String = "user://test_la_skills.json"
const PRACTICE: String = "user://test_la_practice.json"

const Isolate = preload("res://tests/integration/support/isolate.gd")

var failed: bool = false
var _iso: Array = []
var _mode: String = "still"
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _t: int = 0
var _wave_from: int = 0


func _initialize() -> void:
	_iso = Isolate.paths("la")
	_clean()
	ActionsScript.skills_path = SKILLS
	ActionsScript.practice_path = PRACTICE
	_rng.seed = 7
	_test_gate()
	FlyConnectomeScript.override_pack_dir = TOY_PACK
	var ring = _ring()
	_test_capture(ring)
	_test_card(ring)
	ring.close()
	FlyConnectomeScript.override_pack_dir = ""
	_clean()
	Isolate.clean(_iso)
	quit(1 if failed else 0)


func _row(t: int, accel: Vector3, gyro: Vector3) -> Dictionary:
	return {"t_ms": t, "motion": [accel.x, accel.y, accel.z, gyro.x, gyro.y, gyro.z], "sound": null}


## The synthetic motion now: still (noise round gravity) or a one-second wave.
func _motion() -> Dictionary:
	var j: float = 0.08
	var accel: Vector3 = Vector3(_rng.randfn(0.0, j), -9.6 + _rng.randfn(0.0, j), _rng.randfn(0.0, j))
	var gyro: Vector3 = Vector3(_rng.randfn(0.0, j * 0.4), _rng.randfn(0.0, j * 0.4), _rng.randfn(0.0, j * 0.4))
	if _mode == "wave":
		var p: float = clampf(float(_t - _wave_from) / 1000.0, 0.0, 1.0)
		accel += Vector3(6.0 * sin(PI * p), 0.0, 0.0)
		gyro.z += 3.0 * sin(TAU * p)
	return {"accel": accel, "gyro": gyro}


func _test_gate() -> void:
	var still: Dictionary = PracticeScript.activity_of(_row(0, Vector3(0.0, -9.80665, 0.0), Vector3.ZERO), ["body"], 0.0, NAN)
	check(float(still.level) < PracticeScript.REST_LEVEL, "a still phone rests (%.3f)" % float(still.level))
	var wave: Dictionary = PracticeScript.activity_of(_row(0, Vector3(4.0, -9.8, 0.0), Vector3(0.0, 0.0, 2.0)), ["body"], 0.0, NAN)
	check(float(wave.level) >= PracticeScript.ONSET_LEVEL, "a wave crosses the onset (%.3f)" % float(wave.level))
	var held: Dictionary = PracticeScript.activity_of(_row(0, Vector3(0.0, -9.80665, 0.0), Vector3.ZERO), ["body"], 1.0, NAN)
	check(absf(float(held.level) - PracticeScript.decay_per_row()) < 1e-5, "the level is peak-held, decaying per row (%.3f)" % float(held.level))
	var snd: Dictionary = PracticeScript.activity_of({"t_ms": 0, "motion": null, "sound": 0.3}, ["sound"], 0.0, 0.3)
	check(float(snd.level) < PracticeScript.ONSET_LEVEL, "sound at the room's floor rests")
	snd = PracticeScript.activity_of({"t_ms": 0, "motion": null, "sound": 0.6}, ["sound"], 0.0, 0.3)
	check(float(snd.level) >= PracticeScript.ONSET_LEVEL, "a sound over the floor crosses the onset (%.3f)" % float(snd.level))
	# the grid: a short span keeps its native rate (the last 32 rows), a long one is resampled
	var hist: Array = []
	for i in range(80):
		hist.append(_row(i * 63, Vector3(float(i), -9.8, 0.0), Vector3.ZERO))
	var short: Array = PracticeScript.to_grid(hist, hist.slice(60))
	check(short.size() == 32 and short[0] == hist[48] and short[31] == hist[79], "a span the grid holds: the last 32 rows, native rate")
	var long: Array = PracticeScript.to_grid(hist, hist.slice(10))
	check(long.size() == 32 and is_equal_approx(float(long[0].motion[0]), 10.0) and is_equal_approx(float(long[31].motion[0]), 79.0),
		"a longer span: resampled onto 32 rows, its ends kept")
	check(PracticeScript.resample_levels([0.0, 1.0, 1.0, 0.0], 2) == [0.5, 0.5], "an example's trace is averaged into points")
	# The gate on a bare draft (no engine needed to cut).
	var p = PracticeScript.new()
	p._draft = {"state": "recording", "auto": true, "senses": ["body"], "input": "motion", "gate": PracticeScript.GATE_WAITING,
		"level": 0.0, "floor": NAN, "ring": [], "examples": [], "t0": -1, "rest_ms": 0, "last_t": -1, "since_ms": 0,
		"rows": [], "steps": [], "seg_from": 0, "elapsed_ms": 0, "seg_ms": 0, "need": null}
	var t: int = 0
	for k in range(2):
		for i in range(32):
			t += 63
			p.learn_row(_row(t, Vector3(0.0, -9.80665, 0.0), Vector3.ZERO))
		check(String(p._draft.gate) == PracticeScript.GATE_WAITING and p.take_caught().is_empty(), "still: nothing is caught (%d)" % k)
		var from: int = t
		for i in range(16):
			t += 63
			p.learn_row(_row(t, Vector3(4.0 * sin(PI * float(t - from) / 1000.0), -9.8, 0.0), Vector3(0.0, 0.0, 3.0 * sin(TAU * float(t - from) / 1000.0))))
		check(String(p._draft.gate) == PracticeScript.GATE_MOVING, "the wave opened an example (%d)" % k)
		for i in range(32):
			t += 63
			p.learn_row(_row(t, Vector3(0.0, -9.80665, 0.0), Vector3.ZERO))
		var caught: Array = p.take_caught()
		check(caught.size() == 1 and int(caught[0].n) == k + 1 and int(caught[0].len_ms) >= PracticeScript.MIN_SPAN_MS and int(caught[0].len_ms) <= 2500,
			"still again: the example closed after the rest hold %s" % str(caught))
	var ex: Array = p.learn_examples()
	check(ex.size() == 2 and (ex[0].trace as Array).size() == PracticeScript.TRACE_POINTS and (p._draft.examples[0].rows as Array).size() == 32,
		"each example: on the 32-row grid, its trace drawn in %d points" % PracticeScript.TRACE_POINTS)
	check(not p.learn_record_pause(t).ok and not p.learn_record_finish(t).ok, "auto: pause refused (Hexy cuts), finish refused under 3 examples")


func _ring() -> Object:
	var ring = Ring.new(RECEIPTS, Clock.fake(50_000_000))
	ring.config.autosave = false
	ring.actions.live.motion_provider = _motion
	ring.actions.live.has_motion_sensors = true
	_t = 50_000_000
	ring.tick(_t)
	return ring


## Run `seconds` of rows at 16 Hz with a ring tick every second.
func _run(ring: Object, seconds: float, mode: String) -> void:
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
			next_tick += 1000
	ring.tick(_t)


func _test_capture(ring: Object) -> void:
	_run(ring, 1.0, "still")
	var r: Dictionary = ring.act("learn_record_start", {"senses": ["body"], "auto": true, "input": "motion"})
	check(r.ok and r.reason == "catching motion: do it 3 times", "start {auto, input}: catching (%s)" % r.reason)
	var st: Dictionary = ring.tick(_t).learn
	check(st.auto == true and st.input == "motion" and st.gate == "waiting" and (st.examples as Array).is_empty() and st.needed == 3,
		"the tick shows the catching (%s)" % str(st))
	_run(ring, 3.0, "still")
	check((ring.tick(_t).learn.examples as Array).is_empty(), "a still phone: nothing caught")
	check(not ring.act("learn_record_pause").ok, "pause refused: Hexy cuts the examples")
	var before: int = ProofScript.tail.size()
	for k in range(3):
		_run(ring, 1.0, "wave")
		_run(ring, 2.5, "still")
	var lines: Array = ProofScript.tail.slice(before).filter(func(l): return String(l).begins_with("hexy proof: learn_example "))
	var re: RegEx = RegEx.create_from_string("^hexy proof: learn_example motion n=(\\d) len_ms=(\\d+)$")
	var ok_lines: bool = lines.size() == 3
	for i in range(lines.size()):
		var mt: RegExMatch = re.search(String(lines[i]))
		ok_lines = ok_lines and mt != null and int(mt.get_string(1)) == i + 1 and int(mt.get_string(2)) >= 1000 and int(mt.get_string(2)) <= 3000
	check(ok_lines, "three waves: three proof lines 'learn_example motion n=k len_ms=...' %s" % str(lines))
	st = ring.tick(_t).learn
	check(st.state == "finished" and (st.examples as Array).size() == 3 and st.gate == "full", "the third example closes the catching: finished (%s)" % str(st.state))
	before = ProofScript.tail.size()
	r = ring.act("learn_record_save", {"name": "Motion 1"})
	check(r.ok and r.reason == "saved Motion 1: 3 examples (body)", "save: %s" % r.reason)
	var saved: Array = ProofScript.tail.slice(before).filter(func(l): return String(l) == "hexy proof: learn_saved motion Motion 1 examples=3")
	check(saved.size() == 1, "'hexy proof: learn_saved motion Motion 1 examples=3' is printed")
	var out: Dictionary = ring.tick(_t)
	var row: Dictionary = out.skills[0] if not (out.skills as Array).is_empty() else {}
	check(out.learn == null and row.get("name") == "Motion 1" and row.get("examples") == 3 and row.get("input") == "motion" and row.get("steps") == 1 and row.get("from_id") == "",
		"the skill row: one step, three examples, its input, mine (%s)" % str(row))
	var store = SkillStoreScript.new(SKILLS)
	check(store.load_records() and store.records.size() == 1 and (store.records[0].columns as Array).size() == 1 and int(store.records[0].examples) == 3,
		"on disk: one record, ONE column for its three examples")
	_run(ring, 2.0, "still")
	r = ring.act("teach_practice_start", {"skill": "Motion 1"})
	check(r.ok and r.reason == "step 1 of 1: Motion 1", "the caught skill can be practised (%s)" % r.reason)
	ring.act("teach_practice_skip")
	var dot: Array = (ring.tick(_t).teach_dots as Array).filter(func(d): return d.name == "Motion 1")
	check(dot.size() == 1 and dot[0].has("done") and int(dot[0].done) == 0, "its practice log dot carries the practices completed (0)")
	# discard: a draft still catching goes, nothing kept
	check(ring.act("learn_record_start", {"senses": ["body"], "auto": true, "input": "motion"}).ok and ring.act("learn_record_discard").ok and ring.tick(_t).learn == null,
		"a draft still catching is discarded, nothing kept")
	var sn: Dictionary = ring.tick(_t).sense_now
	check(sn.accel_ms2 is float and sn.gyro_rad_s is float and sn.sound == null, "sense_now: the motion in its units (%s)" % str(sn))


## The ring's tick as a phone's: this desktop has no motion reader (permission "no
## reader"), the test's provider stands in for it, so the tick says the phone's grant.
func _phone_tick(ring: Object) -> Dictionary:
	var tk: Dictionary = ring.tick(_t).duplicate()
	var perms: Dictionary = (tk.get("permissions", {}) as Dictionary).duplicate()
	perms["body"] = "built in"
	tk["permissions"] = perms
	var grants: Dictionary = (tk.get("grants", {}) as Dictionary).duplicate()
	grants["body"] = true
	tk["grants"] = grants
	return tk


func _test_card(ring: Object) -> void:
	var m = ScreenModel.new()
	m.ring = ring
	m.update(_phone_tick(ring), _t)
	m.turn_until_ms = 0
	m.go(4, _t)
	m.turn_until_ms = 0
	m.update(_phone_tick(ring), _t)
	var cell: Dictionary = Sense.cell(m, "motion")
	check(int(cell.skills) == 1 and cell.slots[0].kind == "known" and cell.slots[1].kind == "free" and bool(cell.reader), "the motion cell: one known slot, the rest free (%s)" % str(cell.slots))
	check(int(Sense.cell(m, "mic").skills) == 0, "the mic cell holds no motion skill")
	m.face_tap({"do": "sense", "sense": "motion"}, _t)
	var v: Dictionary = m.sense_card_view()
	var rows: Array = v.get("skills", [])
	check(rows.size() == 1 and rows[0].name == "Motion 1" and rows[0].from == "" and int(rows[0].examples) == 3 and int(rows[0].well) == 0,
		"SKILLS: the real saved skill, mine, seen 3, how well 0 (%s)" % str(rows))
	check(v.status == "live" and String(v.value).ends_with("m/s²") and v.focus == "new", "the header: live, the value in m/s², Learn opens on NEW SKILL (%s, %s)" % [v.status, v.value])
	# (gd5) nothing starts by itself: Do it now starts the draft (explicit) and arms a try
	check(ring.tick(_t).learn == null, "the card opens catching nothing (explicit control)")
	m.face_tap({"do": "rule_try"}, _t + 5)
	var lt: Variant = ring.tick(_t).learn
	check(lt is Dictionary and lt.auto == true and lt.explicit == true and lt.armed == true, "Do it now: the draft starts and one try is armed (%s)" % str(lt))
	m.face_tap({"do": "sense_close"}, _t + 10)
	check(ring.tick(_t).learn == null and m.sense_card_view().is_empty(), "closing the card drops the catching")
	# Teach: the same card, opened on TEACH; do = Teach's practice of that skill
	m.turn_until_ms = 0
	m.go(3, _t)
	m.turn_until_ms = 0
	m.update(_phone_tick(ring), _t)
	m.face_tap({"do": "sense", "sense": "motion"}, _t + 20)
	v = m.sense_card_view()
	check(v.focus == "teach" and ring.tick(_t).learn == null, "Teach opens the card on TEACH, catching nothing")
	m.face_tap({"do": "rule_practise", "name": "Motion 1"}, _t + 30)
	var p: Variant = ring.tick(_t).teach
	check(p is Dictionary and p.skill == "Motion 1" and m.sense_card_view().is_empty(), "practise: Teach practises that skill, the card closes")
	ring.act("teach_practice_skip")


func _clean() -> void:
	for p in [RECEIPTS, SKILLS, PRACTICE]:
		for f in [p, p + ".bak", p + ".tmp", p + ".feeds.json", p + ".feeds.json.bak", p + ".feeds.json.tmp", p + ".feeds.jsonl"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
