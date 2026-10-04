extends SceneTree
## OWN TEST (build-order step B3; AC-P1d, its single-requester half): ONLY THE
## SHELL'S allow_all ASKS THE OS FOR A PERMISSION. A code scan:
##   - no script under scripts/, ui/, addons/ or scenes/ names
##     request_permission / request_permissions in code (comments are words,
##     not calls), except scripts/integration/actions.gd, where the one
##     literal is the OS seam `os_request` and `os_request` is called only in
##     the body of _allow_all;
##   - no script calls a native requester of a turned-on plugin (IxMnn's
##     mic_permission and sensor_capture_request_permission ask Android
##     themselves): their native requests stay unreachable;
##   - the Kotlin of the turned-on plugins holds exactly the native requests
##     this table names, and IxLoc (coarse place, B3) holds none: it only
##     checks its grant;
##   - negative controls prove each detector fires.

const Plugins = preload("res://tests/android/support/plugin_sources.gd")

const ROOTS: PackedStringArray = ["res://scripts", "res://ui", "res://addons", "res://scenes"]
const SHELL: String = "res://scripts/integration/actions.gd"
const REQUESTER_FUNC: String = "_allow_all"
## GDScript-callable doors to a native permission request (plugin -> names).
const NATIVE_DOORS: Dictionary = {"ixmnn": ["mic_permission", "sensor_capture_request_permission"]}
## How many `requestPermissions(` each turned-on plugin's Kotlin holds, and
## behind which door (none reachable: no script calls the door).
const NATIVE_REQUESTS: Dictionary = {
	"ixmnn": {"IxMnn.kt": 1, "SensorCapture.kt": 1},
	"ixloc": {},
	"ixmesh": {"IxMesh.kt": 1},
}

var failed: bool = false


func _initialize() -> void:
	_controls()
	var files: PackedStringArray = PackedStringArray()
	for r in ROOTS:
		_walk(r, files)
	check(files.size() > 50 and files.has(SHELL), "scanned %d scripts, the shell's actions among them" % files.size())
	var bad: PackedStringArray = PackedStringArray()
	var doors: PackedStringArray = PackedStringArray()
	for f in files:
		var text: String = FileAccess.get_file_as_string(f)
		bad.append_array(_requests(f, text))
		doors.append_array(_door_calls(f, text))
	check(bad.is_empty(), "only the shell's allow_all asks the OS for a permission %s" % str(bad))
	check(doors.is_empty(), "no script calls a plugin's native permission request %s" % str(doors))
	var shell: String = FileAccess.get_file_as_string(SHELL)
	check(_calls_in(shell, "os_request.call(") == PackedStringArray([REQUESTER_FUNC]),
		"actions.gd calls its OS request in %s and nowhere else %s" % [REQUESTER_FUNC, str(_calls_in(shell, "os_request.call("))])
	_native()
	quit(1 if failed else 0)


## Lines of `text` (path `f`) that name a permission request in code.
static func _requests(f: String, text: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var lines: PackedStringArray = text.split("\n")
	for i in range(lines.size()):
		var code: String = _code(lines[i])
		if not code.contains("request_permission"):
			continue
		if f == SHELL and code.contains("var os_request: Callable = Callable(OS, \"request_permissions\")"):
			continue
		out.append("%s:%d" % [f, i + 1])
	return out


## Lines of `text` that call a native requester door.
static func _door_calls(f: String, text: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var lines: PackedStringArray = text.split("\n")
	for i in range(lines.size()):
		var code: String = _code(lines[i])
		for m in NATIVE_DOORS:
			for door in NATIVE_DOORS[m]:
				var re: RegEx = RegEx.create_from_string("(\\.|\")%s(\\(|\")" % String(door))
				if re.search(code) != null:
					out.append("%s:%d %s" % [f, i + 1, String(door)])
	return out


## The functions whose bodies contain `needle` (in code).
static func _calls_in(text: String, needle: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var current: String = ""
	for line in text.split("\n"):
		if line.begins_with("func ") or line.begins_with("static func "):
			current = line.split("func ", true, 1)[1].split("(")[0]
		elif line != "" and not line.begins_with("\t") and not line.begins_with("#") and not line.begins_with(" "):
			current = ""
		if _code(line).contains(needle) and not out.has(current):
			out.append(current)
	return out


## A line without its comment (a # outside a string).
static func _code(line: String) -> String:
	var in_str: bool = false
	var q: String = ""
	for i in range(line.length()):
		var c: String = line[i]
		if in_str:
			if c == "\\":
				continue
			if c == q:
				in_str = false
		elif c == "\"" or c == "'":
			in_str = true
			q = c
		elif c == "#":
			return line.substr(0, i)
	return line


func _native() -> void:
	var on: PackedStringArray = Plugins.enabled()
	check(on.has("ixloc"), "coarse place's plugin is turned on (B3)")
	for m in on:
		var want: Dictionary = NATIVE_REQUESTS.get(m, {})
		var got: Dictionary = {}
		var files: PackedStringArray = PackedStringArray()
		_walk_kt("res://android_plugin/%s/src/main" % m, files)
		for f in files:
			var n: int = FileAccess.get_file_as_string(f).count("requestPermissions(")
			if n > 0:
				got[f.get_file()] = n
		check(got == want, "%s: the Kotlin's native requests are exactly %s (%s)" % [m, str(want), str(got)])


func _controls() -> void:
	check(not _requests("res://scripts/x.gd", "\tOS.request_permission(\"CAMERA\")").is_empty(),
		"control: a request in another script is caught")
	check(not _requests("res://ui/x.gd", "\tvar c := Callable(OS, \"request_permissions\")").is_empty(),
		"control: a request named through a Callable is caught")
	check(_requests("res://scripts/x.gd", "## only the shell calls OS.request_permissions()").is_empty(),
		"control: a comment is words, not a call")
	check(not _door_calls("res://scripts/x.gd", "\tplugin.call(\"mic_permission\")").is_empty()
		and not _door_calls("res://scripts/x.gd", "\tixmnn.sensor_capture_request_permission(id)").is_empty(),
		"control: a call to a native requester door is caught")
	var shell: String = "func a() -> void:\n\tos_request.call()\n\n\nfunc _allow_all() -> Dictionary:\n\tos_request.call()\n"
	check(_calls_in(shell, "os_request.call(") == PackedStringArray(["a", "_allow_all"]),
		"control: a second caller of the OS request is caught")


func _walk(dir_path: String, found: PackedStringArray) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	for sub in dir.get_directories():
		if not sub.begins_with("."):
			_walk(dir_path.path_join(sub), found)
	for f in dir.get_files():
		if f.ends_with(".gd"):
			found.append(dir_path.path_join(f))


func _walk_kt(dir_path: String, found: PackedStringArray) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	for sub in dir.get_directories():
		_walk_kt(dir_path.path_join(sub), found)
	for f in dir.get_files():
		if f.ends_with(".kt"):
			found.append(dir_path.path_join(f))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
