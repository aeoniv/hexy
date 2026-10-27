extends SceneTree
## Step B11, slice 5 (the pure half of "shoot one moment"): scripts/logic/mesh/
## shot_gate.gd -- the arm gate, the frame nearest the instant, the moment's
## record.
##
## Gates held here: "the arm is refused while a clock is over 1 ms of jitter or
## over 5 minutes old, naming the late phone; each phone's kept frame is the one
## nearest the instant by its own pinned time stamp, or the spread is stated; the
## moment is kept on every phone that took part". Three stand-in phones, each
## with a camera of its own that starts at its own time (the first prototype's
## two handsets started 218 ms apart: ix64-hexy docs/hexcam.md lines 662-670),
## each frame stamped on the room's clock.

const Gate := preload("res://scripts/logic/mesh/shot_gate.gd")
const SRC := "res://scripts/logic/mesh/shot_gate.gd"

const A := "a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1"
const B := "b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2"
const C := "c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3"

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
	print("\n--- TEST SHOT GATE (B11 slice 5, pure half) ---")
	_test_constants()
	_test_arm_accepts()
	_test_arm_refuses_naming_the_late_phone()
	_test_arm_edges()
	_test_arm_no_clock()
	_test_arm_then_accepted()
	_test_arm_no_input_changed()
	_test_instant_and_clock_problem()
	_test_own_quality()
	_test_nearest()
	_test_three_cameras()
	_test_result()
	_test_moment()
	_test_source()
	print("--- %d checks, %d failed ---" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _q(jitter: Variant, age: Variant, ok: bool = true) -> Dictionary:
	var d: Dictionary = {"ok": ok}
	if jitter != null:
		d["jitter_ms"] = jitter
	if age != null:
		d["age_ms"] = age
	return d


func _test_constants() -> void:
	check(Gate.ARM_LEAD_MS == 4000 and Gate.MAX_JITTER_MS == 1.0 and Gate.MAX_CLOCK_AGE_MS == 300000,
		"constants: the arm is 4 s ahead (the camera binds, then the shutter leads: build 720), the jitter limit 1 ms, the age limit 5 minutes (cam_session.gd lines 161, 179)")


func _test_arm_accepts() -> void:
	var quality: Dictionary = {B: _q(0.4, 1200), C: _q(0.9, 3000)}
	var r: Dictionary = Gate.arm(100000.4, [B, C], quality)
	check(bool(r["ok"]) and r["reason"] == "" and (r["late"] as Array).is_empty() and (r["why"] as Dictionary).is_empty(), "arm: clocks inside the limits, the arm goes")
	check(r["at"] == 104000, "arm: the take is four seconds after the tap, a whole number of ms (100000.4 -> 104000)")
	check(is_equal_approx(float(r["worst_ms"]), 0.9), "arm: the worst jitter of the clocks that held is stated (0.9)")
	check(Gate.arm(100000.6, [B], {B: _q(0.1, 0)})["at"] == 104001, "arm: the instant rounds as a whole number (100000.6 -> 104001)")
	check(Gate.arm(100000, [C, B, B, C], quality)["ok"] == true, "arm: a phone named twice is checked once")


func _test_arm_refuses_naming_the_late_phone() -> void:
	var quality: Dictionary = {B: _q(0.4, 1200), C: _q(1.8, 3000)}
	var r: Dictionary = Gate.arm(100000, [B, C], quality)
	check(not bool(r["ok"]) and r["at"] == null, "refused: a phone whose clock is over 1 ms of jitter stops the arm, no instant is given")
	check(r["late"] == [C] and (r["why"] as Dictionary).keys() == [C], "refused: the late phone is named in the list (%s)" % str(r["late"]))
	check(String(r["reason"]).contains(Gate.short(C)) and String(r["reason"]).contains("1.8") and not String(r["reason"]).contains(Gate.short(B)),
		"refused: the sentence names the late phone and its jitter, and not the good one (%s)" % String(r["reason"]))
	check(is_equal_approx(float(r["worst_ms"]), 0.4), "refused: the worst jitter among the clocks that held is still stated")
	# too old
	var old: Dictionary = Gate.arm(100000, [B, C], {B: _q(0.4, 1200), C: _q(0.2, 6 * 60000)})
	check(not bool(old["ok"]) and old["late"] == [C] and String(old["reason"]).contains(Gate.short(C)) and String(old["reason"]).contains("6 minutes"),
		"refused: a clock that is old (6 minutes) stops the arm and is named (%s)" % String(old["reason"]))
	# two late: the smaller id first, the other counted
	var both: Dictionary = Gate.arm(100000, [C, B], {B: _q(5.0, 1), C: _q(0.1, 400000)})
	check(both["late"] == [B, C] and String(both["reason"]).contains(Gate.short(B)) and String(both["reason"]).contains("1 more"),
		"refused: two late phones: both in the list, the first named, the other counted (%s)" % String(both["reason"]))


func _test_arm_edges() -> void:
	check(bool(Gate.arm(1, [B], {B: _q(1.0, 300000)})["ok"]), "edges: exactly 1 ms of jitter and exactly 5 minutes old are not over")
	check(not bool(Gate.arm(1, [B], {B: _q(1.001, 0)})["ok"]), "edges: a hair over 1 ms is over")
	check(not bool(Gate.arm(1, [B], {B: _q(0.0, 300001)})["ok"]), "edges: a millisecond over 5 minutes is over")
	check(bool(Gate.arm(1, [B], {B: _q(0, 0)})["ok"]) and bool(Gate.arm(1, [B], {B: _q(1, 5)})["ok"]), "edges: whole numbers are taken as numbers")


func _test_arm_no_clock() -> void:
	var r: Dictionary = Gate.arm(1, [B, C], {B: _q(0.1, 1)})
	check(not bool(r["ok"]) and r["late"] == [C] and String(r["reason"]).contains("no clock"), "no clock: a phone the clock knows nothing of is named, not skipped (%s)" % String(r["reason"]))
	var not_ok: Dictionary = Gate.arm(1, [B], {B: _q(0.1, 1, false)})
	check(not bool(not_ok["ok"]) and String(not_ok["reason"]).contains("no clock"), "no clock: a reading that is not ready is no clock")
	for jitter: Variant in [null, NAN, INF, "0.4", true]:
		var x: Dictionary = Gate.arm(1, [B], {B: _q(jitter, 1)})
		check(not bool(x["ok"]) and String(x["reason"]).contains(Gate.short(B)), "no clock: a jitter that is not a finite number (%s) is no clock" % str(jitter))
	var no_age: Dictionary = Gate.arm(1, [B], {B: _q(0.1, null)})
	check(not bool(no_age["ok"]) and String(no_age["reason"]).contains("no age"), "no age: a clock whose age is not known cannot be called under 5 minutes, and is refused (%s)" % String(no_age["reason"]))
	check(not bool(Gate.arm(1, [B], {B: _q(0.1, NAN)})["ok"]) and not bool(Gate.arm(1, [B], {B: "fine"})["ok"]) and not bool(Gate.arm(1, [B], {B: null})["ok"]), "no age: NAN, a text or null in place of the reading are refused")
	# nothing to arm with
	var none: Dictionary = Gate.arm(1, [], {})
	check(not bool(none["ok"]) and String(none["reason"]).contains("no other phone") and none["at"] == null, "no phone: one phone is not a shot (%s)" % String(none["reason"]))
	check(not bool(Gate.arm(1, ["", 5, null], {})["ok"]), "no phone: ids that are not text are no phones")
	for now: Variant in [null, NAN, INF, "100000"]:
		var n: Dictionary = Gate.arm(now, [B], {B: _q(0.1, 1)})
		check(not bool(n["ok"]) and String(n["reason"]).contains("clock is not ready") and n["at"] == null, "no clock of the starter's own: now = %s refuses with the reason" % str(now))


func _test_arm_then_accepted() -> void:
	var quality: Dictionary = {B: _q(0.4, 1200), C: _q(1.8, 3000)}
	var first: Dictionary = Gate.arm(100000, [B, C], quality)
	# the late phone measures again (its jitter comes under the limit), and the arm is taken
	quality[C] = _q(0.7, 200)
	var second: Dictionary = Gate.arm(100500, [B, C], quality)
	check(not bool(first["ok"]) and bool(second["ok"]) and second["at"] == 104500 and (second["late"] as Array).is_empty(), "refused, then accepted: the same phones, the late one's clock mended: the arm goes, 4 s after this tap")


func _test_arm_no_input_changed() -> void:
	var joined: Array = [C, B]
	var quality: Dictionary = {B: _q(0.4, 1200), C: _q(1.8, 3000)}
	var copy_j: Array = joined.duplicate(true)
	var copy_q: Dictionary = quality.duplicate(true)
	Gate.arm(100000, joined, quality)
	check(joined == copy_j and quality == copy_q, "arm: the lists handed in are not changed")


## The instant is the gate's own; a phone judges its own clock with the same words.
func _test_instant_and_clock_problem() -> void:
	check(Gate.instant(100000.4) == 104000 and Gate.instant(100000.6) == 104001 and Gate.instant(5) == 4005, "instant: the starter's instant rounded plus 4000 ms, a whole number")
	check(Gate.instant(null) == null and Gate.instant(NAN) == null and Gate.instant("1") == null and Gate.instant(INF) == null, "instant: absent (null) when the time is not a number")
	check(Gate.arm(100000.4, [B], {B: _q(0.1, 1)})["at"] == Gate.instant(100000.4), "instant: the arm's instant is that one")
	check(Gate.clock_problem(_q(0.4, 1200)) == "" and Gate.clock_problem(_q(1.0, 300000)) == "", "clock problem: a clock inside the limits has none")
	check(Gate.clock_problem(_q(1.8, 1)).contains("1.8") and Gate.clock_problem(_q(0.1, 600000)).contains("10 minutes") and Gate.clock_problem(_q(0.1, null)).contains("no age")
		and Gate.clock_problem(null).contains("no clock") and Gate.clock_problem(_q(0.1, 1, false)).contains("no clock") and Gate.clock_problem({}).contains("no clock"),
		"clock problem: over 1 ms of jitter, over 5 minutes old, no age, no reading, not ready: each says what the clock is")


func _test_own_quality() -> void:
	var good: Array = [{"ready": true, "spread_ms": 0.3, "age_ms": 500}, {"ready": true, "spread_ms": 0.9, "age_ms": 1500}]
	var own: Dictionary = Gate.own_quality(true, good)
	check(own == {"ok": true, "jitter_ms": 0.9, "age_ms": 1500.0} and Gate.clock_problem(own) == "", "own quality: the worst spread and the oldest age of a phone's offsets to the others, and it passes the gate")
	check(Gate.own_quality(false, good) == {"ok": false} and Gate.own_quality(true, []) == {"ok": false} and Gate.own_quality(true, [good[0], {}]) == {"ok": false} and Gate.own_quality(true, [good[0], null]) == {"ok": false},
		"own quality: a clock that is not ready, no other phone, or a missing offset: not ok, and nothing more")
	check(Gate.own_quality(true, [good[0], {"ready": false, "spread_ms": 0.1, "age_ms": 1}]) == {"ok": false} and Gate.own_quality(true, [{"ready": true, "spread_ms": 0.1}]) == {"ok": false}
		and Gate.own_quality(true, [{"ready": true, "spread_ms": NAN, "age_ms": 1}]) == {"ok": false} and Gate.own_quality(true, [{"ready": true, "spread_ms": "0.1", "age_ms": 1}]) == {"ok": false},
		"own quality: an offset not ready, with no age, or with a spread that is not a number: not ok")
	var slow: Dictionary = Gate.own_quality(true, [{"ready": true, "spread_ms": 1.6, "age_ms": 2000}])
	check(bool(slow["ok"]) and String(Gate.clock_problem(slow)).contains("1.6") and Gate.clock_problem(Gate.own_quality(false, good)).contains("no clock"), "own quality: a spread over 1 ms is ok as a reading and refused by the gate; a clock not ready is no clock")


func _test_nearest() -> void:
	var r: Dictionary = Gate.nearest([99990.0, 100010.5, 100034.0], 100000.0)
	check(r["index"] == 0 and r["at_ms"] == 99990.0 and is_equal_approx(float(r["offset_ms"]), -10.0) and is_equal_approx(float(r["spread_ms"]), 10.0) and r["n"] == 3,
		"nearest: of three frames the one 10 ms before (not 10.5 after) is kept, and the spread stated (%s)" % str(r))
	check(bool(r["covered"]), "nearest: the frames run from before the instant to after it: covered")
	var unsorted: Dictionary = Gate.nearest([100034.0, 99990.0, 100010.5], 100000.0)
	check(unsorted["index"] == 1 and unsorted["at_ms"] == 99990.0, "nearest: frames in any order; the index is the place in the list given")
	var tie: Dictionary = Gate.nearest([99995.0, 100005.0], 100000.0)
	var tie_back: Dictionary = Gate.nearest([100005.0, 99995.0], 100000.0)
	check(tie["index"] == 0 and tie["at_ms"] == 99995.0 and tie_back["index"] == 1 and tie_back["at_ms"] == 99995.0, "nearest: two as near as each other: the earlier stamp, whichever is listed first")
	var exact: Dictionary = Gate.nearest([99990.0, 100000.0, 100010.0], 100000.0)
	check(exact["index"] == 1 and float(exact["spread_ms"]) == 0.0, "nearest: a frame on the instant has a spread of 0")
	# the camera started late: every frame after the instant
	var late: Dictionary = Gate.nearest([100218.0, 100251.0, 100284.0], 100000.0)
	check(late["index"] == 0 and is_equal_approx(float(late["spread_ms"]), 218.0) and not bool(late["covered"]), "nearest: a camera that started 218 ms late keeps its first frame, spread 218 ms, and is not covered")
	var ended: Dictionary = Gate.nearest([99600.0, 99633.0, 99666.0], 100000.0)
	check(ended["index"] == 2 and not bool(ended["covered"]), "nearest: a camera that stopped before the instant is not covered either")
	check(Gate.nearest([], 100000.0).is_empty() and Gate.nearest([99990.0], null).is_empty() and Gate.nearest([99990.0], NAN).is_empty() and Gate.nearest(["a", null, NAN, INF], 100000.0).is_empty(),
		"nearest: no frame, or no instant: nothing is kept, and nothing is made up ({})")
	var junk: Dictionary = Gate.nearest(["x", null, 99998.0, NAN, true, [1], 100100], 100000.0)
	check(junk["index"] == 2 and junk["n"] == 2, "nearest: a stamp that is not a finite number is skipped (the index still counts the list as given)")
	check(Gate.nearest([5], 7)["spread_ms"] == 2.0, "nearest: whole numbers are taken")
	var one: Dictionary = Gate.nearest([100000.5], 100000.0)
	check(not bool(one["covered"]) and one["n"] == 1, "nearest: one frame cannot cover an instant it is not exactly on")


## Three phones, each camera started when it likes (218 ms apart in the field),
## each frame stamped at 30 frames a second on the room's clock.
func _test_three_cameras() -> void:
	var instant: float = 102000.0
	var starts: Array = [101100.0, 101318.0, 101487.5]
	var results: Dictionary = {}
	var spreads: Array = []
	var ids: Array = [A, B, C]
	for i in 3:
		var frames: Array = []
		for k in 60:
			frames.append(float(starts[i]) + float(k) * (1000.0 / 30.0))
		var kept: Dictionary = Gate.nearest(frames, instant)
		spreads.append(float(kept["spread_ms"]))
		check(bool(kept["covered"]) and float(kept["spread_ms"]) <= 1000.0 / 30.0 / 2.0 + 1e-9, "three cameras: phone %d (camera started at %.1f) keeps the frame nearest the instant, within half a frame: %.2f ms" % [i, float(starts[i]), float(kept["spread_ms"])])
		results[ids[i]] = Gate.result_of(kept)
	var rec: Dictionary = Gate.moment(instant, ids, results)
	check(bool(rec["complete"]) and rec["who"] == [A, B, C] and rec["instant_ms"] == 102000, "three cameras: the moment names the three, the instant")
	var biggest: float = 0.0
	for s: float in spreads:
		biggest = maxf(biggest, s)
	check(rec["worst_us"] == int(roundf(biggest * 1000.0)), "three cameras: and the worst of the three spreads (%d us)" % int(rec["worst_us"]))


func _test_result() -> void:
	var kept: Dictionary = Gate.nearest([99990.0, 100010.5], 100000.0)
	var r: Dictionary = Gate.result_of(kept)
	check(r == {"spread_us": 10000, "covered": true}, "result: a spread in whole microseconds and whether the instant was covered (%s)" % str(r))
	check(Gate.result_of({}).is_empty() and Gate.result_of({"index": 1}).is_empty(), "result: nothing kept, nothing said")
	# nothing is filled in: a kept frame without its coverage, or its spread, is refused
	var no_cover: Dictionary = {"spread_ms": 1}
	check(Gate.result_of(no_cover).is_empty() and Gate.result_reason(no_cover).contains("no coverage"), "result: a spread without its coverage gives an empty answer and the reason (%s)" % Gate.result_reason(no_cover))
	check(Gate.result_of({"covered": true}).is_empty() and Gate.result_reason({"covered": true}).contains("no spread"), "result: coverage without a spread is refused too (%s)" % Gate.result_reason({"covered": true}))
	var odd_kept: Array = [null, 5, "x", [], {"spread_ms": -1, "covered": true}, {"spread_ms": NAN, "covered": true}, {"spread_ms": "1", "covered": true}, {"spread_ms": 1, "covered": 1}, {"spread_ms": 1, "covered": null}, {"spread_ms": null, "covered": true}]
	var made_up: int = 0
	for candidate: Variant in odd_kept:
		if not Gate.result_of(candidate).is_empty() or Gate.result_reason(candidate) == "":
			made_up += 1
	check(made_up == 0, "result: a missing, negative, not-a-number, text or null spread, and a coverage that is not a bool, are refused: nothing is made up (%d of %d made up)" % [made_up, odd_kept.size()])
	check(Gate.result_reason(kept) == "" and Gate.result_reason({"spread_ms": 0, "covered": false}) == "" and Gate.result_of({"spread_ms": 0.0004, "covered": false}) == {"spread_us": 0, "covered": false}, "result: and what is whole is taken, a spread of nothing too")
	check(Gate.result_error(r) == "" and Gate.result_error(JSON.parse_string(JSON.stringify(r))) == "", "result: result_error() accepts it, also after a JSON round trip")
	var names: Array = r.keys()
	names.sort()
	check(names == ["covered", "spread_us"], "result: two keys: no frame, no time stamp, no clip")
	var bad: Array = [null, [], 5, "x", {}, {"spread_us": 5}, {"covered": true},
		{"spread_us": 5, "covered": true, "frames": [1.0]}, {"spread_us": 5, "covered": true, "at_ms": 100000.0},
		{"spread_us": 5, "covered": 1}, {"spread_us": -1, "covered": true}, {"spread_us": 2.5, "covered": true},
		{"spread_us": "5", "covered": true}, {"spread_us": Gate.MAX_SPREAD_US + 1, "covered": true}, {"spread_us": NAN, "covered": true}]
	var taken: int = 0
	for candidate: Variant in bad:
		if Gate.result_error(candidate) == "":
			taken += 1
	check(taken == 0, "result: a frame list, a time stamp, an extra key, a wrong type or a number out of range are none of a result (%d taken of %d)" % [taken, bad.size()])


func _test_moment() -> void:
	var ra: Dictionary = {"spread_us": 10000, "covered": true}
	var rb: Dictionary = {"spread_us": 500, "covered": true}
	var rc: Dictionary = {"spread_us": 218000, "covered": false}
	var partial: Dictionary = Gate.moment(100000.4, [C, A, B], {A: ra, B: rb})
	check(partial["who"] == [A, B, C] and partial["instant_ms"] == 100000 and not bool(partial["complete"]), "moment: who took part (sorted), the instant, and not complete while one phone has said nothing")
	check(partial["taken"] == [{"id": A, "spread_us": 10000, "covered": true}, {"id": B, "spread_us": 500, "covered": true}, {"id": C, "spread_us": null, "covered": null}],
		"moment: each phone's spread; the one that said nothing is absent (null), not zero (%s)" % str(partial["taken"]))
	check(partial["worst_us"] == 10000, "moment: the worst spread stated is the largest of those held")
	var full: Dictionary = Gate.moment(100000.4, [A, B, C], {A: ra, B: rb, C: rc})
	check(bool(full["complete"]) and full["worst_us"] == 218000 and (full["taken"] as Array)[2]["covered"] == false, "moment: with all three, it is complete; the late camera's spread and its not covering the instant are in it")
	# the same record on every phone that took part
	var on_a: Dictionary = Gate.moment(100000.4, [B, C, A], {C: rc, B: rb, A: ra})
	var on_b: Dictionary = Gate.moment(100000.4, [A, B, C], {A: ra, B: rb, C: rc})
	check(on_a == on_b and on_a == full, "moment: three phones that heard the same results keep the same record, whatever order they heard them in")
	# one that is not a result is not held; one for a phone that did not take part is not in it
	var odd: Dictionary = Gate.moment(5, [A, B], {A: ra, B: {"spread_us": -3, "covered": true}, C: rc})
	check(odd["taken"] == [{"id": A, "spread_us": 10000, "covered": true}, {"id": B, "spread_us": null, "covered": null}] and not bool(odd["complete"]) and odd["who"] == [A, B],
		"moment: a result that is not exactly a result is not held; a phone that did not take part has no row")
	var none: Dictionary = Gate.moment(5, [A], {})
	check(none["worst_us"] == null and not bool(none["complete"]) and (none["taken"] as Array).size() == 1, "moment: nobody has said anything: no worst spread (null), not complete")
	check(Gate.moment(null, [A], {}).is_empty() and Gate.moment(NAN, [A], {}).is_empty() and Gate.moment(5, [], {}).is_empty() and Gate.moment(5, ["", 5], {}).is_empty(),
		"moment: no instant, or nobody who took part: nothing ({})")
	check(Gate.moment(5, [A, A], {A: ra})["who"] == [A], "moment: a phone named twice is one")
	var wired: Variant = JSON.parse_string(JSON.stringify(full))
	check(wired is Dictionary and (wired as Dictionary)["who"] == [A, B, C] and ((wired as Dictionary)["taken"] as Array).size() == 3, "moment: the record is plain data (it goes through JSON)")


func _test_source() -> void:
	var text: String = FileAccess.get_file_as_string(SRC)
	check(text != "" and not text.contains("res://scripts/logic/q6") and not text.contains("res://scripts/integration") and not text.contains("res://ui"),
		"source: the file loads nothing from the q6 folder, the shell or the ui")
	var clean: bool = true
	for call: String in ["Time.", "OS.", "Clock", "randi", "randf", "FileAccess", "DirAccess", "await", "Timer", "Engine.", "Camera"]:
		if text.contains(call):
			clean = false
	check(clean, "source: no system time, no clock, no file, no timer, no randomness, no camera")
	check(text.count("preload(") + text.count("load(") == 0, "source: it loads nothing at all")
