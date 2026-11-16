extends SceneTree
## BODY SENSE, pinned headless — Phase 5's first slice with no camera in the
## room, which is the only way most of these can be asserted at all.
##
## What is asserted, in order:
##   1. CONSENT DEFAULTS ON — all four switches, through the store that actually
##      answers at boot (owner, 2026-09-04: "no permission silently off") — and
##      the duty cycle is still unreachable without it. Not "the flag is false":
##      that a full session of ticks against a node that was never consented
##      opens zero windows. A remembered NO still outlives a launch, because the
##      ruling is defaults-on and not always-on,
##   2. the duty-cycle arithmetic: the fraction, when a window is due, when it
##      is over, and the first-sample-immediately rule,
##   3. the expression classifier, including the precedence between a smile and
##      shut eyes,
##   4. the mock backend: it runs the whole path a camera runs, and it never
##      claims to be one,
##   5. THE EVENT HAS NO FRAME IN IT. Structurally — an event carrying an
##      image-shaped key, or bytes at any depth under any name, is rejected by
##      the same check the real events pass,
##   6. the workshop's BODY lines, including the honest empty shapes.
## Prints === ALL PASS === or fails.

const BodySense = preload("res://scripts/logic/body/body_sense.gd")
## (port batch 3) const Workshop = preload("res://scripts/ui/workshop.gd")  -- not in the port (the owner excluded the workshop panel); section 6 is not carried.

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
const Consents = preload("res://scripts/logic/senses/consents.gd")
const MIN_CHECKS := 125
## (port batch 3) floor lowered from 141 to 125: section 6 (the workshop's BODY lines, 15
## checks) and the four-switches count (the port's store has a fifth, PLACE) are not carried.
## Consents.set_path is the port store's use_path (same meaning, renamed).
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_consent()
	_cadence()
	_expressions()
	_held_open()
	_the_mock()
	_no_frames()
	_lines()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


# ── 1. consent starts ON, and off still means off ───────────────────────────
## PHASE 9.7 FLIPPED THE DEFAULT AND NOTHING ELSE IN THIS SECTION. `DEFAULT_
## CONSENT` is true now (owner, 2026-08-24), so a fresh sense is consented -
## and every assertion below is the one that was always here, because the
## default was never what made this lane safe. What makes it safe is that the
## camera is shut 19 seconds in every 20 even fully consented, that nothing
## starts a window while the switch is down, and that the switch is on screen.
func _consent() -> void:
	var b := BodySense.new()
	_check(BodySense.DEFAULT_CONSENT, "the first-run default is ON, by ruling")

	# ── THE FOUR SWITCHES, ON A PHONE THAT HAS NEVER BEEN CONSENTED ON ──────
	# docs/SURFACE.md, THE LAW OF THE DARK (owner, 2026-09-04): "nothing
	# hidden, no permission silently off". Each sense asserts its own default
	# in its own suite; this walks all four through the STORE, which is the
	# thing that actually answers at boot (`main.gd::_load_consents`) — a
	# build default of true and a store that quietly returns false is exactly
	# the silent OFF the ruling forbids.
	Consents.store = load("res://scripts/logic/journal/safe_write.gd")  # (port batch 3) the shell hands the store in (hand_ins.gd); so does this test
	var kept: String = Consents.path()
	Consents.use_path("user://consents_defaults_smoke.json")
	Consents.clear()
	_check(Consents.load_all().is_empty(),
		"a phone that has never been consented on has an empty store")
	for key: String in Consents.KEYS:
		_check(Consents.saved(key) == null,
			"`%s` has no saved answer yet - which is not the same as NO" % key)
		_check(Consents.resolve(key, true),
			"...and `%s` resolves ON: NO SWITCH STARTS DOWN" % key)
	pass  # (port batch 3) check not carried: "four switches, and the list is closed" (the port's Consents.KEYS has five: + place)

	# AND THE RULING DOES NOT DELETE THE SWITCH. A stored NO still outlives a
	# launch; defaults-on is about the never-answered case only.
	Consents.remember(Consents.BODY, false)
	_check(not Consents.resolve(Consents.BODY, true),
		"A REMEMBERED NO STILL WINS OVER THE DEFAULT - consent stays a real "
		+ "switch, and the ruling is defaults-on, not always-on")
	Consents.clear()
	Consents.use_path(kept)

	_check(b.consented(), "consent is ON on a fresh sense")
	_check(not b.window_open(),
		"AND NO WINDOW IS OPEN ON IT - a default is not a camera")
	b.set_consent(false)
	_check(not b.consented(), "the visible OFF switch still turns it off")
	_check(b.state() == BodySense.STATE_AWAY, "a fresh sense reports away")
	_check(b.expression() == BodySense.EXPR_NONE, "...and no expression")

	# The load-bearing one. Ten minutes of clock against an unconsented sense,
	# with a face sitting right in front of the mock, opens nothing.
	b.set_mock_face(true, 0.9)
	for t in range(0, 600000, 500):
		b.tick(t)
	_check(b.windows_run() == 0, "ten minutes of ticks open ZERO windows without consent")
	_check(b.state() == BodySense.STATE_AWAY, "...and the state never moved")
	_check(b.last_event().is_empty(), "...and no event was ever minted")

	# And a yes is a yes.
	var consents := []
	b.consent_changed.connect(func(on): consents.append(on))
	b.set_consent(true)
	_check(b.consented(), "set_consent(true) turns it on")
	_check(consents == [true], "...and announces it once")
	b.set_consent(true)
	_check(consents == [true], "...and a repeat is free")

	b.tick(600500)
	_check(b.window_open(), "the first window opens immediately after consent")
	_check(b.state() == BodySense.STATE_WATCHING, "the mock face is seen")

	# A no is a no NOW, not at the end of the window.
	b.set_consent(false)
	_check(not b.window_open(), "turning the camera off shuts an OPEN window at once")
	_check(b.state() == BodySense.STATE_AWAY, "...and drops the reading")
	_check(b.expression() == BodySense.EXPR_NONE, "...and the expression with it")
	b.free()


# ── 2. the duty cycle ────────────────────────────────────────────────────────
func _cadence() -> void:
	_check(absf(BodySense.duty_fraction(1500, 30000) - 0.05) < 0.0001,
		"1.5 s in 30 s is a 5% duty cycle")
	_check(BodySense.duty_fraction() == BodySense.duty_fraction(
		BodySense.WINDOW_MS, BodySense.PERIOD_MS),
		"the default duty cycle is the one the constants describe")
	_check(BodySense.duty_fraction(10, 0) == 0.0, "a zero period is 0%, not a divide by zero")
	_check(BodySense.duty_fraction(99999, 1000) == 1.0, "a duty cycle cannot exceed 100%")

	_check(BodySense.window_due(0, -1), "a sense that has never sampled is due at once")
	_check(not BodySense.window_due(1000, 0, 30000), "...and not again one second later")
	_check(not BodySense.window_due(29999, 0, 30000), "...nor at 29.999 s")
	_check(BodySense.window_due(30000, 0, 30000), "...and exactly at the period, it is")

	_check(not BodySense.window_over(1499, 0, 1500), "a window is not over at 1.499 s")
	_check(BodySense.window_over(1500, 0, 1500), "...and is at 1.5 s")

	# The cadence end to end: five minutes of consented clock is ten windows at
	# a 30 s period, not eleven and not one.
	var b := BodySense.new()
	b.set_consent(true)
	for t in range(0, 300000, 100):
		b.tick(t)
	_check(b.windows_run() == 10, "five minutes at a 30 s period is ten windows")
	_check(b.windows_with_face() == 0, "...and none of them saw anything (no mock face)")
	b.free()


# ── 2b. held open, and put back ──────────────────────────────────────────────
## The calibrate room's ask. What is asserted is not "the flag sets" but that a
## held window SURVIVES its own duration, that a refused ask changes nothing,
## and that the cadence after a release is the cadence from before it.
func _held_open() -> void:
	var b := BodySense.new()
	b.set_consent(true)

	# It is not a way into a camera nobody opened.
	b.set_consent(false)
	_check(not b.hold_open("room", 0), "a hold under a switch that is down REFUSES")
	_check(not b.window_open(), "...and opens nothing")
	_check(not b.held_open(), "...and is not remembered for later")
	b.set_consent(true)

	_check(b.hold_open("room", 1000), "a hold under consent is granted")
	_check(b.window_open(), "...and the window opens at once, not at the next period")
	_check(b.held_open() and b.open_holders() == ["room"],
		"...and the holder is named")
	var opened := b.windows_run()

	# The duty cycle is suspended, not merely stretched: five minutes of clock
	# past the 1.5 s window and the camera is still open, and no SECOND window
	# was counted.
	for t in range(1000, 301000, 100):
		b.tick(t)
	_check(b.window_open(), "five minutes later the held window is STILL open")
	_check(b.windows_run() == opened, "...and it is still one window, not ten")

	# ONE SCREEN AT A TIME, AND THE SECOND IS REFUSED — Phase 19. The old hold
	# dictionary allowed two names on one window and nothing ever used it: both
	# decks refuse each other in main.gd, from both sides, in two places. A
	# second name quietly replacing the first would be a claim whose leak gets
	# printed under somebody else's name.
	_check(not b.hold_open("mirror", 301000),
		"a SECOND screen is refused - the window has one name on it")
	_check(b.open_holders() == ["room"], "...and the first name is untouched")
	_check(b.window_open(), "...and its window is still open")
	b.release_open("mirror", 301000)
	_check(b.window_open(),
		"a release under a name that does not hold it changes nothing")
	b.release_open("room", 301000)
	_check(not b.window_open(), "the holder out shuts the window")
	_check(not b.held_open(), "...and nothing is held")
	_check(b.last_event().has("state"), "...and the held window minted its event")

	# And the cadence resumes from the release, not from whenever the held
	# window opened - otherwise a room somebody sat in for five minutes fires an
	# extra window the instant they leave.
	b.tick(301100)
	_check(not b.window_open(), "no extra window the instant the room closes")
	for t in range(301100, 331100, 100):
		b.tick(t)
	_check(b.window_open(), "...and the ordinary window lands a period after the release")
	_check(b.windows_run() == opened + 1, "...exactly one of them")

	# A release nobody asked for is free, and consent-off takes every hold.
	b.release_open("nobody")
	_check(not b.held_open(), "an unknown release is a no-op")
	_check(b.hold_open("room", 331200), "held again")
	b.set_consent(false)
	_check(not b.held_open(), "THE SWITCH OUTRANKS EVERY HOLD")
	_check(not b.window_open(), "...and the window goes with it")
	b.set_consent(true)
	b.tick(400000)
	_check(b.windows_run() > 0 and not b.held_open(),
		"consent returning does not resurrect a room nobody is standing in")

	# Contention still wins: a hold is a request for OUR camera, not a claim on
	# the lane that already took it. `hold()` used to be a flag main.gd wrote
	# from a lambda; it is one question to the arbiter now, so the way to set
	# the situation up in a test is to have the other lane really take the lens.
	var Broker = load("res://scripts/logic/mesh/broker.gd")
	var arb = Broker.new()
	var c := BodySense.new()
	c.broker = arb
	c.set_consent(true)
	arb.take(Broker.BACK_LENS, Broker.HOLDER_FIND, "")
	_check(c.held(),
		"A FIND ON THE BACK LENS IS THE FRONT ONE LOST - one camera, said once")
	_check(not c.hold_open("room", 0), "a hold is refused while another lane has the camera")
	_check(not c.window_open(), "...and no window opened under it")
	c.tick(0)
	_check(not c.window_open(), "...and the ordinary cadence does not open one either")
	arb.release(Broker.BACK_LENS, Broker.HOLDER_FIND)
	_check(not c.held(), "and the camera comes back when the find lets go")
	c.free()
	arb.free()
	b.free()


# ── 3. expressions ───────────────────────────────────────────────────────────
func _expressions() -> void:
	_check(BodySense.expression_of(0.0, 0.0, 0.0) == BodySense.EXPR_NEUTRAL,
		"a resting face is neutral, not none")
	_check(BodySense.expression_of(0.12, 0.09, 0.11) == BodySense.EXPR_NEUTRAL,
		"blendshape idle noise stays neutral")
	_check(BodySense.expression_of(0.8, 0.1, 0.0) == BodySense.EXPR_SMILE, "a smile is a smile")
	_check(BodySense.expression_of(0.1, 0.7, 0.0) == BodySense.EXPR_SURPRISE, "surprise reads")
	_check(BodySense.expression_of(0.9, 0.1, 0.9) == BodySense.EXPR_EYES_SHUT,
		"shut eyes beat a smile — a blink is a blink whatever the mouth does")
	_check(BodySense.expression_of(0.6, 0.9, 0.0) == BodySense.EXPR_SURPRISE,
		"the stronger of smile and surprise wins")
	_check(BodySense.expression_value(BodySense.EXPR_SMILE, 0.8, 0.1, 0.0) == 0.8,
		"the reported strength is the score that decided it")
	_check(BodySense.expression_value(BodySense.EXPR_NEUTRAL, 0.1, 0.1, 0.1) == 0.0,
		"neutral measures nothing and says so")
	_check(BodySense.expression_value(BodySense.EXPR_NONE, 0.9, 0.9, 0.9) == 0.0,
		"and so does no-face")

	# The ladder is declared whole and honest about what it can reach.
	_check(BodySense.STATES.size() == 4, "the engagement ladder has four rungs")
	_check(not BodySense.STATES_REACHABLE.has(BodySense.STATE_HANDS),
		"hands is declared and NOT reachable by a face-only slice")
	_check(not BodySense.STATES_REACHABLE.has(BodySense.STATE_WHOLE),
		"whole-body likewise")


# ── 4. the mock ──────────────────────────────────────────────────────────────
func _the_mock() -> void:
	var b := BodySense.new()
	_check(b.backend_name() == "mock" or b.available(),
		"the backend name is honest about which engine answered")
	_check(not b.available(), "there is no plugin in a headless test")

	var states := []
	var exprs := []
	b.state_changed.connect(func(s, _c): states.append(s))
	b.expression_changed.connect(func(e, _v): exprs.append(e))
	b.set_consent(true)
	b.set_mock_face(true, 0.85, 0.0, 0.0)
	b.tick(0)
	_check(states.back() == BodySense.STATE_WATCHING, "a window with a face reports watching")
	_check(exprs.back() == BodySense.EXPR_SMILE, "...and reads the smile")
	_check(b.confidence() > 0.0 and b.confidence() <= 1.0, "confidence is a fraction")
	b.tick(BodySense.WINDOW_MS)
	_check(not b.window_open(), "the window closes on its own")
	var ev := b.last_event()
	_check(not ev.is_empty(), "a closed window mints an event")
	_check(String(ev["backend"]) == "mock",
		"THE EVENT SAYS IT CAME FROM A MOCK — a mock reading is never dressed as real")
	_check(String(ev["state"]) == BodySense.STATE_WATCHING, "the event carries the state")
	_check(String(ev["expr"]) == BodySense.EXPR_SMILE, "...and the expression")
	_check(int(ev["dur_ms"]) == BodySense.WINDOW_MS, "...and the window it is a verdict on")
	_check(b.windows_with_face() == 1, "the hit counter moved")

	# A window does not inherit the last one's verdict.
	b.set_mock_face(false)
	b.tick(BodySense.PERIOD_MS)
	_check(b.state() == BodySense.STATE_AWAY, "a face that left is gone the next window")
	b.tick(BodySense.PERIOD_MS + BodySense.WINDOW_MS)
	_check(String(b.last_event()["state"]) == BodySense.STATE_AWAY,
		"...and 'nobody there' is itself a minted reading")
	_check(b.windows_with_face() == 1, "an empty window is not a hit")
	b.free()


# ── 5. no frame ever becomes an event ────────────────────────────────────────
func _no_frames() -> void:
	var ev := BodySense.make_event(BodySense.STATE_WATCHING, BodySense.EXPR_SMILE,
		0.87, 1000.0)
	_check(BodySense.event_is_valid(ev), "a made event is a valid event")
	_check(BodySense.event_is_clean(ev), "...and it is clean")

	# THE STRUCTURAL GUARANTEE. Named exhaustively rather than "there is no
	# image field": the check is what stops one being added, so it is the check
	# that has to be tested.
	for key: String in ["image", "frame", "bytes", "face_image", "raw_bytes",
			"jpeg", "png", "pixels", "rgb", "yuv", "buffer", "photo",
			"landmarks", "thumbnail"]:
		var dirty := ev.duplicate()
		dirty[key] = "anything at all"
		_check(not BodySense.event_is_clean(dirty),
			"an event carrying `%s` is refused" % key)

	var bytes := ev.duplicate()
	bytes["detail"] = PackedByteArray([1, 2, 3])
	_check(not BodySense.event_is_clean(bytes),
		"bytes under an innocent name are refused too")

	var floats := ev.duplicate()
	floats["detail"] = PackedFloat32Array([0.1, 0.2])
	_check(not BodySense.event_is_clean(floats), "so is a float array")

	var nested := ev.duplicate()
	nested["detail"] = {"inner": {"deeper": PackedByteArray([9])}}
	_check(not BodySense.event_is_clean(nested),
		"...and so are bytes buried two dictionaries deep")

	var in_array := ev.duplicate()
	in_array["detail"] = [1, 2, {"png": "x"}]
	_check(not BodySense.event_is_clean(in_array),
		"...and a forbidden key inside an array element")

	# Every field of a real event is a word or a number, and that is checkable.
	for k: Variant in ev:
		var t := typeof(ev[k])
		_check(t == TYPE_STRING or t == TYPE_FLOAT or t == TYPE_INT,
			"event field `%s` is a word or a number" % k)

	# Validation is not just cleanliness.
	var bad_state := ev.duplicate()
	bad_state["state"] = "asleep"
	_check(not BodySense.event_is_valid(bad_state), "an unknown state is not a valid event")
	var bad_expr := ev.duplicate()
	bad_expr["expr"] = "smirk"
	_check(not BodySense.event_is_valid(bad_expr), "nor an unknown expression")
	var bad_conf := ev.duplicate()
	bad_conf["conf"] = 1.4
	_check(not BodySense.event_is_valid(bad_conf), "nor a confidence above 1")
	var short := ev.duplicate()
	short.erase("backend")
	_check(not BodySense.event_is_valid(short),
		"nor an event that will not say which engine saw it")
	_check(BodySense.KIND_BODY == "body", "the mesh kind is fixed now, while it is cheap")


# ── 6. what the panel says ───────────────────────────────────────────────────
func _lines() -> void:
	pass  # (port batch 3) 15 checks not carried: they read the original's workshop panel (scripts/ui/workshop.gd), which the port does not have
