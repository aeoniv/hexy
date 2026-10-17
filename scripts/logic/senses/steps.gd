extends RefCounted
## THE STEP DETECTOR (st1). Pure: it is handed the motion seam's samples (an
## acceleration vector and the instant on the one clock) and answers step
## instants and a cadence. It reads no sensor and no clock.
##
## METHOD: the magnitude of acceleration minus its own slow mean (the gravity
## THIS sensor reads, BASELINE_TAU_MS; sf2), low-passed (an exponential filter
## in time, so the rate of the samples does not move it); a step on each UPWARD
## crossing of a threshold; no second step within REFRACTORY_MS; the threshold
## follows the recent CREST of the filtered signal (a fraction of it, never
## below THRESHOLD_MIN, the crest fading with time).
## (sf2) WHY THE SLOW MEAN: Godot on Android hands the raw TYPE_ACCELEROMETER
## (m/s^2, gravity included, signs flipped: GodotInputHandler.onSensorChanged ->
## GodotLib.accelerometer(-x, -y, -z)), but a sensor's magnitude at rest is
## 9.80665 only to its calibration: a part reading 0.4 low took the crests of a
## hand-held walk (about 1 to 2 m/s^2) under the threshold, and the deeper
## troughs raised the old |peak|; no step was read at all.
## CADENCE: steps a minute from the spacing of the steps inside the last
## CADENCE_WINDOW_MS (a spacing near twice the lower quartile counts as two steps, sf2); absent with fewer than CADENCE_MIN_STEPS steps there, or
## when the last sample is older than the seam's own limit (MotionSeam.STALE_MS).
##
## RATE: a step is read only between two samples at most MAX_GAP_MS apart. On
## screen the samples come once a frame (a long frame, such as the one the 1 s
## tick runs in, stays under MAX_GAP_MS); OFF SCREEN the keep service's
## sample is read about once a second (the tick's beat), too slow to see a step
## (a step lasts about 400 ms): there NO STEP IS READ and the cadence is absent.
## The detector says it cannot read steps at that rate; it never guesses.

const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")

## Standard gravity, m/s^2: the slow mean's first value before any sample.
const GRAVITY: float = 9.80665
## (sf2) Time constant of the slow mean of the magnitude, ms: a 1.8 Hz walk
## moves it by under 5 % of its swing (1 / (2 pi 1.8 Hz 2 s)); a sensor's own
## offset is taken off within a few seconds.
const BASELINE_TAU_MS: float = 2000.0
## Low-pass time constant, ms (about 40 ms: keeps a 140 a minute walk, drops jitter).
const LOWPASS_TAU_MS: float = 40.0
## Smallest threshold, m/s^2 (a phone lying still or in a hand does not reach
## it: sensor noise of 0.4 m/s^2 rms filtered stays under 0.3). sf2: 0.7, was
## 1.0: a phone held in front of the eyes swings about 1 m/s^2 a step.
const THRESHOLD_MIN: float = 0.7
## The signal must fall below this fraction of the threshold before it can step again.
const REARM_FRACTION: float = 0.5
## The threshold as a fraction of the recent peak (unitless, 0..1).
const THRESHOLD_FRACTION: float = 0.6
## Time constant of the peak's fading, ms.
const PEAK_TAU_MS: float = 3000.0
## No second step this soon after a step, ms (4 steps a second is the limit of a run).
const REFRACTORY_MS: int = 250
## Largest spacing of two samples that still gives a step, ms. sf2: 400, was
## 150: a frame the 1 s tick runs in can last 200 to 300 ms on a phone, and each
## such frame restarted the filter; the keep service's 1 s still reads none.
const MAX_GAP_MS: int = 400
## The window the cadence is read over, ms.
const CADENCE_WINDOW_MS: int = 10000
## Fewest steps in the window for a cadence.
const CADENCE_MIN_STEPS: int = 3
## Step instants are kept this long, ms (the stream the acts together read).
const KEEP_MS: int = 60000

## Instants of the steps, oldest first (ms, the one clock).
var _steps: Array[int] = ([] as Array[int])
var _last_sample_ms: int = -1
var _filtered: float = 0.0
## Whether the signal is up at or over the threshold since its last step (re-armed below).
var _up: bool = true
var _peak: float = 0.0
## (sf2) The slow mean of the magnitude, m/s^2 (the sensor's own gravity).
var _baseline: float = GRAVITY
var _has_baseline: bool = false
## (sf2) The threshold at the last sample, m/s^2 (the proof line reads it).
var _threshold: float = THRESHOLD_MIN


## One sample. `acc` null (no sample) still advances the window; an
## instant not after the last sample is ignored. True when this sample is a step.
func feed(at_ms: int, acc: Variant) -> bool:
	if at_ms <= _last_sample_ms:
		return false
	if not (acc is Vector3):
		# no sample: the window still advances, the stream is pruned, the filter restarts as on a gap
		_last_sample_ms = at_ms
		_filtered = 0.0
		_up = true
		_prune(at_ms)
		return false
	var a: Vector3 = acc
	var m: float = a.length()
	var dt: int = at_ms - _last_sample_ms
	var was: int = _last_sample_ms
	_last_sample_ms = at_ms
	# (sf2) the slow mean follows across gaps too (it is the sensor's gravity, not the step)
	if not _has_baseline:
		_baseline = m
		_has_baseline = true
	else:
		var bdt: float = float(mini(dt, 1000))
		_baseline += (m - _baseline) * (bdt / (BASELINE_TAU_MS + bdt))
	var x: float = m - _baseline
	if was < 0 or dt > MAX_GAP_MS:
		# a gap: the filter starts again from this sample; no step is read across it
		_filtered = x
		_up = true
		return false
	_filtered += (x - _filtered) * (float(dt) / (LOWPASS_TAU_MS + float(dt)))
	var threshold: float = maxf(THRESHOLD_MIN, THRESHOLD_FRACTION * _peak)
	_threshold = threshold
	var step: bool = false
	if _filtered < threshold * REARM_FRACTION:
		_up = false
	if not _up and _filtered >= threshold:
		_up = true
		var last: int = _steps[_steps.size() - 1] if not _steps.is_empty() else -REFRACTORY_MS
		if at_ms - last >= REFRACTORY_MS:
			_steps.append(at_ms)
			step = true
	# (sf2) the crest only: a trough does not raise the bar an upward crossing must clear
	_peak = maxf(maxf(_filtered, 0.0), _peak * exp(-float(dt) / PEAK_TAU_MS))
	_prune(at_ms)
	return step


## (sf2) What the detector holds now, for the phone's proof line:
## {filtered, threshold, baseline} in m/s^2.
func probe() -> Dictionary:
	return {"filtered": _filtered, "threshold": _threshold, "baseline": _baseline}


func _prune(at_ms: int) -> void:
	while not _steps.is_empty() and _steps[0] < at_ms - KEEP_MS:
		_steps.remove_at(0)


## Step instants strictly after `since_ms`, no older than KEEP_MS before the
## last sample; oldest first.
func steps_since(since_ms: int) -> Array[int]:
	var out: Array[int] = ([] as Array[int])
	for s in _steps:
		if s > since_ms and s >= _last_sample_ms - KEEP_MS:
			out.append(s)
	return out


## Whether the samples are fresh at `now_ms` (the last one within the seam's limit).
func fresh(now_ms: int) -> bool:
	return _last_sample_ms >= 0 and now_ms - _last_sample_ms <= MotionSeam.STALE_MS


## Steps a minute over the last CADENCE_WINDOW_MS, or null.
func cadence(now_ms: int) -> Variant:
	if not fresh(now_ms):
		return null
	var in_window: Array[int] = steps_since(now_ms - CADENCE_WINDOW_MS)
	if in_window.size() < CADENCE_MIN_STEPS:
		return null
	var span: int = in_window[in_window.size() - 1] - in_window[0]
	if span <= 0:
		return null
	# (sf2) a step missed (a long frame hid its crest) is one spacing twice as
	# long: each spacing counts as round(spacing / unit) steps, the unit the
	# lower quartile of the spacings (a step is never read twice: REFRACTORY_MS
	# and the re-arm), so the span is divided by the steps that were walked,
	# not only the ones read; up to three in four missed still read true.
	var gaps: Array[int] = ([] as Array[int])
	for i in range(1, in_window.size()):
		gaps.append(in_window[i] - in_window[i - 1])
	var sorted: Array[int] = gaps.duplicate()
	sorted.sort()
	var unit: float = float(sorted[(sorted.size() - 1) / 4])
	var walked: int = 0
	for g in gaps:
		walked += maxi(1, int(roundf(float(g) / unit)))
	return float(walked) * 60000.0 / float(span)


## The instant of the last step within CADENCE_WINDOW_MS, or null.
func last_step(now_ms: int) -> Variant:
	if not fresh(now_ms):
		return null
	var in_window: Array[int] = steps_since(now_ms - CADENCE_WINDOW_MS)
	return in_window[in_window.size() - 1] if not in_window.is_empty() else null


## {cadence, last}, each null when absent.
func reading(now_ms: int) -> Dictionary:
	return {"cadence": cadence(now_ms), "last": last_step(now_ms)}


# -- (rk1) the day's count -------------------------------------------------------
## THE STEPS OF EACH DAY: every step the detector reads is counted into the
## local day it falls on (the day's key, "YYYY-MM-DD", handed in by the caller:
## this file reads no clock). Only steps read are counted: off screen at the
## keep service's rate no step is read, so a day's count is the steps seen on
## screen, never an estimate of the rest. USUAL: the median of the last
## USUAL_DAYS full days held before today; absent with fewer than
## USUAL_MIN_DAYS of them. The caller persists [days] and hands them back
## through [load_days].

const USUAL_DAYS: int = 7
const USUAL_MIN_DAYS: int = 3
## Days kept: the usual's seven and today.
const DAYS_KEPT: int = 8

## day key -> steps counted that day.
var _days: Dictionary = {}
## The instant of the last step counted (ms, the one clock); -1 before any.
var _counted_ms: int = -1


## Counts the steps read since the last call into `day`. Returns how many.
func count_into(day: String) -> int:
	var fresh_steps: Array[int] = steps_since(_counted_ms)
	if fresh_steps.is_empty() or day == "":
		return 0
	_counted_ms = fresh_steps[fresh_steps.size() - 1]
	_days[day] = int(_days.get(day, 0)) + fresh_steps.size()
	_trim_days()
	return fresh_steps.size()


func _trim_days() -> void:
	var keys: Array = _days.keys()
	keys.sort()
	while keys.size() > DAYS_KEPT:
		_days.erase(keys.pop_front())


## The counts held: {day: count} (a copy, for the caller to persist).
func days() -> Dictionary:
	return _days.duplicate()


## The counts read back from disk; a malformed entry is dropped.
func load_days(d: Variant) -> void:
	_days = {}
	if not (d is Dictionary):
		return
	for k in (d as Dictionary).keys():
		var v: Variant = d[k]
		if k is String and String(k).length() == 10 and (v is int or v is float) and float(v) >= 0.0:
			_days[String(k)] = int(v)
	_trim_days()


## {today, usual}: today's count (0 when no step was read today) and the
## median of the last USUAL_DAYS full days before it, null under USUAL_MIN_DAYS.
## Both null when `day` is unknown ("").
func day_reading(day: String) -> Dictionary:
	if day == "":
		return {"today": null, "usual": null}
	var before: Array = []
	for k in _days.keys():
		if String(k) < day:
			before.append(String(k))
	before.sort()
	while before.size() > USUAL_DAYS:
		before.pop_front()
	var usual: Variant = null
	if before.size() >= USUAL_MIN_DAYS:
		var counts: Array = []
		for k in before:
			counts.append(int(_days[k]))
		counts.sort()
		var n: int = counts.size()
		usual = float(counts[n / 2]) if n % 2 == 1 else (counts[n / 2 - 1] + counts[n / 2]) / 2.0
	return {"today": int(_days.get(day, 0)), "usual": usual}
