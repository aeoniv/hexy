extends SceneTree
## Step B11, slice 3 (the pure half of "move to one rhythm"): scripts/logic/mesh/
## beat.gd -- the beat instants on the room's clock, and a person's own steps
## (handed in as times) against them.
##
## Gate held here: "three phones buzz one beat at one instant of the room's clock;
## a phone whose person steps on the beat says so; a phone lying still says not;
## no motion stream leaves a phone". The stand-in phones are three instances of a
## small holder that got the same start message (through a JSON round trip, as the
## mesh gives it) and sense steps of their own.

const Beat := preload("res://scripts/logic/mesh/beat.gd")
const SRC := "res://scripts/logic/mesh/beat.gd"

var failures: int = 0
var checks: int = 0


func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST BEAT (B11 slice 3, pure half) ---")
	_test_period()
	_test_instants()
	_test_three_phones()
	_test_next()
	_test_judged_beats()
	_test_on_the_beat()
	_test_off_the_beat()
	_test_lying_still()
	_test_edges()
	_test_thresholds()
	_test_chance()
	_test_junk_steps()
	_test_only_the_result()
	_test_no_motion()
	_test_source()
	print("--- %d checks, %d failed ---" % [checks, failures])
	quit(1 if failures > 0 else 0)


## The steps of a person who follows the beat: one near every beat from `first`
## to `last`, each `jitter(i)` ms from it.
func _follow(period: int, at: int, first: int, last: int, jitter: Callable) -> Array:
	var out: Array = []
	for b: int in Beat.instants(period, at, float(first), float(last)):
		out.append(float(b) + float(jitter.call(out.size())))
	return out


func _test_period() -> void:
	check(Beat.valid_period(500) and Beat.valid_period(2000) and Beat.valid_period(600) and Beat.valid_period(600.0), "period: 500 to 2000 ms, as a whole number (a JSON float that is whole too)")
	check(not Beat.valid_period(499) and not Beat.valid_period(2001) and not Beat.valid_period(0) and not Beat.valid_period(-600), "period: not under 500 or over 2000")
	check(not Beat.valid_period(600.5) and not Beat.valid_period("600") and not Beat.valid_period(null) and not Beat.valid_period(NAN) and not Beat.valid_period(INF) and not Beat.valid_period(true),
		"period: not a fraction, a text, null, NAN, INF or a bool")


func _test_instants() -> void:
	var xs: Array[int] = Beat.instants(600, 100000, 100000.0, 103000.0)
	check(xs == [100000, 100600, 101200, 101800, 102400, 103000], "instants: at, at + period, ... to the edge of the window, edges in (%s)" % str(xs))
	xs = Beat.instants(600, 100000, 101000.0, 102000.0)
	check(xs == [101200, 101800], "instants: a window in the middle holds the beats inside it only (%s)" % str(xs))
	xs = Beat.instants(600, 100000, 99000.0, 100700.0)
	check(xs == [100000, 100600], "instants: none before the act's own instant (%s)" % str(xs))
	check(Beat.instants(600, 100000, 90000.0, 99999.0).is_empty(), "instants: a window wholly before the act holds none")
	check(Beat.instants(499, 100000, 100000.0, 103000.0).is_empty() and Beat.instants(600, 100000, 103000.0, 100000.0).is_empty() and Beat.instants(600, 100000, NAN, 1.0).is_empty(),
		"instants: none for a period that is not valid, a window that runs backwards, or a time that is not a number")
	var long: Array[int] = Beat.instants(500, 0, 0.0, 99999999.0)
	check(long.size() == Beat.MAX_BEATS, "instants: a window of more than %d beats is cut at %d" % [Beat.MAX_BEATS, Beat.MAX_BEATS])
	var all_whole: bool = true
	for b: int in Beat.instants(700, 123457, 123457.0, 140000.0):
		if (b - 123457) % 700 != 0:
			all_whole = false
	check(all_whole, "instants: every one is the instant plus a whole number of periods")


## Three phones that each heard the same start (period and instant, through JSON,
## so the numbers are floats) list the same beats, whatever window each looks at
## and whatever its own clock reads inside the window.
func _test_three_phones() -> void:
	var wire: Dictionary = JSON.parse_string(JSON.stringify({"at": 105000, "args": {"period_ms": 600}}))
	var phones: Array = []
	for i in 3:
		phones.append({"period": int((wire["args"] as Dictionary)["period_ms"]), "at": int(wire["at"])})
	var lists: Array = []
	for p: Dictionary in phones:
		lists.append(Beat.instants(int(p["period"]), int(p["at"]), 105000.0, 111000.0))
	check(lists[0] == lists[1] and lists[1] == lists[2] and (lists[0] as Array).size() == 11, "three phones: the same 11 beat instants from 105000 to 111000 (%s)" % str(lists[0]))
	# different windows (each phone starts and ends where it likes) agree on the instants they share
	var a: Array[int] = Beat.instants(600, 105000, 105000.0, 108000.0)
	var b: Array[int] = Beat.instants(600, 105000, 106000.0, 111000.0)
	var overlap: Array = []
	for t: int in a:
		if b.has(t):
			overlap.append(t)
	check(overlap == [106200, 106800, 107400, 108000], "three phones: windows that overlap agree on the beats in the overlap (%s)" % str(overlap))
	# the same instants after a phone's own clock reading is off by a fraction of a ms (the window moves, the beats do not)
	check(Beat.instants(600, 105000, 105000.4, 108000.4) == [105600, 106200, 106800, 107400, 108000], "three phones: a window that starts a fraction of a millisecond late still lists the whole-number beats")


func _test_next() -> void:
	check(Beat.next_instant(600, 100000, 90000.0) == 100000 and Beat.next_instant(600, 100000, 100000) == 100000, "next: before the act, or at it, the first beat")
	check(Beat.next_instant(600, 100000, 100001.0) == 100600 and Beat.next_instant(600, 100000, 100600) == 100600 and Beat.next_instant(600, 100000, 100600.5) == 101200,
		"next: the first beat at or after now")
	check(Beat.next_instant(600, 100000, null) == null and Beat.next_instant(600, 100000, "x") == null and Beat.next_instant(10, 100000, 100000) == null and Beat.next_instant(600, 100000, NAN) == null,
		"next: absent (null) when the time is not a number or the period is not valid")


func _test_judged_beats() -> void:
	# period 500, act at 0, steps sensed over 0..10000: the beat at 0 is not judged (steps before 0 could not be seen), nor the one at 10000
	var xs: Array[int] = Beat.judged_beats(500, 0, 0.0, 10000.0)
	check(xs.size() == 19 and xs[0] == 500 and xs[18] == 9500, "judged beats: those whose whole window (beat +- %d ms) lies inside the span sensed: 500 .. 9500, 19 beats" % Beat.TOLERANCE_MS)
	xs = Beat.judged_beats(500, 0, -100.0, 10100.0)
	check(xs.size() == 21 and xs[0] == 0 and xs[20] == 10000, "judged beats: sensed from a tolerance before the first to a tolerance after the last, all 21 are judged")
	check(Beat.judged_beats(500, 0, 0.0, 150.0).is_empty(), "judged beats: a span shorter than two tolerances judges nothing")


func _test_on_the_beat() -> void:
	var steps: Array = _follow(600, 100000, 100000, 115000, func(i: int) -> float: return float((i * 37) % 121) - 60.0)   # +-60 ms
	var r: Dictionary = Beat.judge(steps, 600, 100000, 100000.0, 115000.0)
	var c: Dictionary = Beat.count(steps, 600, 100000, 100000.0, 115000.0)
	check(bool(r["on_beat"]) and int(r["judged"]) == c["judged"] and int(c["hits"]) == int(c["judged"]) and int(r["judged"]) == 24, "on the beat: steps within 60 ms of every beat say so (judged %d, hit %d)" % [int(c["judged"]), int(c["hits"])])
	# a person who hits most beats, misses a few: 3 misses in 24 is still on the beat
	var some: Array = steps.duplicate()
	some.remove_at(10)
	some.remove_at(6)
	some.remove_at(2)
	var r2: Dictionary = Beat.judge(some, 600, 100000, 100000.0, 115000.0)
	check(bool(r2["on_beat"]) and int(Beat.count(some, 600, 100000, 100000.0, 115000.0)["hits"]) == int(r2["judged"]) - 3, "on the beat: three missed beats in 24 are still on the beat (21 of 24 hold 75%)")
	# two steps to a beat (one on, one between): every beat still has a step near it
	var double_steps: Array = steps.duplicate()
	for s: float in steps:
		double_steps.append(s + 300.0)
	check(bool(Beat.judge(double_steps, 600, 100000, 100000.0, 115000.0)["on_beat"]), "on the beat: a step on the beat and one between is on the beat")
	# the order the steps come in is no matter
	var shuffled: Array = steps.duplicate()
	shuffled.reverse()
	check(Beat.judge(shuffled, 600, 100000, 100000.0, 115000.0) == r, "on the beat: the steps in any order give the same result")


func _test_off_the_beat() -> void:
	var between: Array = _follow(600, 100000, 100000, 115000, func(_i: int) -> float: return 300.0)   # half a beat off
	var r: Dictionary = Beat.judge(between, 600, 100000, 100000.0, 115000.0)
	check(not bool(r["on_beat"]) and int(r["judged"]) == 24 and int(Beat.count(between, 600, 100000, 100000.0, 115000.0)["hits"]) == 0, "off the beat: steps half a beat away say not")
	# their own pace (not the beat's): a step every 530 ms against a beat every 600
	var own: Array = []
	var t: float = 100000.0
	while t < 115000.0:
		own.append(t)
		t += 530.0
	var r2: Dictionary = Beat.judge(own, 600, 100000, 100000.0, 115000.0)
	check(not bool(r2["on_beat"]) and int(r2["judged"]) == 24, "off the beat: a person walking at their own pace (530 ms) against a 600 ms beat says not (hits %d of 24)" % int(Beat.count(own, 600, 100000, 100000.0, 115000.0)["hits"]))
	# a constant lag of 250 ms: a person a half step behind is off
	var behind: Array = _follow(600, 100000, 100000, 115000, func(_i: int) -> float: return 250.0)
	check(not bool(Beat.judge(behind, 600, 100000, 100000.0, 115000.0)["on_beat"]), "off the beat: a constant lag over the tolerance (250 ms) says not")
	# one step in two missing is half the beats: under 75%
	var half: Array = []
	var follow: Array = _follow(600, 100000, 100000, 115000, func(_i: int) -> float: return 0.0)
	for i in follow.size():
		if i % 2 == 0:
			half.append(follow[i])
	check(not bool(Beat.judge(half, 600, 100000, 100000.0, 115000.0)["on_beat"]), "off the beat: steps on every other beat only (half time) say not")


func _test_lying_still() -> void:
	var r: Dictionary = Beat.judge([], 600, 100000, 100000.0, 115000.0)
	check(r == {"on_beat": false, "judged": 24}, "lying still: no steps say not, and still say how many beats were judged (%s)" % str(r))
	check(not bool(Beat.judge([], 600, 100000, 100000.0, 100300.0).get("on_beat", true)), "lying still: and a window too short to judge anything says not")
	var c: Dictionary = Beat.count([], 600, 100000, 100000.0, 115000.0)
	check(c == {"judged": 24, "hits": 0}, "lying still: no hit in any beat")


func _test_edges() -> void:
	# one step at exactly the tolerance counts, one a millisecond beyond does not
	var at_edge: Dictionary = Beat.count([100600.0 + 100.0], 600, 100000, 100500.0, 100800.0)
	var beyond: Dictionary = Beat.count([100600.0 + 101.0], 600, 100000, 100500.0, 100800.0)
	var before: Dictionary = Beat.count([100600.0 - 100.0], 600, 100000, 100500.0, 100800.0)
	check(int(at_edge["judged"]) == 1 and int(at_edge["hits"]) == 1 and int(beyond["hits"]) == 0 and int(before["hits"]) == 1, "edges: a step exactly %d ms from a beat is on it, one more millisecond is not" % Beat.TOLERANCE_MS)
	check(Beat.judge([1.0], 499, 0, 0.0, 10000.0).is_empty() and Beat.judge([1.0], 600, 0, 10000.0, 0.0).is_empty() and Beat.judge([1.0], 600, 0, NAN, 10.0).is_empty(),
		"edges: nothing is judged, nothing is said, for a period that is not valid or a window that is not one")
	check(Beat.count([], 600, 0, 10000.0, 0.0).is_empty(), "edges: count says nothing for a window that is not one")


func _test_thresholds() -> void:
	# a window with exactly 8 beats judged: period 500, beats at 500..4000, sensed 400..4100
	var beats: Array[int] = Beat.judged_beats(500, 0, 400.0, 4100.0)
	check(beats.size() == Beat.MIN_BEATS and beats[0] == 500 and beats[7] == 4000, "thresholds: a window of exactly %d beats (500 .. 4000)" % Beat.MIN_BEATS)
	var six: Array = []
	for i in 6:
		six.append(float(beats[i]))
	var five: Array = six.slice(0, 5)
	check(bool(Beat.judge(six, 500, 0, 400.0, 4100.0)["on_beat"]), "thresholds: 6 of 8 (75%) is on the beat")
	check(not bool(Beat.judge(five, 500, 0, 400.0, 4100.0)["on_beat"]), "thresholds: 5 of 8 (62.5%) is not")
	# seven beats judged, all hit: too few to say
	var seven: Array[int] = Beat.judged_beats(500, 0, 400.0, 3600.0)
	var all7: Array = []
	for b: int in seven:
		all7.append(float(b))
	var r: Dictionary = Beat.judge(all7, 500, 0, 400.0, 3600.0)
	check(seven.size() == Beat.MIN_BEATS - 1 and not bool(r["on_beat"]) and int(r["judged"]) == 7, "thresholds: 7 beats judged, every one hit, is too few to say on the beat (judged %d)" % int(r["judged"]))


## The numbers are chosen, so the claim made for them is worked out here: a
## person stepping at random, one step per beat, passes by luck about 1 time in
## 20 at the fastest period, and the slower the period the less.
func _test_chance() -> void:
	var tail: Callable = func(period: int) -> float:
		var p: float = float(2 * Beat.TOLERANCE_MS) / float(period)
		var n: int = Beat.MIN_BEATS
		var need: int = int(ceil(float(n * Beat.HIT_PERCENT) / 100.0))
		var sum: float = 0.0
		for k in range(need, n + 1):
			var comb: float = 1.0
			for j in k:
				comb = comb * float(n - j) / float(j + 1)
			sum += comb * pow(p, k) * pow(1.0 - p, n - k)
		return sum
	var fast: float = tail.call(Beat.MIN_PERIOD_MS)
	var slow: float = tail.call(Beat.MAX_PERIOD_MS)
	check(fast > 0.04 and fast < 0.06, "chance: at %d ms, 6 hits in 8 beats come by luck %.1f%% of the time (about 1 in 20)" % [Beat.MIN_PERIOD_MS, fast * 100.0])
	check(slow < 0.001, "chance: at %d ms, %.4f%%" % [Beat.MAX_PERIOD_MS, slow * 100.0])
	check(Beat.MIN_BEATS == 8 and Beat.HIT_PERCENT == 75 and Beat.TOLERANCE_MS == 100 and Beat.MIN_PERIOD_MS == 500 and Beat.MAX_PERIOD_MS == 2000, "chance: the constants are the ones the claim is about")


func _test_junk_steps() -> void:
	var good: Array = _follow(600, 100000, 100000, 115000, func(_i: int) -> float: return 20.0)
	var junk: Array = good.duplicate()
	junk.append_array(["12", null, NAN, INF, -INF, true, [1, 2], {"t": 5}, Vector2.ONE])
	check(Beat.judge(junk, 600, 100000, 100000.0, 115000.0) == Beat.judge(good, 600, 100000, 100000.0, 115000.0), "junk: a step that is not a finite number is skipped, the result is the same")
	var far: Array = good.duplicate()
	far.append_array([-5000.0, 0.0, 99999999.0])
	check(Beat.judge(far, 600, 100000, 100000.0, 115000.0) == Beat.judge(good, 600, 100000, 100000.0, 115000.0), "junk: steps far outside the span change nothing")
	var ints: Array = []
	for s: float in good:
		ints.append(int(s))
	check(bool(Beat.judge(ints, 600, 100000, 100000.0, 115000.0)["on_beat"]), "junk: steps as whole numbers are taken")
	var wire: Variant = JSON.parse_string(JSON.stringify(good))
	check(Beat.judge(wire as Array, 600, 100000, 100000.0, 115000.0) == Beat.judge(good, 600, 100000, 100000.0, 115000.0), "junk: steps after a JSON round trip give the same result")


## Only the result leaves a phone.
func _test_only_the_result() -> void:
	var steps: Array = _follow(600, 100000, 100000, 115000, func(_i: int) -> float: return 10.0)
	var r: Dictionary = Beat.judge(steps, 600, 100000, 100000.0, 115000.0)
	var names: Array = r.keys()
	names.sort()
	check(names == ["judged", "on_beat"] and r["on_beat"] is bool and r["judged"] is int, "only the result: what judge() gives is the two keys, a bool and a whole number, and nothing else")
	check(Beat.result_error(r) == "" and Beat.result_error({"on_beat": false, "judged": 0}) == "" and Beat.result_error(JSON.parse_string(JSON.stringify(r))) == "", "only the result: result_error() accepts it, also after a JSON round trip")
	var bad: Array = [
		null, [], 5, "x", {}, {"on_beat": true}, {"judged": 3},
		{"on_beat": true, "judged": 3, "steps": [1.0, 2.0]},
		{"on_beat": true, "judged": 3, "hits": 2},
		{"on_beat": "yes", "judged": 3}, {"on_beat": 1, "judged": 3}, {"on_beat": true, "judged": -1},
		{"on_beat": true, "judged": 2.5}, {"on_beat": true, "judged": "3"}, {"on_beat": true, "judged": Beat.MAX_JUDGED + 1},
		{"on_beat": true, "judged": NAN}, {"on_beat": true, "judged": [1, 2, 3]}, {"on_beat": true, "times": [1.0]},
	]
	var taken: int = 0
	for candidate: Variant in bad:
		if Beat.result_error(candidate) == "":
			taken += 1
	check(taken == 0, "only the result: step times, a count of hits, an extra key, a wrong type or a number out of range are none of a result (%d taken of %d)" % [taken, bad.size()])
	# what the person did is not in what is sent: a thousand different step sets that judge the same give the same dictionary
	var other: Array = _follow(600, 100000, 100000, 115000, func(i: int) -> float: return float((i * 53) % 161) - 80.0)
	check(Beat.judge(other, 600, 100000, 100000.0, 115000.0) == r, "only the result: two different people's steps, both on the beat, give the one same result: nothing of the steps is in it")


## Beat has no state, and takes times only.
func _test_no_motion() -> void:
	var b: Object = Beat.new()
	var held: int = 0
	for prop: Dictionary in b.get_property_list():
		if (int(prop["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			held += 1
	check(held == 0, "no motion: the part holds no variable at all: no step, no time, no stream is kept between calls")
	var thousand: Array = []
	for i in 5000:
		thousand.append(100000.0 + float(i) * 3.0)
	var r: Dictionary = Beat.judge(thousand, 600, 100000, 100000.0, 115000.0)
	check(r.size() == 2 and r.has("on_beat") and r.has("judged"), "no motion: 5000 times in, two keys out")


func _test_source() -> void:
	var text: String = FileAccess.get_file_as_string(SRC)
	check(text != "" and not text.contains("res://scripts/logic/q6") and not text.contains("res://scripts/integration") and not text.contains("res://ui"),
		"source: the file loads nothing from the q6 folder, the shell or the ui")
	var clean: bool = true
	for call: String in ["Time.", "OS.", "Clock", "randi", "randf", "FileAccess", "DirAccess", "await", "Timer", "Input.", "Engine.", "Vector3", "get_accelerometer", "get_gravity"]:
		if text.contains(call):
			clean = false
	check(clean, "source: no system time, no clock, no file, no timer, no randomness, no sensor and no vector (no acceleration, no position)")
	var loads: int = text.count("preload(") + text.count("load(")
	check(loads == 0, "source: it loads nothing at all")
