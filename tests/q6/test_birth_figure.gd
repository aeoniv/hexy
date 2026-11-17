extends SceneTree
## Step B17 (pure part): my birth figure -- the Sun's place on the wheel of 64
## at a birth instant and at the design moment (88 deg of solar arc before).
## Golden table: tests/golden/birth_figure_golden.json, made once by
## tools/birth_golden.py natal from ix64-core's apps/huohoutu natal.py
## (compute_chart, pyswisseph Moshier). AC-P3s (pure part), AC-SIXG6 (the
## figure carries its frame: utc; the local helper takes the offset explicitly).

const BF := preload("res://scripts/logic/q6/birth_figure.gd")
const KingWen := preload("res://scripts/logic/q6/king_wen.gd")
const Huohoutu := preload("res://scripts/logic/q6/huohoutu_data.gd")
const GOLDEN: String = "res://tests/golden/birth_figure_golden.json"
const SRC_PATH: String = "res://scripts/logic/q6/birth_figure.gd"

## B17 gate: the golden table is compared for every instant whose Sun is more
## than this far from a line's edge.
const EDGE_MARGIN_DEG: float = 0.02
## The formula's error budget against natal.py (Meeus gives 0.01 deg).
const FORMULA_MAX_DEG: float = 0.01

var failures: int = 0
var rows: Array = []
var natal_anchor: float = 0.0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _init() -> void:
	print("\n--- TEST BIRTH FIGURE (B17) ---")
	_load_golden()
	if not rows.is_empty():
		_test_formula_error()
		_test_golden_table()
		_test_known_good_chart()
		_test_design_arc_and_seasons()
		_test_earth_is_opposite()
		_test_bit_order_gate_24()
		_test_civil_time()
	_test_anchor()
	_test_wheel_tiling()
	_test_local_offset_and_refusals()
	_test_absent_said()
	_test_purity()
	_test_source_scan()
	if failures == 0:
		print("--- ALL BIRTH FIGURE TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- BIRTH FIGURE TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _load_golden() -> void:
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(GOLDEN))
	check(doc is Dictionary and doc.get("rows") is Array and (doc["rows"] as Array).size() >= 400,
		"golden table loads (%s)" % GOLDEN)
	if doc is Dictionary and doc.get("rows") is Array:
		rows = doc["rows"]
		natal_anchor = float(doc["source"]["anchor"])


func _pair(a: Dictionary) -> Array:
	return [int(a["king_wen"]), int(a["line"])]


func _want(row: Dictionary, key: String) -> Array:
	return [int(row[key][0]), int(row[key][1])]


func _diff(a: float, b: float) -> float:
	return absf(fposmod(a - b + 180.0, 360.0) - 180.0)


## The formula against natal.py's longitude (swisseph), at the birth and at
## natal.py's own design instant.
func _test_formula_error() -> void:
	var worst: float = 0.0
	var sum_sq: float = 0.0
	var n: int = 0
	for r: Dictionary in rows:
		var e1: float = _diff(BF.sun_longitude(BF.julian_day_of_unix(float(r["unix"]))), float(r["sun_lon"]))
		var e2: float = _diff(BF.sun_longitude(float(r["design_jd"])), float(r["design_sun_lon"]))
		worst = maxf(worst, maxf(e1, e2))
		sum_sq += e1 * e1 + e2 * e2
		n += 2
	var rms: float = sqrt(sum_sq / float(n))
	print("  formula vs natal.py: max %.5f deg, rms %.5f deg over %d longitudes (a line is 0.9375)" % [worst, rms, n])
	check(worst <= FORMULA_MAX_DEG, "the Sun's longitude is within %.3f deg of natal.py at every golden instant (max %.5f)" % [FORMULA_MAX_DEG, worst])
	check(absf(BF.julian_day_of_unix(584040600.0) - 2447347.229166667) < 1e-6,
		"1988-07-04 17:30 UTC is JD 2447347.229166667 (test_natal.py)")


## B17 gate: the figure and the line on the phone equal natal.py's for every
## instant more than 0.02 deg from a line's edge -- both sides, Sun and Earth.
func _test_golden_table() -> void:
	var checked: int = 0
	var bad: Array[String] = []
	var near: int = 0
	var near_same: int = 0
	for r: Dictionary in rows:
		var fig: Dictionary = BF.of_utc(int(r["unix"]))
		var p_ok: bool = _pair(fig["personality"]["sun"]) == _want(r, "sun") \
			and _pair(fig["personality"]["earth"]) == _want(r, "earth")
		var d_ok: bool = _pair(fig["design"]["sun"]) == _want(r, "design_sun") \
			and _pair(fig["design"]["earth"]) == _want(r, "design_earth")
		for side: Array in [[p_ok, float(r["sun_edge"])], [d_ok, float(r["design_sun_edge"])]]:
			if float(side[1]) > EDGE_MARGIN_DEG:
				checked += 1
				if not bool(side[0]):
					bad.append(String(r["utc"]))
			else:
				near += 1
				if bool(side[0]):
					near_same += 1
	check(checked + near == 2 * rows.size() and checked > near * 10 and bad.is_empty(),
		"golden table 1950-2050: %d Sun/Earth readings clear of a line edge equal natal.py (wrong: %s)" % [checked, str(bad)])
	print("  %d readings within %.2f deg of an edge not compared; %d of them agree anyway" % [near, EDGE_MARGIN_DEG, near_same])


## test_natal.py's known-good chart: 1988-07-04 14:30 America/Sao_Paulo (UTC-3).
func _test_known_good_chart() -> void:
	var fig: Dictionary = BF.of_local(1988, 7, 4, 14, 30, -180)
	check(int(fig.get("birth_unix", -1)) == 584040600, "14:30 at UTC-3 is 17:30 UTC (584040600)")
	check(_pair(fig["personality"]["sun"]) == [39, 4] and _pair(fig["personality"]["earth"]) == [38, 4],
		"known-good personality: Sun 39.4, Earth 38.4 (test_natal.py KNOWN_GOOD_PERSONALITY)")
	check(_pair(fig["design"]["sun"]) == [21, 6] and _pair(fig["design"]["earth"]) == [48, 6],
		"known-good design: Sun 21.6, Earth 48.6 (test_natal.py KNOWN_GOOD_DESIGN)")
	check(String(fig["profile"]) == "4/6", "known-good profile 4/6 (humandesign get_profile: birth Sun line / design Sun line)")
	var days: float = float(fig["design"]["days_before_birth"])
	check(absf(days - 91.229) < 0.02,
		"a July birth: 88 deg of arc lie %.4f days back (test_natal.py 91.229)" % days)


## The design moment is 88 deg of solar ARC, not a day count (SPEC.md 13.3).
func _test_design_arc_and_seasons() -> void:
	var worst_arc: float = 0.0
	var worst_days: float = 0.0
	for r: Dictionary in rows:
		var jd: float = BF.julian_day_of_unix(float(r["unix"]))
		var djd: float = BF.design_julian_day(jd)
		worst_arc = maxf(worst_arc, absf(BF.solar_arc_between(djd, jd) - 88.0))
		worst_days = maxf(worst_days, absf((jd - djd) - float(r["design_days"])))
	check(worst_arc <= 1e-6, "the root-finder lands 88 deg of the phone's solar arc back at every golden birth (worst %s deg)" % str(worst_arc))
	# Budget: two longitudes each within 0.01 deg, the Sun at least 0.953 deg/day -> 0.021 d.
	check(worst_days <= 0.021,
		"the design instant is within %.4f days of natal.py's at every golden birth (budget 0.021)" % worst_days)
	var jan: float = BF.julian_day_of_unix(631368000.0)   # 1990-01-03 12:00 UTC
	var jul: float = BF.julian_day_of_unix(647092800.0)   # 1990-07-04 12:00 UTC
	var d_jan: float = jan - BF.design_julian_day(jan)
	var d_jul: float = jul - BF.design_julian_day(jul)
	check(absf(d_jan - 87.34) < 0.1 and absf(d_jul - 91.20) < 0.1,
		"the day count varies with the season: Jan %.2f d, Jul %.2f d (test_natal.py 87.34, 91.20)" % [d_jan, d_jul])
	check(is_nan(BF.design_julian_day(jan, 0.0)) and is_nan(BF.design_julian_day(jan, 360.0)),
		"an arc outside (0, 360) has no design moment (NAN), as natal.py refuses it")


## SPEC.md 13.4: the Earth is the Sun + 180 deg, so the same line, 32 gates on.
func _test_earth_is_opposite() -> void:
	var bad: int = 0
	for r: Dictionary in rows:
		var fig: Dictionary = BF.of_utc(int(r["unix"]))
		for side: String in ["personality", "design"]:
			var s: Dictionary = fig[side]["sun"]
			var e: Dictionary = fig[side]["earth"]
			if int(e["line"]) != int(s["line"]) or int(e["wheel_index"]) != posmod(int(s["wheel_index"]) + 32, 64):
				bad += 1
	check(bad == 0, "the Earth sits 32 slots on the wheel from the Sun, same line, both sides (%d wrong)" % bad)


## B17 gate: a Sun in Gate 24 gives the figure with only its bottom line yang.
func _test_bit_order_gate_24() -> void:
	var row: Dictionary = {}
	for r: Dictionary in rows:
		if String(r["why"]).find("Gate 24") != -1:
			row = r
	check(not row.is_empty() and int(row["sun"][0]) == 24, "the golden table holds a birth natal.py puts in Gate 24")
	if row.is_empty():
		return
	var sun: Dictionary = BF.of_utc(int(row["unix"]))["personality"]["sun"]
	check(int(sun["king_wen"]) == 24 and int(sun["bits"]) == 1,
		"Gate 24 (%s) gives bits 0b000001 in the port's order" % String(row["utc"]))
	check(KingWen.lines(int(sun["bits"])) == [1, 0, 0, 0, 0, 0], "only the bottom line is yang (KingWen.lines, bottom first)")
	check(KingWen.number(int(sun["bits"])) == 24, "the bits name King Wen 24 back through KingWen's mirror")


## The calendar arithmetic against Python's datetime: every golden row's UTC
## string, typed as a local time at offset 0, gives the row's unix seconds.
func _test_civil_time() -> void:
	var bad: int = 0
	for r: Dictionary in rows:
		var s: String = String(r["utc"])
		var u: int = BF.unix_of_local(s.substr(0, 4).to_int(), s.substr(5, 2).to_int(), s.substr(8, 2).to_int(),
			s.substr(11, 2).to_int(), s.substr(14, 2).to_int(), 0)
		if u != int(r["unix"]):
			bad += 1
	check(bad == 0, "the local-to-UTC arithmetic equals Python's datetime on %d golden instants (%d wrong)" % [rows.size(), bad])
	check(BF.days_from_civil(1970, 1, 1) == 0 and BF.days_from_civil(2000, 3, 1) == 11017
			and BF.days_from_civil(1969, 12, 31) == -1 and BF.days_from_civil(1950, 1, 1) == -7305,
		"days from 1970-01-01: 1970-01-01 0, 2000-03-01 11017, 1969-12-31 -1, 1950-01-01 -7305")


## SPEC.md 13.2: the anchor, derived on the phone, is ~302.005 deg and Gate 41 line 1.
func _test_anchor() -> void:
	var a: float = BF.anchor_longitude()
	check(absf(a - 302.005) < 0.01, "the anchor derived on the phone is %.6f deg, within 0.01 of 302.005" % a)
	if natal_anchor > 0.0:
		check(absf(a - natal_anchor) < 0.01, "and within 0.01 deg of natal.py's %.6f" % natal_anchor)
	var at: Dictionary = BF.activation(a, a)
	check(int(at["king_wen"]) == 41 and int(at["line"]) == 1 and int(at["wheel_index"]) == 0,
		"the anchor resolves to Gate 41, line 1, wheel slot 0")
	check(BF.anchor_longitude() == a, "the anchor is the same on every call")


## The 64 gates tile the circle from the anchor; six lines walk each gate.
func _test_wheel_tiling() -> void:
	var a: float = BF.anchor_longitude()
	var bad: int = 0
	var seen: Dictionary = {}
	for i in range(64):
		var start: float = a + float(i) * BF.DEGREE_PER_HEXAGRAM
		var first: Dictionary = BF.activation(start + 1e-6, a)
		var last: Dictionary = BF.activation(start + BF.DEGREE_PER_HEXAGRAM - 1e-6, a)
		if _pair(first) != [Huohoutu.HEAD_SEQUENCE[i], 1] or _pair(last) != [Huohoutu.HEAD_SEQUENCE[i], 6]:
			bad += 1
		seen[int(first["king_wen"])] = true
		for line in range(1, 7):
			var mid: float = start + (float(line) - 0.5) * BF.DEGREE_PER_LINE
			if int(BF.activation(mid, a)["line"]) != line:
				bad += 1
	check(bad == 0 and seen.size() == 64, "64 gates tile the circle in HEAD_SEQUENCE order, lines 1..6 inside each (%d wrong)" % bad)
	check(BF.DEGREE_PER_LINE * 384.0 == 360.0, "384 lines of 0.9375 deg cover the circle exactly")
	var wrap: Dictionary = BF.activation(a - 1e-6, a)
	check(int(wrap["wheel_index"]) == 63 and int(wrap["line"]) == 6 and int(wrap["king_wen"]) == 60,
		"just before the anchor is the last gate (60), line 6")
	check(int(BF.activation(a + 720.0 + 0.5, a)["line"]) == 1 and int(BF.activation(-1e-9 + a + 360.0, a)["line"]) == 6,
		"longitudes are taken mod 360")


## The local helper takes the UTC offset explicitly (no zone database here).
func _test_local_offset_and_refusals() -> void:
	# One instant typed in three zones.
	var utc: Dictionary = BF.of_local(1988, 7, 4, 17, 30, 0)
	var sao: Dictionary = BF.of_local(1988, 7, 4, 14, 30, -180)
	var tokyo: Dictionary = BF.of_local(1988, 7, 5, 2, 30, 540)
	var nepal: Dictionary = BF.of_local(1988, 7, 4, 23, 15, 345)
	check(int(utc["birth_unix"]) == 584040600 and int(sao["birth_unix"]) == 584040600
			and int(tokyo["birth_unix"]) == 584040600 and int(nepal["birth_unix"]) == 584040600,
		"one instant typed at UTC, UTC-3, UTC+9 and UTC+5:45 is one UTC instant")
	check(utc["personality"] == sao["personality"] and sao["design"] == tokyo["design"],
		"so one figure, whatever zone it was typed in")
	check(String(sao["frame"]) == "utc" and sao["given"] == {"date": "1988-07-04", "time": "14:30", "utc_offset_minutes": -180},
		"the figure says its frame (utc) and keeps what was given, offset included")
	# The same local time at another offset is another instant: the offset matters.
	check(int(BF.of_local(1988, 7, 4, 14, 30, 0)["birth_unix"]) - int(sao["birth_unix"]) == -3 * 3600,
		"14:30 at UTC+0 is three hours before 14:30 at UTC-3")
	var refusals: Array = [
		[[1988, 13, 1, 12, 0, 0], "month"], [[1988, 0, 1, 12, 0, 0], "month"],
		[[1988, 4, 31, 12, 0, 0], "day"], [[1900, 2, 29, 12, 0, 0], "day"], [[1988, 1, 0, 12, 0, 0], "day"],
		[[1988, 7, 4, 25, 0, 0], "hour"], [[1988, 7, 4, 24, 0, 0], "hour"], [[1988, 7, 4, -1, 0, 0], "hour"],
		[[1988, 7, 4, 12, 60, 0], "minute"], [[1988, 7, 4, 12, 0, 900], "utc_offset"],
		[[1988, 7, 4, 12, 0, -780], "utc_offset"], [[0, 7, 4, 12, 0, 0], "year"],
	]
	var bad: Array[String] = []
	for r: Array in refusals:
		var a: Array = r[0]
		var got: Dictionary = BF.of_local(a[0], a[1], a[2], a[3], a[4], a[5])
		if String(got.get("refused", "")) != String(r[1]) or got.has("personality") or got.has("profile"):
			bad.append("%s -> %s" % [str(a), str(got.get("refused", "none"))])
	check(bad.is_empty(), "a field out of range is refused, named, and nothing is computed (13th month, 25:00, 31 April, ...) %s" % str(bad))
	check(not BF.of_local(2000, 2, 29, 12, 0, 0).has("refused") and not BF.of_local(1988, 7, 4, 23, 59, 840).has("refused")
			and not BF.of_local(1988, 7, 4, 0, 0, -720).has("refused"),
		"29 Feb 2000, 23:59, UTC+14:00 and UTC-12:00 are accepted")


## What the phone does not compute is said, never filled in.
func _test_absent_said() -> void:
	var fig: Dictionary = BF.of_utc(584040600)
	var absent: Dictionary = fig.get("absent", {})
	check(",".join(PackedStringArray(absent.get("bodies", []))) == "Mercury,Venus,Mars,Jupiter,Saturn,Uranus,Neptune,Pluto,North Node,South Node"
			and String(absent.get("bodies_reason", "")).find("D73") != -1,
		"the eleven other bodies of ix64-core's chart are named absent, with the reason")
	var sun: Dictionary = fig["personality"]["sun"]
	check(not sun.has("color") and not sun.has("tone") and not sun.has("base")
			and String(absent.get("color_tone_base", "")).find("0.0052") != -1,
		"colour, tone and base are not given, and the result says why")
	check(fig["personality"]["moon"] is Dictionary and fig["design"]["moon"] is Dictionary, "the Moon is filled in at birth and design (q6/moon.gd, gd6)")


## Same instant, same figure: two instances, many calls.
func _test_purity() -> void:
	var a: RefCounted = BF.new()
	var b: RefCounted = BF.new()
	var bad: int = 0
	for u: int in [-631152000, 0, 584040600, 1800600480, 2556143999]:
		var fa: Dictionary = a.of_utc(u)
		if fa != b.of_utc(u) or fa != BF.of_utc(u) or fa != a.of_utc(u):
			bad += 1
	check(bad == 0, "the same instant gives the same figure on two instances and on every call (%d differ)" % bad)


func _test_source_scan() -> void:
	var f: FileAccess = FileAccess.open(SRC_PATH, FileAccess.READ)
	check(f != null, "birth_figure.gd is readable for the scan")
	if f == null:
		return
	var src: String = f.get_as_text()
	var banned: Array[String] = [
		"Time.", "OS.", "Engine.", "get_ticks", "unix_time", "system", "Input.",
		"PacketPeer", "StreamPeer", "HTTP", "ENet", "WebSocket", "Senses", "Sense",
		"Clock", "signal ", "randi", "randf", "RandomNumber", "FileAccess", "DirAccess",
		"load(", "Mesh", "Wmn", "Journal", "Store", "Plugin", "JavaClass", "get_node", "Node.",
	]
	var found: Array[String] = []
	for line in src.split("\n"):
		var code: String = line.split("#")[0].replace("preload(", "")
		if code.strip_edges().begins_with("##"):
			continue
		for w in banned:
			if code.find(w) != -1 and not found.has(w):
				found.append(w)
	check(found.is_empty(), "code scan: no clock, file, network, mesh, plugin, screen or randomness (found %s)" % str(found))
	var members: int = 0
	for line in src.split("\n"):
		if line.begins_with("var ") or line.begins_with("static var "):
			members += 1
	check(members == 0, "no state: birth_figure.gd declares no member variables")
