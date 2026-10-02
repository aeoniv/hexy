extends SceneTree
## OWN TEST (s7 actions, slice 3): sensed act -> commit -> feed -> receipt.
## sequences.mmd Loop/Receipt, contracts economy.mint ("a receipt mints only
## on an act an add-on sensed"), AC-ECO1, design review C05 (one durable local
## route: commit with a stable id first, then feed once; replay feeds nothing).
##   - Journal.sign refuses anything not SENSED (a typed act, a tap, an
##     unnamed add-on, no frame, no completion id, a line outside 1..6);
##   - sign() commits one receipt with its DAG parent; the same completion id
##     again is a duplicate: no second row;
##   - the ring: the body add-on reading moving for acts.body_hold_s without a
##     gap commits ONE walk act -> receipt -> need body (line 1) restored,
##     marked applied, persisted; the next act needs a full new hold;
##   - one still sample breaks the hold (no act), and so does a gap of more
##     than 5 s between samples (the app was paused);
##   - still while Hexy is in front for acts.focus_hold_s -> need focus; not
##     in front -> nothing;
##   - replaying a committed act feeds nothing; the connection line is never
##     fed without an attested source;
##   - no id of the seam feeds a need: there is no "feed" action, and a
##     prompt is not an act.

const Ring = preload("res://scripts/integration/ring.gd")
const JournalScript = preload("res://scripts/logic/journal/journal.gd")
const ReceiptsScript = preload("res://scripts/logic/journal/receipts.gd")
const RECEIPTS: String = "user://test_sensed_act_receipts.json"
const SIGN: String = "user://test_sensed_act_sign.json"

const Isolate = preload("res://tests/integration/support/isolate.gd")

var failed: bool = false
var _iso: Array = []


func _initialize() -> void:
	_iso = Isolate.paths("sa")
	_clean()
	_sign()
	_walk()
	_focus()
	_clean()
	Isolate.clean(_iso)
	quit(1 if failed else 0)


func _frame() -> Dictionary:
	return {"place": null, "time": {"t_ms": 1}, "body": null}


func _sign() -> void:
	var j = JournalScript.new(ReceiptsScript.new(SIGN))
	var base: Dictionary = {"kind": "sensed", "completion_id": "walk:1", "addon": "body", "line": 1,
		"need": "body", "frame": _frame(), "restore": {"line": 1, "strength": 0.25}}
	var typed: Dictionary = base.duplicate(true)
	typed["kind"] = "typed"
	check(not j.sign(typed).ok, "a typed act mints nothing (AC-ECO1)")
	var tap: Dictionary = base.duplicate(true)
	tap["kind"] = "tap"
	check(not j.sign(tap).ok, "a tap mints nothing")
	for k in ["addon", "frame", "completion_id"]:
		var bad: Dictionary = base.duplicate(true)
		bad.erase(k)
		check(not j.sign(bad).ok, "no %s: refused" % k)
	var line0: Dictionary = base.duplicate(true)
	line0["line"] = 0
	check(not j.sign(line0).ok, "line 0: refused")
	check(j.receipts.records.is_empty(), "refusals wrote no row")
	var a: Dictionary = j.sign(base)
	check(a.ok and a.durable and a.parents == [] and a.applied == false, "a sensed act commits one durable receipt, no parent yet")
	var second: Dictionary = base.duplicate(true)
	second["completion_id"] = "walk:2"
	var b: Dictionary = j.sign(second)
	check(b.ok and b.parents == [a.event_id], "the next receipt's parent is the one before it (DAG)")
	var again: Dictionary = j.sign(base)
	check(again.ok and again.duplicate == true and j.receipts.records.size() == 2, "the same completion id is a duplicate: no new row")
	check(j.pending().size() == 2 and j.mark_applied("walk:1", 5) and not j.mark_applied("walk:1", 6),
		"pending lists unapplied commits; mark_applied writes once")
	var reread = ReceiptsScript.new(SIGN)
	reread.load_records()
	check(reread.records.size() == 2 and bool(reread.records[0].applied) and reread.records[0].completion_id == "walk:1",
		"the commit and its applied mark are on disk")


func _ring(moving: Array) -> Object:
	var ring = Ring.new(RECEIPTS)
	ring.config.autosave = false
	ring.config.set_value("acts.body_hold_s", 30)
	ring.config.set_value("acts.focus_hold_s", 60)
	ring.actions.providers["body"] = func(_now: int) -> Dictionary:
		return {"value": 0.9 if moving[0] else 0.1, "source": "accelerometer+gyroscope"}
	var wall: Array = [1_800_000_000_000]
	ring.actions.wall_ms = func() -> int: return wall[0]
	return ring


func _walk() -> void:
	var moving: Array = [true]
	var ring = _ring(moving)
	ring.senses.set_screen_on(false)
	var t0: int = 20_000_000
	var out: Dictionary = ring.tick(t0)
	var acts: int = 0
	var fed_at: int = -1
	var before: float = 0.0
	var after: float = 0.0
	for i in range(1, 31):
		before = float(out.needs[0])
		out = ring.tick(t0 + i * 1000)
		acts += out.sensed.size()
		if not out.sensed.is_empty():
			fed_at = i
			after = float(ring.brain.character.get_fullness(0))
	check(acts == 1 and fed_at == 30, "moving for 30 s without a gap: one walk act, at 30 s (%d acts, at %d)" % [acts, fed_at])
	check(out.receipts_count == 1 and ring.receipts.records.size() == 1, "one receipt minted")
	var row: Dictionary = ring.receipts.records[0]
	check(row.kind == "sensed" and row.act == "walk" and row.line == 1 and row.need == "body" and row.addon == "body"
		and row.source == "accelerometer+gyroscope", "the receipt names the add-on, the line and the need")
	check(row.frame is Dictionary and row.frame.has("time") and row.frame.has("place") and row.frame.has("body"),
		"the receipt carries the frame (gauge)")
	check(bool(row.applied) and row.restore.line == 1 and is_equal_approx(float(row.restore.strength), 0.25),
		"committed with its restoration, then marked applied")
	check(after - before > 0.2 and out.fed[0] == true, "need body restored (%.3f -> %.3f) and marked fed" % [before, after])
	check(out.sensed[0].completion_id == "walk:1800000000000", "the completion id is the rule and the hold's wall-clock start")
	var replay: Dictionary = ring.actions.commit({"kind": "sensed", "completion_id": row.completion_id, "addon": "body",
		"line": 1, "need": "body", "act": "walk", "frame": row.frame}, t0 + 31_000)
	var need_now: float = float(ring.brain.character.get_fullness(0))
	check(not replay.ok and replay.duplicate == true and ring.receipts.records.size() == 1, "a replayed act commits nothing")
	check(is_equal_approx(float(ring.brain.character.get_fullness(0)), need_now), "and feeds nothing")
	var early: int = 0
	for i in range(31, 50):
		early += ring.tick(t0 + i * 1000).sensed.size()
	check(early == 0 and ring.receipts.records.size() == 1, "19 s into the next hold: no second act, still one receipt")

	# A break and a gap.
	moving[0] = false
	out = ring.tick(t0 + 50_000)
	moving[0] = true
	var n: int = 0
	for i in range(51, 80):
		n += ring.tick(t0 + i * 1000).sensed.size()
	check(n == 0, "one still sample broke the hold: no act 29 s later")
	var t1: int = t0 + 80_000 + 6000
	for i in range(0, 25):
		n += ring.tick(t1 + i * 1000).sensed.size()
	check(n == 0, "a 6 s gap (app paused) breaks the hold too")
	check(ring.act("feed", {"line": 1}).reason == "not built: feed", "the seam has no feed action")
	ring.close()


func _focus() -> void:
	_clean()
	var moving: Array = [false]
	var ring = _ring(moving)
	ring.senses.set_screen_on(false)
	var t0: int = 30_000_000
	var n: int = 0
	for i in range(0, 65):
		n += ring.tick(t0 + i * 1000).sensed.size()
	check(n == 0, "still for 64 s while Hexy is not in front: nothing")
	ring.senses.set_screen_on(true)
	var acts: Array = []
	for i in range(65, 130):
		acts.append_array(ring.tick(t0 + i * 1000).sensed)
	check(acts.size() == 1 and acts[0].act == "still" and acts[0].line == 5 and acts[0].fed == true,
		"still 60 s in front: one focus act, need focus fed (%s)" % str(acts))
	var six: Dictionary = ring.actions.commit({"kind": "sensed", "completion_id": "x:1", "addon": "body", "line": 6,
		"need": "connection", "frame": _frame()}, t0 + 200_000)
	check(not six.ok and String(six.reason).contains("attested") and ring.receipts.records.size() == 1,
		"the connection line is not committed or fed without an attested source")
	ring.close()


func _clean() -> void:
	for p in [RECEIPTS, SIGN]:
		for f in [p, p + ".bak", p + ".tmp"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
