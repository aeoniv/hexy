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
## CADENCE (sf4): from the AUTOCORRELATION of the same filtered signal, not
## from the spacing of the steps read. The signal is put on a fixed grid
## (GRID_MS, 25 a second) over the last ACF_WINDOW_MS; a grid point inside a
## frame longer than HOLE_MS is a hole and is left out of every product (a
## long frame's straight line would itself repeat once a second). The lag of the
## first normalized peak in ACF_MIN_LAG_MS..ACF_MAX_LAG_MS at least
## FIRST_FRACTION of the highest is the period; while a positive peak sits
## at half that lag (at least HALF_FRACTION of it), the half is taken: one
## foot's stride is two steps.
## Steps a minute = 60 / lag (the lag refined between grid points). Absent
## when the peak is under ACF_MIN (random taps, knocks, a car's sway, a phone
## held still), the signal's spread is under ACF_RMS_MIN, the step lag is
## outside STEP_MIN_MS..STEP_MAX_MS, fewer than CADENCE_MIN_STEPS steps were
## read in the last CADENCE_WINDOW_MS, more crests read than COUNT_RATIO
## times the period allows, or the last sample is older than
## MotionSeam.STALE_MS. Why: on a real hand-held walk (build 658) the crests
## came and went (half read, then a third), so their spacing said 132 to 186
## for a walk counted at 60 to 100; the signal's own repetition does not need
## every crest. Computed at most once each ACF_EVERY_MS (about 200 x 53
## products), never per frame.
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
## 1.0: a phone held in front of the eyes swings about 1 m/s^2 a step. sf3:
## 0.5: the weaker foot's crest of a hand-held walk is about 1 m/s^2, and the
## 40 ms filter keeps about 60 % of its narrow heel strike.
const THRESHOLD_MIN: float = 0.5
## The signal must fall below this fraction of the threshold before it can step again.
const REARM_FRACTION: float = 0.5
## The threshold as a fraction of the recent peak (unitless, 0..1). sf3: 0.3,
## was 0.6: the two feet do not strike alike (the Fold's walk: crests of 2 to
## 3.3 m/s^2 against about 1.2 for the other foot); at 0.6 of the strong
## crest the weak foot never crossed and half the steps were lost (about 54
## a minute for 108). A trough still re-arms it (REARM_FRACTION), so the
## push-off bump inside one step is not a second step.
const THRESHOLD_FRACTION: float = 0.3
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
## (sf4) The grid the cadence's signal is put on, ms (25 a second).
const GRID_MS: int = 40
## (sf4) The window of the autocorrelation, ms (200 grid points).
const ACF_WINDOW_MS: int = 8000
## (sf4) Fewest grid points before a cadence (6 s: over 4 to
## 5 s, random taps lined up by chance to a peak of 0.43).
const ACF_MIN_POINTS: int = 150
## (sf4) Fewest of them with a value (not holes).
const ACF_MIN_VALUES: int = 100
## (sf4) A grid point inside a frame longer than this is a hole, ms.
const HOLE_MS: int = 100
## (sf4) The lags searched, ms: a step (0.32 s) to a stride of the slowest
## walk (2 x 1.2 s).
const ACF_MIN_LAG_MS: int = 320
const ACF_MAX_LAG_MS: int = 2400
## (sf4) The band a step's lag must end in, ms (180 to 50 a minute).
const STEP_MIN_MS: int = 330
const STEP_MAX_MS: int = 1200
## (sf4) A half lag is taken only while it stays this long or more, ms (150
## a minute): a slow walk's push-off bump half way through the step is not
## halved into a run.
const HALF_MIN_MS: int = 400
## (sf4) The smallest normalized peak for a cadence. Measured on synthetic
## hand-held walks (two feet 3.0 / 1.2 m/s^2, 0 to 50 % of the crests at a
## third, 7 % spread, 36 to 51 samples a second, a 250 ms frame each second):
## the tenth percentile of the peak is 0.44; on random taps 200 to 500 ms
## apart at 2 and 4 m/s^2 the ninetieth percentile is 0.36.
const ACF_MIN: float = 0.4
## (sf4) The first peak at least this fraction of the highest is the period.
const FIRST_FRACTION: float = 0.85
## (sf4) A half-lag peak is taken when it is at least this fraction of the
## peak above it, and at least HALF_MIN_R.
const HALF_FRACTION: float = 0.2
const HALF_MIN_R: float = 0.05
## (sf4) The smallest spread (rms) of the filtered signal for a cadence,
## m/s^2 (a phone held still is under 0.1).
const ACF_RMS_MIN: float = 0.2
## (sf4) The crests read over ACF_WINDOW_MS may be at most this many times
## the steps the period gives, plus two: a walk's crests are read at most
## once a step (fewer when some are lost); random taps read 25 crests in
## 10 s where the chance period said 9.
const COUNT_RATIO: float = 1.5
## (sf4) The autocorrelation is computed at most this often, ms.
const ACF_EVERY_MS: int = 500
## (sf5) THE PHONE'S OWN STEP SENSOR. While it runs (use_hardware(true)) the
## steps are the ones it reports (add_step), the accelerometer reads no step,
## and the cadence is 60000 / the MEDIAN of the last HW_INTERVALS_MAX spacings
## inside CADENCE_WINDOW_MS (at least HW_INTERVALS_MIN of them), a spacing over
## HW_PAUSE_MS being a pause (left out). Why: four accelerometer methods did not
## survive a hand-held walk on the Fold (r9b: 63 to 180 a minute within 90 s at
## 0.2 to 1.1 m/s^2); Android's detector is tuned per phone by its maker.
const HW_INTERVALS_MIN: int = 6
const HW_INTERVALS_MAX: int = 10
const HW_PAUSE_MS: int = 2000
## Step instants are kept this long, ms (the stream the acts together read).
const KEEP_MS: int = 60000

## Instants of the steps, oldest first (ms, the one clock).
var _steps: Array[int] = ([] as Array[int])
var _last_sample_ms: int = -1
var _filtered: float = 0.0
## Whether the signal is up at or over the threshold since its last step (re-armed below).
var _up: bool = true
var _peak: float = 0.0
## (sf5) Whether the steps come from the phone's own step sensor.
var _hw: bool = false
## (sf2) The slow mean of the magnitude, m/s^2 (the sensor's own gravity).
var _baseline: float = GRAVITY
var _has_baseline: bool = false
## (sf2) The threshold at the last sample, m/s^2 (the proof line reads it).
var _threshold: float = THRESHOLD_MIN
## (sf4) The cadence's grid: values of the filtered signal, NAN for a hole,
## oldest first; the instant of the next grid point (-1 none).
var _grid: Array[float] = ([] as Array[float])
var _grid_next_ms: int = -1
## (sf4) The last autocorrelation's answer, its peak, and when it was computed.
var _acf_ms: int = -1
var _acf_cadence: Variant = null
var _acf_peak: float = 0.0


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
		_grid_reset(at_ms)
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
		_grid_reset(at_ms)
		return false
	var before: float = _filtered
	_filtered += (x - _filtered) * (float(dt) / (LOWPASS_TAU_MS + float(dt)))
	_grid_fill(was, before, at_ms, _filtered)
	var threshold: float = maxf(THRESHOLD_MIN, THRESHOLD_FRACTION * _peak)
	_threshold = threshold
	var step: bool = false
	if _filtered < threshold * REARM_FRACTION:
		_up = false
	if not _up and _filtered >= threshold:
		_up = true
		# (sf5) while the step sensor reads the steps, the filter runs for the proof line only
		if not _hw:
			var last: int = _steps[_steps.size() - 1] if not _steps.is_empty() else -REFRACTORY_MS
			if at_ms - last >= REFRACTORY_MS:
				_steps.append(at_ms)
				step = true
	# (sf2) the crest only: a trough does not raise the bar an upward crossing must clear
	_peak = maxf(maxf(_filtered, 0.0), _peak * exp(-float(dt) / PEAK_TAU_MS))
	_prune(at_ms)
	return step


## (sf5) The steps from the phone's own step sensor (on) or from the
## accelerometer (off). A change starts the stream again: two methods' steps
## are never mixed in one spacing.
func use_hardware(on: bool) -> void:
	if on == _hw:
		return
	_hw = on
	_steps.clear()
	_acf_ms = -1
	_acf_cadence = null


func hardware() -> bool:
	return _hw


## (sf5) One step the sensor reported, at `at_ms` on the one clock; ignored
## when the sensor is not in use or the step is not after the last one. True
## when held.
func add_step(at_ms: int) -> bool:
	if not _hw:
		return false
	if not _steps.is_empty() and at_ms <= _steps[_steps.size() - 1]:
		return false
	_steps.append(at_ms)
	_prune(at_ms)
	return true


## (sf5) The step sensor's cadence (see HW_INTERVALS_MIN), or null.
func _hw_cadence(now_ms: int) -> Variant:
	var s: Array[int] = steps_since(now_ms - CADENCE_WINDOW_MS)
	var gaps: Array[int] = ([] as Array[int])
	for i in range(1, s.size()):
		var g: int = s[i] - s[i - 1]
		if g <= HW_PAUSE_MS:
			gaps.append(g)
	if gaps.size() < HW_INTERVALS_MIN:
		return null
	gaps = gaps.slice(maxi(0, gaps.size() - HW_INTERVALS_MAX))
	gaps.sort()
	var n: int = gaps.size()
	var median: float = float(gaps[n / 2]) if n % 2 == 1 else (gaps[n / 2 - 1] + gaps[n / 2]) / 2.0
	return 60000.0 / median if median > 0.0 else null


## (sf2) What the detector holds now, for the phone's proof line:
## {filtered, threshold, baseline} in m/s^2; (sf4) acf: the last
## autocorrelation's peak.
func probe() -> Dictionary:
	return {"filtered": _filtered, "threshold": _threshold, "baseline": _baseline, "acf": _acf_peak}


## (sf4) The grid starts again after `at_ms` (a gap, no sample).
func _grid_reset(at_ms: int) -> void:
	_grid.clear()
	_grid_next_ms = (at_ms / GRID_MS + 1) * GRID_MS


## (sf4) The grid points in (from_ms, to_ms], the filtered value drawn
## straight between the two samples; inside a frame longer than HOLE_MS a hole.
func _grid_fill(from_ms: int, from_v: float, to_ms: int, to_v: float) -> void:
	if _grid_next_ms < 0:
		_grid_next_ms = (from_ms / GRID_MS + 1) * GRID_MS
	var span: int = to_ms - from_ms
	while _grid_next_ms <= to_ms:
		if span > HOLE_MS:
			_grid.append(NAN)
		else:
			_grid.append(from_v + (to_v - from_v) * float(_grid_next_ms - from_ms) / float(span))
		_grid_next_ms += GRID_MS
	var keep: int = ACF_WINDOW_MS / GRID_MS
	if _grid.size() > keep:
		_grid = _grid.slice(_grid.size() - keep)


## (sf4) The autocorrelation's cadence over the grid now: {cadence, peak}
## (cadence null when absent; see the head).
func acf_reading() -> Dictionary:
	var n: int = _grid.size()
	var mean: float = 0.0
	var count: int = 0
	for v in _grid:
		if not is_nan(v):
			mean += v
			count += 1
	if n < ACF_MIN_POINTS or count < ACF_MIN_VALUES:
		return {"cadence": null, "peak": 0.0}
	mean /= float(count)
	var x: PackedFloat32Array = PackedFloat32Array()
	x.resize(n)
	var ok: PackedByteArray = PackedByteArray()
	ok.resize(n)
	var ss: float = 0.0
	for i in n:
		var v: float = _grid[i]
		ok[i] = 0 if is_nan(v) else 1
		x[i] = 0.0 if is_nan(v) else v - mean
		ss += x[i] * x[i]
	if sqrt(ss / float(count)) < ACF_RMS_MIN:
		return {"cadence": null, "peak": 0.0}
	var k_lo: int = ACF_MIN_LAG_MS / GRID_MS - 1
	var k_hi: int = mini(ACF_MAX_LAG_MS / GRID_MS + 1, n - 21)
	if k_hi <= k_lo + 2:
		return {"cadence": null, "peak": 0.0}
	var r: PackedFloat32Array = PackedFloat32Array()
	r.resize(k_hi + 1)
	for k in range(k_lo, k_hi + 1):
		var num: float = 0.0
		var sa: float = 0.0
		var sb: float = 0.0
		var c: int = 0
		for i in range(0, n - k):
			if ok[i] == 0 or ok[i + k] == 0:
				continue
			var a: float = x[i]
			var b: float = x[i + k]
			num += a * b
			sa += a * a
			sb += b * b
			c += 1
		r[k] = num / sqrt(sa * sb) if c > 20 and sa > 0.0 and sb > 0.0 else 0.0
	# the local peaks inside the searched lags, and the highest
	var peaks: Array[int] = ([] as Array[int])
	var best: int = -1
	for k in range(k_lo + 1, k_hi):
		if r[k] >= r[k - 1] and r[k] >= r[k + 1]:
			peaks.append(k)
			if best < 0 or r[k] > r[best]:
				best = k
	if best < 0:
		return {"cadence": null, "peak": 0.0}
	var peak: float = r[best]
	# the first peak nearly as high as the highest: a pure rhythm repeats at
	# every multiple of its period, and the highest of them may be any one
	var cur: int = best
	for k in peaks:
		if r[k] >= FIRST_FRACTION * peak:
			cur = k
			break
	var lag: float = _refine(r, cur)
	# one foot's stride is two steps: a positive peak at half the lag is the step
	while lag * 0.5 * float(GRID_MS) >= float(HALF_MIN_MS):
		var half: int = -1
		for k in peaks:
			if k < cur and absf(float(k) - lag * 0.5) <= 2.0 and (half < 0 or r[k] > r[half]):
				half = k
		if half < 0 or r[half] < HALF_FRACTION * r[cur] or r[half] < HALF_MIN_R:
			break
		# the step's lag: the half of the stride's and the half peak's own, averaged
		lag = 0.5 * (lag * 0.5 + _refine(r, half))
		cur = half
	var step_ms: float = lag * float(GRID_MS)
	if peak < ACF_MIN or step_ms < float(STEP_MIN_MS) or step_ms > float(STEP_MAX_MS):
		return {"cadence": null, "peak": peak}
	return {"cadence": 60000.0 / step_ms, "peak": peak}


## (sf4) The peak's lag between grid points (a parabola through three).
static func _refine(r: PackedFloat32Array, k: int) -> float:
	var y0: float = r[k - 1]
	var y1: float = r[k]
	var y2: float = r[k + 1]
	var d: float = y0 - 2.0 * y1 + y2
	return float(k) + (0.5 * (y0 - y2) / d if d != 0.0 else 0.0)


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


## Steps a minute (sf4: the autocorrelation's, see the head), or null.
func cadence(now_ms: int) -> Variant:
	if not fresh(now_ms):
		return null
	if _hw:
		return _hw_cadence(now_ms)
	if steps_since(now_ms - CADENCE_WINDOW_MS).size() < CADENCE_MIN_STEPS:
		return null
	if _acf_ms < 0 or now_ms - _acf_ms >= ACF_EVERY_MS or now_ms < _acf_ms:
		var a: Dictionary = acf_reading()
		_acf_cadence = a["cadence"]
		_acf_peak = float(a["peak"])
		_acf_ms = now_ms
		# more crests read than the period allows: not a walk (taps, about 150 a minute read against 54)
		if _acf_cadence != null:
			var expected: float = float(_acf_cadence) * float(ACF_WINDOW_MS) / 60000.0
			if float(steps_since(now_ms - ACF_WINDOW_MS).size()) > COUNT_RATIO * expected + 2.0:
				_acf_cadence = null
	return _acf_cadence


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
