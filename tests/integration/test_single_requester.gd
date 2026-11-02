extends SceneTree
## OWN TEST (build-order step B3; AC-P1d, its single-requester half): ONLY THE
## SHELL'S allow_all ASKS THE OS FOR A PERMISSION. A code scan:
##   - no script under scripts/, ui/, addons/ or scenes/ names
##     request_permission / request_permissions in code (comments are words,
##     not calls), except scripts/integration/actions.gd, where the one
##     literal is the OS seam `os_request` and `os_request` is called only in
##     the body of _allow_all;
##   - THE KOTLIN TOO: no file of a turned-on plugin asks Android for a
##     permission (requestPermissions(, ActivityCompat's, an
##     ActivityResultContracts request, Godot's PermissionsUtil requests; a
##     comment is words, not a call). IxMnn's permission doors (mic_permission,
##     sensor_capture_request_permission) and IxLoc (coarse place) only check
##     the grant, so nothing a script calls can raise a second dialog. A
##     plugin turned on later (ixmesh, step B6, still asks itself) must route
##     its permissions through Allow all before it passes here;
##   - negative controls prove each detector fires.

const Plugins = preload("res://tests/android/support/plugin_sources.gd")
const Actions = preload("res://scripts/integration/actions.gd")

const ROOTS: PackedStringArray = ["res://scripts", "res://ui", "res://addons", "res://scenes"]
const SHELL: String = "res://scripts/integration/actions.gd"
const REQUESTER_FUNC: String = "_allow_all"
## Android's ways to raise a permission dialog from Kotlin or Java.
## (pv2) `requestPermissions?\(` takes the singular too: Godot's own
## `godot.requestPermission(Manifest.permission.CAMERA)`, the call the
## original's IxVoice, IxBody and IxFinder made and pv1 removed by hand.
const KT_REQUEST: String = "requestPermissions?\\s*\\(|ActivityResultContracts\\.Request(Multiple)?Permissions?\\b|PermissionsUtil\\.request"

var failed: bool = false


func _initialize() -> void:
	_controls()
	var files: PackedStringArray = PackedStringArray()
	for r in ROOTS:
		_walk(r, files)
	check(files.size() > 50 and files.has(SHELL), "scanned %d scripts, the shell's actions among them" % files.size())
	var bad: PackedStringArray = PackedStringArray()
	for f in files:
		var text: String = FileAccess.get_file_as_string(f)
		bad.append_array(_requests(f, text))
	check(bad.is_empty(), "only the shell's allow_all asks the OS for a permission %s" % str(bad))
	var shell: String = FileAccess.get_file_as_string(SHELL)
	check(_calls_in(shell, "os_request.call(") == PackedStringArray([REQUESTER_FUNC]),
		"actions.gd calls its OS request in %s and nowhere else %s" % [REQUESTER_FUNC, str(_calls_in(shell, "os_request.call("))])
	_native()
	quit(1 if failed else 0)


## Lines of `text` (path `f`) that name a permission request in code: the
## name called or quoted. MainLoop's on_request_permissions_result is the
## answer, heard, not a request.
static func _requests(f: String, text: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var re: RegEx = RegEx.create_from_string("\\brequest_permissions?\\s*[(\"']")
	var lines: PackedStringArray = text.split("\n")
	for i in range(lines.size()):
		var code: String = _code(lines[i])
		if re.search(code) == null:
			continue
		if f == SHELL and code.contains("var os_request: Callable = Callable(OS, \"request_permissions\")"):
			continue
		# (gd6, build 750) its one-permission twin, called only from _allow_all (the loc card)
		if f == SHELL and code.contains("var os_request_one: Callable = Callable(OS, \"request_permission\")"):
			continue
		out.append("%s:%d" % [f, i + 1])
	return out


## Lines of Kotlin `text` (path `f`) that ask Android for a permission. A
## `//` comment and a KDoc or block-comment line are words, not calls.
static func _kt_requests(f: String, text: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var re: RegEx = RegEx.create_from_string(KT_REQUEST)
	var lines: PackedStringArray = text.split("\n")
	for i in range(lines.size()):
		var code: String = lines[i]
		var t: String = code.strip_edges()
		if t.begins_with("*") or t.begins_with("/*"):
			continue
		var c: int = code.find("//")
		if c >= 0:
			code = code.substr(0, c)
		if re.search(code) != null:
			out.append("%s:%d" % [f.get_file(), i + 1])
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
	var actions: String = FileAccess.get_file_as_string(SHELL)
	check(Actions.DECLARED.get("notifications", "") == "android.permission.POST_NOTIFICATIONS",
		"Allow all reads the parsed notification permission entry in DECLARED")
	check(on.has("ixmnn") and on.has("ixloc"), "the microphone's and coarse place's plugins are turned on (%s)" % str(on))
	for m in on:
		var files: PackedStringArray = PackedStringArray()
		_walk_kt("res://android_plugin/%s/src/main" % m, files)
		var asks: PackedStringArray = PackedStringArray()
		for f in files:
			asks.append_array(_kt_requests(f, FileAccess.get_file_as_string(f)))
		check(not files.is_empty() and asks.is_empty(),
			"%s: none of its %d Kotlin files asks Android for a permission %s" % [m, files.size(), str(asks)])
	# The doors a script can call only read the grant.
	var mnn: String = FileAccess.get_file_as_string("res://android_plugin/ixmnn/src/main/kotlin/com/ix64/hexy/mnn/IxMnn.kt")
	var mic_door: String = _kt_body(mnn, "fun mic_permission(")
	check(mic_door.contains("checkSelfPermission(Manifest.permission.RECORD_AUDIO)") and _kt_requests("IxMnn.kt", mic_door).is_empty(),
		"IxMnn.mic_permission reads the microphone's grant and asks nothing")
	check(_kt_body(mnn, "fun sensor_capture_request_permission(") != "",
		"IxMnn.sensor_capture_request_permission is still a door (a grant check, by the scan above)")


## The text of the Kotlin member that starts with `header`, up to the next
## member at the same indent ("" when there is none).
static func _kt_body(src: String, header: String) -> String:
	var at: int = src.find(header)
	if at < 0:
		return ""
	var re: RegEx = RegEx.create_from_string("\\n\\t(@UsedByGodot|override fun|fun |private fun|/\\*\\*)")
	var next: RegExMatch = re.search(src, at + header.length())
	return src.substr(at, (next.get_start() if next != null else src.length()) - at)


func _controls() -> void:
	check(not _requests("res://scripts/x.gd", "\tOS.request_permission(\"CAMERA\")").is_empty(),
		"control: a request in another script is caught")
	check(not _requests("res://ui/x.gd", "\tvar c := Callable(OS, \"request_permissions\")").is_empty(),
		"control: a request named through a Callable is caught")
	check(_requests("res://scripts/x.gd", "## only the shell calls OS.request_permissions()").is_empty(),
		"control: a comment is words, not a call")
	check(not _requests("res://scripts/x.gd", "\tOS.call(\"request_permission\", \"CAMERA\")").is_empty()
		and not _requests("res://scripts/x.gd", "\tOS.request_permissions ()").is_empty(),
		"control: a request by name through call(), or with a space, is caught")
	check(_requests("res://scripts/x.gd", "\tloop.on_request_permissions_result.connect(answer)").is_empty(),
		"control: hearing the answers (on_request_permissions_result) is not a request")
	check(not _kt_requests("x.kt", "\t\t\t\tact.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 7)").is_empty()
		and not _kt_requests("x.kt", "        activity.runOnUiThread { activity.requestPermissions(arrayOf(permission), requestCode) }").is_empty(),
		"control: an Activity's requestPermissions in Kotlin is caught")
	check(not _kt_requests("x.kt", "\t\tActivityCompat.requestPermissions(activity, missing, PERMISSION_REQUEST_CODE)").is_empty()
		and not _kt_requests("x.kt", "\tval ask = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { }").is_empty()
		and not _kt_requests("x.kt", "\tval one = registerForActivityResult(ActivityResultContracts.RequestPermission()) { }").is_empty()
		and not _kt_requests("x.kt", "\tPermissionsUtil.requestPermission(\"RECORD_AUDIO\", activity)").is_empty(),
		"control: ActivityCompat, ActivityResultContracts and Godot's PermissionsUtil requests are caught")
	# (pv2) the original's three calls, verbatim, and the singular with a space.
	check(not _kt_requests("x.kt", "\t\t\tgodot.requestPermission(Manifest.permission.CAMERA)").is_empty()
		and not _kt_requests("x.kt", "\t\t\tgodot.requestPermission(Manifest.permission.RECORD_AUDIO)").is_empty()
		and not _kt_requests("x.kt", "\t\t\tgodot.requestPermission (Manifest.permission.CAMERA)").is_empty(),
		"(pv2) control: Godot's godot.requestPermission( (singular) in Kotlin is caught")
	check(_kt_requests("x.kt", "\t\t// godot.requestPermission(Manifest.permission.CAMERA)").is_empty()
		and _kt_requests("x.kt", "\tfun onMainRequestPermissionsResult(requestCode: Int) {").is_empty(),
		"(pv2) control: the singular in a comment, and the result callback, are not requests")
	check(_kt_requests("x.kt", "\t\t// act.requestPermissions(arrayOf(p), 7)").is_empty()
		and _kt_requests("x.kt", "\t * the dialog came from requestPermissions(...)").is_empty()
		and _kt_requests("x.kt", "\toverride fun onMainRequestPermissionsResult(").is_empty(),
		"control: a comment, a KDoc line and the result callback are not requests")
	var door: String = "\t@UsedByGodot\n\tfun mic_permission(): String {\n\t\tact.requestPermissions(x, 1)\n\t}\n\n\t@UsedByGodot\n\tfun other() {}\n"
	check(_kt_body(door, "fun mic_permission(").contains("requestPermissions(") and not _kt_body(door, "fun mic_permission(").contains("fun other"),
		"control: a door's body is read up to the next member")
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
