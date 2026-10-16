extends RefCounted
## B11. One offset per direct neighbour, on the one Clock's local base.
## No radio, wall clock or timer here: Wmn supplies signed deliveries and ticks.
const Chirp := preload("res://scripts/logic/mesh/chirp_clock.gd")
const Spine := preload("res://scripts/logic/floor/spine.gd")
const PERIOD_MS := 2000
const FRESH_MS := Chirp.ROUND_FRESH_MS
const SLEW_MS_PER_SECOND := 1.0

var _watch_clock: bool = false
var _clock_seen: bool = false
var _clock_ticks: int = 0
var _clock_gap_low: int = 0
var _clock_gap_high: int = 0
var _clock_width_us: int = 0


func _init(watch_clock: bool = false) -> void:
	_watch_clock = watch_clock


## Clock.wall_ms truncates to 1 ms; ticks_us keeps the microsecond base.
## Between observations the truncation jitter is <1 ms, plus the measured
## wall-read brackets. Disjoint gap intervals (or backwards ticks) reset all
## evidence. Keep their intersection so small changes cannot accumulate.
## Overlapping intervals can hide up to their combined widths of real change:
## reserve twice the largest width since reset (2 ms with zero read span).
func _observe_clock() -> void:
	if not _watch_clock:
		return
	var clock: Clock = Clock.the()
	var before: int = clock.ticks_us()
	var wall: int = clock.wall_ms()
	var after: int = clock.ticks_us()
	var low: int = wall * 1000 - after
	var high: int = (wall + 1) * 1000 - before
	if _clock_seen and (before < _clock_ticks or low > _clock_gap_high or high < _clock_gap_low):
		# Do not reuse a pre-jump stamp after backwards ticks: a delayed old
		# echo must never match a newly sent stamp with the same integer.
		var last_sent: int = _last_sent
		reset(id)
		_last_sent = last_sent
		_next = maxi(before / 1000, last_sent + 1)
	if not _clock_seen:
		_clock_gap_low = low
		_clock_gap_high = high
	else:
		_clock_gap_low = maxi(_clock_gap_low, low)
		_clock_gap_high = mini(_clock_gap_high, high)
	_clock_width_us = maxi(_clock_width_us, high - low)
	_clock_ticks = after
	_clock_seen = true


var id: String = ""
var _sent: Dictionary = {}
var _heard: Dictionary = {}
var _peers: Dictionary = {}
var _used: Dictionary = {}
var _advertised: Dictionary = {}
var _last_sent: int = -1
var _next: int = -1
var _epoch: String = ""
var _bias: float = 0.0
var _updated: int = -1
var _members: Array = []


func reset(who: String) -> void:
	id = who
	_clock_seen = false
	_clock_width_us = 0
	_sent.clear()
	_heard.clear()
	_peers.clear()
	_used.clear()
	_advertised.clear()
	_next = -1
	_last_sent = -1
	_epoch = ""
	_bias = 0.0
	_updated = -1
	_members.clear()


func forget(who: String) -> void:
	_heard.erase(who)
	_peers.erase(who)
	_used.erase(who)
	_advertised.erase(who)


func prune(direct: Array, now: int) -> void:
	_observe_clock()
	for who in _heard.keys():
		if not direct.has(who) or now - int(_heard[who][1]) > FRESH_MS:
			forget(who)
	for stamp in _sent.keys():
		if now - int(stamp) > FRESH_MS:
			_sent.erase(stamp)


## Called each mesh tick. A frequent figure change cannot postpone a stamp.
func beacon(now: int, direct: Array) -> Dictionary:
	prune(direct, now)
	if _next >= 0 and now < _next:
		return {}
	_next = now + PERIOD_MS
	_sent[now] = true
	_last_sent = now
	var echo: Dictionary = {}
	for who in _heard:
		echo[who] = _heard[who].duplicate()
	return {"s": now, "e": echo, "room": advertisement()}


## Already signature-checked by MeshFabric. Missing or stale echoes invalidate
## the peer's offset immediately; a new one-way stamp is only saved to echo.
func receive(who: String, packet: Dictionary, now: int) -> bool:
	_observe_clock()
	var stamp: int = int(packet.s)
	if _heard.has(who) and stamp <= int(_heard[who][0]):
		return false
	_heard[who] = [stamp, now]
	var echo: Variant = packet.e.get(id)
	if not echo is Array or echo.size() != 2:
		_peers.erase(who)
		_advertised.erase(who)
		return false
	var t1: int = int(echo[0])
	if not _sent.has(t1) or now - t1 > FRESH_MS:
		_peers.erase(who)
		_advertised.erase(who)
		return false
	# Unequal crystal rates can echo the same still-fresh stamp twice. It is
	# no new sample and cannot renew freshness, but it is not missing evidence.
	if t1 <= int(_used.get(who, -1)):
		return false
	if not _peers.has(who):
		_peers[who] = Chirp.new()
	if not _peers[who].round_trip(t1, int(echo[1]), stamp, now):
		_peers.erase(who)
		_advertised.erase(who)
		return false
	_used[who] = t1
	_advertised[who] = packet.get("room", {}).duplicate(true)
	return true


func offset(who: String, now: int) -> Dictionary:
	_observe_clock()
	var reading: Dictionary = _peers[who].reading(now) if _peers.has(who) else {}
	if not reading.is_empty() and _watch_clock:
		reading.error_bound_ms += 2.0 * float(_clock_width_us) / 1000.0
	return reading


## Initially use the smallest id in the direct clique. An arriving phone
## adopts the established epoch, even if its id is smaller. The epoch survives
## its original phone leaving: remaining clocks carry the same virtual base.
## Subsequent corrections slew, so membership cannot step an existing clock.
func discipline(members: Array, now: int) -> void:
	_observe_clock()
	_members = members.duplicate()
	var elapsed: int = maxi(0, now - _updated) if _updated >= 0 else 0
	_updated = now
	if members.size() < Spine.ROOM_MIN_MEMBERS or not members.has(id):
		return
	var readings: Dictionary = {}
	for who in members:
		if who == id:
			continue
		var r := offset(who, now)
		if r.is_empty() or not r.ready:
			return
		readings[who] = r
	var epoch: String = _epoch
	for who in readings:
		var ad: Dictionary = _advertised.get(who, {})
		var other: String = String(ad.get("epoch", ""))
		if other != "" and (epoch == "" or other < epoch):
			epoch = other
	var target: float = _bias
	if epoch == "":
		var ordered: Array = members.duplicate()
		ordered.sort()
		epoch = String(ordered[0])
		target = 0.0 if epoch == id else float(readings[epoch].offset_ms)
	else:
		var estimates: Array[float] = []
		for who in readings:
			var ad: Dictionary = _advertised.get(who, {})
			if String(ad.get("epoch", "")) == epoch:
				estimates.append(float(readings[who].offset_ms) + float(ad.bias_ms))
		if not estimates.is_empty():
			estimates.sort()
			target = (estimates[(estimates.size() - 1) / 2] + estimates[estimates.size() / 2]) / 2.0
	if _epoch == "":
		_bias = target
	else:
		var limit: float = float(elapsed) * SLEW_MS_PER_SECOND / 1000.0
		_bias += clampf(target - _bias, -limit, limit)
	_epoch = epoch


func advertisement() -> Dictionary:
	_observe_clock()
	return {} if _epoch == "" else {"epoch": _epoch, "bias_ms": _bias}


func status(now: int) -> Dictionary:
	_observe_clock()
	var ready: bool = _epoch != "" and _members.size() >= Spine.ROOM_MIN_MEMBERS and _members.has(id)
	var why: String = ""
	if _epoch == "":
		why = "epoch"
	elif _members.size() < Spine.ROOM_MIN_MEMBERS:
		why = "members"
	elif not _members.has(id):
		why = "self"
	var error: float = 0.0
	var gap: Variant = null
	for who in _members:
		if who == id:
			continue
		var r := offset(who, now)
		if r.is_empty() or not r.ready:
			ready = false
			if why == "":
				why = "offset"
		else:
			error = maxf(error, float(r.error_bound_ms))
			var ad: Dictionary = _advertised.get(who, {})
			if _epoch == "" or String(ad.get("epoch", "")) != _epoch:
				ready = false
				if why == "":
					why = "advertised_epoch"
			elif not ad.has("bias_ms"):
				ready = false
				if why == "":
					why = "bias_ms"
			else:
				var peer_gap: float = absf(_bias - (float(r.offset_ms) + float(ad.bias_ms)))
				gap = maxf(float(gap), peer_gap) if gap != null else peer_gap
				if peer_gap > float(r.error_bound_ms):
					ready = false
					if why == "":
						why = "bias_gap"
	return {"ready": ready, "epoch": _epoch, "error_bound_ms": error if ready else null,
		"instant_ms": float(now) + _bias if ready else null, "members": _members.size(),
		"why": why if why != "" else "none", "err_ms": error if error > 0.0 else null,
		"gap_ms": gap}


## A conversion snapshots today's affine mapping; callers should keep the
## returned bias if they need to invert an old conversion after a later slew.
func to_room(local_ms: float, now: int) -> Variant:
	return local_ms + _bias if status(now).ready else null


func to_local(room_ms: float, now: int) -> Variant:
	return room_ms - _bias if status(now).ready else null
