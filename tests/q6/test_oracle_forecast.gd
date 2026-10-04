extends SceneTree
## Step B8 (pure part): the oracle of the lines. interface.json oracle (method,
## horizons, score, new, cast, questions); AC-H11, AC-P3o, AC-P3p (the parts
## pure logic can show); AC-A-forecast (no forecast reads absent).
##
## Every history here is built by hand. A row is [day, hour, l1..l6]; its hour
## index is t = day * 24 + hour. lv(f) gives the levels of figure f (an open
## line 1.0, a closed one 0.0), so between two constant stretches of figures G
## and Q each hour costs the number of lines they differ in (squared
## differences of 0/1 levels), and the warping's cheapest path is the diagonal
## of 24 hours: distance = sqrt(24 * lines that differ).

const F := preload("res://scripts/logic/q6/oracle_forecast.gd")
const Ruler := preload("res://scripts/logic/q6/dtw_ruler.gd")
const CastScript := preload("res://scripts/logic/q6/cast.gd")
const Tendency := preload("res://scripts/logic/q6/oracle_tendency.gd")
const SRC_CAST: String = "res://scripts/logic/q6/cast.gd"
const SRC_FORECAST: String = "res://scripts/logic/q6/oracle_forecast.gd"

var failures: int = 0
var today: Dictionary = {}
var tomorrow: Dictionary = {}


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST ORACLE FORECAST (B8) ---")
	today = F.HORIZONS[0]
	tomorrow = F.HORIZONS[1]
	_test_rules()
	_test_three_nearest_vote()
	_test_same_hour()
	_test_holes()
	_test_tie_keeps_the_line()
	_test_mine_first_then_newer()
	_test_band_of_one()
	_test_table_and_one_step_tomorrow()
	_test_invalid_timestamps()
	_test_exact_hour_bound()
	_test_never_seen()
	_test_scoring()
	_test_incomplete_score_hours()
	_test_surprise_mark()
	_test_cast_rate_exact()
	_test_cast_same_bytes()
	_test_no_rng_no_clock()
	if failures == 0:
		print("--- ALL ORACLE FORECAST TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- ORACLE FORECAST TESTS FAILED: ", failures, " ---\n")
		quit(1)


# -- hand-built histories ------------------------------------------------------

func lv(fig: int) -> Array:
	var out: Array = []
	for i in range(6):
		out.append(1.0 if (fig >> i) & 1 == 1 else 0.0)
	return out


func row(t: int, fig: int) -> Array:
	var r: Array = [t / 24, t % 24]
	r.append_array(lv(fig))
	return r


## `n` hourly rows of figure `fig` from hour index t0.
func flat(t0: int, n: int, fig: int) -> Array:
	var out: Array = []
	for k in range(n):
		out.append(row(t0 + k, fig))
	return out


## Rows from t0, one figure an hour.
func run(t0: int, figs: Array) -> Array:
	var out: Array = []
	for k in range(figs.size()):
		out.append(row(t0 + k, int(figs[k])))
	return out


func repeat(fig: int, n: int) -> Array:
	var out: Array = []
	for k in range(n):
		out.append(fig)
	return out


## The rows with hour index t replaced by figure fig (or removed, fig -1).
func with_at(rows: Array, t: int, fig: int) -> Array:
	var out: Array = []
	for r: Array in rows:
		if int(r[0]) * 24 + int(r[1]) == t:
			if fig >= 0:
				out.append(row(t, fig))
		else:
			out.append(r)
	return out


## Another Hexy's history: a stretch of figure g over day 5 (t 120..143, so it
## ends at hour 23) and the six hours after it at figure fut (t 144..149, the
## row 6 hours after the end being t 149).
func other(g: int, fut: int) -> Array:
	return flat(120, 24, g) + flat(144, 6, fut)


func who(f: Dictionary) -> Array:
	var out: Array = []
	for s: Dictionary in f.get("stretches", []):
		out.append([String(s["hexy"]), int(s["end"])])
	return out


# -- the rules -----------------------------------------------------------------

func _test_rules() -> void:
	check(String(today["key"]) == "today" and int(today["ahead"]) == 6,
		"later today is 6 hours ahead, one step of the table")
	check(String(tomorrow["key"]) == "tomorrow" and int(tomorrow["ahead"]) == 24,
		"tomorrow is 24 hours ahead, one table transition at that gap")
	check(F.LENGTH == 24 and F.BAND == 1 and F.BEST == 3 and is_equal_approx(F.OPEN_AT, 0.5),
		"the last 24 hours, a band of one sample, the three most alike, open at 0.5")
	check(is_equal_approx(F.NEW_ABOVE, 3.0), "new above a surprise of 3.0 (the original's wake level)")
	check(F.figure([0.5, 0.49, 1.0, 0.0, 0.7, 0.2]) == 0b010101, "a line is open at 0.5 or more")


# -- the three nearest vote ----------------------------------------------------

## Mine: day 10, hours 0..23, figure 0 (t 240..263): now is t 263, hour 23,
## figure 0. My own history holds no earlier stretch, so every candidate is
## another Hexy's, each ending at t 143 (hour 23), its future at t 149:
##   a: stretch 0      future 0b000111   distance 0
##   b: stretch 1      future 0b000011   distance sqrt(24)  (one line differs)
##   c: stretch 3      future 0b000001   distance sqrt(48)  (two lines)
##   d: stretch 63     future 0b111000   distance 12        (six lines)
## The three nearest are a, b, c. Line 1: open in 3 of 3 -> open; line 2: 2
## of 3 -> open; line 3: 1 of 3 -> closed; lines 4..6: 0 -> closed. The
## forecast is 0b000011 = 3. (All four would give 0b000001: line 2 ties 2 of 4
## and keeps now's closed line; only the nearest would give 0b000111.)
func base_others() -> Dictionary:
	return {"a": other(0, 0b000111), "b": other(1, 0b000011), "c": other(3, 0b000001), "d": other(63, 0b111000)}


func _test_three_nearest_vote() -> void:
	var mine: Array = flat(240, 24, 0)
	var f: Dictionary = F.forecast(mine, base_others(), today)
	check(String(f.get("method", "")) == "stretch" and int(f.get("used", 0)) == 3,
		"like stretches exist: the three most alike vote (method stretch, 3 used)")
	check(int(f.get("figure", -1)) == 3, "each line by majority of the three: 0b000011 (got %s)" % str(f.get("figure")))
	check(who(f) == [["a", 143], ["b", 143], ["c", 143]], "the three are a, b, c, nearest first (got %s)" % str(who(f)))
	var d: Array = []
	for s: Dictionary in f.get("stretches", []):
		d.append(float(s["distance"]))
	check(d.size() == 3 and is_equal_approx(d[0], 0.0) and is_equal_approx(d[1], sqrt(24.0)) and is_equal_approx(d[2], sqrt(48.0)),
		"their distances are 0, sqrt(24), sqrt(48) (got %s)" % str(d))
	check(int(f.get("made", -1)) == 263 and int(f.get("for", -1)) == 269 and int(f.get("from", -1)) == 0
		and String(f.get("horizon", "")) == "today",
		"made at now (the latest row, t 263) for 6 hours later (t 269), from figure 0")
	# Tomorrow: no stretch has its row 24 hours on recorded (a ends at t 143,
	# its rows stop at t 149), so the 24-hour table answers: a has six
	# transitions from 0 at t 120..125 to 7 at t 144..149.
	var ft: Dictionary = F.forecast(mine, base_others(), tomorrow)
	check(String(ft.get("method", "")) == "table" and int(ft.get("figure", -1)) == 7 and int(ft.get("for", -1)) == 287,
		"tomorrow: no stretch with its row 24 hours on, the table answers 7 for t 287 (got %s)" % str(ft))


## Same hour: e has a stretch of figure 0 (distance 0) ending at t 142, hour
## 22, with its future at t 148 = 63. Its only stretch ending at hour 23 (t
## 143) has no row 6 hours on. So e is not compared: the forecast stays 3.
## Control e2: the same history one hour later (ending at hour 23) does vote:
## a and e2 at distance 0 (same end, id order), then b: line 1 3/3, line 2
## 3/3, line 3 2/3 open, lines 4..6 1/3 closed -> 0b000111 = 7.
func _test_same_hour() -> void:
	var mine: Array = flat(240, 24, 0)
	var others: Dictionary = base_others()
	others["e"] = flat(119, 24, 0) + flat(143, 6, 63)
	var f: Dictionary = F.forecast(mine, others, today)
	check(int(f.get("figure", -1)) == 3 and who(f) == [["a", 143], ["b", 143], ["c", 143]],
		"a stretch ending at another hour (22, not 23) is not compared, even at distance 0")
	others.erase("e")
	others["e2"] = flat(120, 24, 0) + flat(144, 6, 63)
	var f2: Dictionary = F.forecast(mine, others, today)
	check(int(f2.get("figure", -1)) == 7 and who(f2) == [["a", 143], ["e2", 143], ["b", 143]],
		"control: the same stretch ending at the same hour votes and moves the forecast to 7")


## Holes: h's stretch t 96..119 (figure 0, distance 0, ending at hour 23,
## future t 125 = 63) lacks t 100; k's stretch t 72..95 is whole but its row 6
## hours on (t 101) is missing. Neither is compared: the forecast stays 3.
## Control: h with t 100 present votes (a, h, b -> 7). A hole in my own last
## 24 hours: no latest stretch, so the table answers (method table).
func _test_holes() -> void:
	var mine: Array = flat(240, 24, 0)
	var others: Dictionary = base_others()
	var h_full: Array = flat(96, 24, 0) + flat(120, 6, 63)
	others["h"] = with_at(h_full, 100, -1)
	others["k"] = flat(72, 24, 0) + flat(96, 5, 63)
	var f: Dictionary = F.forecast(mine, others, today)
	check(int(f.get("figure", -1)) == 3 and who(f) == [["a", 143], ["b", 143], ["c", 143]],
		"a stretch with a hole, and one whose future hour is a hole, are not compared")
	others["h"] = h_full
	var f2: Dictionary = F.forecast(mine, others, today)
	check(int(f2.get("figure", -1)) == 7 and who(f2) == [["a", 143], ["h", 119], ["b", 143]],
		"control: the same stretch without the hole votes (a, h, b -> 7)")
	var holed: Array = with_at(mine, 250, -1)
	var f3: Dictionary = F.forecast(holed, base_others(), today)
	check(String(f3.get("method", "")) == "table" and int(f3.get("figure", -1)) == 0,
		"a hole in my last 24 hours: no stretch to compare, the table (0 most often followed 0) answers")


# -- the tie rules ---------------------------------------------------------------

## Two candidates only. Now is figure 1 (line 1 open). a (future 0b000011) and
## b (future 0) tie on lines 1 and 2, one vote each: each keeps the line as it
## is now -> line 1 open, line 2 closed -> 1. (Ties to open would give 3, ties
## to closed 0.) Control: now figure 2 with the same futures -> line 1 keeps
## closed, line 2 keeps open -> 2.
func _test_tie_keeps_the_line() -> void:
	var f: Dictionary = F.forecast(flat(240, 24, 1), {"a": other(1, 0b000011), "b": other(1, 0)}, today)
	check(int(f.get("used", 0)) == 2 and int(f.get("figure", -1)) == 1,
		"a tie in the vote keeps the line as it is now (now 1 -> 1; got %s)" % str(f.get("figure")))
	var f2: Dictionary = F.forecast(flat(240, 24, 2), {"a": other(2, 0b000011), "b": other(2, 0)}, today)
	check(int(f2.get("figure", -1)) == 2, "control: now 2 -> 2 (the tie follows now, got %s)" % str(f2.get("figure")))


## Equal distances. Mine: a stretch of figure 0 over day 2 (t 48..71, ends at
## hour 23) with the row 6 hours on, t 77 = 0b100; then now's day 10 (t
## 240..263, figure 0). Others, all figure 0 (distance 0): a ends t 143
## (future 0b010), b ends t 167 (future 0b001), c ends t 191 (future 0b101).
## Four at distance 0: mine first, then the newer: c, b; a is left out.
## Votes mine 0b100, c 0b101, b 0b001: line 1 2/3 open, line 2 0/3, line 3
## 2/3 open -> 0b101 = 5. (Only the newest c, b, a -> 0b001 = 1; mine then the
## older a, b -> 0.)
func _test_mine_first_then_newer() -> void:
	var mine: Array = flat(48, 24, 0) + [row(77, 0b100)] + flat(240, 24, 0)
	var others: Dictionary = {
		"a": flat(120, 24, 0) + flat(144, 6, 0b010),
		"b": flat(144, 24, 0) + flat(168, 6, 0b001),
		"c": flat(168, 24, 0) + flat(192, 6, 0b101),
	}
	var f: Dictionary = F.forecast(mine, others, today)
	check(who(f) == [["", 71], ["c", 191], ["b", 167]],
		"equal distances: my own stretch first, then the newer (got %s)" % str(who(f)))
	check(int(f.get("figure", -1)) == 5, "and their vote is 0b101 = 5 (got %s)" % str(f.get("figure")))


# -- the band ------------------------------------------------------------------

## The query: figure 0 except line 1 open at hour 10 (t 250). Candidates
## (ending t 143, future t 149):
##   x: the pulse at hour 11       -> distance 0 (the band lets a sample meet
##      the one next to it)                                     future 0b101
##   y: the pulse at hour 12       -> distance sqrt(2): two hours apart is
##      outside the band, so each pulse meets a closed line     future 0b101
##   w1: the pulse at hour 10, line 6 open at hour 0 -> distance 1   future 0b010
##   w2: the pulse at hour 10, line 5 open at hour 0 -> distance 1   future 0b010
## Band of one: x, w1, w2 vote -> line 1 1/3, line 2 2/3, line 3 1/3 -> 0b010
## = 2. With a band of two y would sit at distance 0 and x, y, w1 would vote
## 0b101 = 5.
func _test_band_of_one() -> void:
	var mine: Array = with_at(flat(240, 24, 0), 250, 1)
	var x: Array = with_at(other(0, 0b101), 131, 1)
	var y: Array = with_at(other(0, 0b101), 132, 1)
	var w1: Array = with_at(with_at(other(0, 0b010), 130, 1), 120, 32)
	var w2: Array = with_at(with_at(other(0, 0b010), 130, 1), 120, 16)
	var q: PackedFloat32Array = F._stretch(F.index(mine), 263)
	var sx: PackedFloat32Array = F._stretch(F.index(x), 143)
	var sy: PackedFloat32Array = F._stretch(F.index(y), 143)
	var sw: PackedFloat32Array = F._stretch(F.index(w1), 143)
	check(is_equal_approx(Ruler.dtw_distance(sx, q, 6, 24, 1), 0.0), "band 1: a pulse one hour late is met (distance 0)")
	check(is_equal_approx(Ruler.dtw_distance(sy, q, 6, 24, 1), sqrt(2.0)), "band 1: a pulse two hours late is not (distance sqrt 2)")
	check(is_equal_approx(Ruler.dtw_distance(sy, q, 6, 24, 2), 0.0), "control: band 2 would meet it (distance 0)")
	check(is_equal_approx(Ruler.dtw_distance(sw, q, 6, 24, 1), 1.0), "one line apart for one hour: distance 1")
	var f: Dictionary = F.forecast(mine, {"x": x, "y": y, "w1": w1, "w2": w2}, today)
	check(who(f) == [["x", 143], ["w1", 143], ["w2", 143]] and int(f.get("figure", -1)) == 2,
		"the forecast warps with a band of one sample: x, w1, w2 vote 0b010 (got %s %s)" % [str(who(f)), str(f.get("figure"))])


# -- the table -----------------------------------------------------------------

## A = 1, B = 2, C = 4. Mine (t 480..509, day 20 hour 0 to day 21 hour 5):
## A x6, B x6, C x6, A x6, B x6. Now is t 509 (hour 5), figure B. No stretch
## of mine ends at hour 5 with 24 hours before it and a known future, and no
## other Hexy: the table answers.
##   later today (one step of 6 h): t -> t+6 counts A->B 12, B->C 6, C->A 6;
##     B was most often followed by C -> C = 4, for t 515.
##   tomorrow needs a separate 24-hour example: one row of B at t 600, and
##   another Hexy's B x12, A x12, then figure 8 x12. At 24 h B -> 8 twelve times.
##   At 12 h B -> A, then A -> 4 because a second history has A x12 -> 4 x12,
##   tied with A -> 8 and the lower follower wins. Thus two 12 h steps say 4,
##   while the required one 24 h transition says 8, due at t 624.
func table_mine() -> Array:
	return run(480, repeat(1, 6) + repeat(2, 6) + repeat(4, 6) + repeat(1, 6) + repeat(2, 6))


func tomorrow_mine() -> Array:
	return [row(600, 2)]


func tomorrow_others() -> Dictionary:
	return {"o": run(480, repeat(2, 12) + repeat(1, 12) + repeat(8, 12)),
		"p": run(360, repeat(1, 12) + repeat(4, 12))}


func _test_table_and_one_step_tomorrow() -> void:
	var mine: Array = table_mine()
	var f: Dictionary = F.forecast(mine, {}, today)
	check(String(f.get("method", "")) == "table" and int(f.get("figure", -1)) == 4 and int(f.get("for", -1)) == 515,
		"no like stretch: later today is the table's follower of B at 6 hours, C (got %s)" % str(f))
	check(F.forecast(mine, {}, tomorrow).is_empty(),
		"the 24-hour table has no follower of B in this short history")
	var ft: Dictionary = F.forecast(tomorrow_mine(), tomorrow_others(), tomorrow)
	check(String(ft.get("method", "")) == "table" and int(ft.get("figure", -1)) == 8 and int(ft.get("for", -1)) == 624,
		"tomorrow follows B to 8 at the 24-hour gap, due at t 624 (got %s)" % str(ft))
	var t12: RefCounted = F.count_table([F.index(tomorrow_others()["o"]), F.index(tomorrow_others()["p"])], 12)
	check(t12.follower(t12.follower(2)) == 4,
		"control: two 12-hour transitions would say 4, a different figure")
	# The met Hexys count in the table: mine holds one row of 8, never followed
	# in mine; o went 8 x6 then 16 x6, so 8 -> 16 six times at 6 hours.
	var fo: Dictionary = F.forecast([row(600, 8)], {"o": run(480, repeat(8, 6) + repeat(16, 6))}, today)
	check(int(fo.get("figure", -1)) == 16 and String(fo.get("method", "")) == "table",
		"the table counts the histories of the Hexys met: 8 -> 16")
	# A tie in the table goes to the lower figure. At 6 h: 2->2 six times and
	# 2->1 six times, so 1 wins. At 24 h this short history has no follower.
	var o2: Dictionary = {"o": run(480, repeat(2, 12) + repeat(1, 12))}
	check(int(F.forecast([row(600, 2)], o2, today).get("figure", -1)) == 1, "a tie in the table goes to the lower figure")
	check(F.forecast([row(600, 2)], o2, tomorrow).is_empty(),
		"tomorrow has no 24-hour follower: no forecast")


## A bad timestamp must stay a hole. Every row here otherwise has six valid
## levels, so accepting any bad day or hour would create an indexed sample.
func _test_invalid_timestamps() -> void:
	var bad_days: Array = [1.5, "10", -1, NAN, INF]
	for day: Variant in bad_days:
		var sample: Array = row(240, 1)
		sample[0] = day
		check(F.index([sample]).is_empty(), "refuse day %s instead of turning it into a sample" % str(day))
	var bad_hours: Array = [5.5, "5", -1, NAN, INF, 24, 25]
	for hour: Variant in bad_hours:
		var sample: Array = row(245, 1)
		sample[1] = hour
		check(F.index([sample]).is_empty(), "refuse hour %s instead of turning it into a sample" % str(hour))
	var whole: Array = row(245, 1)
	whole[0] = 10.0
	whole[1] = 5.0
	check(F.index([whole]).has(245), "numeric whole day and hour remain valid")
	check(F.hour_index(10.5, 5) == -1 and F.hour_index(10, 24) == -1
		and F.hour_index("10", 5) == -1 and F.hour_index(10, 5) == 245,
		"hour_index refuses malformed day and hour before making a key")
	var invalid_now: Array = row(600, 2)
	invalid_now[1] = "0"
	check(F.forecast([invalid_now], tomorrow_others(), tomorrow).is_empty(),
		"a malformed present hour cannot make a valid-looking forecast")
	check(F.forecast(tomorrow_mine(), tomorrow_others(), {"key": "bad", "ahead": 24.5}).is_empty(),
		"a fractional horizon cannot be rounded into a due hour")
	var rec: Dictionary = {"made": 600, "for": 624.5, "ahead": 24, "from": 2,
		"figure": 8, "method": "table"}
	var records: Array = [rec]
	check(F.settle(records, [row(624, 8)], {}) == 0 and not rec.has("came"),
		"a fractional due hour cannot score against a real hourly sample")
	rec["for"] = "624"
	check(F.settle(records, [row(624, 8)], {}) == 0 and not rec.has("came"),
		"a textual due hour cannot score against a real hourly sample")
	rec["for"] = 624
	rec["ahead"] = 24.5
	check(F.settle(records, [row(624, 8)], {}) == 0 and not rec.has("came"),
		"a fractional gap cannot become the score's table hour")
	var bad_table: RefCounted = F.count_table([F.index(tomorrow_others()["o"])], 24.5)
	check(bad_table.follower(2) == -1,
		"a fractional table gap cannot count a transition")
	check(F.cast(6, PackedByteArray([0x55, 0xB4, 0xCD, 0x76, 0x06]), 700.5).is_empty(),
		"a fractional cast hour cannot become a record")


func _test_exact_hour_bound() -> void:
	check(F.MAX_EXACT_FLOAT_INT == (1 << 53) - 1 and F.MAX_T <= F.MAX_EXACT_FLOAT_INT
		and (F.MAX_DAY + 1) * 24 + 23 > F.MAX_EXACT_FLOAT_INT,
		"the last accepted day is the largest whose every hour fits exactly in a float")
	check(F.hour_index(F.MAX_DAY, 23) == F.MAX_T
		and F.hour_index(float(F.MAX_DAY), 23.0) == F.MAX_T
		and F.hour_index(F.MAX_DAY + 1, 0) == -1,
		"the final hour is exact for integer and float inputs; the next day is refused")


## The present figure never seen followed: mine 1 x6 then 63 at t 486. The
## table at 6 h saw 1 -> 63 only, nothing after 63: no forecast. No history at
## all: no forecast (another Hexy's alone makes none: there is no now).
func _test_never_seen() -> void:
	var mine: Array = run(480, repeat(1, 6) + [63])
	check(F.forecast(mine, {}, today).is_empty() and F.forecast(mine, {}, tomorrow).is_empty(),
		"a present figure never followed: no forecast at either horizon")
	check(F.no_forecast(mine, {}), "so a shake may cast")
	check(F.forecast([], {}, today).is_empty() and F.forecast([], {"o": table_mine()}, today).is_empty(),
		"no history of mine: no forecast")
	check(not F.no_forecast(table_mine(), {}), "with a forecast a shake does not cast")


# -- the score -----------------------------------------------------------------

## The table forecasts above: today made t 509 for t 515, figure C = 4;
## tomorrow made t 600 for t 624, figure 8.
##   a row at t 514 is not t 515: nothing is scored;
##   t 515 = 0b110 (6): today scored, came 6, 4 ^ 6 = 0b010, one line wrong,
##     5 of 6 right;
##   settled again with t 515 = 63: nothing changes (scored once);
##   t 623 = 0: tomorrow still waits; t 624 = 0: scored, 8 ^ 0 one line wrong.
## A second today forecast (figure 63 for t 516, which comes 0): 0 right; the
## running average for later today is (5 + 0) / 2 = 2.5 over 2.
func _test_scoring() -> void:
	var mine: Array = table_mine()
	var recs: Array = [F.forecast(mine, {}, today), F.forecast(tomorrow_mine(), tomorrow_others(), tomorrow)]
	check(F.settle(recs, mine + [row(514, 4)], {}) == 0 and not recs[0].has("came"),
		"a row at another hour scores nothing (t 515 is still a hole)")
	var m2: Array = mine + [row(514, 4), row(515, 6)]
	check(F.settle(recs, m2, {}) == 1 and int(recs[0].get("came", -1)) == 6 and int(recs[0].get("right", -1)) == 5,
		"at its hour the forecast is scored: came 6, 5 of 6 lines right")
	check(not recs[1].has("came"), "tomorrow's forecast waits for its own hour")
	check(F.settle(recs, mine + [row(515, 63)], {}) == 0 and int(recs[0]["came"]) == 6 and int(recs[0]["right"]) == 5,
		"a forecast is scored once")
	check(F.settle(recs, m2 + [row(623, 0)], {}) == 0 and not recs[1].has("came"),
		"tomorrow is not scored an hour before it is due")
	check(F.settle(recs, m2 + [row(624, 0)], {}) == 1 and int(recs[1].get("came", -1)) == 0
		and int(recs[1].get("right", -1)) == 5,
		"tomorrow is scored at t 624: 5 of 6")
	var r: Dictionary = F.running(recs, "today")
	check(int(r["n"]) == 1 and is_equal_approx(float(r["mean"]), 5.0), "later today: 5 of 6 over 1")
	recs.append({"made": 510, "for": 516, "ahead": 6, "horizon": "today", "from": 2, "figure": 63, "method": "table"})
	F.settle(recs, m2 + [row(516, 0)], {})
	r = F.running(recs, "today")
	check(int(r["n"]) == 2 and is_equal_approx(float(r["mean"]), 2.5), "the running average: (5 + 0) / 2 = 2.5 over 2")
	check(F.running([], "tomorrow")["mean"] == null and int(F.running([], "tomorrow")["n"]) == 0,
		"nothing scored: no average (absent), count 0")
	# A cast is never scored, even given an hour that came.
	var c: Dictionary = F.cast(2, PackedByteArray([0x55, 0xB4, 0xCD, 0x76, 0x06]), 509)
	c["for"] = 515
	var with_cast: Array = [c]
	check(F.settle(with_cast, m2, {}) == 0 and not c.has("came"), "a cast is never scored")
	var counted: Dictionary = c.duplicate()
	counted.merge({"came": 47, "right": 6, "horizon": "today"})
	check(int(F.running([counted], "today")["n"]) == 0, "and never counted in the average")
	check(F.lines_right(37, 37) == 6 and F.lines_right(37, 37 ^ 63) == 0 and F.lines_right(4, 6) == 5,
		"lines right out of six")


func _test_incomplete_score_hours() -> void:
	var base: Dictionary = {"made": 600, "for": 624, "ahead": 24, "horizon": "today",
		"from": 2, "figure": 8, "method": "table"}
	for field: String in ["made", "for", "ahead"]:
		var missing: Dictionary = base.duplicate()
		missing.erase(field)
		check(F.settle([missing], [row(624, 8)], {}) == 0 and not missing.has("came")
			and int(F.running([missing], "today")["n"]) == 0,
			"a forecast missing %s is neither scored nor counted" % field)
		for bad: Variant in [null, "24", 1.5, NAN, INF, -1]:
			var malformed: Dictionary = base.duplicate()
			malformed[field] = bad
			check(F.settle([malformed], [row(624, 8)], {}) == 0 and not malformed.has("came")
				and int(F.running([malformed], "today")["n"]) == 0,
				"a forecast with %s=%s is neither scored nor counted" % [field, str(bad)])


# -- the mark for new ----------------------------------------------------------

## surprise = -ln((count + 1) / (row + 64)).
##   count 3 of row 16: -ln(4 / 80) = 2.9957 -> not new;
##   count 3 of row 17: -ln(4 / 81) = 3.0082 -> new;
##   an empty row: ln 64 = 4.159 -> new.
## Through settle (later today, gap 6): mine is figure 1 from t 480 to 515; the
## forecast made at t 509 for t 515. Before t 515 the table saw 1 -> 1 at 6 h
## 29 times (t 480..508). What came 1: -ln(30 / 93) = 1.131, not new. What
## came 2 (t 515 = 2): 1 -> 2 never seen, -ln(1 / 93) = 4.533, new.
func _test_surprise_mark() -> void:
	var t: RefCounted = Tendency.new()
	for k in range(16):
		t.add(5, 9 if k < 3 else 10)
	var s16: float = F.surprise(t, 5, 9)
	check(is_equal_approx(s16, -log(4.0 / 80.0)) and not F.is_new(s16), "3 of 16: surprise 2.996, not new")
	t.add(5, 10)
	var s17: float = F.surprise(t, 5, 9)
	check(is_equal_approx(s17, -log(4.0 / 81.0)) and F.is_new(s17), "3 of 17: surprise 3.008, new")
	check(is_equal_approx(F.surprise(t, 7, 1), log(64.0)) and F.is_new(F.surprise(t, 7, 1)), "an empty row: ln 64, new")
	check(not F.is_new(3.0) and F.is_new(3.0001), "new is strictly above 3.0")
	var mine: Array = flat(480, 36, 1)
	var rec: Dictionary = {"made": 509, "for": 515, "ahead": 6, "horizon": "today", "from": 1, "figure": 1, "method": "table"}
	var a: Array = [rec.duplicate()]
	F.settle(a, mine, {})
	check(is_equal_approx(float(a[0]["surprise"]), -log(30.0 / 93.0)) and a[0]["new"] == false,
		"what came as often before: surprise 1.131, no mark")
	var b: Array = [rec.duplicate()]
	F.settle(b, with_at(mine, 515, 2), {})
	check(is_equal_approx(float(b[0]["surprise"]), log(93.0)) and b[0]["new"] == true,
		"what came never seen after it: surprise 4.533, marked new")


# -- the cast ------------------------------------------------------------------

## Every one of the 64 ways the six bits of one line can fall, counted (not
## sampled): its three coins (each the parity of two bits) are alike in 16 --
## heads-heads-heads 2*2*2 = 8 ways, tails-tails-tails 8 ways -- one in four.
## The other lines' bits are 0; bit 39 (read by no line) is set so the bytes
## are never all one value.
func _test_cast_rate_exact() -> void:
	for line in range(6):
		var changed: int = 0
		var outcomes: int = 0
		for v in range(64):
			var noise := PackedByteArray([0, 0, 0, 0, 0x80])
			for b in range(6):
				if (v >> b) & 1 == 1:
					var n: int = line * 6 + b
					noise[n >> 3] = noise[n >> 3] | (1 << (n & 7))
			var c: Dictionary = CastScript.noise_cast(0, noise)
			outcomes += 1
			if (int(c["moving"]) >> line) & 1 == 1:
				changed += 1
		check(outcomes == 64 and changed == 16, "line %d changes in exactly 16 of its 64 outcomes (one in four; got %d)" % [line + 1, changed])


## Bytes 55 B4 CD 76 06 (hex), bit 0 of byte 0 first. Coins, line 1 first:
##   line 1: bits 0..5 = 1 0 1 0 1 0 -> coins 1 1 1  alike, changes
##   line 2: bits 6..11 = 1 0 0 0 1 0 -> coins 1 0 1
##   line 3: bits 12..17 = 1 1 0 1 1 0 -> coins 0 1 1
##   line 4: bits 18..23 = 1 1 0 0 1 1 -> coins 0 0 0  alike, changes
##   line 5: bits 24..29 = 0 1 1 0 1 1 -> coins 1 1 0
##   line 6: bits 30..35 = 1 0 0 1 1 0 -> coins 1 1 1  alike, changes
## moving = 0b101001 = 41; from 0b000110 = 6 the cast is 6 ^ 41 = 47; throws
## (6 old yin, 7, 8, 9 old yang) 6 7 7 6 8 6.
func _test_cast_same_bytes() -> void:
	var noise := PackedByteArray([0x55, 0xB4, 0xCD, 0x76, 0x06])
	var c: Dictionary = CastScript.noise_cast(6, noise)
	check(c.get("coins", []) == [1, 1, 1, 1, 0, 1, 0, 1, 1, 0, 0, 0, 1, 1, 0, 1, 1, 1],
		"the coins are read from the bytes (got %s)" % str(c.get("coins")))
	check(int(c.get("moving", -1)) == 41 and int(c.get("figure", -1)) == 47 and int(c.get("bits", -1)) == 6,
		"three alike and the line changes: lines 1, 4, 6 -> 47")
	check(c.get("throws", []) == [6, 7, 7, 6, 8, 6], "the throws read the same")
	check(CastScript.noise_cast(6, noise) == c and str(CastScript.noise_cast(6, noise.duplicate())) == str(c),
		"the same bytes give the same cast")
	check(CastScript.noise_cast(6, PackedByteArray([1, 2, 3, 4])).is_empty(), "fewer than 5 bytes: no cast")
	check(CastScript.noise_cast(6, PackedByteArray([7, 7, 7, 7, 7, 7])).is_empty(), "bytes all of one value (no noise): no cast")
	var rec: Dictionary = F.cast(6, noise, 700)
	check(String(rec.get("method", "")) == "cast" and int(rec.get("figure", -1)) == 47 and int(rec.get("from", -1)) == 6
		and int(rec.get("made", -1)) == 700 and not rec.has("for"),
		"the cast's record is marked cast, with no hour to be scored at")
	check(F.cast(6, PackedByteArray(), 700).is_empty(), "no bytes: no cast record")


## No random number generator and no clock in what was written here: the
## noise cast's two functions and the whole oracle file are read.
func _test_no_rng_no_clock() -> void:
	var src: String = FileAccess.get_file_as_string(SRC_CAST)
	var body: String = _func_text(src, "noise_cast") + _func_text(src, "_noise_bit")
	check(body.contains("noise[") and body.length() > 200, "the noise cast's source is read (%d chars)" % body.length())
	check(_rng_words(body).is_empty(), "the noise cast draws no random number of its own %s" % str(_rng_words(body)))
	check(not _rng_words(_func_text(src, "tap_cast")).is_empty(), "control: the detector finds the original's tap_cast generator")
	var fsrc: String = FileAccess.get_file_as_string(SRC_FORECAST)
	check(fsrc.length() > 1000 and _rng_words(fsrc).is_empty(), "the oracle draws no random number")
	var clocky: Array = []
	for w: String in ["Time.", "OS.", "Clock", "FileAccess", "user://"]:
		if _code_only(fsrc).contains(w):
			clocky.append(w)
	check(clocky.is_empty(), "the oracle reads no clock and no file %s" % str(clocky))


func _func_text(src: String, name: String) -> String:
	var at: int = src.find("static func %s(" % name)
	if at < 0:
		return ""
	var end: int = src.find("\nstatic func ", at + 1)
	var end2: int = src.find("\n## ", at + 1)
	if end2 >= 0 and (end < 0 or end2 < end):
		end = end2
	return src.substr(at, (end - at) if end >= 0 else -1)


func _rng_words(text: String) -> Array:
	var out: Array = []
	var code: String = _code_only(text)
	for w: String in ["RandomNumberGenerator", "randi", "randf", "randomize", "rand_from_seed", "randfn"]:
		if code.contains(w):
			out.append(w)
	return out


## The text with every comment taken out.
func _code_only(text: String) -> String:
	var out: PackedStringArray = PackedStringArray()
	for line: String in text.split("\n"):
		var at: int = line.find("#")
		out.append(line.substr(0, at) if at >= 0 else line)
	return "\n".join(out)
