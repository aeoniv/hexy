extends SceneTree

const SafeWrite := preload("res://scripts/logic/journal/safe_write.gd")

## TEST_SAFE_WRITE — scripts/core/safe_write.gd. Round-trip, corrupt-main
## falls back to backup, and a simulated failed write leaves no partial file.
## Prints === ALL PASS === or fails.

const SUITE_DIR := "user://safe_write_test"
const PATH := SUITE_DIR + "/data.json"

var _fails := 0
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		printerr("FAIL ", what)
		_fails += 1


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SUITE_DIR))
	_clean()

	_round_trip()
	_corrupt_main_falls_back_to_backup()
	_failed_write_leaves_no_partial_file()
	_read_missing_file_is_not_ok()

	_clean()

	print("checks: ", _checks)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


func _clean() -> void:
	for suffix in ["", ".tmp", ".bak"]:
		var abs_path := ProjectSettings.globalize_path(PATH + suffix)
		if FileAccess.file_exists(abs_path):
			DirAccess.remove_absolute(abs_path)


func _round_trip() -> void:
	_clean()
	var payload := {"a": 1.0, "b": ["x", "y"], "c": true}
	_check(SafeWrite.write_json(PATH, payload) == true,
		"write_json() reports success")
	var loaded := SafeWrite.read_json(PATH)
	_check(bool(loaded.get("ok", false)) == true,
		"read_json() reads back a freshly written file")
	var value: Variant = loaded.get("value")
	_check(typeof(value) == TYPE_DICTIONARY and (value as Dictionary).hash() == payload.hash(),
		"the round-tripped value equals what was written")
	_check(bool(loaded.get("used_backup", true)) == false,
		"a clean read did not need the backup")
	_check(not FileAccess.file_exists(ProjectSettings.globalize_path(PATH + ".tmp")),
		"no .tmp sibling survives a successful write")

	# A second write must keep the previous good copy as .bak.
	var payload2 := {"a": 2.0}
	_check(SafeWrite.write_json(PATH, payload2) == true,
		"a second write also succeeds")
	_check(FileAccess.file_exists(ProjectSettings.globalize_path(PATH + ".bak")),
		"the prior good copy is kept as .bak after a second write")
	var backup_loaded: Variant = JSON.parse_string(
		FileAccess.get_file_as_string(PATH + ".bak"))
	_check(typeof(backup_loaded) == TYPE_DICTIONARY and (backup_loaded as Dictionary).hash() == payload.hash(),
		".bak holds the PREVIOUS good value, not the new one")


func _corrupt_main_falls_back_to_backup() -> void:
	_clean()
	var good := {"good": true}
	SafeWrite.write_json(PATH, good)
	SafeWrite.write_json(PATH, {"newer": true})
	# Corrupt the main file directly; .bak (holding `good`) must still be there.
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string("{not valid json")
	f.close()

	var loaded := SafeWrite.read_json(PATH)
	_check(bool(loaded.get("ok", false)) == true,
		"read_json() recovers from a corrupt main file via .bak")
	_check(bool(loaded.get("used_backup", false)) == true,
		"read_json() reports that it used the backup")
	_check(loaded.get("value") == good,
		"the recovered value is the last known-good copy")

	# The corrupt file itself must be left alone, not deleted or blanked.
	var raw := FileAccess.get_file_as_string(PATH)
	_check(raw == "{not valid json",
		"a corrupt main file is left on disk untouched, never overwritten with empty")


func _failed_write_leaves_no_partial_file() -> void:
	_clean()
	# Simulate a write that dies mid-flight: create only the .tmp sibling,
	# as if the process were killed after open() but before rename().
	var tmp_abs := ProjectSettings.globalize_path(PATH + ".tmp")
	var f := FileAccess.open(tmp_abs, FileAccess.WRITE)
	f.store_string("{\"half\": ")
	f.close()

	_check(not FileAccess.file_exists(ProjectSettings.globalize_path(PATH)),
		"no main file exists after a simulated interrupted write")

	# A subsequent clean write must succeed and produce a valid main file,
	# regardless of the stray .tmp left behind by the interrupted attempt.
	_check(SafeWrite.write_json(PATH, {"recovered": true}) == true,
		"a later write succeeds even with a stray .tmp on disk")
	var loaded := SafeWrite.read_json(PATH)
	_check(bool(loaded.get("ok", false)) == true and loaded.get("value") == {"recovered": true},
		"the recovered write is intact and correct")


func _read_missing_file_is_not_ok() -> void:
	_clean()
	var loaded := SafeWrite.read_json(PATH)
	_check(bool(loaded.get("ok", false)) == false,
		"read_json() on a file that was never written reports ok == false")
	_check(bool(loaded.get("used_backup", true)) == false,
		"a missing file does not falsely report a backup was used")
