extends SceneTree
## THE ONE CLOCK, BY CODE SCAN (B1; AC-P5a, law "grid").
##
##   no system-time call outside the clock: every .gd file of the app
##   (res://scripts, res://ui, res://addons, res://scenes) is read, comments
##   and strings taken out, and any engine call that reads system time --
##   Time.get_ticks_*, Time.get_*_from_system, OS.get_ticks_*, OS.get_unix_time,
##   OS.get_system_time_*, OS.get_datetime/date/time -- fails the file, except
##   in scripts/logic/senses/clock.gd, the one place time is read;
##   no UTC date call in logic: a date or time made from a unix stamp
##   (Time.get_*_from_unix_time) or a day index floored off one (/ 86400)
##   outside the clock fails -- the local day comes from the clock's frame;
##   the clock itself is the one place that does read system time (the scan
##   sees it, so its silence elsewhere means something).
## tools/ (the test runner) and tests/ are not the app and are not scanned.
## Negative controls feed the detector each kind of call before its silence
## on the app is trusted.

const ROOTS: PackedStringArray = ["res://scripts", "res://ui", "res://addons", "res://scenes"]
const CLOCK_FILE: String = "res://scripts/logic/senses/clock.gd"

var failed: bool = false
var _system_re: RegEx = RegEx.new()
var _utc_re: RegEx = RegEx.new()
var _day_re: RegEx = RegEx.new()
var _string_re: RegEx = RegEx.new()


func _initialize() -> void:
	_system_re.compile("\\b(?:Time\\s*\\.\\s*get_ticks_(?:msec|usec)|Time\\s*\\.\\s*get_[a-z_]*_from_system|OS\\s*\\.\\s*get_ticks_(?:msec|usec)|OS\\s*\\.\\s*get_unix_time[a-z_]*|OS\\s*\\.\\s*get_system_time_[a-z_]*|OS\\s*\\.\\s*get_(?:datetime|date|time)[a-z_]*)\\s*\\(")
	_utc_re.compile("\\bTime\\s*\\.\\s*get_[a-z_]*_from_unix_time\\s*\\(")
	_day_re.compile("floor\\s*\\([^\\n]*/\\s*86_?400(?:_?000)?(?:\\.0)?\\b")
	_string_re.compile("\"(?:[^\"\\\\\\n]|\\\\.)*\"|'(?:[^'\\\\\\n]|\\\\.)*'")
	_controls()

	var files: PackedStringArray = PackedStringArray()
	for r: String in ROOTS:
		_walk(r, files)
	check(files.size() > 50, "the app's scripts are scanned (%d .gd files)" % files.size())
	check(files.has(CLOCK_FILE), "the clock is among them")

	var system_bad: PackedStringArray = PackedStringArray()
	var utc_bad: PackedStringArray = PackedStringArray()
	var clock_reads: int = 0
	for f: String in files:
		var text: String = FileAccess.get_file_as_string(f)
		var s: PackedStringArray = system_calls(text)
		var u: PackedStringArray = utc_calls(text)
		if f == CLOCK_FILE:
			clock_reads = s.size()
			continue
		for hit in s:
			system_bad.append("%s: %s" % [f, hit])
		for hit in u:
			utc_bad.append("%s: %s" % [f, hit])
	check(clock_reads >= 3, "the clock is the one place that reads system time (%d calls)" % clock_reads)
	check(system_bad.is_empty(), "no system-time call outside the clock (%d found)%s" % [system_bad.size(), _list(system_bad)])
	check(utc_bad.is_empty(), "no UTC date call in logic: the local day comes from the clock's frame (%d found)%s" % [utc_bad.size(), _list(utc_bad)])
	quit(1 if failed else 0)


## The system-time calls in `text`'s code (comments and strings removed).
func system_calls(text: String) -> PackedStringArray:
	return _hits(_system_re, text)


## The UTC date calls in `text`'s code: a date from a unix stamp, or a day
## index floored off one.
func utc_calls(text: String) -> PackedStringArray:
	var out: PackedStringArray = _hits(_utc_re, text)
	out.append_array(_hits(_day_re, text))
	return out


func _hits(re: RegEx, text: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var n: int = 0
	for raw: String in text.split("\n"):
		n += 1
		var code: String = _string_re.sub(raw, "\"\"", true)
		var hash_at: int = code.find("#")
		if hash_at >= 0:
			code = code.substr(0, hash_at)
		for m: RegExMatch in re.search_all(code):
			out.append("line %d: %s" % [n, m.get_string().strip_edges()])
	return out


func _controls() -> void:
	check(system_calls("var t := Time.get_ticks_msec()").size() == 1, "control: Time.get_ticks_msec() is caught")
	check(system_calls("var t = Time.get_ticks_usec() * 1000").size() == 1, "control: Time.get_ticks_usec() is caught")
	check(system_calls("var u := Time.get_unix_time_from_system()").size() == 1, "control: Time.get_unix_time_from_system() is caught")
	check(system_calls("var d = Time.get_time_dict_from_system()").size() == 1
		and system_calls("var d = Time.get_datetime_dict_from_system(true)").size() == 1
		and system_calls("var z = Time.get_time_zone_from_system()").size() == 1,
		"control: the local-time calls *_from_system are caught")
	check(system_calls("var t = OS.get_ticks_msec()").size() == 1 and system_calls("var t = OS.get_unix_time()").size() == 1,
		"control: the Godot 3 OS time calls are caught")
	check(system_calls("var t := Clock.now_ms()").is_empty() and system_calls("var t = ring.clock_ms()").is_empty(),
		"control: a read of the one clock passes")
	check(system_calls("# was Time.get_ticks_msec()").is_empty() and system_calls("print(\"Time.get_ticks_msec()\")").is_empty(),
		"control: a comment or a string naming a call is not a call")
	check(utc_calls("var day := Time.get_date_string_from_unix_time(int(ms / 1000))").size() == 1,
		"control: a date made from a unix stamp is caught")
	check(utc_calls("return int(floor(float(Time.get_unix_time_from_system()) / 86400.0))").size() == 1
		and utc_calls("var d := int(floor(float(ms) / 86_400_000.0))").size() == 1,
		"control: a day index floored off a unix stamp is caught")
	check(utc_calls("return maxf(0.0, float(now - last) / 86_400_000.0)").is_empty(),
		"control: a duration in days is not a date")


func _walk(dir_path: String, found: PackedStringArray) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	for sub: String in dir.get_directories():
		if not sub.begins_with("."):
			_walk(dir_path.path_join(sub), found)
	for file: String in dir.get_files():
		if file.get_extension() == "gd":
			found.append(dir_path.path_join(file))


func _list(items: PackedStringArray) -> String:
	if items.is_empty():
		return ""
	return ":\n    " + "\n    ".join(items)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
