extends SceneTree
## OWN TEST (s5 ring): THE APP EXITS CLEAN. Runs the app scene
## (run/main_scene, scenes/hexy.tscn) in a child Godot process exactly as
##   godot --headless --path <project> --quit-after 120
## and fails when the engine reports, at exit, leaked ObjectDB instances
## ("ObjectDB instances were leaked at exit") or resources still in use
## ("resources still in use at exit"), or a script error, or the page never
## printed. Cause of the leak this guards (s5 ring): the ring built the real
## Senses (a Node) and never freed it; the ring now frees every Node it
## builds (Ring.close / release) and the view closes the ring on exit.
## Negative control: tests/integration/support/leaky_main.gd leaves one Node
## unfreed, and the same detector must flag it.
## The child gets its OWN profile (APPDATA / LOCALAPPDATA / XDG_* pointed at a
## fresh folder under this test's user://), so whatever the app writes under
## user:// (the fly brain's seed, ...) never lands in the real profile. It
## runs at 30 fps for 300 frames (~10 s), long enough for several 1 s ticks.

const LEAK_MARKS: PackedStringArray = ["leaked at exit", "still in use at exit"]
const PROFILE: String = "user://clean_exit_profile"
const ENV_KEYS: PackedStringArray = ["APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"]
const MIN_TICKS: int = 3

var failed: bool = false


func _initialize() -> void:
	var project: String = ProjectSettings.globalize_path("res://")
	var control: Dictionary = _run(["--headless", "--path", project, "-s",
		"res://tests/integration/support/leaky_main.gd"])
	check(not _leaks(control.text).is_empty(), "control: a run that leaves a Node unfreed is caught %s" % str(_leaks(control.text)))

	var app: Dictionary = _run(["--headless", "--path", project, "--max-fps", "30", "--quit-after", "300"])
	check(app.code == 0, "the app scene exits with code 0 (got %d)" % int(app.code))
	var pages: int = String(app.text).count("01 | X: ")
	check(pages >= MIN_TICKS, "the app ticked page 01 at least %d times (%d)" % [MIN_TICKS, pages])
	var found: PackedStringArray = _leaks(app.text)
	check(found.is_empty(), "the app's run leaks nothing at exit %s" % str(found))
	check(not String(app.text).contains("SCRIPT ERROR") and not String(app.text).contains("Parse Error"),
		"and raised no script error")
	quit(1 if failed else 0)


func _run(args: PackedStringArray) -> Dictionary:
	_remove_tree(ProjectSettings.globalize_path(PROFILE))
	var profile: String = ProjectSettings.globalize_path(PROFILE)
	DirAccess.make_dir_recursive_absolute(profile.path_join("roaming"))
	DirAccess.make_dir_recursive_absolute(profile.path_join("local"))
	var saved: Dictionary = {}
	for key in ENV_KEYS:
		saved[key] = OS.get_environment(key)
	OS.set_environment("APPDATA", profile.path_join("roaming"))
	OS.set_environment("LOCALAPPDATA", profile.path_join("local"))
	OS.set_environment("XDG_DATA_HOME", profile.path_join("roaming"))
	OS.set_environment("XDG_CONFIG_HOME", profile.path_join("roaming"))
	OS.set_environment("XDG_CACHE_HOME", profile.path_join("local"))
	var out: Array = []
	var code: int = OS.execute(OS.get_executable_path(), args, out, true)
	for key in ENV_KEYS:
		if String(saved[key]) == "":
			OS.unset_environment(key)
		else:
			OS.set_environment(key, String(saved[key]))
	_remove_tree(profile)
	var text: String = ""
	for chunk in out:
		text += String(chunk)
	return {"code": code, "text": text}


func _remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for f in dir.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	for d in dir.get_directories():
		_remove_tree(path.path_join(d))
	DirAccess.remove_absolute(path)


func _leaks(text: String) -> PackedStringArray:
	var hits: PackedStringArray = PackedStringArray()
	for raw: String in text.split("\n"):
		for mark: String in LEAK_MARKS:
			if raw.contains(mark):
				hits.append(raw.strip_edges())
	return hits


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
