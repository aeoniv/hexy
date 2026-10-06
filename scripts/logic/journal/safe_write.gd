class_name SafeWrite
extends RefCounted

## Crash-safe JSON persistence, shared by every store that must survive a
## power-loss or a kill mid-write. THE RULE: a corrupt file must never load
## as empty and then get silently overwritten with nothing. Write goes to a
## `.tmp` sibling, is flushed/closed, read back and re-parsed to prove it is
## really on disk, and only THEN renamed over the target. The previous good
## copy is kept as `.bak` before that rename, so a torn write (crash between
## the rename and now) still leaves a readable file one step behind, and the
## read side can recover it.
##
## Android note: `DirAccess.rename_absolute` does not silently replace an
## existing destination on Android the way it does on desktop — the target
## must be removed first. This helper always removes the destination before
## renaming onto it, so the same code path is safe on both.


## Writes `data` as JSON to `path`, atomically. Returns whether the file on
## disk now holds `data`.
static func write_json(path: String, data: Variant) -> bool:
	var dir := path.get_base_dir()
	if dir != "" and DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir)) != OK:
		return false

	var text := JSON.stringify(data, "  ", true, true)
	var tmp_path := "%s.tmp" % path
	var abs_tmp := ProjectSettings.globalize_path(tmp_path)

	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.flush()
	f.close()

	# Verify it reads back before it is trusted to become the real file.
	var check := FileAccess.open(tmp_path, FileAccess.READ)
	if check == null:
		_remove_if_exists(abs_tmp)
		return false
	var raw := check.get_as_text()
	check.close()
	var reparsed: Variant = JSON.parse_string(raw)
	if raw != text or (reparsed == null and text != "null" and text != ""):
		_remove_if_exists(abs_tmp)
		return false

	var abs_path := ProjectSettings.globalize_path(path)
	var abs_bak := ProjectSettings.globalize_path("%s.bak" % path)

	# A recovered backup is the only readable old copy. Do not rotate an
	# unreadable primary over it while the replacement is still in flight.
	if FileAccess.file_exists(abs_path):
		if bool(_try_read(path).get("ok", false)):
			_remove_if_exists(abs_bak)
			if DirAccess.rename_absolute(abs_path, abs_bak) != OK:
				_remove_if_exists(abs_tmp)
				return false
		elif FileAccess.file_exists(abs_bak) and not bool(_try_read("%s.bak" % path).get("ok", false)):
			_remove_if_exists(abs_tmp)
			return false

	_remove_if_exists(abs_path)
	if DirAccess.rename_absolute(abs_tmp, abs_path) != OK:
		# Roll back: restore the previous good file if we can.
		if FileAccess.file_exists(abs_bak):
			DirAccess.rename_absolute(abs_bak, abs_path)
		_remove_if_exists(abs_tmp)
		return false

	return true


## Reads JSON from `path`. On a parse failure the main file is left alone
## (never deleted, never overwritten with an empty default) and `path.bak`
## is tried instead. Returns {"ok": bool, "value": Variant, "used_backup":
## bool, "error": String}.
static func read_json(path: String) -> Dictionary:
	var primary := _try_read(path)
	if bool(primary.get("ok", false)):
		primary["used_backup"] = false
		return primary

	# A missing primary can mean replacement stopped after its backup move.
	# With no backup, a never-written store still reports not_found.
	var primary_error := String(primary.get("error", ""))
	if primary_error != "not_found":
		print("safe_write: %s failed to read (%s), falling back to backup" % [path, primary_error])
	var backup := _try_read("%s.bak" % path)
	if bool(backup.get("ok", false)):
		backup["used_backup"] = true
		return backup

	return {
		"ok": false,
		"value": null,
		"used_backup": false,
		"error": String(primary.get("error", "not_found")),
	}


static func _try_read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "value": null, "error": "not_found"}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "value": null, "error": "open_failed"}
	var raw := f.get_as_text()
	f.close()
	if raw.is_empty():
		return {"ok": false, "value": null, "error": "empty"}
	var parsed: Variant = JSON.parse_string(raw)
	if parsed == null:
		return {"ok": false, "value": null, "error": "invalid_json"}
	return {"ok": true, "value": parsed, "error": ""}


static func _remove_if_exists(absolute_path: String) -> void:
	if FileAccess.file_exists(absolute_path):
		DirAccess.remove_absolute(absolute_path)
