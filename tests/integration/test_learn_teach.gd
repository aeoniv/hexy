extends SceneTree
## OWN TEST (s7 actions, slice 4): Learn and Teach over the real skill engine
## (ffbrain-mb/1 on the toy pack, tests/golden/ffbrain-toy-pack) and the live
## senses' provider seam, on a controlled clock (rows at 16 Hz, ticks at 1 Hz).
## interface states[n=4]/[n=3], sequences 04 Learn / 03 Teach, design review C12.
##   LEARN  refused: no sense reading, an unknown need, no brain pack, save
##          with nothing recorded, save before finish, no name, a step under
##          3 s (the draft stays), a duplicate name, a write that fails (stays
##          unsaved, retry persists one skill); discard keeps nothing; a pause
##          cuts a step; save -> one record on disk, without need/line tags
##   TEACH  refused: unknown skill, a sense not live; done before the match
##          holds (now, after 1.5 s, on a still window); a gap in the rows
##          resets the hold; >= 0.7 held 2 s passes a step; the last step
##          commits ONE completion (receipt, need fed, practice log); skip
##          gives no credit and no completion; a fresh ring restores the skill

const Ring = preload("res://scripts/integration/ring.gd")
const PracticeScript = preload("res://scripts/logic/brain/practice.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const SkillStoreScript = preload("res://scripts/logic/journal/skill_store.gd")
const TOY_PACK: String = "res://tests/golden/ffbrain-toy-pack"
const RECEIPTS: String = "user://test_tl_receipts.json"
const SKILLS: String = "user://test_tl_skills.json"
const PRACTICE: String = "user://test_tl_practice.json"
const BLOCKER: String = "user://test_tl_blocker"

const Isolate = preload("res://tests/integration/support/isolate.gd")

var failed: bool = false
var _iso: Array = []
var _mode: String = "none"
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _t: int = 0


func _initialize() -> void:
	_iso = Isolate.paths("tl")
	_clean()
	ActionsScript.skills_path = SKILLS
	ActionsScript.practice_path = PRACTICE
	check(PracticeScript.completion_aliases("learn:wave:42").has("teach:wave:42"),
		"old learn completion id is read as the same practice")
	check(PracticeScript.completion_aliases("teach:wave:42").has("learn:wave:42"),
		"new teach completion id reads the saved learn id")
	_rng.seed = 11
	_no_pack()
	FlyConnectomeScript.override_pack_dir = TOY_PACK
	var ring = _ring()
	_learn(ring)
	_teach(ring)
	ring.close()
	_restore()
	FlyConnectomeScript.override_pack_dir = ""
	_clean()
	Isolate.clean(_iso)
	quit(1 if failed else 0)


func _motion() -> Dictionary:
	if _mode == "none":
		return {}
	var j: float = 0.08
	var accel: Vector3 = Vector3(_rng.randfn(0.0, j), -9.6 + _rng.randfn(0.0, j), _rng.randfn(0.0, j))
	var gyro: Vector3 = Vector3(_rng.randfn(0.0, j * 0.4), _rng.randfn(0.0, j * 0.4), _rng.randfn(0.0, j * 0.4))
	if _mode == "wave":
		# A steady sweep (accel x and gyro z rising at a constant rate): every
		# 2 s window of it has the same shape wherever it starts, so the toy
		# pack's pooled (time-binned) code does not depend on where a tick
		# cuts it. The real pack streams a bag of per-sample codes instead.
		var s: float = float(_t - 40_000_000) / 1000.0
		accel += Vector3(3.0 * s, 0.0, 0.0)
		gyro.z += 1.0 * s
	return {"accel": accel, "gyro": gyro}


func _ring() -> Object:
	var ring = Ring.new(RECEIPTS, Clock.fake(50_000_000))
	# Keep this test's deterministic toy skill encoder, but exercise reward on real cells.
	FlyConnectomeScript.override_pack_dir = "res://packs/ffbrain-flywire-v2"
	ring.brain.character = Character.new()
	FlyConnectomeScript.override_pack_dir = TOY_PACK
	ring.config.autosave = false
	ring.actions.live.motion_provider = _motion
	ring.actions.live.has_motion_sensors = true
	_t = 50_000_000
	ring.tick(_t)
	return ring


## Run `seconds` of rows at 16 Hz with a ring tick every second.
func _run(ring: Object, seconds: float, mode: String, gap_at_ms: int = -1) -> void:
	_mode = mode
	var end: int = _t + int(seconds * 1000.0)
	var next_tick: int = _t + 1000
	while _t < end:
		_t += 63
		Clock.the().advance_ms(63)
		if gap_at_ms >= 0 and _t >= gap_at_ms and _t < gap_at_ms + 1000:
			continue
		ring.actions.live.poll(_t)
		if _t >= next_tick:
			ring.tick(_t)
			next_tick += 1000


func _no_pack() -> void:
	var ring = Ring.new(RECEIPTS, Clock.fake(40_000_000))
	ring.config.autosave = false
	ring.actions.live.motion_provider = _motion
	_t = 40_000_000
	_mode = "none"
	ring.tick(_t)
	var r: Dictionary = ring.act("learn_record_start", {"need": "body"})
	check(not r.ok and r.reason.contains("no sense is reading"), "learn before any sense reads: refused (%s)" % r.reason)
	_run(ring, 1.0, "still")
	r = ring.act("learn_record_start", {"need": "body"})
	check(not r.ok and r.reason.contains("no brain pack"), "no brain pack: learn refused, UNAVAILABLE (%s)" % r.reason)
	check(ring.tick(_t).skills == [], "nothing taught: skills is empty")
	ring.close()


func _learn(ring: Object) -> void:
	check(not ring.act("learn_record_start", {"need": "joy"}).ok, "an unknown need: refused")
	check(not ring.act("learn_record_save", {"name": "x"}).ok, "save with nothing recorded: refused")
	check(not ring.act("learn_record_discard").ok, "discard with nothing open: refused")
	_run(ring, 1.0, "still")
	var r: Dictionary = ring.act("learn_record_start", {"need": "body"})
	check(r.ok, "learn_record_start body: recording (%s)" % r.reason)
	check(not ring.act("learn_record_start", {"need": "body"}).ok, "a second start while recording: refused")
	_run(ring, 2.0, "wave")
	var st: Dictionary = ring.tick(_t).learn
	check(st.state == "recording" and st.need == "body" and st.senses == ["body"] and st.steps == 1
		and absf(float(st.elapsed_s) - 2.0) < 0.2, "the tick shows the recording (%s)" % str(st))
	check(not ring.act("learn_record_save", {"name": "short"}).ok, "save before finish: refused")
	check(ring.act("learn_record_finish").ok, "finish")
	r = ring.act("learn_record_save", {"name": "short"})
	check(not r.ok and r.reason.contains("step 1 is"), "a 2 s step is too short: refused (%s)" % r.reason)
	check(ring.tick(_t).learn.state == "finished", "and the draft stays (retry or discard)")
	check(ring.act("learn_record_discard").ok and ring.tick(_t).learn == null, "discard: the draft is gone")
	check(ring.tick(_t).skills.is_empty() and not FileAccess.file_exists(SKILLS), "nothing kept after a discard")

	check(ring.act("learn_record_start", {"need": "body"}).ok, "start again")
	_run(ring, 4.0, "wave")
	r = ring.act("learn_record_pause")
	check(r.ok and ring.tick(_t).learn.state == "paused", "pause cuts step 1 (%s)" % r.reason)
	_run(ring, 1.0, "still")
	check(ring.act("learn_record_resume").ok, "resume: step 2")
	_run(ring, 4.0, "wave")
	r = ring.act("learn_record_finish")
	check(r.ok and r.reason.begins_with("2 steps"), "finish: 2 steps recorded (%s)" % r.reason)
	check(not ring.act("learn_record_save", {"name": "  "}).ok, "a blank name: refused")
	# A save that cannot reach the disk stays unsaved; the retry keeps one.
	var f: FileAccess = FileAccess.open(BLOCKER, FileAccess.WRITE)
	f.store_string("x")
	f.close()
	var good_path: String = ring.actions.skill_store.path
	ring.actions.skill_store.path = BLOCKER + "/skills.json"
	r = ring.act("learn_record_save", {"name": "wave"})
	check(not r.ok and r.reason.contains("unsaved") and ring.tick(_t).learn.state == "finished",
		"a failed write: unsaved, the draft stays (%s)" % r.reason)
	ring.actions.skill_store.path = good_path
	r = ring.act("learn_record_save", {"name": "wave"})
	check(r.ok and r.reason == "saved wave: 2 steps (body)", "save: %s" % r.reason)
	check(r.feed.get("fed", false) and ring.journal.find("learned:" + String(r.skill.id)).act == "learned:wave", "a new sensed skill also commits a reward feed")
	var out: Dictionary = ring.tick(_t)
	check(out.learn == null and out.skills.size() == 1 and out.records.size() == 1, "one skill, the draft closed")
	var sk: Dictionary = out.skills[0]
	check(sk.name == "wave" and sk.need == null and sk.line == null and sk.steps == 2 and sk.senses == ["body"] and sk.available,
		"no need or line; its steps and senses remain (%s)" % str(sk))
	var store = SkillStoreScript.new(SKILLS)
	check(store.load_records() and store.records.size() == 1 and (store.records[0].columns as Array).size() == 2,
		"on disk: one record with two step columns")
	check(ring.act("learn_record_start", {"need": "body"}).ok, "start a third")
	_run(ring, 4.0, "wave")
	ring.act("learn_record_finish")
	r = ring.act("learn_record_save", {"name": "Wave"})
	check(not r.ok and r.reason.contains("already a skill"), "a name already taken: refused")
	ring.act("learn_record_discard")


func _teach(ring: Object) -> void:
	check(not ring.act("teach_practice_start", {"skill": "nope"}).ok, "teach an unknown skill: refused")
	check(not ring.act("teach_practice_done").ok and not ring.act("teach_practice_skip").ok, "done/skip while not practising: refused")
	_run(ring, 1.0, "none")
	var r: Dictionary = ring.act("teach_practice_start", {"skill": "wave"})
	check(not r.ok and r.reason.contains("body is not reading"), "teach while its sense is not reading: refused (%s)" % r.reason)
	_run(ring, 1.0, "still")
	r = ring.act("teach_practice_start", {"skill": "wave"})
	check(r.ok and r.reason == "step 1 of 2: wave", "teach_practice_start: %s" % r.reason)
	check(not ring.act("teach_practice_done").ok, "done at once: refused")
	_run(ring, 3.0, "still")
	var lr: Dictionary = ring.tick(_t).teach
	check(lr.skill == "wave" and lr.step == 1 and lr.steps == 2 and lr.match != null and float(lr.match) < 0.7,
		"a still window: a low match (%s)" % str(lr))
	r = ring.act("teach_practice_done")
	check(not r.ok and r.reason.begins_with("not yet"), "done on a still window: refused (%s)" % r.reason)
	_run(ring, 3.0, "wave")
	lr = ring.tick(_t).teach
	check(lr.match != null and float(lr.match) >= 0.7, "a wave: match >= 0.7 (%s)" % str(lr.match))
	# A one-second hole in the rows breaks the hold.
	_run(ring, 2.0, "wave", _t + 200)
	r = ring.act("teach_practice_done")
	check(not r.ok, "a gap in the rows reset the hold: refused (%s)" % r.reason)
	_run(ring, 6.0, "wave")
	lr = ring.tick(_t).teach
	r = ring.act("teach_practice_done")
	check(r.ok and r.reason == "wave: 1 of 2", "held >= 2 s: step 1 passes (%s, held %.1f)" % [r.reason, float(lr.held_s)])
	var receipts_before: int = ring.receipts.records.size()
	var need_before: float = float(ring.brain.character.get_fullness(0))
	_run(ring, 5.0, "wave")
	r = ring.act("teach_practice_done")
	check(r.ok and r.get("finished") == true and r.completed.get("fed", false), "the last step: a completion, fed (%s)" % r.reason)
	check(ring.receipts.records.size() == receipts_before + 1, "one receipt for the completion")
	var row: Dictionary = ring.receipts.records[ring.receipts.records.size() - 1]
	check(row.act == "recognised:wave" and row.line == 1 and row.need == "reward" and row.addon == "body"
		and float(row.evidence.match) >= 0.7 and float(row.evidence.held_s) >= 2.0, "the receipt carries the skill and its evidence")
	ring.brain.character.bus_tick(_t + 500, 0.5)
	check(float(ring.brain.character.get_fullness(0)) >= 0.5, "recognised skill opens reward through its cell current")
	check(ring.actions.practice_log.rows().size() == 1 and ring.actions.practice_log.rows()[0].sensor_confirmed == 2
		and ring.actions.practice_log.rows()[0].self_reported == false, "the practice log holds one sensed practice")
	check(ring.tick(_t).teach == null, "practice over")

	check(ring.act("teach_practice_start", {"skill": "wave"}).ok, "teach again")
	r = ring.act("teach_practice_skip")
	check(r.ok and r.reason.contains("no credit"), "skip: %s" % r.reason)
	var n: int = ring.receipts.records.size()
	r = ring.act("teach_practice_skip")
	check(r.ok and r.get("finished") == true and not r.has("completed") and ring.receipts.records.size() == n,
		"skipping to the end: finished, no completion, no receipt (%s)" % r.reason)

	# (t9) A second sensed recognition the same local day is signed and feeds nothing: practising
	# feeds Hexy once a day.
	var before_cd: int = ring.receipts.records.size()
	check(ring.act("teach_practice_start", {"skill": "wave"}).ok, "teach a third time")
	_run(ring, 5.0, "wave")
	ring.act("teach_practice_done")
	_run(ring, 5.0, "wave")
	r = ring.act("teach_practice_done")
	check(r.ok and r.get("finished") == true and not r.completed.get("fed", false) and r.reason.contains("once a day")
		and ring.receipts.records.size() == before_cd + 1, "another sensed completion the same day: a receipt, no second feed (%s)" % r.reason)

	var old: Dictionary = ring.journal.sign({"kind": "sensed", "completion_id": "learn:wave:legacy",
		"addon": "body", "source": "skill:wave", "act": "recognised:wave", "line": 1, "frame": {}})
	check(bool(old.get("ok", false)), "an old learn id remains readable in the journal")
	var count_before: int = ring.receipts.records.size()
	var duplicate: Dictionary = ring.actions.commit({"kind": "sensed", "completion_id": "teach:wave:legacy",
		"addon": "body", "source": "skill:wave", "act": "recognised:wave", "line": 1, "frame": {},
		"feeds": false}, _t)
	check(bool(duplicate.get("duplicate", false)) and ring.receipts.records.size() == count_before,
		"the new teach id does not commit an old learn practice twice")


func _restore() -> void:
	var ring = _ring()
	var out: Dictionary = ring.tick(_t)
	check(out.skills.size() == 1 and out.skills[0].available == true, "a new ring restores the saved skill into the brain")
	_run(ring, 1.0, "wave")
	check(ring.act("teach_practice_start", {"skill": "wave"}).ok, "and it can be practised")
	ring.close()


func _clean() -> void:
	for p in [RECEIPTS, SKILLS, PRACTICE]:
		for f in [p, p + ".bak", p + ".tmp", p + ".feeds.json", p + ".feeds.json.bak", p + ".feeds.json.tmp", p + ".feeds.jsonl"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	if FileAccess.file_exists(BLOCKER):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(BLOCKER))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
