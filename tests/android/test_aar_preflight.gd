extends SceneTree
## AN AAR OLDER THAN ITS SOURCE STOPS THE EXPORT (build-order step B2,
## slice 2). tools/preflight_aars.py runs before every export
## (tools/android/export_apk.sh) and exits nonzero when a staged plugin AAR
## is older than its Kotlin, C++ or build file, missing, or stamped with a
## version the Kotlin does not declare. Here it runs on a fixture tree, so the
## gate proves the refusal with no Gradle and no phone.

const TOOL := "res://tools/preflight_aars.py"
## The fixture tree lives in this test's own scratch folder (a new folder under
## the system temp folder, removed at the end), never in the Godot user folder,
## which is the real profile outside the gate.
const Scratch := preload("res://tests/support/scratch.gd")

var _fails := 0
var _checks := 0
var _py := ""
var _root := ""


func check(ok: bool, what: String) -> void:
	_checks += 1
	if ok:
		print("PASS: ", what)
	else:
		_fails += 1
		print("FAIL: ", what)


func _initialize() -> void:
	print("\n--- AAR PREFLIGHT (B2) ---")
	for exe in ["python", "python3"]:
		var o: Array = []
		if OS.execute(exe, ["--version"], o, true) == 0:
			_py = exe
			break
	check(_py != "", "a python is on PATH to run the preflight")
	check(FileAccess.file_exists(TOOL), "tools/preflight_aars.py is in the tree")
	if _py != "":
		_run_cases()
	print("--- %d checks, %d failures ---" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)


func _write(rel: String, text: String) -> void:
	var path := _root.path_join(rel)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


## Exit code and output of the preflight on the fixture tree.
func _preflight(args: PackedStringArray) -> Array:
	var out: Array = []
	var full := PackedStringArray([ProjectSettings.globalize_path(TOOL), "--root", _root])
	full.append_array(args)
	var code := OS.execute(_py, full, out, true)
	return [code, "\n".join(PackedStringArray(out))]


func _stage_aars(version: String) -> void:
	_write("addons/ixmnn/bin/debug/ixmnn-debug.aar", "aar")
	_write("addons/ixmnn/bin/release/ixmnn-release.aar", "aar")
	_write("addons/ixmnn/bin/VERSION", version + "\n")


func _run_cases() -> void:
	_root = Scratch.make("aar_preflight")
	check(_root != "" and Scratch.outside_user_folder(_root),
		"the fixture tree goes in a new scratch folder outside the Godot user folder (%s)" % _root)
	if _root == "":
		return
	_write("project.godot", "[editor_plugins]\n\nenabled=PackedStringArray(\"res://addons/ixmnn/plugin.cfg\")\n")
	_write("android_plugin/ixmnn/build.gradle.kts", "// fixture\n")
	_write("android_plugin/ixmnn/src/main/kotlin/IxMnn.kt", "const val PLUGIN_VERSION = \"ixmnn/10\"\n")
	# The real export plugin: its _get_android_libraries names the files the
	# export loads, so the fixture checks exactly what an export would.
	_write("addons/ixmnn/export_plugin.gd",
		FileAccess.get_file_as_string("res://addons/ixmnn/export_plugin.gd"))

	var r := _preflight(PackedStringArray())
	check(int(r[0]) != 0 and String(r[1]).contains("NO AAR STAGED"), "no staged AAR: refused, naming it")

	OS.delay_msec(1100)
	_stage_aars("ixmnn/10")
	r = _preflight(PackedStringArray())
	check(int(r[0]) == 0, "AARs newer than every source and stamped ixmnn/10: the export may go on")

	OS.delay_msec(1100)
	_write("android_plugin/ixmnn/src/main/kotlin/IxMnn.kt", "const val PLUGIN_VERSION = \"ixmnn/10\"\n// edited\n")
	r = _preflight(PackedStringArray())
	check(int(r[0]) != 0 and String(r[1]).contains("STALE") and String(r[1]).contains("IxMnn.kt"),
		"the Kotlin edited after the AAR was built: refused, naming the file")

	OS.delay_msec(1100)
	_stage_aars("ixmnn/10")
	r = _preflight(PackedStringArray())
	check(int(r[0]) == 0, "rebuilt: accepted again")

	OS.delay_msec(1100)
	_write("android_plugin/ixmnn/src/main/cpp/ffbrain.cpp", "// native step edited\n")
	r = _preflight(PackedStringArray())
	check(int(r[0]) != 0 and String(r[1]).contains("ffbrain.cpp"), "the C++ edited after the AAR: refused too")

	OS.delay_msec(1100)
	_stage_aars("ixmnn/8")
	r = _preflight(PackedStringArray())
	check(int(r[0]) != 0 and String(r[1]).contains("ixmnn/8"), "a stamp that is not the Kotlin's version: refused")

	# The exact file the export plugin loads is checked, not the first .aar in
	# the folder: a stale ixmnn-debug.aar beside a newer unrelated AAR whose
	# name sorts first (aaa-other.aar) is still refused, naming the shipped file.
	OS.delay_msec(1100)
	_stage_aars("ixmnn/10")
	OS.delay_msec(1100)
	_write("android_plugin/ixmnn/src/main/kotlin/IxMnn.kt", "const val PLUGIN_VERSION = \"ixmnn/10\"\n// edited again\n")
	OS.delay_msec(1100)
	_write("addons/ixmnn/bin/debug/aaa-other.aar", "a newer, unrelated aar")
	_write("addons/ixmnn/bin/release/aaa-other.aar", "a newer, unrelated aar")
	r = _preflight(PackedStringArray())
	check(int(r[0]) != 0 and String(r[1]).contains("ixmnn-debug.aar") and String(r[1]).contains("STALE"),
		"a stale shipped ixmnn-debug.aar beside a newer unrelated aaa-other.aar: refused, naming the shipped file")
	DirAccess.remove_absolute(_root.path_join("addons/ixmnn/bin/debug/ixmnn-debug.aar"))
	r = _preflight(PackedStringArray())
	check(int(r[0]) != 0 and String(r[1]).contains("NO AAR STAGED") and String(r[1]).contains("ixmnn-debug.aar"),
		"the shipped AAR missing while another .aar sits in the folder: refused, naming ixmnn-debug.aar")
	DirAccess.remove_absolute(_root.path_join("addons/ixmnn/bin/debug/aaa-other.aar"))
	DirAccess.remove_absolute(_root.path_join("addons/ixmnn/bin/release/aaa-other.aar"))
	var plugin_gd := _root.path_join("addons/ixmnn/export_plugin.gd")
	var real_plugin := FileAccess.get_file_as_string(plugin_gd)
	_write("addons/ixmnn/export_plugin.gd", "extends EditorPlugin\n")
	_stage_aars("ixmnn/10")
	r = _preflight(PackedStringArray())
	check(int(r[0]) != 0 and String(r[1]).contains("names no debug AAR"),
		"an export plugin that names no AAR: refused (nothing to hold the build to)")
	_write("addons/ixmnn/export_plugin.gd", real_plugin)

	_stage_aars("ixmnn/10")
	OS.delay_msec(1100)
	_write("android_plugin/settings.gradle.kts", "// a shared build file\n")
	r = _preflight(PackedStringArray())
	check(int(r[0]) != 0, "a shared build file edited after the AAR: refused (every AAR is built with it)")

	# Off plugins are not checked by default, and are with --all.
	OS.delay_msec(1100)
	_stage_aars("ixmnn/10")
	_write("android_plugin/ixloc/src/main/kotlin/IxLoc.kt", "const val PLUGIN_VERSION = \"ixloc/1\"\n")
	_write("addons/ixloc/export_plugin.gd",
		FileAccess.get_file_as_string("res://addons/ixloc/export_plugin.gd"))
	r = _preflight(PackedStringArray())
	check(int(r[0]) == 0, "a plugin project.godot keeps off (ixloc, no AAR) does not stop the export")
	r = _preflight(PackedStringArray(["--all"]))
	check(int(r[0]) != 0 and String(r[1]).contains("ixloc"), "--all checks every module and names ixloc")
	check(Scratch.remove(_root), "the scratch folder is removed again (%s)" % _root)
