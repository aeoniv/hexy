extends RefCounted
## B11. One offset per direct neighbour, on the one Clock's local base.
## No radio, wall clock or timer here: Wmn supplies signed deliveries and ticks.
const Chirp := preload("res://scripts/logic/mesh/chirp_clock.gd")
const PERIOD_MS := 2000
const FRESH_MS := Chirp.ROUND_FRESH_MS
const SLEW_MS_PER_SECOND := 1.0

var id: String = ""
var _sent: Dictionary = {}
var _heard: Dictionary = {}
var _peers: Dictionary = {}
var _used: Dictionary = {}
var _advertised: Dictionary = {}
var _next: int = -1
var _epoch: String = ""
var _bias: float = 0.0
var _updated: int = -1
var _members: Array = []


func reset(who: String) -> void:
	id = who
	_sent.clear()
	_heard.clear()
	_peers.clear()
	_used.clear()
	_advertised.clear()
	_next = -1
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
	var echo: Dictionary = {}
	for who in _heard:
		echo[who] = _heard[who].duplicate()
	return {"s": now, "e": echo, "room": advertisement()}


## Already signature-checked by MeshFabric. Missing or stale echoes invalidate
## the peer's offset immediately; a new one-way stamp is only saved to echo.
func receive(who: String, packet: Dictionary, now: int) -> bool:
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
	return _peers[who].reading(now) if _peers.has(who) else {}


## Initially use the smallest id in the direct clique. An arriving phone
## adopts the established epoch, even if its id is smaller. The epoch survives
## its original phone leaving: remaining clocks carry the same virtual base.
## Subsequent corrections slew, so membership cannot step an existing clock.
func discipline(members: Array, now: int) -> void:
	_members = members.duplicate()
	var elapsed: int = maxi(0, now - _updated) if _updated >= 0 else 0
	_updated = now
	if members.size() < 3 or not members.has(id):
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
	return {} if _epoch == "" else {"epoch": _epoch, "bias_ms": _bias}


func status(now: int) -> Dictionary:
	var ready: bool = _epoch != "" and _members.size() >= 3 and _members.has(id)
	var error: float = 0.0
	for who in _members:
		if who == id:
			continue
		var r := offset(who, now)
		if r.is_empty() or not r.ready:
			ready = false
		else:
			error = maxf(error, float(r.error_bound_ms))
			var ad: Dictionary = _advertised.get(who, {})
			if String(ad.get("epoch", "")) != _epoch:
				ready = false
			elif absf(_bias - (float(r.offset_ms) + float(ad.bias_ms))) > float(r.error_bound_ms):
				ready = false
	return {"ready": ready, "epoch": _epoch, "error_bound_ms": error if ready else null,
		"instant_ms": float(now) + _bias if ready else null}


## A conversion snapshots today's affine mapping; callers should keep the
## returned bias if they need to invert an old conversion after a later slew.
func to_room(local_ms: float, now: int) -> Variant:
	return local_ms + _bias if status(now).ready else null


func to_local(room_ms: float, now: int) -> Variant:
	return room_ms - _bias if status(now).ready else null
