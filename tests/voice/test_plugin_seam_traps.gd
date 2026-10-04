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
##      sits behind a bypass of the real singleton, read from the object it is
##      called on and the control flow before it (a stand-in `_override` in
##      the same condition, or an `if <object> == Engine.get_singleton(...)`
##      that returns first), so only a script stand-in is ever reflected on.
##      Fixtures show a guarded plugin call is refused (site_problem).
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
##   c. the manifest packaged inside the APK carries it for each turned-on
##      plugin (tests/android/test_android_manifest.gd);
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
				var why := site_problem(lines, i)
				if why != "":
					unbypassed.append("%s:%d %s (%s)" % [path, i + 1, line.strip_edges(), why])
	check(guarded.is_empty(), "no script guards a plugin-only method with has_method(\"...\") %s" % str(guarded))
	check(unbypassed.is_empty(), "every has_method(<variable>) beside a plugin singleton bypasses the real singleton (%d sites) %s" % [var_sites, str(unbypassed)])
	if not ambiguous.is_empty():
		print("INFO: names a plugin and a script both define, guarded on a script object: %s" % str(ambiguous))
	# The checker itself catches the trap (a fixture line).
	var bad_line := "\tif ix.has_method(\"q6_state\"):"
	var hit := re_lit.search(bad_line)
	check(hit != null and plugin_methods.has(hit.get_string(1)) and not script_defined.has(hit.get_string(1)),
		"the check catches a has_method(\"q6_state\") guard (a fixture line)")
	_site_fixtures()


## Why the has_method(<variable>) at lines[i] can reach the real plugin
## singleton, or "" when it cannot. The check reads the object has_method is
## called on and the control flow before it, not just nearby words:
##   - no receiver (the script's own has_method): a script, never the singleton;
##   - a receiver that is an expression (a call, an index): refused, it may be
##     Engine.get_singleton(...) itself;
##   - a receiver assigned straight from Engine.get_singleton: refused;
##   - `_override != null and` earlier in the same condition: only a stand-in
##     is reflected on (the condition short-circuits for the real singleton);
##   - an `if ... <receiver> == Engine.get_singleton(...)` at the same depth,
##     shortly before, whose body starts with `return`, and no new value given
##     to the receiver in between: the real singleton has left the function.
static func site_problem(lines: PackedStringArray, i: int) -> String:
	var line := lines[i]
	var re_call := RegEx.create_from_string("has_method\\(\\s*[A-Za-z_]")
	var text := "\n".join(lines)
	for m in re_call.search_all(line):
		var prefix := line.substr(0, m.get_start()).strip_edges(false, true)
		if not prefix.ends_with("."):
			continue  # the script's own has_method
		var before := prefix.substr(0, prefix.length() - 1).strip_edges(false, true)
		var rm := RegEx.create_from_string("([A-Za-z_]\\w*)$").search(before)
		if rm == null or (rm.get_start() > 0 and ".)]".contains(before[rm.get_start() - 1])):
			return "has_method on an expression, which may be the singleton itself"
		var recv := rm.get_string(1)
		if prefix.contains("_override != null and"):
			continue
		if _left_before(lines, i, recv):
			continue
		if RegEx.create_from_string("(?m)\\b%s\\s*:?=\\s*Engine\\.get_singleton\\(" % recv).search(text) != null:
			return "%s is assigned from Engine.get_singleton and nothing sends it away first" % recv
		return "nothing before it sends the real singleton away from %s.has_method" % recv
	return ""


static func _indent(line: String) -> int:
	var n := 0
	while n < line.length() and (line[n] == "\t" or line[n] == " "):
		n += 1
	return n


## True when, within six lines before lines[i] and at its depth, an
## `if ... recv == Engine.get_singleton(...)` returns, and recv is not given a
## new value between that `if` and lines[i].
static func _left_before(lines: PackedStringArray, i: int, recv: String) -> bool:
	var depth := _indent(lines[i])
	var re_if := RegEx.create_from_string(
		"^\\s*if\\b.*(\\b%s\\s*==\\s*Engine\\.get_singleton\\(|Engine\\.get_singleton\\([^)]*\\)\\s*==\\s*%s\\b)" % [recv, recv])
	var re_set := RegEx.create_from_string("^\\s*(var\\s+)?%s\\s*:?=[^=]" % recv)
	for j in range(i - 1, maxi(-1, i - 7), -1):
		var l := lines[j]
		if l.strip_edges() == "" or l.strip_edges().begins_with("#"):
			continue
		if _indent(l) < depth:
			return false  # left the block the call sits in
		if _indent(l) == depth and re_set.search(l) != null:
			return false
		if _indent(l) == depth and re_if.search(l) != null:
			for k in range(j + 1, i):
				var body := lines[k]
				if body.strip_edges() == "" or body.strip_edges().begins_with("#"):
					continue
				return _indent(body) > depth and body.strip_edges().begins_with("return")
			return false
	return false


## The checker on fixtures: the guards the scripts really use pass; a guarded
## plugin call that only stands near Engine.get_singleton is refused.
func _site_fixtures() -> void:
	var ok_override := PackedStringArray([
		"func _call(method: String) -> Variant:",
		"\tvar got: Object = plugin()",
		"\tif _override != null and not got.has_method(method):",
		"\t\treturn null"])
	check(site_problem(ok_override, 2) == "", "fixture: `_override != null and not got.has_method(m)` is a bypass")
	var ok_compare := PackedStringArray([
		"func has(node: Object, method: String) -> bool:",
		"\tif Engine.has_singleton(\"IxMnn\") and node == Engine.get_singleton(\"IxMnn\"):",
		"\t\treturn true",
		"\treturn node.has_method(method)"])
	check(site_problem(ok_compare, 3) == "", "fixture: the real singleton returns before node.has_method(m): a bypass")
	var guarded := PackedStringArray([
		"func ask(method: String) -> Variant:",
		"\tvar ix := Engine.get_singleton(\"IxMnn\")",
		"\tif ix.has_method(method):",
		"\t\treturn ix.call(method)"])
	check(site_problem(guarded, 2) != "",
		"fixture: `ix := Engine.get_singleton(...)` then `if ix.has_method(m)` is refused (the guarded plugin call): %s" % site_problem(guarded, 2))
	var direct := PackedStringArray([
		"func ask(method: String) -> bool:",
		"\treturn Engine.get_singleton(\"IxMnn\").has_method(method)"])
	check(site_problem(direct, 1) != "", "fixture: Engine.get_singleton(...).has_method(m) is refused")
	var no_return := PackedStringArray([
		"func has(node: Object, method: String) -> bool:",
		"\tif Engine.has_singleton(\"IxMnn\") and node == Engine.get_singleton(\"IxMnn\"):",
		"\t\tprint(\"the real one\")",
		"\treturn node.has_method(method)"])
	check(site_problem(no_return, 3) != "", "fixture: a singleton comparison whose branch does not return is refused")
	var other := PackedStringArray([
		"func has(node: Object, other: Object, method: String) -> bool:",
		"\tif other == Engine.get_singleton(\"IxMnn\"):",
		"\t\treturn true",
		"\treturn node.has_method(method)"])
	check(site_problem(other, 3) != "", "fixture: comparing another object with the singleton is refused")
	var reassigned := PackedStringArray([
		"func has(node: Object, method: String) -> bool:",
		"\tif node == Engine.get_singleton(\"IxMnn\"):",
		"\t\treturn true",
		"\tnode = _pick()",
		"\treturn node.has_method(method)"])
	check(site_problem(reassigned, 4) != "", "fixture: a receiver given a new value after the bypass is refused")
	var window_only := PackedStringArray([
		"func ask(node: Object, method: String) -> bool:",
		"\tvar name := str(Engine.get_singleton(\"IxMnn\"))",
		"\tprint(name)",
		"\treturn node.has_method(method)"])
	check(site_problem(window_only, 3) != "",
		"fixture: Engine.get_singleton( merely nearby is not a bypass (the old window rule passed this)")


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
