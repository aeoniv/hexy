extends SceneTree
## THE TWO PLUGIN TRAPS (build-order step B2, slice 2), for the three plugins
## the port builds (ixmnn, ixmesh, ixloc).
##
## TRAP 1 -- has_method() is always FALSE for a plugin's methods. A
## JNISingleton answers has_method false for every @UsedByGodot method it owns
## (ix64-hexy android_plugin/README.md lines 243 to 248), so a call guarded by
## it never happens on the device it was written for, and the desktop fallback
## runs silently. Checked in the source:
##   a. no script asks has_method("<m>") for a method name only a plugin owns
##      (read from the Kotlin's @UsedByGodot functions, never restated);
##   b. every has_method(<variable>) in a file that reaches a plugin singleton
##      sits behind a bypass of the real singleton (a stand-in `_override`, or
##      a comparison with Engine.get_singleton), so only a script stand-in is
##      ever reflected on.
## A plugin method name that a script also defines (embed, release, ...) is
## ambiguous by name alone; those are listed, and the per-plugin seam tests
## (tests/voice/test_ixmnn_seam_smoke.gd) pin their callers.
##
## TRAP 2 -- a plugin without its meta-data line falls back silently: the AAR
## ships, Godot's registry never sees it, Engine.has_singleton() is false and
## the caller runs without it (README.md lines 252 to 257). So the line is
## checked at every hop it must survive:
##   a. the module's own manifest names org.godotengine.plugin.v2.<Name> with
##      the init class, and <Name> is what getPluginName() answers;
##   b. the staged AAR's manifest carries it (when this machine built one;
##      HEXY_REQUIRE_BUILD=1, set by tools/android/export_apk.sh, makes an
##      absent AAR of a turned-on plugin a FAIL);
##   c. the merged manifest of the APK carries it for each turned-on plugin
##      (tests/android/test_android_manifest.gd);
##   d. ON THE PHONE, the singleton answers: Engine.has_singleton(<Name>) and
##      its plugin_version() is the version the Kotlin declares. That half
##      needs the installed APK and is build-order slice 3's device run; this
##      file prints SKIP for it.

const Plugins := preload("res://tests/android/support/plugin_sources.gd")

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
	print("\n--- PLUGIN SEAM TRAPS (B2) ---")
	var infos: Dictionary = {}
	for m in Plugins.MODULES:
		infos[m] = Plugins.describe(m)
	_trap_has_method(infos)
	_trap_meta_data(infos)
	_on_the_phone(infos)
	print("--- %d checks, %d failures ---" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)


## Every .gd under the roots, path -> lines.
func _scripts(roots: PackedStringArray) -> Dictionary:
	var out: Dictionary = {}
	var todo: Array = Array(roots)
	while not todo.is_empty():
		var dir := String(todo.pop_back())
		var d := DirAccess.open(dir)
		if d == null:
			continue
		for sub in d.get_directories():
			todo.append(dir + "/" + sub)
		for f in d.get_files():
			if f.ends_with(".gd"):
				out[dir + "/" + f] = FileAccess.get_file_as_string(dir + "/" + f).split("\n")
	return out


func _trap_has_method(infos: Dictionary) -> void:
	print("--- trap 1: no has_method() guard around a plugin call ---")
	var plugin_methods: Dictionary = {}
	for m in infos:
		var info: Dictionary = infos[m]
		check((info["methods"] as PackedStringArray).size() > 0,
			"%s: its @UsedByGodot methods are read from the Kotlin (%d)" % [m, (info["methods"] as PackedStringArray).size()])
		for name in (info["methods"] as PackedStringArray):
			plugin_methods[name] = m
	var scripts := _scripts(PackedStringArray(["res://scripts", "res://addons"]))
	# Method names a script also defines are ambiguous by name alone.
	var script_defined: Dictionary = {}
	var re_func := RegEx.create_from_string("^\\s*(?:static\\s+)?func\\s+(\\w+)")
	for path in scripts:
		for line in (scripts[path] as PackedStringArray):
			var f := re_func.search(line)
			if f != null:
				script_defined[f.get_string(1)] = true
	var re_lit := RegEx.create_from_string("has_method\\(\"(\\w+)\"\\)")
	var re_var := RegEx.create_from_string("has_method\\(\\s*[A-Za-z_]")
	var guarded: PackedStringArray = PackedStringArray()
	var ambiguous: PackedStringArray = PackedStringArray()
	var unbypassed: PackedStringArray = PackedStringArray()
	var var_sites := 0
	for path in scripts:
		var lines: PackedStringArray = scripts[path]
		var text := "\n".join(lines)
		var reaches_plugin := text.contains("Engine.get_singleton(") or text.contains("Engine.has_singleton(")
		for i in lines.size():
			var line := lines[i]
			if line.strip_edges().begins_with("#"):
				continue
			for m in re_lit.search_all(line):
				var name := m.get_string(1)
				if not plugin_methods.has(name):
					continue
				if script_defined.has(name):
					ambiguous.append("%s:%d %s" % [path, i + 1, name])
				else:
					guarded.append("%s:%d has_method(\"%s\") (%s)" % [path, i + 1, name, plugin_methods[name]])
			if reaches_plugin and re_var.search(line) != null:
				var_sites += 1
				var window := ""
				for k in range(maxi(0, i - 3), i + 1):
					window += lines[k] + "\n"
				if not (window.contains("_override != null") or window.contains("Engine.get_singleton(")):
					unbypassed.append("%s:%d %s" % [path, i + 1, line.strip_edges()])
	check(guarded.is_empty(), "no script guards a plugin-only method with has_method(\"...\") %s" % str(guarded))
	check(unbypassed.is_empty(), "every has_method(<variable>) beside a plugin singleton bypasses the real singleton (%d sites) %s" % [var_sites, str(unbypassed)])
	if not ambiguous.is_empty():
		print("INFO: names a plugin and a script both define, guarded on a script object: %s" % str(ambiguous))
	# The checker itself catches the trap (a fixture line).
	var bad_line := "\tif ix.has_method(\"q6_state\"):"
	var hit := re_lit.search(bad_line)
	check(hit != null and plugin_methods.has(hit.get_string(1)) and not script_defined.has(hit.get_string(1)),
		"the check catches a has_method(\"q6_state\") guard (a fixture line)")


func _trap_meta_data(infos: Dictionary) -> void:
	print("--- trap 2: a plugin without its meta-data line ---")
	var on := Plugins.enabled()
	var require_build := OS.get_environment("HEXY_REQUIRE_BUILD") == "1"
	for m in infos:
		var info: Dictionary = infos[m]
		var singleton := String(info["singleton"])
		check(singleton != "" and String(info["init_class"]) != "" and String(info["version"]) != "",
			"%s: getPluginName() %s, init class %s, PLUGIN_VERSION %s" % [m, singleton, info["init_class"], info["version"]])
		var src := FileAccess.get_file_as_string(String(info["manifest_path"]))
		check(Plugins.meta_value(src, singleton) == String(info["init_class"]),
			"%s: its own manifest names %s%s = %s" % [m, Plugins.META_PREFIX, singleton, info["init_class"]])
		var stamp := FileAccess.get_file_as_string("res://addons/%s/bin/VERSION" % m).strip_edges()
		check(stamp == String(info["version"]), "%s: addons/%s/bin/VERSION (%s) is the Kotlin's %s" % [m, m, stamp, info["version"]])
		for flavour in ["debug", "release"]:
			var aar := Plugins.aar_manifest(m, flavour)
			if aar == "":
				if require_build and on.has(m):
					check(false, "%s/%s: a staged AAR exists (the plugin is turned on and HEXY_REQUIRE_BUILD=1)" % [m, flavour])
				else:
					print("SKIP: %s/%s: no staged AAR on this machine (bash tools/android/build_plugins.sh builds it)" % [m, flavour])
				continue
			check(Plugins.meta_value(aar, singleton) == String(info["init_class"]),
				"%s/%s: the staged AAR's manifest carries the meta-data line" % [m, flavour])
	# The check itself fails a manifest whose line is gone (a fixture).
	var ixmnn: Dictionary = infos["ixmnn"]
	var stripped := FileAccess.get_file_as_string(String(ixmnn["manifest_path"])).replace(
		Plugins.META_PREFIX + String(ixmnn["singleton"]), "org.example.removed")
	check(Plugins.meta_value(stripped, String(ixmnn["singleton"])) == "",
		"a manifest with the meta-data line removed is read as missing (fixture)")


func _on_the_phone(_infos: Dictionary) -> void:
	# tests/ and android_plugin/ are not exported, so this file cannot run on
	# the phone; the half that asks the installed app's singletons is slice 3's
	# device run (build-order B2), not this desktop file.
	print("SKIP: the singleton-answers half needs the APK on a phone (B2 slice 3); this desktop run checks the meta-data line at every hop the build makes")
