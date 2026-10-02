extends SceneTree
## OWN TEST (s7 actions, slice 5): setting_set, leave, and the needs behind
## needs.persist (the owner has not ruled; default off = the frozen app).
##   - setting_set: an unknown key or no value is refused; a known key is
##     clamped by the drawer's schema and the drawer writes its file;
##   - leave: writes H and X as they are -- an absent H as null with why, never
##     a made-up figure -- d, the wall clock, and saves the drawer;
##   - needs.persist off: leave keeps no needs, the next launch starts from
##     the Character's own fills;
##   - needs.persist on: leave keeps the six needs; the next launch restores
##     them and lets them decay for the wall-clock time away; a committed
##     restoration never applied (a crash between commit and feed) is applied
##     once at launch and only once.

const Ring = preload("res://scripts/integration/ring.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const SafeWriteScript = preload("res://scripts/logic/journal/safe_write.gd")
const RECEIPTS: String = "user://test_ls_receipts.json"
const LEAVE: String = "user://test_ls_leave.json"
const CFG: String = "user://test_ls.cfg"
const NEEDS: String = "user://test_ls_needs.json"
const BLOCK: String = "user://test_ls_block"

var failed: bool = false
var _wall: Array = [1_900_000_000_000]


func _initialize() -> void:
	_clean()
	ConfigScript.save_path = CFG
	ActionsScript.leave_path = LEAVE
	ActionsScript.needs_path = NEEDS
	ActionsScript.wall_override = func() -> int: return _wall[0]
	ActionsScript.skills_path = "user://test_ls_skills.json"
	ActionsScript.practice_path = "user://test_ls_practice.json"
	_settings()
	_off()
	_on()
	ConfigScript.save_path = ConfigScript.SAVE_PATH
	ActionsScript.wall_override = Callable()
	_clean()
	quit(1 if failed else 0)


func _ring() -> Object:
	var ring = Ring.new(RECEIPTS)
	ring.actions.wall_ms = func() -> int: return _wall[0]
	return ring


func _settings() -> void:
	var ring = _ring()
	check(not ring.act("setting_set", {"key": "nope.key", "value": 1}).ok, "an unknown key: refused")
	check(not ring.act("setting_set", {"key": "acts.body_hold_s"}).ok, "no value: refused")
	var r: Dictionary = ring.act("setting_set", {"key": "acts.body_hold_s", "value": 999999})
	check(r.ok and r.value == 7200 and int(ring.config.get_value("acts.body_hold_s")) == 7200, "a known key, clamped by its row (%s)" % r.reason)
	ring.config.save()
	var cf := ConfigFile.new()
	check(cf.load(CFG) == OK and int(cf.get_value("acts", "acts.body_hold_s", -1)) == 7200, "the drawer keeps it on disk")
	ring.close()


func _off() -> void:
	_clean_files([LEAVE, RECEIPTS, NEEDS])
	var ring = _ring()
	ring.config.autosave = false
	var out: Dictionary = ring.tick(60_000_000)
	ring.brain.character.feed(2, 0.3, "test", 60_000_000)
	out = ring.tick(60_001_000)
	var r: Dictionary = ring.act("leave")
	check(r.ok and r.reason.contains("H absent") and r.reason.contains("needs not kept"), "leave: %s" % r.reason)
	var doc: Dictionary = SafeWriteScript.read_json(LEAVE).get("value", {})
	check(doc.get("H") == null and String(doc.get("H_why", "")).contains("sight") and doc.get("d") == null,
		"an absent H is saved as absent, with why (%s)" % str(doc.get("H_why")))
	check(int(doc.get("X", -1)) == int(out.X) and int(doc.get("at_ms", 0)) == _wall[0], "X and the wall clock are saved")
	check(doc.get("needs") == null, "needs.persist off: no needs saved")
	ring.close()
	var again = _ring()
	check(is_equal_approx(float(again.brain.character.get_fullness(1)), 0.6), "the next launch starts from the Character's own fills")
	again.close()


func _on() -> void:
	_clean_files([LEAVE, RECEIPTS, NEEDS])
	var ring = _ring()
	ring.config.autosave = false
	ring.config.set_value("needs.persist", true)
	ring.config.save()
	ring.tick(70_000_000)
	ring.brain.character.feed(2, 0.3, "test", 70_000_000)
	var kept: float = float(ring.brain.character.get_fullness(1))
	var r: Dictionary = ring.act("leave")
	check(r.ok and r.reason.contains("needs") and not r.reason.contains("not kept"), "leave with needs.persist: %s" % r.reason)
	ring.close()
	_wall[0] += 3_600_000
	var again = _ring()
	var back: float = float(again.brain.character.get_fullness(1))
	check(back < kept and back > kept - 0.2, "the needs come back, decayed for the hour away (%.3f -> %.3f)" % [kept, back])
	again.tick(5_000)
	again.tick(5_000 + 3_600_000)
	var later: float = float(again.brain.character.get_fullness(1))
	check(later < back - 0.001, "and keep decaying on the ring's clock after the restore (%.3f -> %.3f)" % [back, later])
	again.close()

	# A restoration committed but never applied: applied once at launch.
	_wall[0] += 1000
	var ring3 = _ring()
	ring3.tick(80_000_000)
	var row: Dictionary = ring3.journal.sign({"kind": "sensed", "completion_id": "walk:42", "addon": "body", "line": 1,
		"need": "body", "act": "walk", "frame": {"place": null, "time": {}, "body": null},
		"restore": {"line": 1, "strength": 0.25}})
	check(row.ok and ring3.journal.pending().size() == 1, "a commit with its feed not applied (a crash in between)")
	ring3.act("leave")
	var before: float = float(ring3.brain.character.get_fullness(0))
	ring3.close()
	var ring4 = _ring()
	var after: float = float(ring4.brain.character.get_fullness(0))
	check(after > before + 0.2 and ring4.journal.pending().is_empty(), "the next launch applies it once (%.3f -> %.3f)" % [before, after])
	ring4.close()
	var ring5 = _ring()
	var f5: float = float(ring5.brain.character.get_fullness(0))
	check(ring5.journal.pending().is_empty() and absf(f5 - after) < 0.01,
		"and never twice: the launch after holds it once (the snapshot written when it was applied) and replays nothing (%.3f)" % f5)
	ring5.close()

	# Killed before Leave: a fed act is in the snapshot written when it was applied.
	_clean_files([LEAVE, RECEIPTS, NEEDS])
	var r6 = _ring()
	r6.tick(90_000_000)
	var n0: float = float(r6.brain.character.get_fullness(0))
	var c: Dictionary = r6.actions.commit({"kind": "sensed", "completion_id": "walk:600", "addon": "body", "line": 1,
		"need": "body", "act": "walk", "frame": {"place": null, "time": {}, "body": null}}, 90_000_000)
	check(c.fed == true and FileAccess.file_exists(NEEDS), "a fed act writes the needs snapshot at once")
	r6.close()  # no Leave
	var r7 = _ring()
	check(float(r7.brain.character.get_fullness(0)) > n0 + 0.2 and r7.journal.pending().is_empty(),
		"killed before Leave: the next launch has the fed need, and replays nothing")
	r7.close()

	# The applied mark fails to write: retried each tick, never fed twice.
	var r8 = _ring()
	r8.tick(91_000_000)
	var f: FileAccess = FileAccess.open(BLOCK, FileAccess.WRITE)
	f.store_string("x")
	f.close()
	var row8: Dictionary = r8.journal.sign({"kind": "sensed", "completion_id": "walk:700", "addon": "body", "line": 1,
		"need": "body", "act": "walk", "frame": {"place": null, "time": {}, "body": null}, "restore": {"line": 1, "strength": 0.25}})
	var good: String = r8.receipts.path
	r8.receipts.path = BLOCK + "/r.json"
	var a1: float = float(r8.brain.character.get_fullness(0))
	r8.actions._apply(row8, 91_000_000)
	var a2: float = float(r8.brain.character.get_fullness(0))
	r8.actions._apply(row8, 91_000_000)
	check(a2 > a1 and is_equal_approx(float(r8.brain.character.get_fullness(0)), a2) and r8.actions._unmarked == ["walk:700"],
		"the mark failed: fed once, a replay feeds nothing, the mark is queued (%.3f %.3f %.3f %s)" % [a1, a2, float(r8.brain.character.get_fullness(0)), str(r8.actions._unmarked)])
	r8.receipts.path = good
	r8.tick(91_001_000)
	check(r8.actions._unmarked.is_empty() and bool(r8.journal.find("walk:700").applied), "the next tick writes the mark")
	r8.close()


func _clean() -> void:
	_clean_files([RECEIPTS, LEAVE, CFG, NEEDS, BLOCK, "user://test_ls_skills.json", "user://test_ls_practice.json"])


func _clean_files(paths: Array) -> void:
	for p in paths:
		for f in [p, p + ".bak", p + ".tmp"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
