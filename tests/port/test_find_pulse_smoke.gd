extends SceneTree
## THE EYES-FREE FIND LOOP, pinned headless — Phase 14, on an injected clock and
## with no motor, no camera and no mouth anywhere in the room.
##
## What is asserted, in order:
##   1. THE RATE CHANNEL IS THE BEARING: the interval is monotonic in the angle,
##      exactly 750 ms at the far end and 220 ms at the near one, and it
##      INTERPOLATES between them rather than stepping,
##   2. AHEAD IS A SHAPE, not a faster rate: inside 8 degrees the ticks stop and
##      a long buzz begins, re-armed on its own clock,
##   3. LOST IS A DIFFERENT SHAPE and it arrives only after the hold — a blink
##      is not a state change,
##   4. ARRIVED IS A TRIPLE AND THEN SILENCE: the motor stops and stays stopped,
##      because the spoken "got it" takes over,
##   5. THE VOICE MIRROR: left/right/ahead by sign, at its own slow cadence,
##   6. NO CLOCK OF ITS OWN — not one `Time.` call in the grammar,
##   7. THE ONE-SKILL RULE: the class does not know where the angle came from,
##   8. THE WIRING, by grep: the bearing is computed from the box and the FOV,
##      the shapes reach PulseSense, and the hint takes the QUEUEING door and
##      not the flushing one.
## Prints === ALL PASS === or fails.

const FindPulseScript = preload("res://scripts/logic/brain/find_pulse.gd")
const PulseSenseScript = preload("res://scripts/logic/voice/pulse_sense.gd")

## (port batch 4) main.gd + sense_wiring.gd's find wiring lives in teach_find.gd.
const MAIN := "res://scripts/integration/teach_find.gd"
const GRAMMAR := "res://scripts/logic/brain/find_pulse.gd"
const KOTLIN := "res://android_plugin/ixvoice/src/main/kotlin/com/ix64/hexy/voice/Pulse.kt"
const IXVOICE := "res://android_plugin/ixvoice/src/main/kotlin/com/ix64/hexy/voice/IxVoice.kt"

## One newline, so the comment stripper below can split on it.
const CR := "\n"

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
const MIN_CHECKS := 74
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_the_rate_is_the_bearing()
	_ahead_is_a_shape()
	_lost_is_a_shape()
	_arrived_then_silence()
	_the_voice_mirror()
	_no_clock_of_its_own()
	_one_skill()
	_the_wiring()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


func _src(path: String) -> String:
	return FileAccess.get_file_as_string(path)


## The same file with every comment line taken out, so a grep for a dependency
## cannot be tripped by a sentence explaining that there isn't one.
func _code(path: String) -> String:
	var out := ""
	for line in _src(path).split(CR):
		if line.strip_edges().begins_with("#"):
			continue
		out += line + CR
	return out


## A grammar with its log, driven frame by frame from `from` to `to` in `step`
## milliseconds at a fixed angle. Returns the kinds emitted in that window.
func _run(g: RefCounted, angle: Variant, close: bool, from: int, to: int,
		step: int) -> Array:
	var out: Array = []
	var t := from
	while t <= to:
		var k: String = g.update(angle, close, t)
		if k != "":
			out.append(k)
		t += step
	return out


# ── 1. rate encodes bearing ──────────────────────────────────────────────────
func _the_rate_is_the_bearing() -> void:
	_check(FindPulseScript.interval_for(90.0) == FindPulseScript.FAR_MS,
		"far off axis is one tick every 750 ms")
	_check(FindPulseScript.interval_for(FindPulseScript.FAR_DEG)
		== FindPulseScript.FAR_MS, "...and exactly 750 at the 25 degree edge")
	_check(FindPulseScript.interval_for(FindPulseScript.AHEAD_DEG)
		== FindPulseScript.NEAR_MS, "at the 8 degree edge it is 220 ms")
	_check(FindPulseScript.interval_for(0.0) == FindPulseScript.NEAR_MS,
		"...and never faster than that")

	# THE RAMP. Monotonic, strictly so inside the band, and it really ramps —
	# a three-zone step function would pass a weaker test than this one.
	var last := FindPulseScript.interval_for(0.0)
	var steps := 0
	var deg := 0.0
	while deg <= 30.0:
		var v: int = FindPulseScript.interval_for(deg)
		if v < last:
			_check(false, "the interval never shortens as the angle grows (%f)" % deg)
			return
		if v > last:
			steps += 1
		last = v
		deg += 0.5
	_check(true, "THE INTERVAL IS MONOTONIC in the angle, all the way out")
	_check(steps > 20, "...and it INTERPOLATES (%d distinct steps, not 3 zones)"
		% steps)
	var mid: int = FindPulseScript.interval_for(
		(FindPulseScript.FAR_DEG + FindPulseScript.AHEAD_DEG) / 2.0)
	_check(mid > FindPulseScript.NEAR_MS and mid < FindPulseScript.FAR_MS,
		"halfway is halfway: %d ms" % mid)

	# AND IT IS FELT AS A RATE. Twice the clock at half the angle is more ticks.
	var far: RefCounted = FindPulseScript.new()
	far.start(0)
	var far_ticks := _run(far, 40.0, false, 0, 3000, 50).size()
	var near: RefCounted = FindPulseScript.new()
	near.start(0)
	var near_ticks := _run(near, 12.0, false, 0, 3000, 50).size()
	_check(near_ticks > far_ticks,
		"turning onto it ACCELERATES the pulse (%d vs %d in three seconds)"
		% [near_ticks, far_ticks])


# ── 2. ahead is a shape ──────────────────────────────────────────────────────
func _ahead_is_a_shape() -> void:
	var g: RefCounted = FindPulseScript.new()
	g.start(0)
	var kinds := _run(g, 2.0, false, 0, 2000, 50)
	_check(not kinds.is_empty(), "dead ahead says something")
	for k: String in kinds:
		if k != FindPulseScript.KIND_LONG:
			_check(false, "ahead is ONLY the long buzz, never a tick")
			return
	_check(true, "AHEAD IS A LONG BUZZ — a shape, not a faster rate")
	# Re-armed on its own clock: about one every 400 ms over two seconds.
	_check(kinds.size() >= 5 and kinds.size() <= 7,
		"...re-armed about every 400 ms (%d in two seconds)" % kinds.size())

	# The threshold itself, from both sides.
	var out: RefCounted = FindPulseScript.new()
	out.start(0)
	_check(_run(out, FindPulseScript.AHEAD_DEG + 0.5, false, 0, 1000, 50)
		.has(FindPulseScript.KIND_TICK), "just outside 8 degrees is a tick")
	var inn: RefCounted = FindPulseScript.new()
	inn.start(0)
	_check(_run(inn, FindPulseScript.AHEAD_DEG - 0.5, false, 0, 1000, 50)
		.has(FindPulseScript.KIND_LONG), "just inside 8 degrees is the buzz")
	# The sign does not change the shape — a bearing is a bearing either way.
	var left: RefCounted = FindPulseScript.new()
	left.start(0)
	_check(_run(left, -30.0, false, 0, 1000, 50) == [FindPulseScript.KIND_TICK,
		FindPulseScript.KIND_TICK],
		"a left bearing ticks exactly as a right one does")


# ── 3. lost is a different shape ─────────────────────────────────────────────
## SHAPE ENCODES STATE, RATE ENCODES BEARING, AND NO TWO MEANINGS SHARE A
## CHANNEL. If losing the track merely slowed the ticks it would be
## indistinguishable from a thing at the edge of the frame.
func _lost_is_a_shape() -> void:
	var g: RefCounted = FindPulseScript.new()
	g.start(0)
	g.update(30.0, false, 0)
	# Inside the hold: nothing at all. A dropped frame is not a state change.
	var early := _run(g, null, false, 100, FindPulseScript.LOST_MS, 100)
	_check(early.is_empty(), "a blink says nothing — no shape inside the hold")
	var late := _run(g, null, false, FindPulseScript.LOST_MS + 100, 5000, 100)
	_check(not late.is_empty(), "...and a real loss is never silent")
	for k: String in late:
		if k != FindPulseScript.KIND_KNOCK:
			_check(false, "lost is ONLY the knock")
			return
	_check(true, "LOST IS THE DOUBLE-KNOCK — its own shape")
	_check(late.size() == 3, "...every two seconds, not oftener (%d in five)"
		% late.size())
	# And the shapes are all distinct from one another: five meanings, five
	# names, no reuse.
	var kinds := [FindPulseScript.KIND_TICK, FindPulseScript.KIND_LONG,
		FindPulseScript.KIND_KNOCK, FindPulseScript.KIND_TRIPLE,
		FindPulseScript.KIND_STOP]
	var seen := {}
	for k: String in kinds:
		seen[k] = true
	_check(seen.size() == kinds.size(), "five states, five distinct shapes")


# ── 4. arrived: a triple, then silence ───────────────────────────────────────
func _arrived_then_silence() -> void:
	var g: RefCounted = FindPulseScript.new()
	var log: Array = []
	g.pulsed.connect(func(kind: String): log.append(kind))
	g.start(0)
	g.update(20.0, false, 0)
	_check(log == [FindPulseScript.KIND_TICK], "one tick on the way in")
	var k: String = g.update(1.0, true, 500)
	_check(k == FindPulseScript.KIND_TRIPLE, "close enough is the TRIPLE")
	_check(log[log.size() - 1] == FindPulseScript.KIND_STOP,
		"...and the motor is told to stop right behind it")
	_check(not g.active(), "the grammar is done — arrival is terminal")
	var after: int = log.size()
	_run(g, 1.0, true, 600, 5000, 50)
	_run(g, 30.0, false, 600, 5000, 50)
	_check(log.size() == after,
		"AND NOTHING MORE IS EVER FELT: the spoken `got it` takes over")

	# The ordinary end — a stop — is the same one shape and it is idempotent.
	var s: RefCounted = FindPulseScript.new()
	var slog: Array = []
	s.pulsed.connect(func(kind: String): slog.append(kind))
	s.start(0)
	s.stop(10)
	s.stop(20)
	_check(slog == [FindPulseScript.KIND_STOP], "a stop is one stop, then quiet")
	_check(s.update(30.0, false, 100) == "", "a stopped grammar feels nothing")


# ── 5. the voice mirror ──────────────────────────────────────────────────────
## EVERYTHING FELT IS ALSO SAYABLE. The law this whole slice exists under.
func _the_voice_mirror() -> void:
	_check(FindPulseScript.hint_for(-30.0) == FindPulseScript.HINT_LEFT,
		"a negative bearing is `left`")
	_check(FindPulseScript.hint_for(30.0) == FindPulseScript.HINT_RIGHT,
		"a positive bearing is `right`")
	_check(FindPulseScript.hint_for(1.0) == FindPulseScript.HINT_AHEAD,
		"inside 8 degrees it is `ahead`, whatever the sign")
	_check(FindPulseScript.hint_for(-1.0) == FindPulseScript.HINT_AHEAD,
		"...from the other side too")

	var g: RefCounted = FindPulseScript.new()
	var said: Array = []
	g.say_hint.connect(func(t: String): said.append(t))
	g.start(0)
	_run(g, -30.0, false, 0, 10000, 50)
	_check(said.size() == 5, "one hint every 2.5 s, no oftener (%d in ten)"
		% said.size())
	for t: String in said:
		_check(t == FindPulseScript.HINT_LEFT, "...and it says `left` while left")
		break
	# ASCII, because every player-facing string in this repo is.
	for t: String in [FindPulseScript.HINT_LEFT, FindPulseScript.HINT_RIGHT,
			FindPulseScript.HINT_AHEAD]:
		for i in t.length():
			_check(t.unicode_at(i) >= 32 and t.unicode_at(i) < 127,
				"`%s` is ASCII" % t)
			break

	# A LOST TRACK SAYS NOTHING IT DOES NOT KNOW. There is no bearing, so there
	# is no direction, so the mouth stays shut and the knock carries it.
	var l: RefCounted = FindPulseScript.new()
	var lsaid: Array = []
	l.say_hint.connect(func(t: String): lsaid.append(t))
	l.start(0)
	_run(l, null, false, 0, 10000, 50)
	_check(lsaid.is_empty(), "no bearing, no direction spoken")


# ── 6. no clock of its own ───────────────────────────────────────────────────
func _no_clock_of_its_own() -> void:
	var src := _code(GRAMMAR)
	_check(src != "", "the grammar exists and is readable")
	_check(src.find("Time.") == -1,
		"NOT ONE `Time.` CALL — every clock is injected, so this is testable")
	_check(src.find("func update(") != -1 and src.find("now_ms: int") != -1,
		"...and `now_ms` is a parameter everywhere")


# ── 7. the one-skill rule ────────────────────────────────────────────────────
## The same grammar will serve peer-finding off ixloc's bearing. It stays usable
## for that only while it is ignorant of WHERE the angle came from.
func _one_skill() -> void:
	# THE CODE, NOT THE PROSE. The header explains at length what this class is
	# ignorant of, and naming a thing in order to say "not this" is the opposite
	# of a dependency — so the comments come off before the grep.
	var src := _code(GRAMMAR)
	for foreign in ["camera", "Camera", "box", "frame_w", "cx", "IxBody",
			"Finder", "peer", "WorldSense", "PulseSense"]:
		_check(src.find(foreign) == -1,
			"the grammar knows nothing about `%s`" % foreign)
	# NO UI EITHER, for the same reason the pulse seam has none.
	for ui in ["Control", "Button", "draw_", "Node2D"]:
		_check(src.find(ui) == -1, "...nor about `%s`" % ui)
	_check(_src(GRAMMAR).find("ixloc") != -1,
		"...and the reuse is written down where the next person will read it")


# ── 8. the wiring ────────────────────────────────────────────────────────────
func _the_wiring() -> void:
	# M5 — the vision wiring moved to `scripts/shell/sense_wiring.gd`; the
	# shell plus that file is what used to be `main.gd`.
	var main := _src(MAIN)
	_check(main.find("const FindPulseScript = preload(") != -1,
		"main.gd owns the grammar")
	_check(main.find("CAMERA_FOV_DEG") != -1,
		"THE BEARING IS GEOMETRY main.gd does: an approximate horizontal FOV")
	_check(main.find("(cx - 0.5) * CAMERA_FOV_DEG") != -1,
		"...applied to the tracked box centre, in one line")
	_check(main.find("func _tick_find_pulse(") != -1
		and main.find("_tick_find_pulse(Time.get_ticks_msec())") != -1,
		"...fed once per frame from the room's clock")
	_check(main.find("find_pulse.start(") != -1 and main.find("find_pulse.stop(")
		!= -1, "a find arming starts it and a find ending stops it")
	_check(main.find("GUIDE_GOT_IT") != -1,
		"ARRIVAL IS THE SAME `got it` THE MOUTH USES — one definition, two channels")
	_check(main.find("find_pulse.pulsed.connect(_on_find_pulse)") != -1,
		"the shapes reach the adapter")
	_check(main.find("pulse.pulse_tick(") != -1
		and main.find("pulse.pulse_stop()") != -1,
		"...and the adapter is the only thing that touches the motor")
	# (port batch 4) mind.speak_more is the port's _speak_more (the screen line).
	_check(main.find("find_pulse.say_hint.connect(_speak_more)") != -1,
		"THE HINT TAKES THE QUEUEING DOOR (`speak_more`), which cannot flush a "
		+ "peer's answer out of the mouth")
	_check(main.find("find_pulse.say_hint.connect(_speak)") == -1,
		"...and NOT the flushing one")
	# ALWAYS ON. There is no switch, no consent line, no workshop toggle: the
	# pulse is the second channel of every search, not a mode.
	_check(main.find("eyes_free") == -1 and main.find("EYES_FREE") == -1,
		"eyes-free is not a setting — it is on for every find")

	# THE PRIMITIVE, in the seam and in the Kotlin under it.
	var seam := _src("res://scripts/logic/voice/pulse_sense.gd")
	_check(seam.find("func pulse_tick(") != -1,
		"the seam has the one new primitive")
	_check(seam.find("\"pulse_tick\"") != -1, "...and calls it on the plugin")
	var ix := _src(IXVOICE)
	_check(ix.find("fun pulse_tick(") != -1 and ix.find("@UsedByGodot") != -1,
		"IxVoice exposes pulse_tick to Godot")
	_check(ix.find("runOnUiThread") != -1,
		"...on the UI thread, like every other pulse road")
	var kt := _src(KOTLIN)
	_check(kt.find("fun burst(") != -1, "Pulse.kt builds the burst by hand")
	_check(kt.find("coerceIn") != -1,
		"...bounded, so a caller with a bug cannot buzz for a minute")
	_check(kt.find("createWaveform") != -1,
		"...and it is the same waveform road the hexagram uses")

	# ONE REFUSAL PER SEARCH on a phone with no motor: never silent, never a nag.
	var s: RefCounted = PulseSenseScript.new()
	var why: Array = []
	s.faulted.connect(func(w: String): why.append(w))
	_check(s.pulse_tick(70, 200, 1) == false,
		"off a phone the primitive refuses, loudly")
	_check(why == [PulseSenseScript.NO_PLUGIN], "...with the honest sentence")
	_check(s.intents() == ["tick:70:200:1"],
		"...and the intent is recorded, so a desktop run can see the lane")
	_check(main.find("_find_pulse_refused") != -1,
		"and main.gd says it ONCE per search rather than sixty times a second")
