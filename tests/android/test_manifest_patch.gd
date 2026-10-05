extends SceneTree
## ONE ACTIVITY IN ONE TASK, PATCHED BEFORE EVERY EXPORT (build-order step
## B2, slice 2). Port of the first prototype's tests/android_manifest_smoke.gd.
##
## Hexy opened again from recents while the old copy is still closing must not
## die. The first prototype died on a dead Vulkan surface from two activity
## instances on the Fold; launchMode singleTask and a full configChanges list
## fixed it through 10 home-and-resume cycles (ix64-hexy docs/ROADMAP.md lines
## 4618 to 4662). Godot 4.7.1's template ships singleInstancePerTask, and the
## file the export reads (android/build/src/main/AndroidManifest.xml) is
## git-ignored and reset by a template reinstall. So:
##   1. the tracked tool (tools/patch_android_manifest.py) is run on a copy of
##      the 4.7.1 template's own manifest (tests/android/fixtures/), checked,
##      and run again to prove it changes nothing the second time;
##   2. the live template is checked whenever this machine has one installed.
## Whether a relaunch really survives is the phones' half (slice 3: ten
## relaunches from recents on the A22).

const TOOL := "res://tools/patch_android_manifest.py"
const FIXTURE := "res://tests/android/fixtures/godot_4.7.1_template_AndroidManifest.xml"
const LIVE := "res://android/build/src/main/AndroidManifest.xml"
const AndroidXml := preload("res://tests/android/support/android_xml.gd")
## The copy the tool patches lives in this test's own scratch folder (a new
## folder under the system temp folder, removed at the end), never in the Godot
## user folder, which is the real profile outside the gate.
const Scratch := preload("res://tests/support/scratch.gd")
const TOKENS: PackedStringArray = ["screenSize", "smallestScreenSize", "screenLayout",
	"density", "orientation", "uiMode", "keyboard", "keyboardHidden", "navigation"]

var _fails := 0
var _checks := 0


func check(ok: bool, what: String) -> void:
	_checks += 1
	if ok:
		print("PASS: ", what)
	else:
		_fails += 1
		print("FAIL: ", what)


func _initialize() -> void:
	print("\n--- MANIFEST PATCH (B2) ---")
	_on_the_template_copy()
	_live()
	print("--- %d checks, %d failures ---" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)


## {launchMode, configChanges tokens, taskAffinity?, alias launchMode?} of a manifest.
func _activity(text: String) -> Dictionary:
	var els := AndroidXml.elements(text)
	var out := {"count": 0, "mode": "", "tokens": PackedStringArray(), "affinity": false, "alias_mode": false}
	for e in AndroidXml.find(els, "application/activity"):
		var a: Dictionary = (e as Dictionary)["attrs"]
		if String(a.get("android:name", "")) == ".GodotApp":
			out["count"] = int(out["count"]) + 1
			out["mode"] = String(a.get("android:launchMode", ""))
			out["tokens"] = String(a.get("android:configChanges", "")).split("|")
			out["affinity"] = a.has("android:taskAffinity")
	for e in AndroidXml.find(els, "application/activity-alias"):
		out["alias_mode"] = bool(out["alias_mode"]) or ((e as Dictionary)["attrs"] as Dictionary).has("android:launchMode")
	return out


func _python() -> String:
	for exe in ["python", "python3"]:
		var out: Array = []
		if OS.execute(exe, ["--version"], out, true) == 0:
			return exe
	return ""


func _on_the_template_copy() -> void:
	print("--- the tool on a copy of the 4.7.1 template's manifest ---")
	check(FileAccess.file_exists(TOOL), "tools/patch_android_manifest.py is in the tree")
	var original := FileAccess.get_file_as_string(FIXTURE)
	var before := _activity(original)
	check(int(before["count"]) == 1 and String(before["mode"]) == "singleInstancePerTask",
		"the template as shipped: one GodotApp activity, launchMode %s (the one that allows a second instance)" % before["mode"])
	var py := _python()
	check(py != "", "a python is on PATH to run the tool")
	if py == "":
		return
	var dir := Scratch.make("manifest_patch")
	check(dir != "" and Scratch.outside_user_folder(dir),
		"the copy goes in a new scratch folder outside the Godot user folder (%s)" % dir)
	if dir == "":
		return
	var copy := dir.path_join("AndroidManifest.xml")
	var f := FileAccess.open(copy, FileAccess.WRITE)
	f.store_string(original)
	f.close()
	var out: Array = []
	var code := OS.execute(py, [ProjectSettings.globalize_path(TOOL), "--manifest", copy], out, true)
	print("  ", "\n  ".join(PackedStringArray(out)).strip_edges())
	check(code == 0, "the tool exits 0 on the template's manifest")
	var patched := FileAccess.get_file_as_string(copy)
	var after := _activity(patched)
	check(int(after["count"]) == 1, "still exactly one GodotApp activity")
	check(String(after["mode"]) == "singleTask", "launchMode is singleTask: one instance, one task")
	for t in TOKENS:
		check((after["tokens"] as PackedStringArray).has(t), "configChanges carries %s (a fold or a turn is a resize)" % t)
	check(not bool(after["affinity"]), "no taskAffinity: the default affinity is the single task")
	check(not bool(after["alias_mode"]), "no launchMode on the launcher alias, where it would do nothing")
	# Only the activity element changed.
	var re := RegEx.create_from_string("(?s)<activity\\b[^>]*android:name=\"\\.GodotApp\"[^>]*>")
	var rest_before := re.sub(original.trim_prefix("\ufeff"), "", true)
	var rest_after := re.sub(patched.trim_prefix("\ufeff"), "", true)
	# (pv2) ...and the datatransport removal block, checked on its own below.
	var block := RegEx.create_from_string("(?s)[ \\t]*<!-- hexy: no usage-log upload [^\\n]*\\n.*?<!-- /hexy: no usage-log upload -->\\n")
	rest_after = block.sub(rest_after, "", true)
	check(rest_before == rest_after, "nothing outside the GodotApp activity element and the removal block changed")
	_upload_removals(patched)
	out.clear()
	code = OS.execute(py, [ProjectSettings.globalize_path(TOOL), "--manifest", copy], out, true)
	check(code == 0 and FileAccess.get_file_as_string(copy) == patched, "a second run changes nothing (idempotent)")
	# A manifest whose activity changed shape is refused, not half-patched.
	var broken := original.replace("android:name=\".GodotApp\"", "android:name=\".SomethingElse\"")
	f = FileAccess.open(copy, FileAccess.WRITE)
	f.store_string(broken)
	f.close()
	out.clear()
	code = OS.execute(py, [ProjectSettings.globalize_path(TOOL), "--manifest", copy], out, true)
	check(code != 0, "a manifest with no GodotApp activity is refused (exit %d)" % code)
	check(Scratch.remove(dir), "the scratch folder is removed again (%s)" % dir)


# ── (pv2) nothing sent to Google ────────────────────────────────────────────
## MediaPipe's datatransport (its usage-log upload to Google): the tool marks
## its three components tools:node="remove" inside <application>, once, so
## the manifest merger drops them and with TransportBackendDiscovery the CCT
## backend's registration meta-data. tests/android/test_android_manifest.gd
## holds the built APK to their absence.
const UPLOAD_REMOVED: Dictionary = {
	"com.google.android.datatransport.runtime.backends.TransportBackendDiscovery": "service",
	"com.google.android.datatransport.runtime.scheduling.jobscheduling.JobInfoSchedulerService": "service",
	"com.google.android.datatransport.runtime.scheduling.jobscheduling.AlarmManagerSchedulerBroadcastReceiver": "receiver",
}


func _upload_removals(text: String) -> void:
	var els := AndroidXml.elements(text)
	for nm in UPLOAD_REMOVED:
		var kind := String(UPLOAD_REMOVED[nm])
		var n := 0
		for e in AndroidXml.find(els, "application/" + kind):
			var a: Dictionary = (e as Dictionary)["attrs"]
			if String(a.get("android:name", "")) == nm and String(a.get("tools:node", "")) == "remove":
				n += 1
		check(n == 1, "(pv2) the patched manifest removes %s %s once, inside <application> (%d)" % [kind, nm.get_slice(".", nm.get_slice_count(".") - 1), n])


func _live() -> void:
	print("--- the manifest the export reads ---")
	if not FileAccess.file_exists(LIVE):
		print("SKIP: no android build template installed on this machine (tools/android/export_apk.sh installs and patches it)")
		return
	var a := _activity(FileAccess.get_file_as_string(LIVE))
	check(String(a["mode"]) == "singleTask", "the installed template's GodotApp is singleTask")
	for t in TOKENS:
		check((a["tokens"] as PackedStringArray).has(t), "the installed template handles %s itself" % t)
	# (pv2) the installed template carries the datatransport removals too.
	_upload_removals(FileAccess.get_file_as_string(LIVE))
