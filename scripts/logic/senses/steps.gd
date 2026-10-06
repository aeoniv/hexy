extends RefCounted
## THE STEP DETECTOR (st1). Pure: it is handed the motion seam's samples (an
## acceleration vector and the instant on the one clock) and answers step
## instants and a cadence. It reads no sensor and no clock.
##
## METHOD: the magnitude of acceleration minus gravity, low-passed (an
## exponential filter in time, so the rate of the samples does not move it); a
## step on each UPWARD crossing of a threshold; no second step within
## REFRACTORY_MS; the threshold follows the recent peak of the filtered signal
## (a fraction of it, never below THRESHOLD_MIN, the peak fading with time).
## CADENCE: steps a minute from the spacing of the steps inside the last
## CADENCE_WINDOW_MS; absent with fewer than CADENCE_MIN_STEPS steps there, or
## when the last sample is older than the seam's own limit (MotionSeam.STALE_MS).
##
## RATE: a step is read only between two samples at most MAX_GAP_MS apart. On
## screen the samples come about 16 a second; OFF SCREEN the keep service's
## sample is read about once a second (the tick's beat), too slow to see a step
## (a step lasts about 400 ms): there NO STEP IS READ and the cadence is absent.
## The detector says it cannot read steps at that rate; it never guesses.

const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")

## Standard gravity, m/s^2: taken off the magnitude of the acceleration.
const GRAVITY: float = 9.80665
## Low-pass time constant, ms (about 40 ms: keeps a 140 a minute walk, drops jitter).
const LOWPASS_TAU_MS: float = 40.0
## Smallest threshold, m/s^2 (a phone lying still or in a hand does not reach it).
const THRESHOLD_MIN: float = 1.0
## The signal must fall below this fraction of the threshold before it can step again.
const REARM_FRACTION: float = 0.5
## The threshold as a fraction of the recent peak (unitless, 0..1).
const THRESHOLD_FRACTION: float = 0.6
## Time constant of the peak's fading, ms.
const PEAK_TAU_MS: float = 3000.0
## No second step this soon after a step, ms (4 steps a second is the limit of a run).
const REFRACTORY_MS: int = 250
## Largest spacing of two samples that still gives a step, ms (a rate of 8 Hz or more).
const MAX_GAP_MS: int = 150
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
	var x: float = a.length() - GRAVITY
	var dt: int = at_ms - _last_sample_ms
	var was: int = _last_sample_ms
	_last_sample_ms = at_ms
	if was < 0 or dt > MAX_GAP_MS:
		# a gap: the filter starts again from this sample; no step is read across it
		_filtered = x
		_up = true
		return false
	_filtered += (x - _filtered) * (float(dt) / (LOWPASS_TAU_MS + float(dt)))
	var threshold: float = maxf(THRESHOLD_MIN, THRESHOLD_FRACTION * _peak)
	var step: bool = false
	if _filtered < threshold * REARM_FRACTION:
		_up = false
	if not _up and _filtered >= threshold:
		_up = true
		var last: int = _steps[_steps.size() - 1] if not _steps.is_empty() else -REFRACTORY_MS
		if at_ms - last >= REFRACTORY_MS:
			_steps.append(at_ms)
			step = true
	_peak = maxf(absf(_filtered), _peak * exp(-float(dt) / PEAK_TAU_MS))
	_prune(at_ms)
	return step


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
	return float(in_window.size() - 1) * 60000.0 / float(span)


## The instant of the last step within CADENCE_WINDOW_MS, or null.
func last_step(now_ms: int) -> Variant:
	if not fresh(now_ms):
		return null
	var in_window: Array[int] = steps_since(now_ms - CADENCE_WINDOW_MS)
	return in_window[in_window.size() - 1] if not in_window.is_empty() else null


## {cadence, last}, each null when absent.
func reading(now_ms: int) -> Dictionary:
	return {"cadence": cadence(now_ms), "last": last_step(now_ms)}
