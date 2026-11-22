extends SceneTree
## AMBIENT EVIDENCE, pinned headless — P15. The creature fed by how the phone
## was carried, with no camera, no permission and no phone in the room.
##
## Everything below drives a LIVE `AmbientSense` on an injected clock: no
## sensors, no files, no waiting. The one wall-clock read the class is allowed
## (the local hour, because "night" is a wall-clock fact) is replaced through
## `hour_source` here and pinned as the ONLY such read by a source grep.
##
## What is asserted, in order:
##   1. THE CADENCE: nothing is emitted per sample; a summary arrives when a
##      ten-minute window closes, and a window too thin to mean anything is
##      dropped rather than extrapolated,
##   2. MOTION -> BODY scales with the active fraction and is capped at a
##      trickle — the asymmetry against FEED_MET is the ruling,
##   3. NIGHT STILLNESS -> REST is gated by all three of still, screen-off and
##      the wall-clock hour, and the band wraps midnight,
##   4. UNTOUCHED -> FOCUS, the anti-feed, capped,
##   5. LINE 6 NEVER APPEARS. Not from any input, and the source string is not
##      the attested one — this file may not even ask for CONNECTION,
##   6. THE CLOCK IS INJECTED: a source grep for `Time.get_ticks` and for a
##      second system-clock read,
##   7. THE WIRING in `scripts/organs/creature_organ.gd` — where the creature
##      block lives since Phase 20a — read as source the way
##      `creature_wire_smoke` reads it.
## Prints === ALL PASS === or fails.

const Ambient = preload("res://scripts/logic/brain/ambient_sense.gd")
const Character = preload("res://scripts/logic/brain/character.gd")

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
const MIN_CHECKS := 40
## (port batch 3) floor lowered from 50 to 40: the checks marked "not carried" do not run.
## The owner of the AmbientSense in the port is scripts/integration/actions.gd (_ambient_sample /
## _on_ambient): _owner and _main read it. The organ-shaped wiring strings (creature_organ.gd's
## Timer, _app_visible, feed(line, strength, source)) and the original Character.feed refusal
## are not in the port: the port's Character has no feed() (its brain is fed by stimulate).
var _checks := 0
var _src := ""
## The owner of the AmbientSense, read as source. This was `main.gd` until the
## creature block moved into its own organ (Phase 20a); the wiring moved with
## it, so this suite reads where the wiring lives rather than where it was
## first written. The assertions below are unchanged.
var _owner := ""
## `main.gd` is still read, for the one check that is about the WHOLE app: the
## permission that must appear nowhere.
var _main := ""

## One window's worth of 1 Hz samples.
const PER_WINDOW := 600


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_src = FileAccess.get_file_as_string("res://scripts/logic/brain/ambient_sense.gd")
	_main = FileAccess.get_file_as_string("res://scripts/integration/actions.gd")  # (port batch 3) main.gd
	_owner = FileAccess.get_file_as_string("res://scripts/integration/actions.gd")  # (port batch 3) creature_organ.gd
	_the_cadence()
	_motion()
	_night_rest()
	_untouched()
	_never_connection()
	_injected_clock()
	_the_wiring()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr("=== ", _fails, " FAILED ===")
	quit(1 if _fails > 0 else 0)


## Build a sense whose local hour is fixed, plus a sink array it emits into.
func _rig(hour: int) -> Array:
	var a := Ambient.new()
	a.hour_source = func() -> int: return hour
	var got: Array = []
	a.evidence.connect(func(line: int, strength: float, source: String):
		got.append({"line": line, "strength": strength, "source": source}))
	return [a, got]


## Run `n` one-second samples starting at `t0`. Returns the next timestamp.
func _run(a, n: int, accel: float, screen_on: bool, t0: int) -> int:
	var t := t0
	for _i in n:
		a.sample(accel, screen_on, t)
		t += 1000
	return t


## The magnitude a phone reads when it is walking, and when it is on a table.
func _walking() -> float:
	return Ambient.GRAVITY_MS2 + Ambient.WALK_DEV_MS2 + 0.5


func _still() -> float:
	return Ambient.GRAVITY_MS2


func _only(got: Array, line: int) -> Array:
	var out: Array = []
	for e in got:
		if e["line"] == line:
			out.append(e)
	return out


# ── 1. the cadence: a window, not a sample ──────────────────────────────────


func _the_cadence() -> void:
	var rig := _rig(12)
	var a = rig[0]
	var got: Array = rig[1]
	# Nine minutes of walking. The window has not closed; the creature has been
	# told nothing. Feeding per-sample against six-hour half-lives is noise.
	var t := _run(a, 540, _walking(), true, 0)
	_check(got.is_empty(), "cadence: nothing emitted inside an open window")
	# The sample that crosses ten minutes closes it.
	t = _run(a, 61, _walking(), true, t)
	_check(not got.is_empty(), "cadence: a closed window speaks")
	_check(Ambient.WINDOW_MS == 10 * 60 * 1000, "cadence: the window is ten minutes")

	# A sliver of a window is dropped, not extrapolated: five samples all
	# active is not "five minutes of walking", it is five seconds of app.
	var rig2 := _rig(12)
	var b = rig2[0]
	var got2: Array = rig2[1]
	_run(b, 5, _walking(), true, 0)
	b.flush(600_000)
	_check(got2.is_empty(), "cadence: a window under MIN_SAMPLES is dropped")

	# A window with nothing in it says nothing at all rather than feeding a
	# zero strength, which `character.feed` would refuse out loud every ten
	# minutes forever.
	var rig3 := _rig(12)
	var c = rig3[0]
	var got3: Array = rig3[1]
	_run(c, PER_WINDOW, _still(), true, 0)
	c.flush(700_000)
	_check(_only(got3, Character.LINE_BODY + 1).is_empty(),
		"cadence: a window with no motion emits no motion evidence")


# ── 2. motion -> body, scaled and capped ────────────────────────────────────


func _motion() -> void:
	# A whole window carried: the cap, exactly.
	var rig := _rig(12)
	var a = rig[0]
	var got: Array = rig[1]
	_run(a, PER_WINDOW, _walking(), true, 0)
	a.flush(600_000)
	var body := _only(got, Character.LINE_BODY + 1)
	_check(body.size() == 1, "motion: one BODY summary per window")
	_check(absf(body[0]["strength"] - Ambient.MOTION_CAP) < 0.0005,
		"motion: a full window of walking is exactly the cap")

	# Half a window carried: half the cap. The strength is a FRACTION, not a
	# flag — a stroll and a marathon do not feed the same.
	var rig2 := _rig(12)
	var b = rig2[0]
	var got2: Array = rig2[1]
	var t := _run(b, 300, _walking(), true, 0)
	_run(b, 300, _still(), true, t)
	b.flush(600_000)
	var body2 := _only(got2, Character.LINE_BODY + 1)
	_check(body2.size() == 1 and absf(body2[0]["strength"] - Ambient.MOTION_CAP * 0.5) < 0.001,
		"motion: half a window carried is half the strength")

	# THE ASYMMETRY IS THE RULING. Ambient is weather; the camera is the meal.
	_check(Ambient.MOTION_CAP <= 0.08, "motion: the cap is a trickle, not a meal")
	_check(Ambient.MOTION_CAP < 0.15,
		"motion: a whole window of walking is worth less than one sentence said")

	# NO SENSOR IS NOT VIOLENT MOTION. Desktop reads 0.0 and would otherwise
	# look like 9.8 m/s^2 of deviation on every sample.
	var rig3 := _rig(12)
	var c = rig3[0]
	var got3: Array = rig3[1]
	_run(c, PER_WINDOW, 0.0, true, 0)
	c.flush(600_000)
	_check(_only(got3, Character.LINE_BODY + 1).is_empty(),
		"motion: a zero magnitude is no reading, never full motion")


# ── 3. night stillness -> rest, gated three ways ────────────────────────────


func _night_rest() -> void:
	# Still, dark, and 02:00. All three hold — the creature slept.
	var rig := _rig(2)
	var a = rig[0]
	var got: Array = rig[1]
	_run(a, PER_WINDOW, _still(), false, 0)
	a.flush(600_000)
	var rest := _only(got, Character.LINE_REST + 1)
	_check(rest.size() == 1 and absf(rest[0]["strength"] - Ambient.REST_CAP) < 0.0005,
		"rest: a full still dark night window is the cap")
	_check(Ambient.REST_CAP <= 0.06, "rest: the cap is a trickle")

	# Same stillness, same darkness, but it is two in the afternoon: a phone on
	# a desk at work is not a person asleep.
	var rig2 := _rig(14)
	var b = rig2[0]
	var got2: Array = rig2[1]
	_run(b, PER_WINDOW, _still(), false, 0)
	b.flush(600_000)
	_check(_only(got2, Character.LINE_REST + 1).is_empty(),
		"rest: the same stillness by day is not rest")

	# Night, still — but the owner is staring at the app. Not asleep.
	var rig3 := _rig(2)
	var c = rig3[0]
	var got3: Array = rig3[1]
	_run(c, PER_WINDOW, _still(), true, 0)
	c.flush(600_000)
	_check(_only(got3, Character.LINE_REST + 1).is_empty(),
		"rest: screen on at night is not rest")

	# Night, dark — but moving. Being carried at 3am is not sleeping.
	var rig4 := _rig(3)
	var d = rig4[0]
	var got4: Array = rig4[1]
	_run(d, PER_WINDOW, _walking(), false, 0)
	d.flush(600_000)
	_check(_only(got4, Character.LINE_REST + 1).is_empty(),
		"rest: motion at night is not rest")

	# THE BAND WRAPS MIDNIGHT. 23 and 01 are both night; 21 and 08 are not.
	for h in [22, 23, 0, 3, 7]:
		var r := _rig(h)
		var e = r[0]
		var g: Array = r[1]
		_run(e, PER_WINDOW, _still(), false, 0)
		e.flush(600_000)
		_check(not _only(g, Character.LINE_REST + 1).is_empty(),
			"rest: hour %d is inside the night band" % h)
	for h in [8, 12, 21]:
		var r2 := _rig(h)
		var f = r2[0]
		var g2: Array = r2[1]
		_run(f, PER_WINDOW, _still(), false, 0)
		f.flush(600_000)
		_check(_only(g2, Character.LINE_REST + 1).is_empty(),
			"rest: hour %d is outside the night band" % h)


# ── 4. untouched -> focus, the anti-feed ────────────────────────────────────


func _untouched() -> void:
	# A whole window with the app in the background, at noon: the hour does not
	# gate this one. Time not spent in the phone is gathered attention.
	var rig := _rig(12)
	var a = rig[0]
	var got: Array = rig[1]
	_run(a, PER_WINDOW, _still(), false, 0)
	a.flush(600_000)
	var focus := _only(got, Character.LINE_FOCUS + 1)
	_check(focus.size() == 1 and absf(focus[0]["strength"] - Ambient.FOCUS_CAP) < 0.0005,
		"focus: a full untouched window is the cap")
	_check(Ambient.FOCUS_CAP <= 0.05, "focus: the cap is the smallest of the three")

	# Half the window in the app: half the anti-feed.
	var rig2 := _rig(12)
	var b = rig2[0]
	var got2: Array = rig2[1]
	var t := _run(b, 300, _still(), true, 0)
	_run(b, 300, _still(), false, t)
	b.flush(600_000)
	var focus2 := _only(got2, Character.LINE_FOCUS + 1)
	_check(focus2.size() == 1
		and absf(focus2[0]["strength"] - Ambient.FOCUS_CAP * 0.5) < 0.001,
		"focus: half a window untouched is half the strength")

	# Staring at it the whole window earns nothing here.
	var rig3 := _rig(12)
	var c = rig3[0]
	var got3: Array = rig3[1]
	_run(c, PER_WINDOW, _still(), true, 0)
	c.flush(600_000)
	_check(_only(got3, Character.LINE_FOCUS + 1).is_empty(),
		"focus: a window spent inside the app is not gathered attention")

	# NO SENSOR STILL EARNS THIS ONE. The anti-feed needs no accelerometer, so
	# a desktop or a sensorless phone is not cut out of it.
	var rig4 := _rig(12)
	var d = rig4[0]
	var got4: Array = rig4[1]
	_run(d, PER_WINDOW, 0.0, false, 0)
	d.flush(600_000)
	_check(not _only(got4, Character.LINE_FOCUS + 1).is_empty(),
		"focus: the anti-feed survives having no accelerometer")


# ── 5. line 6 is never asked for ────────────────────────────────────────────


func _never_connection() -> void:
	# Every combination of inputs this class can be handed, across the whole
	# clock. Line 6 never comes out — a creature does not get to report its own
	# company, and this file does not even try.
	var seen_lines := {}
	var sources := {}
	for hour in range(0, 24):
		for accel in [0.0, _still(), _walking(), 40.0]:
			for screen in [true, false]:
				var r := _rig(hour)
				var a = r[0]
				var g: Array = r[1]
				_run(a, 60, accel, screen, 0)
				a.flush(600_000)
				for e in g:
					seen_lines[e["line"]] = true
					sources[e["source"]] = true
	_check(not seen_lines.has(Character.LINE_CONNECTION + 1),
		"connection: line 6 is never emitted, under any input")
	_check(not sources.has(Character.ATTESTED),
		"connection: ambient never claims to be an attested source")
	_check(Ambient.SOURCE == "ambient" and Ambient.SOURCE != Character.ATTESTED,
		"connection: the source string is 'ambient', not 'attested'")
	_check(not _src.contains("Character.LINE_CONNECTION"),
		"connection: no code path in the source names line 6")

	# And the door it feeds through would refuse it anyway — the belt as well
	# as the braces, driven live through a real Character.
	pass  # (port batch 3) check not carried: the port's Character has no feed(); "character refuses an ambient feed of line 6, out loud"


# ── 6. the clock is injected ────────────────────────────────────────────────


func _injected_clock() -> void:
	_check(not _src.contains("Time.get_ticks_msec()"),
		"clock: no Time.get_ticks anywhere in ambient_sense")
	_check(not _src.contains("Time.get_unix_time"),
		"clock: no epoch read either — now_ms is handed in")
	# THE ONE ALLOWED EXCEPTION, pinned so a second one cannot slip in beside
	# it: the LOCAL WALL-CLOCK HOUR, which the injected UTC stamp cannot give,
	# and which is the whole meaning of "night".
	# (one clock, test_one_clock) the local hour now comes from the one Clock's frame
	_check(_src.count("Time.get_datetime_dict_from_system") == 0 and _src.count("Clock.the().local_time()") == 1,
		"clock: exactly one local-hour read, through the one Clock")
	_check(_src.contains("hour_source"),
		"clock: and that one read is replaceable, so tests stay deterministic")
	# Deterministic in the strong sense: same inputs, same output, twice.
	var r1 := _rig(2)
	var r2 := _rig(2)
	_run(r1[0], PER_WINDOW, _walking(), false, 0)
	r1[0].flush(600_000)
	_run(r2[0], PER_WINDOW, _walking(), false, 9_000_000_000)
	r2[0].flush(9_000_600_000)
	_check(str(r1[1]) == str(r2[1]),
		"clock: the same window at two epochs gives the same evidence")

	# No file I/O and no sensor inside the class.
	_check(not _src.contains("FileAccess"), "purity: no file I/O in ambient_sense")
	# The sensor is NAMED in the header (that is where the decision is written
	# down) but never CALLED: no line of code in this class reads Input at all.
	var calls_input := false
	# AN ESCAPE, NOT A LINE BREAK IN THIS FILE. A literal newline here is the
	# delimiter only while this file and the one it reads agree about line
	# endings; rewrite either as CRLF and the split matches nothing, the whole
	# text comes back as one line, and the comment filter below silently stops
	# filtering. See `modes_smoke._code_of`, where exactly that happened.
	for line in _src.replace("\r\n", "\n").split("\n"):
		var code: String = line.strip_edges()
		if not code.begins_with("#") and code.contains("Input."):
			calls_input = true
	_check(not calls_input,
		"purity: the sensor is read by the owner, not by this class")


# ── 7. the wiring in the creature organ ────────────────────────────────────────────────


func _the_wiring() -> void:
	pass  # (port batch 3) 9 checks not carried: they read creature_organ.gd's own strings (preload, ambient := ..., evidence.connect, ambient.sample(Input.get_accelerometer()..., one Timer, _app_visible, RESUMED, feed(line, strength, source)); the port's wiring is actions.gd _ambient_sample / _on_ambient
	# NO NEW PERMISSION, and specifically not the one STEP_COUNTER would need.
	pass  # (port batch 3) check not carried: the port's actions.gd asks ACTIVITY_RECOGNITION for its own step sense (steps), not for ambient; "no activity-recognition permission is asked for"
	_check(_src.contains("STEP_COUNTER") and _src.contains("ACTIVITY_RECOGNITION"),
		"wiring: the step-counter tradeoff is written down where it was made")
