extends SceneTree
## THE OFFLINE RULE (this repo's own test, not a frozen one).
##
## Hexy is offline first: ModelFetch (scripts/logic/voice/model_fetch.gd) may
## download only because a person asked (a tap on "download the pack"). It must
## never run at boot, on a timer, from wire() or from any other unprompted path.
## The rule is written in the header of scripts/integration/hand_ins.gd.
##
## WHAT THIS CHECKS: every .gd under res://scripts except model_fetch.gd itself
## is scanned as TEXT. A line (comments stripped) that calls `ensure(` or
## `ensure_all(` must sit inside a function whose NAME marks a user action:
## it contains one of USER_ACTION_WORDS (e.g. `_on_download_pressed`,
## `_on_fetch_tapped`, `user_fetch`). Anything else fails, naming file:line.
##
## BLIND SPOTS (honest): a text scan does not see calls made by string
## (`call("ensure_all")`, `callv`), a Callable or signal connected to ensure,
## an alias (`var f = mf.ensure`), a function NAMED like a user action that is
## in fact called at boot, or code outside res://scripts. Negative controls
## below prove the detector fires on the shapes it does see.

const ROOT: String = "res://scripts"
const EXEMPT: String = "res://scripts/logic/voice/model_fetch.gd"
const USER_ACTION_WORDS: PackedStringArray = [
	"pressed", "tapped", "tap", "clicked", "button", "user", "download_requested",
]

var failed: bool = false
var _call_re: RegEx = RegEx.new()
var _func_re: RegEx = RegEx.new()


func _initialize() -> void:
	_call_re.compile(r"\bensure(_all)?\s*\(")
	_func_re.compile(r"^\s*(?:static\s+)?func\s+([A-Za-z0-9_]+)")
	_controls()

	var files: PackedStringArray = PackedStringArray()
	_collect(ROOT, files)
	check(files.size() > 10, "scanned %d script files under %s" % [files.size(), ROOT])
	check(FileAccess.file_exists(EXEMPT), "the fetcher itself exists (%s)" % EXEMPT)
	var bad: PackedStringArray = PackedStringArray()
	for path in files:
		if path == EXEMPT:
			continue
		bad.append_array(_violations(path, FileAccess.get_file_as_string(path)))
	check(bad.is_empty(), "no ensure()/ensure_all() outside a user-action function %s" % (
		str(bad) if not bad.is_empty() else ""))
	check(FileAccess.get_file_as_string("res://scripts/integration/hand_ins.gd").contains("OFFLINE RULE"),
		"the rule is written in the hand_ins.gd header")
	_actions_fetch_nothing()
	quit(1 if failed else 0)


## (s7 actions) Every action of the ring's seam, tapped on a ticked ring --
## download included -- builds no fetcher and opens no HTTP request: no URL
## for a pack exists in this build, and download says so.
func _actions_fetch_nothing() -> void:
	var Isolate: Script = load("res://tests/integration/support/isolate.gd")
	var iso: Array = Isolate.call("paths", "off")
	var ring = load("res://scripts/integration/ring.gd").new("user://t_off_receipts.json")
	ring.tick(1_800_000_000_000)
	# The mesh has no act: it starts by itself at the first tick once its
	# permissions are on record (b6w), so no act is named for it to tap or skip;
	# every id of the seam is tapped below except `leave`, which closes the ring.
	check(not ring.actions.IDS.has("mesh_start") and ring.actions.IDS.has("allow_all"),
		"the seam has no mesh_start act (the mesh starts by itself); allow_all is the one request")
	for id in ring.actions.IDS:
		if id == "leave":
			continue
		ring.act(id, {"pack": "voice", "need": "body", "skill": "x", "peer": "x", "record": "x", "event": "x",
			"key": "acts.feed_strength", "value": 0.25, "name": "x", "text": "hi"})
	ring.act("download", {"pack": "brain"})
	ring.tick(1_800_000_001_000)
	var found: Array = []
	_find_fetch(root, found)
	check(found.is_empty(), "no action of the seam builds a fetcher or opens an HTTP request %s" % str(found))
	check(not bool(ring.act("download", {"pack": "voice"}).ok), "download answers, honestly, not built")
	ring.close()
	iso.append("user://t_off_receipts.json")
	Isolate.call("clean", iso)


func _find_fetch(n: Node, found: Array) -> void:
	var sc: Script = n.get_script() as Script
	if n is HTTPRequest or (sc != null and sc.resource_path == EXEMPT):
		found.append(str(n.get_path()))
	for c: Node in n.get_children():
		_find_fetch(c, found)


## file:line for each call to ensure/ensure_all outside a user-action function.
func _violations(path: String, src: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var current: String = ""
	var n: int = 0
	for raw in src.split("\n"):
		n += 1
		var line: String = _strip_comment(raw)
		var m: RegExMatch = _func_re.search(line)
		if m != null:
			current = m.get_string(1)
		elif not raw.begins_with("\t") and not raw.begins_with(" ") and line.strip_edges() != "":
			current = ""  # back at file level
		if _call_re.search(line) == null or line.strip_edges().begins_with("func "):
			continue
		if not _is_user_action(current):
			out.append("%s:%d (in %s)" % [path, n, current if current != "" else "<file level>"])
	return out


func _is_user_action(fn: String) -> bool:
	var low: String = fn.to_lower()
	for w in USER_ACTION_WORDS:
		if low.contains(w):
			return true
	return false


## Drops a trailing # comment that is not inside a string (good enough for
## this scan; a '#' inside a string only makes the scan stricter).
static func _strip_comment(line: String) -> String:
	var in_str: String = ""
	for i in range(line.length()):
		var c: String = line[i]
		if in_str != "":
			if c == in_str:
				in_str = ""
		elif c == "\"" or c == "'":
			in_str = c
		elif c == "#":
			return line.substr(0, i)
	return line


func _collect(dir: String, out: PackedStringArray) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for sub in d.get_directories():
		_collect(dir.path_join(sub), out)


func _controls() -> void:
	check(_violations("ctl", "func _ready() -> void:\n\tfetch.ensure_all()\n").size() == 1,
		"control: ensure_all() in _ready is caught")
	check(_violations("ctl", "func _on_timer() -> void:\n\tmf.ensure(\"finder\")\n").size() == 1,
		"control: ensure() on a timer is caught")
	check(_violations("ctl", "var x = ModelFetch.new()\nvar y = x.ensure_all()\n").size() == 1,
		"control: a file-level call is caught")
	check(_violations("ctl", "func _on_download_pressed() -> void:\n\tmf.ensure_all()\n").is_empty(),
		"control: a user-action handler may fetch")
	check(_violations("ctl", "func _ready() -> void:\n\t# mf.ensure_all() is never called here\n\tpass\n").is_empty(),
		"control: a comment is not a call")
	check(_violations("ctl", "func _ready() -> void:\n\t_ensure_mock()\n").is_empty(),
		"control: another name ending in ensure is not the fetch")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
