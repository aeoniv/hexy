class_name WireClock
extends RefCounted

## A tiny NTP for a room full of phones.
##
## Two phones cannot compare figures cast "at the same moment" unless they
## agree what the moment was, and `Clock.now_ms()` is boot-relative, so
## two devices in the same room differ by hours. This holds the single integer
## that reconciles them: `now_ms() == get_ticks_msec() + offset_ms()`.
##
## Each sample is the classic four-timestamp exchange:
##   t1 my_send_ms            (my clock, when I chirped)
##   t2 peer_recv_of_mine_ms  (their clock, when they heard it)
##   t3 peer_send_ms          (their clock, when they chirped back)
##   t4 local_recv_ms         (my clock, when I heard that)
## offset = ((t2 - t1) + (t3 - t4)) / 2, which cancels the flight time exactly
## when the path is symmetric. With only (t3, t4) the honest estimate is
## t3 - t4, biased by one flight; it is kept because a peer that only beacons
## is still better than no peer, and the MEDIAN is what survives to the answer.
##
## Median, not mean, on purpose: one phone whose radio stalled for 400 ms
## produces one wild sample, and a mean would hand that stall to the whole room.
## Deterministic and network-free: every number comes in through note().

const MAX_SAMPLES := 32

## How many (offset, instant) points the drift line keeps. A chirp every few
## seconds for a few minutes; the slope wants the RECENT crystal.
const DRIFT_HISTORY := 128
## One dot is not a line.
const DRIFT_MIN_POINTS := 2
## THE BASELINE FLOOR, seconds. Derived in the original from a 0.2 ms round
## jitter and a 5 ppm error budget: ppm error ≈ 1000·0.2·√2 / S = 283/S, so
## S ≥ 57 s. Below it the slope is the jitter with a decimal point on it.
const DRIFT_MIN_SPAN_S := 60.0
## Consumer crystals are ±20 ppm; ±50 is a hot phone in a pocket. Past 200 it is
## a bad fit, not a crystal, and the honest answer is "no slope".
const DRIFT_MAX_PPM := 200.0
## The round jitter the span floor was derived from, so a test can re-derive.
const DRIFT_JITTER_MS := 0.2

var _samples: Array[int] = ([] as Array[int])
var _offset := 0
var _dirty := false
## THE DRIFT TABLE (N11 step 5.1, ported from the original `chirp_clock.gd`'s
## R2-drift `track_offset`/`rate_ppm`): every `observe()` books one
## `{ms, at_ms}` point, and a least-squares line through them has a slope in
## ms/s — a thousand parts per million per ms/s. The offset table above says
## how far apart the clocks are; this one says how fast that is changing.
var _drift: Array[Dictionary] = ([] as Array[Dictionary])

## B11: the mesh uses only completed rounds, never the legacy beacon API.
## A 2 s beacon can wait almost 2 s after receipt, then take 2 s each way.
const ROUND_FRESH_MS := 8000
const READING_FRESH_MS := 6000
const READY_SAMPLES := 4
var _round_at: int = -1
var _round_rtt: Array[float] = []


func round_trip(t1: int, t2: int, t3: int, t4: int) -> bool:
	var rtt: int = (t4 - t1) - (t3 - t2)
	if t4 < t1 or t3 < t2 or t4 - t1 > ROUND_FRESH_MS or rtt < -2:
		return false
	if _round_at >= 0 and t4 - _round_at > ROUND_FRESH_MS:
		clear()
	note(t3, t4, t2, t1)
	_round_at = t4
	_round_rtt.append(maxf(0.0, float(rtt)))
	if _round_rtt.size() > MAX_SAMPLES:
		_round_rtt.pop_front()
	return true


## Empty means absent. Spread is precision, NOT an accuracy claim: even a
## constant asymmetric path biases NTP. RTT/2 bounds that unobserved bias.
func reading(local_ms: int) -> Dictionary:
	if _round_at < 0 or local_ms < _round_at or local_ms - _round_at > READING_FRESH_MS:
		return {}
	var uncertainty := spread_ms() + 1.0
	for rtt in _round_rtt:
		uncertainty = maxf(uncertainty, rtt / 2.0 + spread_ms() + 1.0)
	return {"offset_ms": offset_ms(), "spread_ms": spread_ms(),
		"error_bound_ms": uncertainty, "age_ms": local_ms - _round_at,
		"samples": _round_rtt.size(),
		"ready": _round_rtt.size() >= READY_SAMPLES}


## One observation. Pass all four timestamps when a round trip completed;
## pass the first two alone for a one-way beacon.
func note(peer_send_ms: int, local_recv_ms: int,
		peer_recv_of_mine_ms: int = -1, my_send_ms: int = -1) -> int:
	var est := 0
	if peer_recv_of_mine_ms >= 0 and my_send_ms >= 0:
		est = int(round(((peer_recv_of_mine_ms - my_send_ms) + (peer_send_ms - local_recv_ms)) / 2.0))
	else:
		est = peer_send_ms - local_recv_ms
	_samples.append(est)
	while _samples.size() > MAX_SAMPLES:
		_samples.pop_front()
	_dirty = true
	return est


func sample_count() -> int:
	return _samples.size()


func clear() -> void:
	_round_at = -1
	_round_rtt.clear()
	_samples.clear()
	_offset = 0
	_dirty = false
	_drift.clear()


func offset_ms() -> int:
	if _dirty:
		_offset = _median(_samples)
		_dirty = false
	return _offset


## The room's clock. This is the number every cast is stamped with.
func now_ms() -> int:
	# PORT CUT (s3 mesh): was Clock.now_ms() (scripts/core/clock.gd, not mesh),
	# (B1) it is again: the one clock.
	return Clock.now_ms() + offset_ms()


## How far apart the samples are — a rough confidence. 0 with fewer than two.
func spread_ms() -> int:
	if _samples.size() < 2:
		return 0
	var lo: int = _samples[0]
	var hi: int = _samples[0]
	for s in _samples:
		lo = mini(lo, s)
		hi = maxi(hi, s)
	return hi - lo


static func _median(xs: Array[int]) -> int:
	if xs.is_empty():
		return 0
	var sorted: Array[int] = xs.duplicate()
	sorted.sort()
	var n := sorted.size()
	if n % 2 == 1:
		return sorted[n / 2]
	return int(round((sorted[n / 2 - 1] + sorted[n / 2]) / 2.0))


# ── the drift (N11 step 5.1) ─────────────────────────────────────────────────
#
# PURE MATH, NO DEVICE. `local_ms` is this phone's clock at the instant a chirp
# arrived here; `remote_ms` is the peer's clock at the instant THE SAME chirp
# arrived there (or, one-way, when it left). Their difference is the offset in
# this file's own sign: `now_ms() == local + offset`, so offset = remote − local.
# The device gate — two phones, `chirp_emit`/`chirp_record_window`, offset
# stable within 2 ms over 60 s — is what `tests/test_chirp_clock.gd` rehearses
# with synthetic samples, and it stays OPEN until the field says so.


## One simultaneous reading of both clocks. Feeds the median table (so
## `offset_ms()` answers) AND books a drift point. Returns the estimate.
## Only acquisition code may assert real_source; synthetic callers leave false.
## Provenance does not change offset, drift or stable() arithmetic.
func observe(local_ms: int, remote_ms: int, real_source: bool = false) -> int:
	var est := remote_ms - local_ms
	_samples.append(est)
	while _samples.size() > MAX_SAMPLES:
		_samples.pop_front()
	_dirty = true
	_drift.append({"ms": est, "at_ms": local_ms, "real_source": real_source})
	while _drift.size() > DRIFT_HISTORY:
		_drift.pop_front()
	return est


func drift_points() -> int:
	return _drift.size()


## Detached observation history for provenance and freshness checks.
## at_ms uses the caller's local monotonic millisecond clock.
func observations() -> Array[Dictionary]:
	return _drift.duplicate(true)


## Median absolute deviation of the offset samples, ms. 0 with fewer than two.
func jitter_ms() -> float:
	if _samples.size() < 2:
		return 0.0
	var m := _median(_samples)
	var dev: Array[int] = ([] as Array[int])
	for v in _samples:
		dev.append(absi(v - m))
	return float(_median(dev))


## `{ok, ppm, span_s, n, why}`. A refusal always carries its `why`: too few
## points, too short a baseline, or a slope no crystal could produce. Ordinary
## least squares with times taken from the first point, so the sums stay small.
func drift() -> Dictionary:
	var n := _drift.size()
	var out := {"ok": false, "ppm": 0.0, "span_s": 0.0, "n": n, "why": ""}
	if n < DRIFT_MIN_POINTS:
		out["why"] = "only %d clock reading%s - a slope needs %d" % [n, "" if n == 1 else "s", DRIFT_MIN_POINTS]
		return out
	var t0 := int(_drift[0]["at_ms"])
	var span_s := float(int(_drift[n - 1]["at_ms"]) - t0) / 1000.0
	out["span_s"] = span_s
	if span_s < DRIFT_MIN_SPAN_S:
		var noise := 0.0 if span_s <= 0.0 else 1000.0 * DRIFT_JITTER_MS * sqrt(2.0) / span_s
		out["why"] = "only %.0f seconds between readings - a slope from that is worth ±%.0f ppm of noise, and I need %.0f seconds" % [span_s, noise, DRIFT_MIN_SPAN_S]
		return out
	var sx := 0.0
	var sy := 0.0
	var sxx := 0.0
	var sxy := 0.0
	for p in _drift:
		var x := float(int(p["at_ms"]) - t0) / 1000.0
		var y := float(int(p["ms"]))
		sx += x
		sy += y
		sxx += x * x
		sxy += x * y
	var denom := float(n) * sxx - sx * sx
	if absf(denom) <= 1e-12:
		out["why"] = "every reading landed at the same instant - no baseline at all"
		return out
	var ppm := (float(n) * sxy - sx * sy) / denom * 1000.0
	out["ppm"] = ppm
	if absf(ppm) > DRIFT_MAX_PPM:
		out["why"] = "%.0f ppm is not a crystal - a reading is on the wrong clock base" % ppm
		return out
	out["ok"] = true
	return out


## The slope, ppm, POSITIVE when the remote clock gains on ours. NAN when
## `drift()` refuses — never a confident zero.
func drift_ppm() -> float:
	var d := drift()
	return float(d["ppm"]) if bool(d["ok"]) else NAN


## THE GATE, AS ARITHMETIC: over the last `window_s` of readings (measured from
## the newest), the offsets stay within `tol_ms` of each other. False when the
## readings do not yet span the window — a 5 s history cannot claim 60 s of
## calm. `stable(60.0, 2.0)` is N11 step 5.1's device gate.
func stable(window_s: float, tol_ms: float) -> bool:
	var n := _drift.size()
	if n < DRIFT_MIN_POINTS or window_s <= 0.0:
		return false
	var newest := int(_drift[n - 1]["at_ms"])
	var oldest := int(_drift[0]["at_ms"])
	if float(newest - oldest) < window_s * 1000.0:
		return false
	var since := newest - int(round(window_s * 1000.0))
	var lo := 0
	var hi := 0
	var first := true
	for p in _drift:
		if int(p["at_ms"]) < since:
			continue
		var v := int(p["ms"])
		if first:
			lo = v
			hi = v
			first = false
		else:
			lo = mini(lo, v)
			hi = maxi(hi, v)
	return not first and float(hi - lo) <= tol_ms


## The offset carried forward to `at_local_ms` along the slope, when there is
## one; the plain median otherwise. 30 ppm for 100 s moves the offset 3 ms.
func offset_at_ms(at_local_ms: int) -> float:
	var base := float(offset_ms())
	var d := drift()
	if not bool(d["ok"]) or _drift.is_empty():
		return base
	var newest := int(_drift[_drift.size() - 1]["at_ms"])
	return base + float(d["ppm"]) * (float(at_local_ms - newest) / 1000.0) / 1000.0


# ── the air (lane ck1) ───────────────────────────────────────────────────────
#
# THE SAME FOUR TIMESTAMPS, TAKEN BY TWO MICROPHONES. The radio's four stamps
# cannot tell a clock offset from a slow one-way path (rc3: Nearby's 500 to
# 2000 ms flights leave up to 750 ms of bias). Sound is the same speed both
# ways, so the pair round (Chirp.kt round, scripts/logic/mesh/air_round.gd)
# measures the four instants at the two microphones instead:
#   t1  my clock,   my own train reaching my microphone   (self-loopback)
#   t2  peer clock, my train reaching the peer's microphone
#   t3  peer clock, the peer's own train reaching its microphone
#   t4  my clock,   the peer's train reaching my microphone
# offset = ((t2 - t1) + (t3 - t4)) / 2. The flight d/c enters t2 and t4 with
# the same sign and cancels; each speaker's output delay enters both of its
# own train's arrivals and cancels; only the microphones' stamps remain.
#
# THE HONEST BOUND, term by term (error_bound_ms in air_reading):
#   AIR_STAMP_MS     each phone's capture stamp (the audio HAL's
#                    getTimestamp): not observable from two phones; an
#                    allowance per phone, two phones
#   AIR_BODY_MS      half the difference of the two phones' own speaker-to-
#                    microphone distances (up to 15 cm between handsets)
#   spread           the largest distance of a sweep's offset from the median
#   motion           how far the distance moved between the two trains, read
#                    from how each phone's train spacing changed in the other
#   read             each phone's ns-to-Clock pin bracket (air_round.gd)
#   AIR_DRIFT_PPM    two crystals since the round, never a measured slope

const AIR_SAMPLES := 4  # (b196) AirRound.TRAIN
const AIR_STAMP_MS := 1.0
const AIR_BODY_MS := 0.25
const AIR_DRIFT_PPM := 40.0
## A round lasts this long: its bound has grown 36 ms by then, and a fresh
## round is one chirp away.
const AIR_FRESH_MS := 900000
## Any |t2 - t1| larger than this is two clocks on different bases, not air.
const AIR_MAX_OFFSET_MS := 86400000.0

## (connect refactor) TWO-WAY ACOUSTIC RANGE from the same four stamps (BeepBeep): with each
## phone's own train heard by its own microphone, the flight is
##   d / c = ((t4 - t1) - (t3 - t2)) / 2
## (my interval between my train and the peer's at my microphone, minus the peer's interval
## between my train and its own at its microphone): both clock offsets cancel, and each
## speaker's output lag enters both arrivals of its own train and cancels, so no saved lag is
## subtracted. What remains is each phone's own speaker-to-microphone path (AIR_BODY_M each).
const SPEED_OF_SOUND: float = 343.0
const AIR_BODY_M: float = 0.15
var _air_range_m: Array[float] = []
var _air_ms: Array[float] = []
var _air_at: int = -1
var _air_motion_ms: float = 0.0
var _air_read_ms: float = 0.0


## One whole pair round, all four arrays of AIR_SAMPLES microsecond instants
## on each phone's own Clock base (mine on mine, the peer's on the peer's).
## `read_ms` is both pins' brackets added. false, and nothing kept, when a
## round is malformed or not one physical event.
func air_round(my_self: Array, my_other: Array, peer_self: Array, peer_other: Array,
		read_ms: float, at_ms: int) -> bool:
	for a: Array in [my_self, my_other, peer_self, peer_other]:
		if a.size() != AIR_SAMPLES:
			return false
		for v: Variant in a:
			if not ((v is int or v is float) and is_finite(float(v))):
				return false
	var ests: Array[float] = []
	var ranges: Array[float] = []
	for i in AIR_SAMPLES:
		var t1: float = float(my_self[i])
		var t2: float = float(peer_other[i])
		var t3: float = float(peer_self[i])
		var t4: float = float(my_other[i])
		var est: float = ((t2 - t1) + (t3 - t4)) / 2000.0
		if absf(est) > AIR_MAX_OFFSET_MS:
			return false
		ests.append(est)
		ranges.append(range_m(t1, t2, t3, t4))
	var span: float = (float(my_self[AIR_SAMPLES - 1]) - float(my_self[0])) / 1000.0
	if span <= 0.0:
		return false
	# How each phone's view of the other's train stretched against its own.
	var dm: float = absf((float(my_other[AIR_SAMPLES - 1]) - float(my_other[0])) / 1000.0 - span)
	var peer_span: float = (float(peer_self[AIR_SAMPLES - 1]) - float(peer_self[0])) / 1000.0
	var dp: float = absf((float(peer_other[AIR_SAMPLES - 1]) - float(peer_other[0])) / 1000.0 - peer_span)
	var sep: float = absf(_mean(my_other) - _mean(my_self)) / 1000.0
	_air_motion_ms = (dm + dp) / 2.0 / span * sep / 2.0
	_air_read_ms = maxf(0.0, read_ms)
	_air_ms = ests
	_air_range_m = ranges
	_air_at = at_ms
	return true


## The air's reading, or {} when there is none (or it is AIR_FRESH_MS old).
## {offset_ms, error_bound_ms, spread_ms, motion_ms, age_ms, samples, ready,
## source: "air"}.
func air_reading(local_ms: int) -> Dictionary:
	if _air_at < 0 or _air_ms.is_empty() or local_ms < _air_at or local_ms - _air_at > AIR_FRESH_MS:
		return {}
	var sorted: Array[float] = _air_ms.duplicate()
	sorted.sort()
	var mid: float = sorted[sorted.size() / 2] if sorted.size() % 2 == 1 \
		else (sorted[sorted.size() / 2 - 1] + sorted[sorted.size() / 2]) / 2.0
	var spread: float = 0.0
	for v in sorted:
		spread = maxf(spread, absf(v - mid))
	var age: int = local_ms - _air_at
	var bound: float = 2.0 * AIR_STAMP_MS + AIR_BODY_MS + spread + _air_motion_ms + _air_read_ms \
		+ AIR_DRIFT_PPM * float(age) / 1000000.0
	var rs: Array[float] = _air_range_m.duplicate()
	rs.sort()
	var range_mid: Variant = null
	var range_err: Variant = null
	if not rs.is_empty():
		range_mid = maxf(0.0, rs[rs.size() / 2] if rs.size() % 2 == 1 else (rs[rs.size() / 2 - 1] + rs[rs.size() / 2]) / 2.0)
		var rspread: float = 0.0
		for v in rs:
			rspread = maxf(rspread, absf(v - float(range_mid)))
		range_err = SPEED_OF_SOUND * (2.0 * AIR_STAMP_MS + _air_motion_ms) / 2000.0 + rspread + AIR_BODY_M
	return {"offset_ms": mid, "error_bound_ms": bound, "spread_ms": spread, "range_m": range_mid, "range_err_m": range_err,
		"motion_ms": _air_motion_ms, "age_ms": age, "samples": _air_ms.size(),
		"ready": true, "source": "air"}


## The distance in metres from one sample's four stamps (microseconds), see SPEED_OF_SOUND.
static func range_m(t1: float, t2: float, t3: float, t4: float) -> float:
	return SPEED_OF_SOUND * ((t4 - t1) - (t3 - t2)) / 2.0 / 1000000.0


static func _mean(xs: Array) -> float:
	var s := 0.0
	for v: Variant in xs:
		s += float(v)
	return s / float(maxi(1, xs.size()))
