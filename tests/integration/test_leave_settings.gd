extends SceneTree
## B4: settings and leave preserve observations, never independent fills.
## Previous needs persistence is deliberately removed.
## OLD CONTRACT replaced:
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
var RECEIPTS: String
var LEAVE: String
var CFG: String
var NEEDS: String
var BLOCK: String

const Scratch = preload("res://tests/support/scratch.gd")
const FC = preload("res://scripts/logic/brain/fly_connectome.gd")
const Identity = preload("res://scripts/logic/mesh/identity.gd")
var _dir: String
var failed: bool = false
var _wall: Array = [1_900_000_000_000]


func _initialize() -> void:
	_dir = Scratch.make("leave_lines")
	RECEIPTS = _dir.path_join("receipts.json"); LEAVE = _dir.path_join("leave.json"); CFG = _dir.path_join("config.cfg")
	NEEDS = _dir.path_join("needs.json"); BLOCK = _dir.path_join("block")
	FC.override_pack_dir = "res://packs/ffbrain-flywire-v2"
	ActionsScript.places_path = _dir.path_join("places.json")
	Identity.config_path = _dir.path_join("identity.cfg")
	Consents.use_path(_dir.path_join("consents.json"))
	_clean()
	ConfigScript.save_path = CFG
	ActionsScript.leave_path = LEAVE
	ActionsScript.needs_path = NEEDS
	ActionsScript.wall_override = func() -> int: return _wall[0]
	ActionsScript.skills_path = _dir.path_join("skills.json")
	ActionsScript.practice_path = _dir.path_join("practice.json")
	_settings()
	_off()
	_on()
	ConfigScript.save_path = ConfigScript.SAVE_PATH
	ActionsScript.wall_override = Callable()
	_clean()
	check(Scratch.remove(_dir), "scratch removed")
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


func _act(id: String) -> Dictionary:
	return {"kind": "sensed", "completion_id": id, "addon": "body", "line": 3,
		"need": "arousal", "act": "walk", "source": "accelerometer+gyroscope", "time_ms": _wall[0],
		"frame": {"place": null, "time": {}, "body": null}, "feed": {"line": 3, "act": "walk", "source": "accelerometer+gyroscope"}}

func _off() -> void:
	_clean_files([LEAVE, RECEIPTS, NEEDS])
	var ring = _ring()
	ring.config.autosave = false
	check(not ring.act("setting_set", {"key": "needs.persist", "value": true}).ok, "obsolete needs persistence setting refused")
	check(not ring.act("setting_set", {"key": "acts.feed_strength", "value": 1}).ok, "no fill strength control")
	ring.tick(1000)
	ring.actions.commit(_act("walk:1"), 1000)
	var out: Dictionary = ring.tick(2000)
	var r: Dictionary = ring.act("map_close")
	check(r.ok and r.reason.contains("H absent"), "leave keeps absent H with its reason")
	var doc: Dictionary = SafeWriteScript.read_json(LEAVE).get("value", {})
	check(doc.H == null and doc.d == null and doc.X == out.X and doc.at_ms == _wall[0], "leave saves actual figures and wall time")
	check(doc.needs == null and not FileAccess.file_exists(NEEDS), "no independently persisted need levels")
	ring.close()
	SafeWriteScript.write_json(NEEDS, {"needs": {"arousal": 1.0}, "at_ms": _wall[0]})
	var again = _ring()
	check(again.brain.character.readout().levels == [0.0, 0.0, 0.0, 0.0, 0.0, 0.0], "old snapshots cannot move the cells at launch")
	check(again.journal.pending().is_empty(), "applied feed is not replayed on relaunch")
	again.close()

func _on() -> void:
	_clean_files([LEAVE, RECEIPTS, NEEDS])
	var ring = _ring()
	var row: Dictionary = ring.journal.sign(_act("walk:pending"))
	check(row.ok and ring.journal.pending().size() == 1, "feed durably committed before an interrupted application")
	ring.close()
	var again = _ring()
	again.tick(0)
	var out: Dictionary = again.tick(1000)
	check(out.levels[2] >= 0.5 and again.journal.pending().is_empty(), "next launch queues pending cell input once and marks it")
	var f: FileAccess = FileAccess.open(BLOCK, FileAccess.WRITE)
	f.store_string("x"); f.close()
	var row2: Dictionary = again.journal.sign(_act("walk:mark"))
	var good: String = again.receipts.path
	again.receipts.path = BLOCK + "/r.json"
	again.actions._apply(row2, 1000)
	again.actions._apply(row2, 1000)
	check(again.actions._fed_here.has("walk:mark") and again.actions._unmarked == ["walk:mark"], "failed applied mark is queued; repeated application is deduped")
	again.receipts.path = good
	again.tick(2000)
	check(again.actions._unmarked.is_empty() and again.journal.find("walk:mark").applied, "next tick retries the durable applied mark")
	again.close()


func _clean() -> void:
	_clean_files([RECEIPTS, LEAVE, CFG, NEEDS, BLOCK, _dir.path_join("skills.json"), _dir.path_join("practice.json")])


func _clean_files(paths: Array) -> void:
	for p in paths:
		for f in [p, p + ".bak", p + ".tmp", p + ".feeds.json", p + ".feeds.json.bak", p + ".feeds.json.tmp", p + ".feeds.jsonl"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
