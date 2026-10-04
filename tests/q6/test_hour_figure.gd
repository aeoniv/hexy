extends SceneTree
## Step B16 (pure part): the hour's figure from LOCAL time. AC-P3r (code test),
## AC-SIXG2 / AC-P5a (read from the time alone, no system-time call),
## AC-SIXG6 (the value carries its frame: local).

const HF := preload("res://scripts/logic/q6/hour_figure.gd")
const KingWen := preload("res://scripts/logic/q6/king_wen.gd")
const Q6Graph := preload("res://scripts/logic/q6/graph.gd")
const SRC_PATH: String = "res://scripts/logic/q6/hour_figure.gd"

## The classical order (D71; ix64-core SOVEREIGN_CALENDAR), k = 0 from 23:00.
const TABLE: Array[int] = [24, 19, 11, 34, 43, 1, 44, 33, 12, 20, 23, 2]
## Their names in the port's own data (huohoutu_data.gd).
const NAMES: Array[String] = [
	"Returning", "Nearing", "Pervading", "Great Invigorating", "Parting", "Force",
	"Coupling", "Retiring", "Obstruction", "Viewing", "Stripping", "Field",
]
## The local start of double-hour k, in hours.
const START_H: Array[int] = [23, 1, 3, 5, 7, 9, 11, 13, 15, 17, 19, 21]

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _init() -> void:
	print("\n--- TEST HOUR FIGURE (B16) ---")
	_test_table_and_names()
	_test_every_minute_of_the_day()
	_test_boundaries_to_the_second()
	_test_one_line_step_and_closed_walk()
	_test_across_midnight()
	_test_bit_order()
	_test_purity_same_time_same_figure()
	_test_source_scan()
	_test_local_frame_and_zones()
	_test_dict_and_absent()
	_test_invalid_local_time()
	if failures == 0:
		print("--- ALL HOUR FIGURE TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- HOUR FIGURE TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _test_table_and_names() -> void:
	for k in range(12):
		var bits: int = HF.bits_of_double_hour(k)
		check(KingWen.number(bits) == TABLE[k],
			"k=%d is King Wen %d (got %d)" % [k, TABLE[k], KingWen.number(bits)])
		var r: Dictionary = HF.reading_of_seconds(START_H[k] * 3600)
		check(int(r["king_wen"]) == TABLE[k] and String(r["name"]) == NAMES[k]
				and int(r["double_hour"]) == k and int(r["bits"]) == bits
				and int(r["starts_s"]) == START_H[k] * 3600,
			"k=%d at %02d:00 reads King Wen %d %s" % [k, START_H[k], TABLE[k], NAMES[k]])
	# The rule as stated: k 0..5 lowest k+1 lines yang; k 6..11 lowest k-5 lines yin.
	var rule_ok: bool = true
	for k in range(12):
		var b: int = HF.bits_of_double_hour(k)
		for i in range(6):
			var yang: bool = ((b >> i) & 1) == 1
			var want: bool = (i <= k) if k < 6 else (i >= k - 5)
			if yang != want:
				rule_ok = false
	check(rule_ok, "yang grows from the bottom to six, then yin grows from the bottom")
	check(HF.bits_of_double_hour(12) == HF.bits_of_double_hour(0)
			and HF.bits_of_double_hour(-1) == HF.bits_of_double_hour(11),
		"double-hour index is taken mod 12")


func _test_every_minute_of_the_day() -> void:
	var bad: int = 0
	var first_last_bad: int = 0
	for m in range(1440):
		var k: int = int(floor(float(posmod(m + 60, 1440)) / 120.0))
		var want: int = KingWen.bits_of(TABLE[k])
		if HF.figure_of_minute(m) != want or HF.figure_of_seconds(m * 60) != want \
				or HF.double_hour_of_minute(m) != k:
			bad += 1
	for k in range(12):
		var first_m: int = START_H[k] * 60
		var last_m: int = posmod(first_m + 119, 1440)
		var want: int = KingWen.bits_of(TABLE[k])
		if HF.figure_of_minute(first_m) != want or HF.figure_of_minute(last_m) != want:
			first_last_bad += 1
	check(bad == 0, "all 1440 minutes of a day equal the table (%d wrong)" % bad)
	check(first_last_bad == 0, "first and last minute of each double-hour (%d wrong)" % first_last_bad)


func _test_boundaries_to_the_second() -> void:
	var bad: int = 0
	for k in range(12):
		var start_s: int = START_H[k] * 3600
		var before: int = posmod(start_s - 1, 86400)
		if HF.double_hour_of_seconds(start_s) != k \
				or HF.double_hour_of_seconds(before) != posmod(k - 1, 12) \
				or HF.double_hour_of_seconds(posmod(start_s + 7199, 86400)) != k:
			bad += 1
	check(bad == 0, "each double-hour starts at hh:00:00 and the one before ends at hh-1:59:59 (%d wrong)" % bad)
	check(HF.double_hour_of_seconds(22 * 3600 + 59 * 60 + 59) == 11
			and HF.double_hour_of_seconds(23 * 3600) == 0
			and HF.double_hour_of_seconds(59 * 60 + 59) == 0
			and HF.double_hour_of_seconds(3600) == 1,
		"22:59:59 is k=11, 23:00:00 and 00:59:59 are k=0, 01:00:00 is k=1")
	# Over every second of a day the figure changes exactly 12 times, only at hh:00:00 of odd hours.
	var changes: Array[int] = []
	var prev: int = HF.figure_of_seconds(86399)
	for s in range(86400):
		var f: int = HF.figure_of_seconds(s)
		if f != prev:
			changes.append(s)
		prev = f
	var at_odd_hours: bool = changes.size() == 12
	for s in changes:
		if s % 7200 != 3600:
			at_odd_hours = false
	check(at_odd_hours, "over 86400 seconds the figure turns 12 times, each at an odd hour's :00:00 (got %d)" % changes.size())


func _test_one_line_step_and_closed_walk() -> void:
	var seen: Dictionary = {}
	var steps_ok: bool = true
	var walk: Array[int] = []
	for k in range(12):
		var a: int = HF.bits_of_double_hour(k)
		var b: int = HF.bits_of_double_hour(k + 1)
		walk.append(a)
		seen[a] = true
		if Q6Graph.distance(a, b) != 1:
			steps_ok = false
	check(steps_ok, "every two neighbouring double-hours differ in exactly one line, 23:00 included")
	check(seen.size() == 12, "the day's twelve figures are twelve different vertices of Q6")
	check(Q6Graph.distance(walk[11], walk[0]) == 1 and HF.bits_of_double_hour(12) == walk[0],
		"the walk of length 12 closes on its start")


func _test_across_midnight() -> void:
	var last_of_day: int = HF.figure_of_seconds(86399)
	var first_of_day: int = HF.figure_of_seconds(0)
	check(last_of_day == first_of_day and KingWen.number(first_of_day) == 24,
		"23:59:59 and 00:00:00 are one double-hour (King Wen 24): midnight is no edge")
	check(Q6Graph.distance(HF.figure_of_seconds(22 * 3600 + 3599), HF.figure_of_seconds(23 * 3600)) == 1
			and Q6Graph.distance(HF.figure_of_seconds(3599), HF.figure_of_seconds(3600)) == 1,
		"the edges either side of midnight (23:00, 01:00) each turn one line")
	check(HF.figure_of_seconds(86400) == HF.figure_of_seconds(0)
			and HF.figure_of_seconds(-1) == HF.figure_of_seconds(86399),
		"seconds wrap mod one day (86400 -> 00:00:00, -1 -> 23:59:59)")


func _test_bit_order() -> void:
	var f24: int = HF.bits_of_double_hour(0)
	check(f24 == 1, "King Wen 24 is bits 0b000001: only bit 0 set")
	check(KingWen.lines(f24) == [1, 0, 0, 0, 0, 0], "24 has only its bottom line yang (KingWen.lines, bottom first)")
	check(KingWen.bits_of(24) == f24 and KingWen.number(f24) == 24, "the mirror in king_wen.gd agrees: bits_of(24) == 1")
	check(HF.bits_of_double_hour(6) == 62 and KingWen.number(62) == 44,
		"King Wen 44 is bits 0b111110: only the bottom line yin")


func _test_purity_same_time_same_figure() -> void:
	# Two instances (two "phones") and two runs: same local time, same figure.
	var phone_a: RefCounted = HF.new()
	var phone_b: RefCounted = HF.new()
	var bad: int = 0
	for s in range(0, 86400, 37):
		var fa: int = phone_a.figure_of_seconds(s)
		var fb: int = phone_b.figure_of_seconds(s)
		var fa2: int = phone_a.figure_of_seconds(s)
		if fa != fb or fa != fa2 or fa != HF.figure_of_seconds(s):
			bad += 1
	check(bad == 0, "same local time gives the same figure on two instances and on every call (%d differ)" % bad)
	var r1: Dictionary = HF.reading_of_seconds(12345)
	var r2: Dictionary = HF.new().reading_of_seconds(12345)
	check(r1 == r2, "the whole reading is the same on two instances")


func _test_source_scan() -> void:
	var f: FileAccess = FileAccess.open(SRC_PATH, FileAccess.READ)
	check(f != null, "hour_figure.gd is readable for the scan")
	if f == null:
		return
	var src: String = f.get_as_text()
	var banned: Array[String] = [
		"Time.", "OS.", "Engine.", "get_ticks", "unix_time", "system", "Input.",
		"PacketPeer", "StreamPeer", "HTTP", "ENet", "WebSocket", "Senses", "Sense",
		"Clock", "signal ", "randi", "randf", "RandomNumber", "FileAccess", "load(",
	]
	var found: Array[String] = []
	for line in src.split("\n"):
		# Code only (comments dropped); preload of KingWen is the one allowed load.
		var code: String = line.split("#")[0].replace("preload(", "")
		for w in banned:
			if code.find(w) != -1 and not found.has(w):
				found.append(w)
	check(found.is_empty(), "code scan: no system-time call, sense, message, randomness or file read (found %s)" % str(found))
	# No state: no member variable at file scope.
	var members: int = 0
	for line in src.split("\n"):
		if line.begins_with("var ") or line.begins_with("static var "):
			members += 1
	check(members == 0, "no state: hour_figure.gd declares no member variables")


## Local time is the argument. The test converts a UTC instant to local time
## itself; the function never sees a zone. Whether phones in different zones
## share one hour is OPEN (B16): these checks only state what local time does.
func _test_local_frame_and_zones() -> void:
	check(HF.FRAME == "local" and String(HF.reading_of_seconds(0)["frame"]) == "local",
		"the reading says its frame: local time")
	# Same local time reached from different zones -> same figure.
	var bad: int = 0
	for offset_h in [-11, -3, 0, 1, 5, 8, 9, 13]:
		for local_s in [0, 3600, 23 * 3600, 40000, 86399]:
			var utc_s: int = posmod(local_s - int(offset_h) * 3600, 86400)
			var back_to_local: int = posmod(utc_s + int(offset_h) * 3600, 86400)
			if HF.figure_of_seconds(back_to_local) != HF.figure_of_seconds(local_s):
				bad += 1
	check(bad == 0, "the same local time gives the same figure whatever the phone's zone")
	# One instant, two zones: the local times differ, so the figure may differ
	# (UTC 12:00 is 12:00 at +0 and 21:00 at +9). Recorded, not decided.
	var at_utc0: int = HF.figure_of_seconds(12 * 3600)
	var at_plus9: int = HF.figure_of_seconds(posmod(12 * 3600 + 9 * 3600, 86400))
	check(KingWen.number(at_utc0) == 44 and KingWen.number(at_plus9) == 2,
		"one instant in two zones reads its own local figure (44 at +0, 2 at +9); sharing a zone is open")


func _test_dict_and_absent() -> void:
	check(HF.figure_of({"hour": 23, "minute": 0, "second": 0}) == KingWen.bits_of(24),
		"a local datetime dict at 23:00:00 gives King Wen 24")
	check(HF.figure_of({"hour": 22, "minute": 59, "second": 59}) == KingWen.bits_of(2),
		"a local datetime dict at 22:59:59 gives King Wen 2")
	check(HF.figure_of({"hour": 9, "minute": 30}) == KingWen.bits_of(1),
		"a dict without seconds counts them as 0 (09:30 gives King Wen 1)")
	check(HF.figure_of({}) == -1, "no hour given: the figure is absent (-1), never guessed")
	var r: Dictionary = HF.reading_of({"minute": 5})
	check(r.has("absent") and not r.has("bits") and String(r["frame"]) == "local",
		"no hour given: the reading says absent and why")


func _test_invalid_local_time() -> void:
	for bad: Variant in [1.5, "1", -1, NAN, INF, 24]:
		var local: Dictionary = {"hour": bad, "minute": 0, "second": 0}
		check(HF.local_seconds_of(local) == -1 and HF.figure_of(local) == -1
			and HF.reading_of(local).has("absent"),
			"invalid local hour %s is absent" % str(bad))
	for bad: Variant in [0.5, "0", -1, NAN, INF, 60]:
		var local: Dictionary = {"hour": 23, "minute": bad, "second": 0}
		check(HF.local_seconds_of(local) == -1 and HF.figure_of(local) == -1,
			"invalid local minute %s is absent" % str(bad))
	for bad: Variant in [0.5, "0", -1, NAN, INF, 60]:
		var local: Dictionary = {"hour": 23, "minute": 0, "second": bad}
		check(HF.local_seconds_of(local) == -1 and HF.figure_of(local) == -1,
			"invalid local second %s is absent" % str(bad))
	check(HF.local_seconds_of({"hour": 23.0, "minute": 0.0, "second": 0.0}) == 82800,
		"numeric whole local time is accepted")
