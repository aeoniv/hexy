extends SceneTree

const SafeWrite := preload("res://scripts/logic/journal/safe_write.gd")
const Scratch := preload("res://tests/support/scratch.gd")

## TEST_SAFE_WRITE — scripts/core/safe_write.gd. Round-trip, corrupt-main
## falls back to backup, and a simulated failed write leaves no partial file.
## Prints === ALL PASS === or fails.

var suite_dir: String = ""
var path: String = ""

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
	suite_dir = Scratch.make("safe_write")
	if suite_dir == "":
		quit(1)
		return
	path = suite_dir.path_join("data.json")
	_clean()

	_round_trip()
	_corrupt_main_falls_back_to_backup()
	_replacement_stops_recover()
	_recovered_write_stops_recover()
	_failed_write_leaves_no_partial_file()
	_read_missing_file_is_not_ok()

	_clean()
	Scratch.remove(suite_dir)

	print("checks: ", _checks)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


func _clean() -> void:
	for suffix in ["", ".tmp", ".bak"]:
		var abs_path := ProjectSettings.globalize_path(path + suffix)
		if FileAccess.file_exists(abs_path):
			DirAccess.remove_absolute(abs_path)


func _round_trip() -> void:
	_clean()
	var payload := {"a": 1.0, "b": ["x", "y"], "c": true}
	_check(SafeWrite.write_json(path, payload) == true,
		"write_json() reports success")
	var loaded := SafeWrite.read_json(path)
	_check(bool(loaded.get("ok", false)) == true,
		"read_json() reads back a freshly written file")
	var value: Variant = loaded.get("value")
	_check(typeof(value) == TYPE_DICTIONARY and (value as Dictionary).hash() == payload.hash(),
		"the round-tripped value equals what was written")
	_check(bool(loaded.get("used_backup", true)) == false,
		"a clean read did not need the backup")
	_check(not FileAccess.file_exists(ProjectSettings.globalize_path(path + ".tmp")),
		"no .tmp sibling survives a successful write")

	# A second write must keep the previous good copy as .bak.
	var payload2 := {"a": 2.0}
	_check(SafeWrite.write_json(path, payload2) == true,
		"a second write also succeeds")
	_check(FileAccess.file_exists(ProjectSettings.globalize_path(path + ".bak")),
		"the prior good copy is kept as .bak after a second write")
	var backup_loaded: Variant = JSON.parse_string(
		FileAccess.get_file_as_string(path + ".bak"))
	_check(typeof(backup_loaded) == TYPE_DICTIONARY and (backup_loaded as Dictionary).hash() == payload.hash(),
		".bak holds the PREVIOUS good value, not the new one")


func _corrupt_main_falls_back_to_backup() -> void:
	_clean()
	var good := {"good": true}
	SafeWrite.write_json(path, good)
	SafeWrite.write_json(path, {"newer": true})
	# Corrupt the main file directly; .bak (holding `good`) must still be there.
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("{not valid json")
	f.close()

	var loaded := SafeWrite.read_json(path)
	_check(bool(loaded.get("ok", false)) == true,
		"read_json() recovers from a corrupt main file via .bak")
	_check(bool(loaded.get("used_backup", false)) == true,
		"read_json() reports that it used the backup")
	_check(loaded.get("value") == good,
		"the recovered value is the last known-good copy")

	# The corrupt file itself must be left alone, not deleted or blanked.
	var raw := FileAccess.get_file_as_string(path)
	_check(raw == "{not valid json",
		"a corrupt main file is left on disk untouched, never overwritten with empty")


func _replacement_stops_recover() -> void:
	_clean()
	var paid := {"paid": "stage"}
	_check(SafeWrite.write_json(path, paid), "stage writes before replacement")
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	f.store_string("{unfinished")
	f.close()
	_check(SafeWrite.read_json(path).get("value") == paid,
		"stop before the backup move reads the staged primary")
	_check(DirAccess.rename_absolute(path, path + ".bak") == OK,
		"simulated replacement moves primary to backup")
	var missing: Dictionary = SafeWrite.read_json(path)
	_check(bool(missing.get("ok", false)) and bool(missing.get("used_backup", false))
		and missing.get("value") == paid,
		"stop after the backup move recovers the paid stage")
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string("{unreadable")
	f.close()
	var unreadable: Dictionary = SafeWrite.read_json(path)
	_check(bool(unreadable.get("ok", false)) and bool(unreadable.get("used_backup", false))
		and unreadable.get("value") == paid,
		"unreadable replacement recovers the paid stage")
	_check(SafeWrite.write_json(path, paid) and SafeWrite.read_json(path).get("value") == paid,
		"completed replacement reads the paid stage")


func _recovered_write_stops_recover() -> void:
	var paid := {"paid": "pending skill"}
	var next := {"paid": "replacement"}
	for stop in range(3):
		_clean()
		_check(SafeWrite.write_json(path, paid), "paid stage starts recovery stop %d" % stop)
		var abs_path: String = ProjectSettings.globalize_path(path)
		var abs_bak: String = ProjectSettings.globalize_path(path + ".bak")
		_check(DirAccess.rename_absolute(abs_path, abs_bak) == OK,
			"paid stage is backed up for recovery stop %d" % stop)
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string("{unreadable")
		f.close()
		var recovered: Dictionary = SafeWrite.read_json(path)
		_check(bool(recovered.get("used_backup", false)) and recovered.get("value") == paid,
			"restart recovers paid stage before replacement stop %d" % stop)
		f = FileAccess.open(path + ".tmp", FileAccess.WRITE)
		f.store_string(JSON.stringify(next))
		f.flush()
		f.close()
		if stop >= 1:
			DirAccess.remove_absolute(abs_path)
		if stop >= 2:
			DirAccess.rename_absolute(ProjectSettings.globalize_path(path + ".tmp"), abs_path)
		var restarted: Dictionary = SafeWrite.read_json(path)
		_check(bool(restarted.get("ok", false)) and
			restarted.get("value") == (next if stop == 2 else paid),
			"restart after recovered write step %d reads the last installed value" % stop)
		_check(SafeWrite.read_json(path + ".bak").get("value") == paid,
			"recovered backup remains readable through step %d" % stop)
	_clean()
	SafeWrite.write_json(path, paid)
	DirAccess.rename_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(path + ".bak"))
	var actual_file := FileAccess.open(path, FileAccess.WRITE)
	actual_file.store_string("{unreadable")
	actual_file.close()
	_check(bool(SafeWrite.read_json(path).get("used_backup", false)), "actual write starts after backup recovery")
	_check(SafeWrite.write_json(path, next) and SafeWrite.read_json(path).get("value") == next
		and SafeWrite.read_json(path + ".bak").get("value") == paid,
		"actual recovered write installs replacement without destroying paid backup")


func _failed_write_leaves_no_partial_file() -> void:
	_clean()
	# Simulate a write that dies mid-flight: create only the .tmp sibling,
	# as if the process were killed after open() but before rename().
	var tmp_abs := ProjectSettings.globalize_path(path + ".tmp")
	var f := FileAccess.open(tmp_abs, FileAccess.WRITE)
	f.store_string("{\"half\": ")
	f.close()

	_check(not FileAccess.file_exists(ProjectSettings.globalize_path(path)),
		"no main file exists after a simulated interrupted write")

	# A subsequent clean write must succeed and produce a valid main file,
	# regardless of the stray .tmp left behind by the interrupted attempt.
	_check(SafeWrite.write_json(path, {"recovered": true}) == true,
		"a later write succeeds even with a stray .tmp on disk")
	var loaded := SafeWrite.read_json(path)
	_check(bool(loaded.get("ok", false)) == true and loaded.get("value") == {"recovered": true},
		"the recovered write is intact and correct")


func _read_missing_file_is_not_ok() -> void:
	_clean()
	var loaded := SafeWrite.read_json(path)
	_check(bool(loaded.get("ok", false)) == false,
		"read_json() on a file that was never written reports ok == false")
	_check(bool(loaded.get("used_backup", true)) == false,
		"a missing file does not falsely report a backup was used")
