extends SceneTree
## THE MERGED MANIFEST, READ BY ATTRIBUTE (build-order step B2, slice 2; its
## half of AC-P1d; the single-requester half lands in B3, the whole check in
## B13).
##
## The rule (contracts.json invariants.permissions.manifest): every permission
## in the final, merged Android manifest that raises a system dialog maps to a
## reader that ships in this build, and the reverse; the normal permissions are
## exactly the named allow-list; each permission is declared in exactly one
## place; no maxSdkVersion caps one; never activity recognition, background
## location, storage or HIGH_SAMPLING_RATE_SENSORS; no foreground service and
## no notifications until B13. What "ships" means is read, not restated: a
## plugin ships when project.godot turns it on (ixmnn from B2, ixloc from B3,
## ixmesh from B6), so this test moves with the steps without an edit.
##
## And one activity in one task: the GodotApp activity is singleTask with the
## full configChanges list (tools/patch_android_manifest.py), so a relaunch
## from recents while the old copy closes cannot build a second instance.
##
## TWO HALVES.
##   1. The source half runs everywhere, in the gate: where each permission is
##      declared, with which attributes, and what the turned-on plugins add.
##   2. The merged half reads the manifest of the APK that was built. It runs
##      when this machine has one (build/android/merged_manifest.xml, written
##      by tools/android/export_apk.sh, or HEXY_MERGED_MANIFEST); the export
##      script runs this file with HEXY_REQUIRE_MERGED=1, where an absent
##      manifest is a FAIL, not a skip. In the gate, absent is a SKIP line.

const AndroidXml := preload("res://tests/android/support/android_xml.gd")
const Plugins := preload("res://tests/android/support/plugin_sources.gd")

const DEFAULT_MERGED := "res://build/android/merged_manifest.xml"
const AP := "android.permission."

## Every permission Hexy may ask for, the reader that needs it and the one
## place it is declared. plugin "" = no plugin, the app itself.
## dialog = it raises a system dialog (a "dangerous" permission).
const READERS: Dictionary = {
	"android.permission.RECORD_AUDIO": {"dialog": true, "plugin": "ixmnn",
		"declared_in": "export_presets.cfg",
		"reader": "the microphone, during a sound skill or a shared act (ixmnn AudioCapture, D34)"},
	"android.permission.INTERNET": {"dialog": false, "plugin": "",
		"declared_in": "export_presets.cfg",
		"reader": "the model's one download (D40)"},
	"android.permission.ACCESS_COARSE_LOCATION": {"dialog": true, "plugin": "ixloc",
		"declared_in": "addons/ixloc/export_plugin.gd", "reader": "coarse place (D33)"},
	"android.permission.BLUETOOTH_ADVERTISE": {"dialog": true, "plugin": "ixmesh",
		"declared_in": "addons/ixmesh/export_plugin.gd", "reader": "the mesh (D35)"},
	"android.permission.BLUETOOTH_CONNECT": {"dialog": true, "plugin": "ixmesh",
		"declared_in": "addons/ixmesh/export_plugin.gd", "reader": "the mesh (D35)"},
	"android.permission.BLUETOOTH_SCAN": {"dialog": true, "plugin": "ixmesh",
		"declared_in": "addons/ixmesh/export_plugin.gd", "reader": "the mesh (D35)",
		"flags": "neverForLocation"},
	"android.permission.NEARBY_WIFI_DEVICES": {"dialog": true, "plugin": "ixmesh",
		"declared_in": "addons/ixmesh/export_plugin.gd", "reader": "the mesh (D35)",
		"flags": "neverForLocation"},
	"android.permission.ACCESS_WIFI_STATE": {"dialog": false, "plugin": "ixmesh",
		"declared_in": "addons/ixmesh/export_plugin.gd", "reader": "the mesh (D35)"},
	"android.permission.CHANGE_WIFI_STATE": {"dialog": false, "plugin": "ixmesh",
		"declared_in": "addons/ixmesh/export_plugin.gd", "reader": "the mesh (D35)"},
}

## Never in Hexy's manifest, with the reason.
const NEVER: Dictionary = {
	"android.permission.ACTIVITY_RECOGNITION": "no reader of the step sensors ships",
	"android.permission.ACCESS_BACKGROUND_LOCATION": "never: background location",
	"android.permission.ACCESS_FINE_LOCATION": "coarse place only (D33)",
	"android.permission.READ_EXTERNAL_STORAGE": "never: storage (a song is picked with the phone's file picker)",
	"android.permission.WRITE_EXTERNAL_STORAGE": "never: storage",
	"android.permission.MANAGE_EXTERNAL_STORAGE": "never: storage",
	"android.permission.READ_MEDIA_AUDIO": "never: storage",
	"android.permission.READ_MEDIA_IMAGES": "never: storage",
	"android.permission.READ_MEDIA_VIDEO": "never: storage",
	"android.permission.HIGH_SAMPLING_RATE_SENSORS": "no reader samples above 200 Hz",
}

## Not yet: the step that ships the reader adds the permission and a row in
## READERS with it.
const LATER: Dictionary = {
	"android.permission.POST_NOTIFICATIONS": "B13",
	"android.permission.FOREGROUND_SERVICE": "B13",
	"android.permission.FOREGROUND_SERVICE_MICROPHONE": "B13",
	"android.permission.FOREGROUND_SERVICE_LOCATION": "B13",
	"android.permission.FOREGROUND_SERVICE_CONNECTED_DEVICE": "B13",
	"android.permission.FOREGROUND_SERVICE_DATA_SYNC": "B13",
	"android.permission.FOREGROUND_SERVICE_HEALTH": "B13",
	"android.permission.CAMERA": "B11",
	"android.permission.VIBRATE": "B5",
}

const CONFIG_TOKENS: PackedStringArray = ["screenSize", "smallestScreenSize",
	"screenLayout", "density", "orientation", "uiMode", "keyboard",
	"keyboardHidden", "navigation"]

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
	print("\n--- ANDROID MANIFEST (B2) ---")
	var on := Plugins.enabled()
	print("plugins turned on in project.godot: %s" % str(on))
	_source_half(on)
	_checker_catches_what_it_should(on)
	_merged_half(on)
	print("--- %d checks, %d failures ---" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)


## The permissions the shipped readers need, given which plugins are on.
static func expected(on: PackedStringArray) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for p in READERS:
		var plugin := String((READERS[p] as Dictionary)["plugin"])
		if plugin == "" or on.has(plugin):
			out.append(p)
	out.sort()
	return out


# ── 1. the source half ────────────────────────────────────────────────────
func _source_half(on: PackedStringArray) -> void:
	print("--- where each permission is declared ---")
	check(on.has("ixmnn"), "ixmnn is turned on (B2 ships the model, the brain's native step and the microphone)")
	check(not on.has("ixloc"), "ixloc stays off until B3 ships coarse place")
	check(not on.has("ixmesh"), "ixmesh stays off until B6 ships the mesh")
	for m in on:
		check(FileAccess.file_exists("res://addons/%s/plugin.cfg" % m)
				and FileAccess.file_exists("res://android_plugin/%s/build.gradle.kts" % m),
			"%s: turned on, and its add-on and its source are in the tree" % m)

	var decl := Plugins.declarations()
	for p in decl:
		var where: Array = decl[p]
		var sources: PackedStringArray = PackedStringArray()
		for w in where:
			sources.append(String((w as Dictionary)["source"]))
		check(where.size() == 1, "%s is declared in exactly one place %s" % [p.trim_prefix(AP), str(sources)])
		for w in where:
			var attrs: Dictionary = (w as Dictionary)["attrs"]
			check(not attrs.has("android:maxSdkVersion"),
				"%s in %s carries no maxSdkVersion" % [p.trim_prefix(AP), String((w as Dictionary)["source"])])
		var module := String(((where[0] as Dictionary)).get("module", ""))
		var ships := module == "" or on.has(module)
		if not ships:
			print("INFO: %s is declared by %s, which is off: it does not reach the manifest" % [p.trim_prefix(AP), sources[0]])
			continue
		check(not NEVER.has(p), "%s is not a never-permission%s" % [p.trim_prefix(AP),
			"" if not NEVER.has(p) else " (" + String(NEVER[p]) + ")"])
		check(not LATER.has(p), "%s is not one whose reader comes later%s" % [p.trim_prefix(AP),
			"" if not LATER.has(p) else " (step " + String(LATER[p]) + ")"])
		check(READERS.has(p), "%s has a reader in this build" % p.trim_prefix(AP))
		if READERS.has(p):
			var rule: Dictionary = READERS[p]
			check(sources[0] == String(rule["declared_in"]),
				"%s is declared where its rule says (%s)" % [p.trim_prefix(AP), String(rule["declared_in"])])
			var reader_plugin := String(rule["plugin"])
			check(reader_plugin == "" or on.has(reader_plugin),
				"%s: its reader (%s) ships" % [p.trim_prefix(AP),
					"the app itself" if reader_plugin == "" else "plugin " + reader_plugin])
	# The reverse at the source: every reader that ships has its permission declared.
	for p in expected(on):
		check(decl.has(p), "%s (%s) is declared for its shipped reader" % [p.trim_prefix(AP),
			String((READERS[p] as Dictionary)["reader"])])


# ── 1b. the checker refuses what it should (fixtures, no APK needed) ─────────
func _checker_catches_what_it_should(on: PackedStringArray) -> void:
	print("--- the merged-manifest checker on fixtures ---")
	var good := _fixture(on, "", "")
	check(_merged_problems(good, on).is_empty(), "a manifest with exactly the shipped readers' permissions passes: %s" % str(_merged_problems(good, on)))
	var capped := _fixture(on, "<uses-permission android:name=\"android.permission.INTERNET\" android:maxSdkVersion=\"32\" />", "INTERNET")
	check(_has(_merged_problems(capped, on), "maxSdkVersion"), "a maxSdkVersion on a permission is refused")
	var extra := _fixture(on, "<uses-permission android:name=\"android.permission.ACTIVITY_RECOGNITION\" />", "")
	check(_has(_merged_problems(extra, on), "ACTIVITY_RECOGNITION"), "a permission with no shipped reader is refused (activity recognition)")
	var fg := _fixture(on, "<uses-permission android:name=\"android.permission.FOREGROUND_SERVICE\" />", "")
	check(_has(_merged_problems(fg, on), "FOREGROUND_SERVICE"), "a foreground-service permission is refused until B13")
	var missing := _fixture(on, "", "RECORD_AUDIO")
	check(_has(_merged_problems(missing, on), "RECORD_AUDIO"), "a shipped reader whose permission is missing is refused (the reverse)")
	var per_task := _fixture(on, "", "").replace("android:launchMode=\"singleTask\"", "android:launchMode=\"singleInstancePerTask\"")
	check(_has(_merged_problems(per_task, on), "launchMode"), "the template's singleInstancePerTask is refused")
	var no_meta := _fixture(on, "", "").replace(Plugins.META_PREFIX + "IxMnn", "org.example.not.a.plugin")
	if on.has("ixmnn"):
		check(_has(_merged_problems(no_meta, on), "meta-data"), "a turned-on plugin missing its meta-data line is refused")
	var service := _fixture(on, "", "").replace("</application>",
		"<service android:name=\"x.Mic\" android:foregroundServiceType=\"microphone\" /></application>")
	check(_has(_merged_problems(service, on), "service"), "a foreground service element is refused until B13")


static func _has(problems: PackedStringArray, needle: String) -> bool:
	for p in problems:
		if p.contains(needle):
			return true
	return false


## A merged manifest as the build would write it for `on`: the expected
## permissions (minus `drop`), plus `extra`, the patched activity and the
## turned-on plugins' meta-data.
func _fixture(on: PackedStringArray, extra: String, drop: String) -> String:
	var perms := ""
	for p in expected(on):
		if drop != "" and p == AP + drop:
			continue
		var flags := String((READERS[p] as Dictionary).get("flags", ""))
		perms += "<uses-permission android:name=\"%s\"%s />\n" % [p,
			"" if flags == "" else " android:usesPermissionFlags=\"%s\"" % flags]
	var meta := ""
	for m in on:
		var info := Plugins.describe(m)
		meta += "<meta-data android:name=\"%s%s\" android:value=\"%s\" />\n" % [Plugins.META_PREFIX,
			info["singleton"], info["init_class"]]
	return """<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="app.ix64.hexy.port"
	android:versionCode="7" android:versionName="0.1.0+abc">
%s%s
<permission android:name="app.ix64.hexy.port.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION" android:protectionLevel="signature" />
<uses-permission android:name="app.ix64.hexy.port.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION" />
<application>
<activity android:name="com.godot.game.GodotApp" android:launchMode="singleTask" android:exported="false"
	android:configChanges="layoutDirection|locale|orientation|keyboardHidden|screenSize|smallestScreenSize|density|keyboard|navigation|screenLayout|uiMode" />
<activity-alias android:name="com.godot.game.GodotAppLauncher" android:targetActivity="com.godot.game.GodotApp" android:exported="true">
<intent-filter><action android:name="android.intent.action.MAIN" /><category android:name="android.intent.category.LAUNCHER" /></intent-filter>
</activity-alias>
%s</application>
</manifest>""" % [perms, extra, meta]


## Everything wrong with a merged manifest, one line each; empty = it passes.
static func _merged_problems(text: String, on: PackedStringArray) -> PackedStringArray:
	var bad: PackedStringArray = PackedStringArray()
	var els := AndroidXml.elements(text)
	if els.is_empty():
		bad.append("the merged manifest is not readable XML")
		return bad
	var root: Dictionary = els[0]
	var package := String((root["attrs"] as Dictionary).get("package", ""))
	# App-defined permissions: only signature-level ones the app itself declares
	# (androidx.core's DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION): no dialog, no reach.
	var own_signature: Dictionary = {}
	for e in AndroidXml.find(els, "manifest/permission"):
		var a: Dictionary = (e as Dictionary)["attrs"]
		if String(a.get("android:protectionLevel", "")) == "signature":
			own_signature[String(a.get("android:name", ""))] = true
	var perms := AndroidXml.permissions(els)
	var want := expected(on)
	for p in perms:
		var list: Array = perms[p]
		if list.size() != 1:
			bad.append("%s appears %d times" % [p, list.size()])
		for attrs in list:
			var a: Dictionary = attrs
			if a.has("android:maxSdkVersion"):
				bad.append("%s carries maxSdkVersion=%s, which caps it for every newer phone" % [p, String(a["android:maxSdkVersion"])])
			if String(a.get("__element", "")) == "uses-permission-sdk-23":
				bad.append("%s is declared as uses-permission-sdk-23" % p)
		if not String(p).begins_with(AP):
			if not own_signature.has(p) or (package != "" and not String(p).begins_with(package + ".")):
				bad.append("%s is not an Android permission nor the app's own signature permission" % p)
			continue
		if NEVER.has(p):
			bad.append("%s is never allowed (%s)" % [p, String(NEVER[p])])
		elif LATER.has(p):
			bad.append("%s has no reader before step %s" % [p, String(LATER[p])])
		elif not want.has(p):
			bad.append("%s has no reader in this build" % p)
		elif (READERS[p] as Dictionary).has("flags"):
			var flags := String(((list[0] as Dictionary)).get("android:usesPermissionFlags", ""))
			if not flags.contains(String((READERS[p] as Dictionary)["flags"])):
				bad.append("%s lacks usesPermissionFlags=%s" % [p, String((READERS[p] as Dictionary)["flags"])])
	for p in want:
		if not perms.has(p):
			bad.append("%s is missing: its reader (%s) ships" % [p, String((READERS[p] as Dictionary)["reader"])])
	# One activity in one task.
	var activities := AndroidXml.find(els, "application/activity")
	var godot_app: Array = []
	for e in activities:
		var a: Dictionary = (e as Dictionary)["attrs"]
		if String(a.get("android:name", "")).ends_with(".GodotApp"):
			godot_app.append(a)
		if a.has("android:taskAffinity"):
			bad.append("activity %s sets a taskAffinity" % String(a.get("android:name", "")))
		var mode := String(a.get("android:launchMode", ""))
		if mode == "singleInstance" or mode == "singleInstancePerTask":
			bad.append("activity %s has launchMode %s" % [String(a.get("android:name", "")), mode])
	if godot_app.size() != 1:
		bad.append("expected one GodotApp activity, found %d" % godot_app.size())
	else:
		var a: Dictionary = godot_app[0]
		if String(a.get("android:launchMode", "")) != "singleTask":
			bad.append("GodotApp launchMode is %s, not singleTask" % String(a.get("android:launchMode", "(none)")))
		var tokens := String(a.get("android:configChanges", "")).split("|")
		for t in CONFIG_TOKENS:
			if not tokens.has(t):
				bad.append("GodotApp configChanges lacks %s" % t)
	for e in AndroidXml.find(els, "application/activity-alias"):
		if ((e as Dictionary)["attrs"] as Dictionary).has("android:launchMode"):
			bad.append("the launcher alias carries a launchMode, where it does nothing")
	# No foreground service before B13.
	for e in AndroidXml.find(els, "application/service"):
		var a: Dictionary = (e as Dictionary)["attrs"]
		if a.has("android:foregroundServiceType"):
			bad.append("service %s is a foreground service (%s) before B13" % [String(a.get("android:name", "")), String(a["android:foregroundServiceType"])])
	# The plugins: the meta-data line of each one turned on, and of no other.
	for m in Plugins.MODULES:
		var info := Plugins.describe(m)
		var value := Plugins.meta_value(text, String(info["singleton"]))
		if on.has(m) and value != String(info["init_class"]):
			bad.append("%s is turned on but its meta-data line %s%s is %s" % [m, Plugins.META_PREFIX,
				info["singleton"], "missing" if value == "" else "wrong (" + value + ")"])
		if not on.has(m) and value != "":
			bad.append("%s is off but its meta-data line is in the manifest" % m)
	return bad


# ── 2. the merged half ────────────────────────────────────────────────────
func _merged_half(on: PackedStringArray) -> void:
	print("--- the merged manifest of the built APK ---")
	var path := OS.get_environment("HEXY_MERGED_MANIFEST")
	if path == "":
		path = DEFAULT_MERGED
	var required := OS.get_environment("HEXY_REQUIRE_MERGED") == "1"
	if not FileAccess.file_exists(path):
		if required:
			check(false, "a merged manifest exists at %s (HEXY_REQUIRE_MERGED=1)" % path)
		else:
			print("SKIP: no merged manifest at %s on this machine; tools/android/export_apk.sh runs this file against the APK it builds" % path)
		return
	print("reading %s" % path)
	var text := FileAccess.get_file_as_string(path)
	var problems := _merged_problems(text, on)
	for p in problems:
		print("  problem: ", p)
	check(problems.is_empty(), "the merged manifest has exactly the shipped readers' permissions, one activity in one task, no foreground service and the turned-on plugins' meta-data (%d problems)" % problems.size())
	var perms := AndroidXml.permissions(AndroidXml.elements(text))
	var names: Array = perms.keys()
	names.sort()
	print("  permissions in the merged manifest: %s" % str(names))
	var want_version := OS.get_environment("HEXY_EXPECT_VERSION")
	if want_version != "":
		var root: Dictionary = AndroidXml.elements(text)[0]
		check(String((root["attrs"] as Dictionary).get("android:versionName", "")) == want_version,
			"the merged manifest's versionName is the stamped %s" % want_version)
