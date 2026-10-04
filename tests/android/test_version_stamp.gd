extends SceneTree
## THE VERSION NAMES THE COMMIT (build-order step B2, slice 2).
##
## project.godot read config/version="0.0.0" for every build, so a phone could
## not say which build it ran. tools/android/stamp_version.py stamps each export
## with the commit (versionName <base>+<sha>, versionCode = commits behind
## HEAD) and puts both tracked files back byte for byte afterwards;
## tools/android/install_apk.sh reads the installed versionName back over adb
## and refuses an install whose version or install time did not change.
## Here: the stamp on a fixture tree, the restore, the refusal of a second
## stamp, and that the committed files carry no stamp.

const TOOL := "res://tools/android/stamp_version.py"
## The fixture tree (and the stamp's backup the tool writes in it) lives in this
## test's own scratch folder (a new folder under the system temp folder, removed
## at the end), never in the Godot user folder, which is the real profile
## outside the gate.
const Scratch := preload("res://tests/support/scratch.gd")

var _fails := 0
var _checks := 0
var _py := ""


func check(ok: bool, what: String) -> void:
	_checks += 1
	if ok:
		print("PASS: ", what)
	else:
		_fails += 1
		print("FAIL: ", what)


func _initialize() -> void:
	print("\n--- VERSION STAMP (B2) ---")
	for exe in ["python", "python3"]:
		var o: Array = []
		if OS.execute(exe, ["--version"], o, true) == 0:
			_py = exe
			break
	check(_py != "", "a python is on PATH to run the stamp")
	_committed()
	if _py != "":
		_fixture()
		_this_tree()
	print("--- %d checks, %d failures ---" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)


func _run(args: PackedStringArray) -> Array:
	var out: Array = []
	var full := PackedStringArray([ProjectSettings.globalize_path(TOOL)])
	full.append_array(args)
	var code := OS.execute(_py, full, out, true)
	return [code, "\n".join(PackedStringArray(out)).strip_edges()]


## What is committed carries no stamp: the base version, an empty preset name.
func _committed() -> void:
	var version := String(ProjectSettings.get_setting("application/config/version", ""))
	check(version != "" and version != "0.0.0" and not version.contains("+"),
		"project.godot config/version is a plain base (%s), not 0.0.0 and not a stamp" % version)
	var cfg := ConfigFile.new()
	check(cfg.load("res://export_presets.cfg") == OK, "export_presets.cfg loads")
	check(String(cfg.get_value("preset.0.options", "version/name", "x")) == "",
		"export_presets.cfg version/name is empty, so the APK's name falls back to the stamped config/version")
	check(bool(cfg.get_value("preset.0.options", "gradle_build/use_gradle_build", false)),
		"export_presets.cfg turns the Gradle build on (the plugins need it)")
	check(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://build/android/stamp-backup"))
			or DirAccess.get_files_at("res://build/android/stamp-backup").is_empty(),
		"no stamp is left applied in this tree")


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _fixture() -> void:
	var root := Scratch.make("version_stamp")
	check(root != "" and Scratch.outside_user_folder(root),
		"the fixture tree goes in a new scratch folder outside the Godot user folder (%s)" % root)
	if root == "":
		return
	var project := "; fixture\n[application]\n\nconfig/name=\"Hexy\"\nconfig/version=\"0.1.0\"\n"
	var presets := "[preset.0.options]\n\nversion/code=1\nversion/name=\"\"\npackage/unique_name=\"app.ix64.hexy.port\"\n"
	_write(root.path_join("project.godot"), project)
	_write(root.path_join("export_presets.cfg"), presets)
	var r := _run(PackedStringArray(["apply", "--root", root, "--sha", "345da1dabcde", "--count", "212", "--dirty", "0"]))
	check(int(r[0]) == 0 and String(r[1]) == "0.1.0+345da1dabcde 212", "apply prints the stamp: %s" % r[1])
	var stamped_p := FileAccess.get_file_as_string(root.path_join("project.godot"))
	var stamped_e := FileAccess.get_file_as_string(root.path_join("export_presets.cfg"))
	check(stamped_p.contains("config/version=\"0.1.0+345da1dabcde\""), "config/version names the commit")
	check(stamped_e.contains("version/code=212"), "version/code is the commit count")
	check(stamped_e.contains("version/name=\"\""), "version/name stays empty (it falls back to config/version)")
	r = _run(PackedStringArray(["apply", "--root", root, "--sha", "ffffffffffff", "--count", "213"]))
	check(int(r[0]) != 0, "a second stamp over a stamped tree is refused")
	r = _run(PackedStringArray(["restore", "--root", root]))
	check(int(r[0]) == 0, "restore exits 0")
	check(FileAccess.get_file_as_string(root.path_join("project.godot")) == project
			and FileAccess.get_file_as_string(root.path_join("export_presets.cfg")) == presets,
		"restore puts both files back byte for byte")
	r = _run(PackedStringArray(["apply", "--root", root, "--sha", "345da1dabcde", "--count", "212", "--dirty", "1"]))
	check(String(r[1]).begins_with("0.1.0+345da1dabcde.dirty"), "a tree with uncommitted changes says so: %s" % r[1])
	_run(PackedStringArray(["restore", "--root", root]))
	# A preset that names its own version would hide the stamp: refused.
	_write(root.path_join("export_presets.cfg"), presets.replace("version/name=\"\"", "version/name=\"0.1.0-port\""))
	r = _run(PackedStringArray(["apply", "--root", root, "--sha", "345da1dabcde", "--count", "212"]))
	check(int(r[0]) != 0, "a preset with its own version/name is refused (it would hide the commit)")
	_run(PackedStringArray(["restore", "--root", root]))
	check(Scratch.remove(root), "the scratch folder, with the stamp's backup folder in it, is removed again (%s)" % root)


## On this tree, describe names HEAD.
func _this_tree() -> void:
	var out: Array = []
	var code := OS.execute("git", ["-C", ProjectSettings.globalize_path("res://"), "rev-parse", "--short=12", "HEAD"], out, true)
	if code != 0:
		print("SKIP: this tree is not a git checkout; describe needs one")
		return
	var sha := String(out[0]).strip_edges()
	var r := _run(PackedStringArray(["describe"]))
	check(int(r[0]) == 0 and String(r[1]).contains("+" + sha), "describe on this tree names HEAD %s: %s" % [sha, r[1]])
