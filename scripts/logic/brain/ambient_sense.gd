class_name AmbientSense
extends RefCounted
## AMBIENT EVIDENCE — P15. The creature fed by how the phone was CARRIED.
##
## THE PROBLEM THIS SOLVES. Phase 14 gave the creature three feeds: a meeting,
## a sentence said to it, a find that landed. All three need the owner to be
## USING the app. So a creature left alone overnight wakes with six lines that
## only fell — nothing that happened to the person between visits ever reached
## it. This file is the other half: the walk, the sleep, the hours the phone
## sat face-down on a table are all real evidence about a real life, and they
## arrive with NO camera, NO new permission, and no sensor this app was not
## already free to read.
##
## WHAT THIS FILE IS NOT. It holds no sensors. `sample()` is handed the numbers
## from outside — the same law `character.gd` holds for its clock, for the same
## reason: a test must be able to walk eighteen simulated hours of carrying in
## one loop with no phone, no sleep and no flake. There is no file I/O here
## either; whoever owns an AmbientSense owns where its evidence goes.
##
## THE SENSOR DECISION, WRITTEN DOWN BECAUSE IT IS THE WHOLE COST OF THE
## FEATURE. Android has a STEP_COUNTER sensor and it is the obvious thing to
## reach for — and on API 29+ reading it requires the ACTIVITY_RECOGNITION
## runtime permission, a dialog asking the owner to let this app track their
## physical activity. It is not worth it. The accelerometer needs NO permission
## at any API level, Godot already exposes it as `Input.get_accelerometer()`
## with no Kotlin plugin at all, and the only question this file asks of it is
## "was the phone moving more than a pocket sways" — a magnitude, not a step
## count, not a gait, not a route. Motion magnitude is enough, and it is free.
##
## THE ASYMMETRY IS THE RULING, NOT AN OVERSIGHT. Every cap below is a
## TRICKLE — the largest is 0.08 fullness per ten-minute window against feeds
## of 0.5 for a meeting and 0.15 for a sentence. Ambient evidence is weather;
## the camera and the meeting are the meal. A creature you could fill by
## leaving the phone in a bag would be a creature nobody had to tend, and the
## bars would stop meaning anything the morning after.
##
## LINE 6 IS NOT IN THIS FILE. CONNECTION is attested-only — `character.gd`
## refuses it from any source but `ATTESTED`, and the honest reading of that
## law is that this file never even ASKS. There is no code path below that
## emits `LINE_CONNECTION`, and `SOURCE` is deliberately not the attested
## string; the smoke test pins both.


## A ten-minute window closed and had something to say. `line` is 1..6, ready
## for `character.feed()`; `strength` is already capped; `source` is `SOURCE`.
signal evidence(line: int, strength: float, source: String)


## Who this evidence claims to be. NOT `Character.ATTESTED` — see the header.
const SOURCE := "ambient"

## HOW OFTEN A SUMMARY IS SPOKEN. `sample()` is called at 1 Hz off the existing
## creature tick, but feeding at 1 Hz would be noise: the creature's half-lives
## are six to ninety-six HOURS, so a per-second feed is a thousand rounding
## errors pretending to be a signal. One summary per window, describing the
## whole window, is the honest shape.
const WINDOW_MS := 10 * 60 * 1000

## A window that collected fewer than this many samples is not summarised — it
## is dropped and the next one starts clean. Guards the case where the app was
## only open for eleven seconds of a ten-minute wall-clock window: three
## samples out of three "active" is not 100% of ten minutes carried.
const MIN_SAMPLES := 30

## TUNING KNOB — earth gravity, the baseline `Input.get_accelerometer()`
## magnitude reads at rest. Deviation from this, not the raw magnitude, is what
## motion means.
const GRAVITY_MS2 := 9.80665

## TUNING KNOB — how far off gravity a sample must sit to count as MOVING, in
## m/s^2. ~1.5 is above a pocket's sway and a table's hum, below a walking
## stride. Raise it and only a run registers; lower it and a bus ride does.
const WALK_DEV_MS2 := 1.5

## TUNING KNOB — the cap on each stream, in fullness per closed window. Read
## these against `main.gd`'s FEED_MET = 0.5: a whole hour of walking is worth
## less than one meeting, on purpose.
const MOTION_CAP := 0.08
const REST_CAP := 0.06
const FOCUS_CAP := 0.05

## TUNING KNOB — the night band, local wall-clock hours, inclusive at both
## ends: 22, 23, 0..7. WALL CLOCK IS THE POINT here and it is the one place
## this file reads a clock it was not handed — see `_local_hour()`.
const NIGHT_START_HOUR := 22
const NIGHT_END_HOUR := 7


## THE ONE ESCAPE HATCH FOR TESTS, and it exists so `_local_hour()` can stay a
## real wall-clock read in the app. Set it to a Callable returning an int hour
## (0..23) and that is used instead. Unset in production, always.
var hour_source: Callable = Callable()

## Window accounting. All four reset together in `_close_window`.
var _window_start_ms := -1
var _samples := 0
var _moving := 0
var _night_still := 0
var _screen_off := 0


## ONE SAMPLE, called at 1 Hz from whoever owns the sensors.
##   `accel_mag` — `Input.get_accelerometer().length()`, m/s^2. Reads 0.0 on
##     desktop and on any device without the sensor, which is handled honestly:
##     a magnitude of 0 is |0 - 9.8| = 9.8 of deviation and would read as
##     violent motion, so a magnitude that is not plausibly a real reading is
##     counted as NO evidence rather than as stillness or as movement.
##   `screen_on` — is the owner looking at this app right now.
##   `now_ms` — the injected clock. Nothing below calls `Time.get_ticks_msec`.
func sample(accel_mag: float, screen_on: bool, now_ms: int) -> void:
	if _window_start_ms < 0:
		_window_start_ms = now_ms
	if now_ms - _window_start_ms >= WINDOW_MS:
		_close_window(now_ms)
	var has_sensor := accel_mag > 0.001
	_samples += 1
	if not screen_on:
		_screen_off += 1
	if not has_sensor:
		# No accelerometer (desktop, headless, a phone that lacks one). The
		# screen-off stream still counts — it needs no sensor — but motion and
		# stillness both go quiet rather than inventing a reading.
		return
	var dev := absf(accel_mag - GRAVITY_MS2)
	var moving := dev >= WALK_DEV_MS2
	if moving:
		_moving += 1
	elif not screen_on and _is_night(now_ms):
		_night_still += 1


## Force the current window closed and emit its summary, if it has one. Called
## by `sample` on the boundary; public so an owner can flush before a save.
func flush(now_ms: int) -> void:
	_close_window(now_ms)


## THE THREE STREAMS, emitted at most once each per window, and only when the
## fraction is non-zero — `character.feed()` refuses a strength of 0 and a
## refusal every ten minutes forever would be a nag, not news.
func _close_window(now_ms: int) -> void:
	if _samples >= MIN_SAMPLES:
		var total := float(_samples)
		# 1. MOTION -> BODY. The phone went somewhere because the owner did.
		var motion_frac := float(_moving) / total
		if motion_frac > 0.0:
			evidence.emit(Character.LINE_BODY + 1, MOTION_CAP * motion_frac, SOURCE)
		# 2. STILLNESS AT NIGHT -> REST. Still, screen dark, and the wall clock
		# agrees it is night. All three, because any one of them alone is a
		# phone on a desk at noon.
		var rest_frac := float(_night_still) / total
		if rest_frac > 0.0:
			evidence.emit(Character.LINE_REST + 1, REST_CAP * rest_frac, SOURCE)
		# 3. UNTOUCHED -> FOCUS. THE ANTI-FEED: this is the phone rewarding you
		# for ignoring it. Time not spent inside this app is attention that
		# went somewhere else, and the creature counts that as gathered rather
		# than lost — the only feed in the whole app that grows while the owner
		# is not using it.
		var untouched_frac := float(_screen_off) / total
		if untouched_frac > 0.0:
			evidence.emit(Character.LINE_FOCUS + 1, FOCUS_CAP * untouched_frac, SOURCE)
	_window_start_ms = now_ms
	_samples = 0
	_moving = 0
	_night_still = 0
	_screen_off = 0


## Is `now_ms` inside the night band, on the LOCAL wall clock? The band wraps
## midnight, so it is two ranges, not one comparison.
func _is_night(now_ms: int) -> bool:
	var h := _local_hour(now_ms)
	return h >= NIGHT_START_HOUR or h <= NIGHT_END_HOUR


## THE ONE ALLOWED CLOCK READ IN THIS FILE, and the reason it is allowed: the
## injected `now_ms` is a UTC epoch stamp and says nothing about what hour it
## is where the owner is standing. "Asleep" is a wall-clock fact — 23:00 in
## Sao Paulo is night whatever UTC thinks — so the LOCAL hour has to come from
## the system's own timezone. Everything else in this file, decay included,
## rides the injected clock; `hour_source` lets a test replace this one.
func _local_hour(_now_ms: int) -> int:
	if hour_source.is_valid():
		return int(hour_source.call())
	return int(Time.get_datetime_dict_from_system()["hour"])
