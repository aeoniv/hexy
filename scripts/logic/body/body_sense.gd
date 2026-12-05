extends Node
## BODY SENSE — the seam over the phone's front camera. Phase 5, first slice.
##
## On Android the IxBody singleton (CameraX + MediaPipe FaceLandmarker) answers;
## everywhere else a deterministic mock does, so every caller and every test runs
## headless with no camera at all. `backend_name()` is honest: a mock reading is
## never presented as a real one, exactly as MnnRuntime does it.
##
## THREE LAWS ARE STRUCTURAL HERE, not documented and hoped for.
##
## 1. NOTHING IN THIS FILE STARTS A CAMERA WHILE CONSENT IS FALSE — not a tick,
##    not a signal, not a caller — and there is exactly one way to change it:
##    `set_consent()`, which the workshop's BODY toggle calls and nothing else
##    does. THAT is the law, and it is the part that never moved.
##
##    TWO THINGS ABOUT IT DID MOVE, both by ruling on 2026-08-24. The first-run
##    default is now ON (`DEFAULT_CONSENT`), like VOICE and VISION; and the
##    switch is now REMEMBERED between launches (scripts/consents.gd), where
##    this header used to say "session-only and never written to disk... a
##    consent stored on a phone is a consent nobody remembers giving". That
##    argument was real and it lost to a plainer one: a person who turns this
##    OFF and finds it ON again at the next launch has not been given a switch.
##    The stored NO is the point; the stored YES only saves a second question.
##
##    WHAT KEEPS IT HONEST IS THE DUTY CYCLE AND THE VISIBLE CONTROL, not the
##    default. `DUTY` is unchanged at 5%: even fully consented, this camera is
##    shut 19 seconds in every 20, and the workshop's BODY toggle is on screen
##    saying so. A companion that quietly watches faces is still not the
##    product — a companion that argues with its own off switch is not one
##    either.
##
## 2. FRAMES NEVER LEAVE THE PHONE, AND NEVER ENTER THE MESH. The plugin boundary
##    carries a state word, an expression word and two floats. There is no method
##    here that returns an image, a buffer or a landmark array, because there is
##    no such thing on this side of the JNI bridge to return. `make_event()`
##    builds the only dictionary this sense ever hands to anything, and
##    `event_is_clean()` proves — as an assertion a test runs, not as a comment —
##    that it holds no image-shaped key and no bytes anywhere in it. README's
##    "device-to-device events, never frames" is a law about wire shape; this is
##    where the wire shape is made.
##
## 3. SAMPLE, DO NOT STREAM. See the duty cycle below.
##
## What this slice can actually see is FACE PRESENCE and a coarse EXPRESSION.
## Hands and whole-body are named in the state ladder because the ROADMAP's
## ladder is four rungs, and are never emitted by this build — a rung that
## cannot be earned is not guessed (the same rule ixmesh's `touch` proximity
## class lives by).

## The engagement state changed. `conf` is the detector's own confidence in
## [0, 1], 0.0 for STATE_AWAY — nobody scores an absence.
signal state_changed(state: String, conf: float)
## A coarse facial expression settled. Fires on the transition, not per frame.
signal expression_changed(expr: String, value: float)
## The camera was turned on or off by a person. Never by a timer, a peer or a
## model.
signal consent_changed(on: bool)
## A sampling window opened or closed — the camera itself powering up and down.
## Separate from `consent_changed` because consent is a whole session and a
## window is a second and a half of it.
signal window_changed(open: bool)

## PHASE 19 — THE FRONT CAMERA, ON THE GLASS. One downscaled JPEG and the shape
## of the frame it came from, forwarded from `IxBody.face_frame`.
##
## THIS IS NOT AN EVENT AND MUST NEVER BECOME ONE. Law 2 of this file says what
## crosses the seam is a state word, an expression word and two floats, and
## `event_is_clean()` refuses a buffer at any depth under any name. That law is
## about what may be STORED, NAMED, FORWARDED TO A PEER or WRITTEN TO DISK — and
## nothing here does any of those. These bytes go to one TextureRect on the glass
## the person is holding, while a hold they asked for is live, and are dropped.
## `picture_surface.gd` states the same boundary at the other end.
##
## IT ARRIVES ONLY UNDER A HOLD. The ambient duty cycle — 1.5 s in every 30 —
## sends no pictures at all: see [set_face_preview] and the plugin's own note on
## its two gates. A window opened to notice somebody walked in is not a window
## anybody asked to watch.
signal face_frame(jpeg: PackedByteArray, w: int, h: int)

## PHASE 13 — THE POSE LANE LIVES NEXT DOOR, AND ON PURPOSE.
##
## `scripts/body/pose_sense.gd` receives the body, the hands and the settled hand
## shapes off the SAME IxBody singleton and the SAME frames this window already
## produces. It is a sibling rather than a section of this file, and the reason
## is law 2 above: what crosses this seam is a state word, an expression word and
## two floats, and `event_is_clean()` refuses a float array at any depth under
## any name. That refusal is right — a skeleton is a measurement of a person's
## body and has no business on the mesh — so the landmarks are held where they
## can be read and never where they can be minted into a fact.
##
## The window is still this file's. Nothing over there binds a lens, and nothing
## over there is looked at until the duty cycle below opens one under a consent
## somebody gave. One camera owner, one consent switch, one place to be wrong.
## THE HANDSHAKE IS NO LONGER SPELLED HERE. `scripts/seam.gd` is still what
## runs it; the adapter below is what calls it, with the NEEDS on the next line.
const Spine = preload("res://scripts/logic/floor/spine.gd")
const SINGLETON := "IxBody"
## THE ONE DOOR TO IxBody. Refactor R5: the two engine calls and the version
## handshake live in `scripts/adapters/body_adapter.gd`, once, for every seam
## that opens this plugin. Nothing else about this file moved.
const BodyAdapterScript = preload("res://scripts/logic/senses/adapters/body_adapter.gd")
## THE AAR THIS SCRIPT WAS WRITTEN AGAINST. Compared with the plugin's own
## `plugin_version()` at attach; see `scripts/seam.gd` for why a mismatch is
## worth a loud line and a degrade rather than a shrug.
const NEEDS := "ixbody/9"
## PHASE 12. The one door onto the hardware; see the broker section at the
## foot of this file.
const BrokerScript = preload("res://scripts/logic/mesh/broker.gd")

# ── the engagement ladder (ROADMAP Phase 5 step 2) ───────────────────────────

## Nobody in front of the camera. The normal state, and the honest one for a
## phone in a pocket, a dark room, or a lens pointed at a ceiling.
const STATE_AWAY := "away"
## A face is there and looking. This slice's only positive rung.
const STATE_WATCHING := "watching"
## Hands in frame. UNBUILT — never emitted by this build.
const STATE_HANDS := "hands"
## The whole body in frame. UNBUILT — never emitted by this build.
const STATE_WHOLE := "whole"
## The ladder in order, weakest evidence first.
const STATES := [STATE_AWAY, STATE_WATCHING, STATE_HANDS, STATE_WHOLE]
## What a face-only detector can honestly reach. Everything else in STATES is
## declared so the ladder reads whole and asserted unreachable so it cannot rot
## into a fiction.
const STATES_REACHABLE := [STATE_AWAY, STATE_WATCHING]

# ── expressions ──────────────────────────────────────────────────────────────
# Four words, not a blendshape vector. The canon this feeds is "shen <- face
# expressions", and shen is a quality of presence rather than a measurement of
# a face — a companion that reported 52 muscle activations would be describing
# the person to themselves, which is the opposite of what a face is for here.

const EXPR_NONE := "none"
const EXPR_NEUTRAL := "neutral"
const EXPR_SMILE := "smile"
const EXPR_SURPRISE := "surprise"
const EXPR_EYES_SHUT := "eyes_shut"
const EXPRESSIONS := [EXPR_NONE, EXPR_NEUTRAL, EXPR_SMILE, EXPR_SURPRISE,
	EXPR_EYES_SHUT]

## MediaPipe blendshape scores run 0..1 and idle around 0.1 for a resting face,
## so a threshold this side of 0.4 calls every neutral face a smile. Measured
## against the ixmirror face lane's own scores; deliberately blunt, because four
## words do not need a fine boundary and a jittering label is worse than a
## coarse one.
const EXPR_MIN := 0.4
## Eyes shut wins over everything: a blink is a blink whatever the mouth is
## doing, and it is also the one reading that means "look away for a moment".
const BLINK_MIN := 0.5


## The word for a set of blendshape scores. Takes plain floats so the whole
## classification is testable with no camera, no plugin and no phone — the same
## bargain geo.gd's classify_pose() makes.
##
## Order is a precedence, not a ranking: shut eyes first (see BLINK_MIN), then
## whichever of surprise and smile is stronger, then neutral. A face that is
## present but doing nothing in particular is EXPR_NEUTRAL and not EXPR_NONE —
## "no expression" and "no face" are different findings and must not share a
## word.
static func expression_of(smile: float, surprise: float, blink: float) -> String:
	if blink >= BLINK_MIN:
		return EXPR_EYES_SHUT
	if surprise >= EXPR_MIN and surprise >= smile:
		return EXPR_SURPRISE
	if smile >= EXPR_MIN:
		return EXPR_SMILE
	return EXPR_NEUTRAL


## How strongly the named expression was read, so a caller never has to
## re-derive it from the three scores. 0.0 for the two words that are not a
## measurement of anything.
static func expression_value(expr: String, smile: float, surprise: float,
		blink: float) -> float:
	match expr:
		EXPR_EYES_SHUT: return blink
		EXPR_SURPRISE: return surprise
		EXPR_SMILE: return smile
		_: return 0.0


# ── the duty cycle ───────────────────────────────────────────────────────────
# THE BATTERY LAW, POINTED AT THE MOST EXPENSIVE SENSOR ON THE PHONE.
#
# A camera held open is roughly an order of magnitude worse than the GNSS duty
# cycle geo.gd already fights over: the sensor, the ISP, an RGBA copy per frame
# and a neural graph on every one of them. ixmirror measured its own full-rate
# pipeline at ~28 fps with the analysis thread busy a large fraction of the
# time; that is a mirror you stand in front of for two minutes, not a companion
# you wear all day. Phase 6's exit criterion is "battery >= half-day", and a
# streaming camera does not reach lunchtime.
#
# So this sense does not stream. It opens the camera for WINDOW_MS, takes what
# it can see, and shuts it — PERIOD_MS apart. Between windows the camera is
# UNBOUND, not idling: `close_window()` calls the plugin's stop(), which
# unbinds the CameraX use case and closes the landmarker, so the hardware is
# actually off rather than merely unwatched.
#
# 1.5 s in 30 s is a 5% duty cycle. The window is sized by what the pipeline
# needs, not by taste: CameraX takes a few hundred milliseconds to bind and
# hand over its first frame, and MediaPipe's first inference is slower than its
# steady state, so a window under a second can honestly return nothing at all
# and report "away" for a face that was there. 1.5 s clears the bind, the warm
# up and several frames. The period is set by what the reading is FOR — Hexy
# noticing you are there is a half-minute-grain fact, not a per-frame one, and
# a person who sits down in front of their phone is still there thirty seconds
# later.
#
# Both are constants and both are printed on the workshop's BODY line, because
# the one thing every duty cycle in this repo has needed is for the number in
# the code and the number on the phone to be checkable against each other
# without a cable.

## How long the camera is bound per sample.
const WINDOW_MS := 1500
## Window start to window start.
const PERIOD_MS := 30000


## The fraction of wall-clock time the camera is powered, in [0, 1]. Printed on
## the panel rather than asserted in a comment, and the one number that says
## whether this sense is affordable.
static func duty_fraction(window_ms: int = WINDOW_MS,
		period_ms: int = PERIOD_MS) -> float:
	if period_ms <= 0:
		return 0.0
	return clampf(float(window_ms) / float(period_ms), 0.0, 1.0)


## Whether a window that started at `last_start_ms` is due to be followed by
## another at `now_ms`. A phone that has never sampled (`last_start_ms` < 0) is
## due immediately: the first reading after consent should not cost a person
## thirty seconds of wondering whether the toggle did anything.
static func window_due(now_ms: int, last_start_ms: int,
		period_ms: int = PERIOD_MS) -> bool:
	if last_start_ms < 0:
		return true
	return now_ms - last_start_ms >= period_ms


## Whether an open window that started at `start_ms` has run its course.
static func window_over(now_ms: int, start_ms: int,
		window_ms: int = WINDOW_MS) -> bool:
	return now_ms - start_ms >= window_ms


# ── the event ────────────────────────────────────────────────────────────────
# THE ONLY THING THIS SENSE EVER HANDS TO ANYTHING ELSE.
#
# Deliberately a flat dictionary of words and numbers with no room in it for an
# image. The privacy promise is not "we delete the frames"; it is that a frame
# never becomes an event in the first place, so there is nothing downstream —
# no relay, no ledger, no tangle, no receipt — that could carry one even by
# mistake. `event_is_clean()` is that promise written as a check a test runs.

## The mesh event kind. Nothing in this build emits it onto the fabric — the
## witnessed-fact half is Phase 5 step 3 and is UNBUILT — but the shape is
## fixed now, while it is cheap, because the shape is the privacy law.
const KIND_BODY: String = Spine.SENSE_BODY

## Keys an event may never carry, and the reason this file exists. Matched as
## substrings of the key, so `face_image` and `raw_bytes` are caught as surely
## as `image` and `bytes`.
const FORBIDDEN_KEY_PARTS := ["image", "frame", "bytes", "pixel", "jpeg", "jpg",
	"png", "rgb", "yuv", "buffer", "photo", "landmark", "mesh_points", "thumb"]


## The one event constructor. `at` is a wall-clock second, `dur_ms` the window
## the reading came from — a reading is a window's verdict, not an instant's,
## and an event that did not say so could not be compared with another phone's.
static func make_event(state: String, expr: String, conf: float, at: float,
		dur_ms: int = WINDOW_MS, backend: String = "mock") -> Dictionary:
	return {
		"state": state,
		"expr": expr,
		# Rounded because the third decimal of a confidence is noise, and an
		# event that differs only in noise dedups as a new fact forever.
		"conf": snappedf(clampf(conf, 0.0, 1.0), 0.01),
		"at": at,
		"dur_ms": dur_ms,
		# WHICH ENGINE SAW THIS. An event minted from the desktop mock must be
		# distinguishable from one a real camera produced, everywhere, forever —
		# the mnn seam's `backend=mock` lesson applied to a fact rather than to
		# a panel line.
		"backend": backend,
	}


## Whether an event is one this file could have made: the right keys, sane
## values, and — the load-bearing half — nothing image-shaped anywhere in it.
static func event_is_valid(ev: Dictionary) -> bool:
	for key in ["state", "expr", "conf", "at", "dur_ms", "backend"]:
		if not ev.has(key):
			return false
	if not STATES.has(String(ev["state"])):
		return false
	if not EXPRESSIONS.has(String(ev["expr"])):
		return false
	var conf := float(ev["conf"])
	if conf < 0.0 or conf > 1.0:
		return false
	if int(ev["dur_ms"]) <= 0:
		return false
	return event_is_clean(ev)


## NO FRAME CROSSED THIS LINE. Recursive, because a nested dictionary is
## exactly how an image would arrive once somebody adds a `detail` field: a
## check that only looked at the top level would pass the day it mattered.
##
## Two things are refused. A KEY whose name contains anything in
## FORBIDDEN_KEY_PARTS — the honest names an image gets called — and a VALUE
## that is bytes or a float/int array, whatever it is called, because a frame
## smuggled in under the name `detail` is still a frame.
static func event_is_clean(value: Variant) -> bool:
	match typeof(value):
		TYPE_DICTIONARY:
			for k: Variant in (value as Dictionary):
				var name := String(k).to_lower()
				for bad: String in FORBIDDEN_KEY_PARTS:
					if name.find(bad) != -1:
						return false
				if not event_is_clean((value as Dictionary)[k]):
					return false
			return true
		TYPE_ARRAY:
			for v: Variant in (value as Array):
				if not event_is_clean(v):
					return false
			return true
		TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, \
		TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY, \
		TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, \
		TYPE_PACKED_VECTOR3_ARRAY, TYPE_OBJECT:
			return false
		_:
			return true


# ── the live half ────────────────────────────────────────────────────────────

var _android: Object = null
var _door := BodyAdapterScript.new(NEEDS, "body", "mediapipe", "mock")
## Where the switch starts when nothing has been remembered about it. See law 1:
## ON since Phase 9.7, and it is the duty cycle and the visible toggle that make
## that safe, not the number in this line. main.gd overrides it at boot with
## whatever `scripts/consents.gd` has on disk, if anything.
const DEFAULT_CONSENT := true
var _consented := DEFAULT_CONSENT
var _window_open := false
var _window_start_ms := -1
var _last_start_ms := -1
var _state := STATE_AWAY
var _conf := 0.0
var _expr := EXPR_NONE
var _expr_value := 0.0
## The last completed reading, as an event. {} until one window has closed.
var _last_event := {}
## How many windows have run this session, and how many saw a face. Both are
## workshop numbers: an all-zero hit count over twenty windows is a broken
## pipeline, and a pipeline that is broken silently is the failure this repo has
## paid for twice.
var _windows := 0
var _hits := 0
## What the plugin last complained about, verbatim. "" is not "fine" — it is
## "nothing has gone wrong yet".
var _fault := ""
## Whatever the mock should report next, so a test can drive a whole window
## without a camera. Ignored entirely when a plugin is present.
## PHASE 19 — THERE IS NO HOLD STATE IN THIS FILE ANY MORE.
##
## Two things used to live here and both were contention systems in a file that
## is supposed to be a duty cycle. `_held` was "another lane has the camera",
## written by main.gd from a lambda on the find's armed edge; `_open_holds` was
## a dictionary of named reasons a screen wanted the window kept open, with its
## own rules about who could add one. Between them and `lens_sense.contention()`
## and main.gd's two hand-written deck guards there were FOUR answers to "who
## has the camera", and a person pressing a door got whichever of the four that
## door happened to ask.
##
## Both questions are the broker's now, and this file asks it:
## `broker.can_take(FRONT_LENS, HOLDER_FACE)` is `_held` inverted, and
## `broker.continuous(FRONT_LENS)` is `_open_holds` non-empty. What is kept is
## the good half — the NAME on a claim, so a hold nobody released can be
## printed with the name of whoever forgot.
## Whether a screen has asked for pictures. The plugin holds the same flag and
## AND-s it with the hold; this copy is here so the panel can print it and so
## `face_preview()` does not have to ask across the JNI boundary.
var _face_preview := false
var _mock_face := false
var _mock_scores := {"smile": 0.0, "surprise": 0.0, "blink": 0.0}


func _ready() -> void:
	attach()


## Finds the plugin, if there is one, and connects its signals. Idempotent.
## Does NOT start a camera — nothing in this file starts a camera except a
## window opened under consent.
func attach() -> void:
	if _android != null:
		return
	# The adapter does the three lines that used to be here: has_singleton, then
	# get_singleton, then THE VERSION HANDSHAKE before a single signal is
	# connected. On a mismatch it hands back null and this seam runs its mock.
	_android = _door.attach("body: source=mock (no %s)" % SINGLETON)
	if _android == null:
		return
	# has_signal, never has_method: a JNISingleton answers false to has_method
	# for every @UsedByGodot method it owns, and a guard around a plugin call is
	# therefore a call that silently never happens. geo.gd paid for that one.
	for sig: String in ["face_seen", "face_gone", "body_fault", "face_frame"]:
		if _android.has_signal(sig):
			_android.connect(sig, Callable(self, "_on_" + sig))
		else:
			print("body: ixbody has no ", sig, " — reading stays partial")
	print("body: source=ixbody")


func available() -> bool:
	return _android != null


## "mediapipe" when a real camera and a real graph answered, "mock" otherwise.
## A mock reading is never dressed as a real one.
func backend_name() -> String:
	return "mediapipe" if available() else "mock"


# ── consent ──────────────────────────────────────────────────────────────────

func consented() -> bool:
	return _consented


## THE OFF SWITCH, AND THE ONLY ON SWITCH. Called by the workshop's BODY toggle
## and by tests. Turning it off shuts an open window immediately rather than
## letting it run out: a person who says stop means now.
func set_consent(on: bool) -> void:
	if _consented == on:
		return
	_consented = on
	print("body: camera consent=", "on" if on else "off")
	if not on:
		# EVERY HOLD DIES WITH THE SWITCH. A screen asking for the window does
		# not outrank the person switching the camera off, and a hold that
		# survived would reopen the lens the moment consent came back for a room
		# nobody is standing in.
		var b := _arbiter()
		if b != null:
			b.call("release", BrokerScript.FRONT_LENS, BrokerScript.HOLDER_DECK)
		_tell_hold()
		_close_window()
		_last_start_ms = -1
		_set_state(STATE_AWAY, 0.0)
		_set_expression(EXPR_NONE, 0.0)
	consent_changed.emit(on)


func toggle_consent() -> void:
	set_consent(not _consented)


# ── the clock ────────────────────────────────────────────────────────────────

func _process(_delta: float) -> void:
	tick(Clock.now_ms())


## Drives the duty cycle. Public and clock-injected so a test can run twenty
## windows in a millisecond; `_process` passes the real clock.
##
## The consent check is FIRST and unconditional. Every other branch below is
## unreachable without it, which is the structural form of law 1: there is no
## path through this function that opens a camera for a person who did not ask.
func tick(now_ms: int) -> void:
	if not _consented:
		return
	# PHASE 11 — HELD. Another lane has the camera (the find detector holds the
	# back lens continuously, and most phones will not bind front and back at
	# once). An open window is closed and no new one opens until the hold lifts.
	#
	# IT IS NOT A CONSENT CHANGE and it deliberately does not touch `_consented`:
	# the person said yes to a face sense, and a hold that flipped their toggle
	# would be the app editing an answer they gave. `windows_run` does not move
	# either — a window that never opened is not a window that saw nobody.
	if _lost_the_lens():
		if _window_open:
			_close_window()
		return
	# PHASE 13.5 — HELD OPEN. A screen that reads this camera at camera rate has
	# asked for the window and is on the glass saying so. The duty cycle is
	# SUSPENDED, not deleted: `window_over` is not consulted while a hold is
	# live, and `release_open()` puts the cadence back. `_held` above still wins
	# — a hold is a request for OUR camera, not a claim on somebody else's.
	if held_open():
		if not _window_open:
			_open_window(now_ms)
		return
	if _window_open:
		if window_over(now_ms, _window_start_ms):
			_close_window()
		return
	if window_due(now_ms, _last_start_ms):
		_open_window(now_ms)


func _open_window(now_ms: int) -> void:
	_window_open = true
	_window_start_ms = now_ms
	_last_start_ms = now_ms
	_windows += 1
	# The window starts with no face, always. Carrying the previous window's
	# verdict forward would turn one glimpse into permanent company.
	_set_state(STATE_AWAY, 0.0)
	_set_expression(EXPR_NONE, 0.0)
	# PHASE 12 — THE CAMERA IS TAKEN BEFORE IT IS OPENED. `hold()` above is now
	# the broker telling us we lost it rather than main.gd guessing; this is the
	# other half, and it is what stops a window opening into a camera the finder
	# already has. `face` is the lowest priority in the building: it is the only
	# holder nobody pressed anything for.
	# UNLESS A SCREEN OF OURS ALREADY HAS IT. `hold_open` takes the lens as
	# `deck` — a claim a person pressed for, which outranks this ambient one —
	# and then asks for a window. Taking it again as `face` here would be this
	# file being refused by its own claim, which is exactly what happened the
	# first time these two were wired up.
	if holder_of_lens() != BrokerScript.HOLDER_DECK 			and not _take(BrokerScript.FRONT_LENS, BrokerScript.HOLDER_FACE):
		_window_open = false
		_windows -= 1
		return
	if _android != null:
		_android.call("start")
	else:
		_mock_window()
	window_changed.emit(true)


func _close_window() -> void:
	if not _window_open:
		return
	_window_open = false
	# ONLY WHAT WE TOOK. A window opened under a screen's `deck` claim is not
	# ours to give back here — `release_open` does that, and freeing it from
	# under a screen that is still up would reopen the duty cycle underneath it.
	_free(BrokerScript.FRONT_LENS, BrokerScript.HOLDER_FACE)
	if _android != null:
		_android.call("stop")
	if _state != STATE_AWAY:
		_hits += 1
	_last_event = make_event(_state, _expr, _conf,
		float(Clock.wall_now_ms()) / 1000.0, WINDOW_MS, backend_name())
	print("body: window %d -> %s %s conf=%.2f" % [_windows, _state, _expr, _conf])
	window_changed.emit(false)


## HAS SOMEBODY WITH A BETTER CLAIM GOT THE CAMERA? This replaces `hold()` and
## `held()`, which were a flag main.gd wrote from a lambda on the find's armed
## edge — a policy decision, in a closure, in a file of four thousand lines.
##
## It is one question to the one arbiter, and it is asked rather than remembered
## so it cannot go stale: a lane that took the lens and crashed without releasing
## it used to leave this window shut forever.
func held() -> bool:
	return _lost_the_lens()


## WHO HAS THE FRONT LENS, by holder name. "" for free. One lookup, for the
## three places in this file that need to tell an ambient window from a screen.
func holder_of_lens() -> String:
	var b := _arbiter()
	return "" if b == null else String(b.call("holder_of",
		BrokerScript.FRONT_LENS))


func _lost_the_lens() -> bool:
	var b := _arbiter()
	if b == null:
		return false
	# A SCREEN OF OURS IS NOT SOMEBODY ELSE. `hold_open` holds the lens as
	# `deck`, which outranks `face`, so asking `can_take` alone would have this
	# file report that it had lost the camera to itself.
	if String(b.call("holder_of", BrokerScript.FRONT_LENS)) 			== BrokerScript.HOLDER_DECK:
		return false
	# NOT `is_held`: the face window is allowed to share with itself, and on
	# most of these phones the BACK lens being taken is what actually shuts the
	# front one — which is the exclusion rule, and `can_take` is the only
	# question that knows about it.
	return not bool(b.call("can_take", BrokerScript.FRONT_LENS,
		BrokerScript.HOLDER_FACE))


# ── held open (Phase 13.5) ───────────────────────────────────────────────────
# THE DUTY CYCLE IS A BATTERY LAW, NOT A CEILING ON WHAT A SCREEN MAY SEE.
#
# 1.5 s in 30 s is right for a companion noticing you are in the room. It is
# wrong for the calibrate room, where a person is standing in front of the phone
# watching their own skeleton and the honest reading is "camera rate or nothing"
# — at 5% that screen shows a live body for a second and a half and then a
# frozen one for twenty-eight, which is not a slow picture, it is a wrong one.
#
# So a screen may ASK, by name, for the window to stay open, and the asking has
# three properties that keep it honest:
#
#   · IT IS NOT A CONSENT. `hold_open()` under a switch that is down REFUSES and
#     returns false. It does not remember the request for later, it does not
#     queue, and it certainly does not flip the toggle: a hold is a screen
#     saying "I need the camera you already said yes to", and a screen that is
#     told no is a screen that draws no green body. Nothing here is a path to a
#     camera the person did not open, which is law 1 and unmoved.
#   · IT IS SCOPED AND NAMED. A reason, not a counter, so `open_holders()` can
#     be printed and a hold nobody released has a name on it. THE NAME NOW LIVES
#     IN THE BROKER, as the reason on a CONTINUOUS claim — see `scripts/broker.gd`
#     — and these four functions are the door onto it rather than a second copy
#     of it. One dictionary of holds beside a file that already had a holder
#     table was one dictionary too many.
#   · IT PUTS THE CADENCE BACK. Releasing the last hold shuts the window then and
#     there and dates the next ordinary one a full period from the release — not
#     from whenever the held window opened, which for a room somebody sat in for
#     five minutes would fire an extra window the instant they left.

## Ask the window to stay open, under `reason`. Returns whether the camera is
## now open for you: false if consent is down, if another lane holds the camera
## (`hold()`), or if the broker gave it to somebody with a better claim. A
## caller that gets false has a lane that will not light and should say so.
##
## `now_ms` is the injected clock, as everywhere in this file; -1 means "ask the
## engine", which is what every caller outside a test wants.
func hold_open(reason: String, now_ms: int = -1) -> bool:
	if reason == "":
		return false
	if not _consented:
		return false
	var b := _arbiter()
	if b == null:
		return false
	# ONE SCREEN AT A TIME, AND IT IS REFUSED RATHER THAN OVERWRITTEN. The old
	# dictionary of holds let two names hold one window; nothing ever used that,
	# because main.gd refuses the second deck from both sides in two places, and
	# a second name silently replacing the first would be a claim whose leak
	# would be printed under somebody else's name.
	var standing := String(b.call("reason_of", BrokerScript.FRONT_LENS))
	if held_open() and standing != "" and standing != reason:
		return false
	# THE CLAIM IS UPGRADED TO CONTINUOUS, under this screen's name, and it is
	# taken as `deck` rather than as `face`: a screen somebody pressed for is a
	# different claim on the same lens from an ambient window nobody did, and
	# the broker's priority table is where that difference is decided. A refusal
	# here means somebody with a better claim has the camera, and the caller has
	# a lane that will not light and should say so.
	if not bool(b.call("take", BrokerScript.FRONT_LENS, BrokerScript.HOLDER_DECK,
			broker_mode, BrokerScript.CLAIM_CONTINUOUS, reason)):
		return false
	if now_ms < 0:
		now_ms = Clock.now_ms()
	if not _window_open:
		_open_window(now_ms)
		if not _window_open:
			# A hold that never opened anything would suspend the duty cycle on
			# behalf of a lane that has no picture, which is the worst of both
			# laws. Hand the claim straight back.
			b.call("release", BrokerScript.FRONT_LENS, BrokerScript.HOLDER_DECK)
			return false
	# THE PLUGIN IS TOLD, because it is the second of the two gates on
	# `face_frame` and it is the one that cannot be left on by accident: a hold
	# dies with consent, dies with the mode, and has a name printed beside it.
	_tell_hold()
	print("body: held open - ", reason)
	return true


## Give back a hold. Unknown or already-released reasons are a no-op, and the
## LAST one out shuts the window and restarts the thirty-second cadence from
## here. Idempotent, so a screen may release on close and again on teardown.
func release_open(reason: String, now_ms: int = -1) -> void:
	var b := _arbiter()
	if b == null or String(b.call("reason_of", BrokerScript.FRONT_LENS)) != reason:
		return
	b.call("release", BrokerScript.FRONT_LENS, BrokerScript.HOLDER_DECK)
	_tell_hold()
	print("body: released - ", reason)
	if now_ms < 0:
		now_ms = Clock.now_ms()
	if _window_open:
		_close_window()
		# The held window WAS a window; the next one is due a period after it
		# ended, not a period after it began.
		_last_start_ms = now_ms


## SHOW THE PERSON, or stop. The screen drawing the picture says so here; the
## plugin AND-s this with the hold below before it compresses a single frame, so
## a preview flag left on by a screen that closed badly cannot turn the ambient
## duty cycle into a stream of somebody's face.
##
## Returns what the lane became. False on a desktop, where there is no plugin and
## therefore no picture, which is the honest answer rather than a promise.
func set_face_preview(on: bool) -> bool:
	if _android == null:
		return false
	_android.call("face_preview_set", on)
	_face_preview = on
	return on


func face_preview() -> bool:
	return _face_preview


## WHY A SCREEN CANNOT HAVE THE WINDOW, in one sentence, or "" when it can.
##
## The broker owns the wording — one reader, one sentence, so what a test asserts
## is what a person reads. There used to be two of these written by hand in
## main.gd, one per screen, plus a third inside `lens_sense`.
func why_not_open() -> String:
	if not _consented:
		return "the camera is off"
	var b := _arbiter()
	if b == null:
		return ""
	var standing := String(b.call("reason_of", BrokerScript.FRONT_LENS))
	if held_open() and standing != "":
		return "%s already has the eye" % standing
	return String(b.call("why_not", BrokerScript.FRONT_LENS,
		BrokerScript.HOLDER_DECK))


## Whether any screen is holding the window open right now. One question to the
## arbiter — `lens_sense.contention()` asks this one too, which is the point.
func held_open() -> bool:
	var b := _arbiter()
	return b != null and bool(b.call("continuous", BrokerScript.FRONT_LENS))


## THE HOLD, ACROSS THE SEAM. One call, from the places the claim can change, so
## the plugin's copy cannot drift from the arbiter's.
func _tell_hold() -> void:
	if _android == null:
		return
	_android.call("face_hold", held_open())


## Who is holding it, by name, for the panel and for a leak hunt. At most one
## now, because the broker holds one claim per device — and two screens were
## never allowed at once anyway: they refused each other, from both sides, in
## main.gd, in two places.
func open_holders() -> Array:
	var b := _arbiter()
	if b == null:
		return []
	var why := String(b.call("reason_of", BrokerScript.FRONT_LENS))
	return [] if why == "" or not held_open() else [why]


func window_open() -> bool:
	return _window_open


func state() -> String:
	return _state


func confidence() -> float:
	return _conf


func expression() -> String:
	return _expr


func expression_strength() -> float:
	return _expr_value


## The last closed window's event, or {} before the first one closes.
func last_event() -> Dictionary:
	return _last_event.duplicate()


func windows_run() -> int:
	return _windows


func windows_with_face() -> int:
	return _hits


func fault() -> String:
	return _fault


# ── what the plugin says ─────────────────────────────────────────────────────
# THREE SIGNALS, ALL WORDS AND FLOATS. There is no fourth carrying an image,
# and there is no method on IxBody that returns one.


func _on_face_seen(conf: float, smile: float, surprise: float, blink: float) -> void:
	_set_state(STATE_WATCHING, conf)
	var expr := expression_of(smile, surprise, blink)
	_set_expression(expr, expression_value(expr, smile, surprise, blink))


func _on_face_gone() -> void:
	_set_state(STATE_AWAY, 0.0)
	_set_expression(EXPR_NONE, 0.0)


## Straight through, and nothing is kept on the way. No copy, no queue, no
## counter that could become a name for one of these.
func _on_face_frame(jpeg: PackedByteArray, w: int, h: int) -> void:
	face_frame.emit(jpeg, w, h)


func _on_body_fault(why: String) -> void:
	_fault = why
	print("body: fault ", why)


func _set_state(next: String, conf: float) -> void:
	_conf = clampf(conf, 0.0, 1.0)
	if next == _state:
		return
	_state = next
	state_changed.emit(_state, _conf)


func _set_expression(expr: String, value: float) -> void:
	_expr_value = value
	if expr == _expr:
		return
	_expr = expr
	expression_changed.emit(_expr, _expr_value)


# ── the mock ─────────────────────────────────────────────────────────────────
# The desktop rig, forever — not a stopgap (ROADMAP's laws). It runs the whole
# path a real camera runs: a window opens, something is or is not seen, the
# same signals fire, the same event is minted. What it never does is claim to
# be a camera; `backend_name()` says "mock" and the event carries it.


## Injection point for tests and the desktop rig: what the next window sees.
func set_mock_face(present: bool, smile: float = 0.0, surprise: float = 0.0,
		blink: float = 0.0) -> void:
	_mock_face = present
	_mock_scores = {"smile": smile, "surprise": surprise, "blink": blink}


func _mock_window() -> void:
	if not _mock_face:
		_on_face_gone()
		return
	# A confidence a mock is entitled to: high enough to exercise every caller,
	# never 1.0, because nothing real is ever certain and a caller tuned against
	# a perfect number is a caller tuned against nothing.
	_on_face_seen(0.9, float(_mock_scores["smile"]),
		float(_mock_scores["surprise"]), float(_mock_scores["blink"]))


func _exit_tree() -> void:
	# A scene teardown is not consent to keep watching. Belt and braces: the
	# plugin also unbinds on Activity pause.
	if _window_open and _android != null:
		_android.call("stop")


# ── the broker (Phase 12) ────────────────────────────────────────────────────
# ONE DOOR ONTO THE HARDWARE, and this is this seam's half of it. `scripts/
# broker.gd` says why it exists; what matters here is that the device is TAKEN
# before it is opened and RELEASED when it closes, every time, on every road.
#
# A NULL BROKER ALLOWS. Every desktop and every test rig runs without one, and a
# seam that refused to work when nobody was arbitrating would make the whole rig
# untestable. The broker is an ARBITER between subsystems, not a permission
# system — the permission system is the consent switch, and it is upstream of
# this and unchanged.

## Wired by main.gd, once, at setup — the one every other seam gets too.
var broker: Object = null
## THE PRIVATE ONE, and why this seam is the exception to "a null broker allows".
##
## Every other seam can be unarbitrated: `world_sense` with no broker simply
## takes what it asks for, and that is fine because its own state is still its
## own. This file is different since Phase 19, because its HOLD STATE moved into
## the broker — `held()`, `held_open()` and `open_holders()` are questions now,
## not fields. A null broker here would not mean "allow", it would mean "the
## duty cycle has no memory of being held", which is a screen watching a camera
## that closes under it every thirty seconds.
##
## So there is always an arbiter. main.gd supplies the shared one; anything else
## — a desktop, a test rig, a headless suite — gets a private one made here, so
## the LAW has exactly one implementation and the only thing that varies is how
## many subsystems are standing in front of it.
var _own_broker: Object = null
## The screen this seam's holds belong to, so leaving it releases them (broker
## law 3). Set by main.gd on every mode change.
var broker_mode := ""


## THE ARBITER, and there is always one. See [_own_broker].
func _arbiter() -> Object:
	if broker != null:
		return broker
	if _own_broker == null:
		_own_broker = BrokerScript.new()
		_own_broker.name = "BodyBroker"
		add_child(_own_broker)
	return _own_broker


## Take the device, or find out somebody with a better claim already has it.
func _take(resource: String, holder: String) -> bool:
	var b := _arbiter()
	return bool(b.call("take", resource, holder, broker_mode))


func _free(resource: String, holder: String) -> void:
	var b := _arbiter()
	b.call("release", resource, holder)
