extends RefCounted
## A TEST'S OWN SCRATCH FOLDER (batch1 fix 2). A test that needs files on disk
## makes them in a new folder under the system's temporary folder
## (OS.get_temp_dir(): TMP / TEMP, which the gate points at its own throwaway
## folder), named for the test and this process, and removes it again with
## remove(). NEVER under the Godot user folder (user://, OS.get_user_data_dir()):
## run outside the gate, that is the real profile of whoever runs the test.


## Make the folder. "" when it cannot be made, or would land in the user folder.
static func make(tag: String) -> String:
	var override: String = OS.get_environment("HEXY_TEST_SCRATCH")
	var base: String = (override if override != "" else OS.get_temp_dir()).replace("\\", "/").trim_suffix("/")
	if base == "":
		return ""
	var dir: String = base.path_join("hexy-test-%s-%d-%d" % [tag, OS.get_process_id(), Time.get_ticks_usec()])
	if not outside_user_folder(dir):
		return ""
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return ""
	return dir


## True when `path` is an OS path outside the Godot user folder.
static func outside_user_folder(path: String) -> bool:
	if path == "" or path.begins_with("user://") or path.begins_with("res://"):
		return false
	var p: String = path.replace("\\", "/").simplify_path().to_lower()
	var user: String = OS.get_user_data_dir().replace("\\", "/").simplify_path().to_lower()
	return p != user and not p.begins_with(user + "/")


## Remove the folder and everything under it. True when it is gone.
static func remove(dir: String) -> bool:
	if not outside_user_folder(dir):
		return false
	_rm(dir)
	return not DirAccess.dir_exists_absolute(dir)


static func _rm(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	d.include_hidden = true
	for sub in d.get_directories():
		_rm(path.path_join(sub))
	for f in d.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)
