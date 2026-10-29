extends RefCounted
## B11. One offset per direct neighbour, on the one Clock's local base.
## No radio, wall clock or timer here: Wmn supplies signed deliveries and ticks.
const Chirp := preload("res://scripts/logic/mesh/chirp_clock.gd")
const Spine := preload("res://scripts/logic/floor/spine.gd")
const PERIOD_MS := 2000
const FRESH_MS := Chirp.ROUND_FRESH_MS
const SLEW_MS_PER_SECOND := 1.0
## (ck1) THE AIR. A pair round's own stamps ride in this phone's beacons this
## long after the round, so a lost beacon does not lose the round.
const AIR_SEND_MS := 30000
## Rounds kept per peer: the one being confirmed and the one before it.
const AIR_ROUNDS := 2
const AIR_ROUND_ID_MAX := 64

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
	observe_read(before, wall, after)


## (gd6, build 730: rhythm "the two phones agree within 3446 ms" while the measured gap
## was 5-25 ms) a wall read the thread was preempted across (a bracket wider than
## READ_SPAN_MAX_US) says nothing about the clock: it is dropped, so one stall can no
## longer widen every bound after it for good (the width is a max since reset).
const READ_SPAN_MAX_US := 5000
func observe_read(before: int, wall: int, after: int) -> void:
	if after - before > READ_SPAN_MAX_US:
		return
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
var _epoch_why: String = ""
## (gd6, build 714: a countdown of 1793101267 s in the chat) the epoch phone's wall minus
## the room's instant, set once by Wmn on the epoch phone and carried in every ad: room
## instant + wall_offset is on the same (wall) base as a phone that has no room clock yet.
var wall_offset: Variant = null
## (ck1) THE AIR, per direct neighbour. The pair round (air_round.gd) hands in
## this phone's own microphone stamps; the peer's arrive in its beacons. Both
## together are one ChirpClock air reading per round id.
##   _air_own   peer -> {r, s: [us], o: [us], u: ms, at}   mine, sent in beacons
##   _air_peer  peer -> {r, s, o, u}                       the peer's, last heard
##   _air       peer -> {round id -> ChirpClock}           completed rounds
##   _aligned   peer -> round id this phone stepped its bias to (the LARGER
##              id of a pair steps; the smaller keeps its clock)
##   _last_ad   peer -> its newest signed room advertisement, kept even when
##              the radio round failed (the air does not need the radio)
## WHO STEPS, AND WHY ONLY ONE. Both phones compute the same offset from the
## same twelve numbers. If both moved their bias by it at once, the gap would
## double instead of closing; so the phone with the larger id steps once to
## (air offset + the smaller's advertised bias) and names the round in its
## advertisement, and the smaller phone reads that round only once the
## advertisement names it (until then it keeps the radio reading, which is
## what the larger phone's old bias was made from). A step, not a slew: the
## radio error (hundreds of ms) would take minutes at SLEW_MS_PER_SECOND,
## and the step happens at the start of the act that asked for the chirp.
var _air_own: Dictionary = {}
var _air_peer: Dictionary = {}
var _air: Dictionary = {}
var _aligned: Dictionary = {}
var _last_ad: Dictionary = {}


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
	wall_offset = null
	_air_own.clear()
	_air_peer.clear()
	_air.clear()
	_aligned.clear()
	_last_ad.clear()


## The peer is gone (lost, or its packet was not a room clock): radio and air.
func forget(who: String) -> void:
	_forget_radio(who)
	_air_own.erase(who)
	_air_peer.erase(who)
	_air.erase(who)
	_aligned.erase(who)
	_last_ad.erase(who)


func _forget_radio(who: String) -> void:
	_heard.erase(who)
	_peers.erase(who)
	_used.erase(who)
	_advertised.erase(who)


## A stale radio round forgets the radio only: a measured air round stays good
## for AIR_FRESH_MS while the peer stays a direct neighbour.
func prune(direct: Array, now: int) -> void:
	_observe_clock()
	for who in _heard.keys():
		if not direct.has(who):
			forget(who)
		elif now - int(_heard[who][1]) > FRESH_MS:
			_forget_radio(who)
	for who in _air.keys():
		if not direct.has(who):
			forget(who)
			continue
		var rounds: Dictionary = _air[who]
		for r in rounds.keys():
			if (rounds[r] as Chirp).air_reading(now).is_empty():
				rounds.erase(r)
		if rounds.is_empty():
			_air.erase(who)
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
	var out: Dictionary = {"s": now, "e": echo, "room": advertisement()}
	var air: Dictionary = {}
	for who in _air_own:
		var own: Dictionary = _air_own[who]
		if direct.has(who) and now - int(own.at) <= AIR_SEND_MS:
			air[who] = {"r": own.r, "s": own.s.duplicate(), "o": own.o.duplicate(), "u": own.u}
	if not air.is_empty():
		out["air"] = air
	return out


## Already signature-checked by MeshFabric. Missing or stale echoes invalidate
## the peer's offset immediately; a new one-way stamp is only saved to echo.
func receive(who: String, packet: Dictionary, now: int) -> bool:
	_observe_clock()
	_air_take(who, packet, now)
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
	var reading: Dictionary = _air_usable(who, now)
	if reading.is_empty():
		reading = _peers[who].reading(now) if _peers.has(who) else {}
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
		_epoch_why = "members"
		return
	_epoch_why = ""
	_air_discipline(members, now)
	var readings: Dictionary = {}
	for who in members:
		if who == id:
			continue
		var r := offset(who, now)
		if r.is_empty() or not r.ready:
			# (gd6, build 706) why no epoch: which peer's offset is missing or short
			_epoch_why = "%s:%s" % [who.substr(0, 8), _offset_why(who, r)]
			return
		readings[who] = r
	var epoch: String = _epoch
	for who in readings:
		var ad: Dictionary = _ad_of(who, readings[who])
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
			var ad: Dictionary = _ad_of(who, readings[who])
			if String(ad.get("epoch", "")) == epoch:
				estimates.append(float(readings[who].offset_ms) + float(ad.bias_ms))
		if not estimates.is_empty():
			estimates.sort()
			target = (estimates[(estimates.size() - 1) / 2] + estimates[estimates.size() / 2]) / 2.0
	if _epoch != "" and epoch != _epoch:
		wall_offset = null
	if _epoch == "":
		_bias = target
	else:
		var limit: float = float(elapsed) * SLEW_MS_PER_SECOND / 1000.0
		_bias += clampf(target - _bias, -limit, limit)
	_epoch = epoch
	if _epoch != id:
		for who in readings:
			var ad2: Dictionary = _ad_of(who, readings[who])
			if String(ad2.get("epoch", "")) == _epoch and (ad2.get("wt") is float or ad2.get("wt") is int):
				wall_offset = float(ad2.wt)


## Why a peer's offset is not ready: never heard, heard but no echo of this
## phone's stamps came back, or too few round trips.
func _offset_why(who: String, r: Dictionary) -> String:
	if not _heard.has(who):
		return "not_heard"
	if r.is_empty():
		return "no_echo" if not _peers.has(who) else "stale"
	return "samples=%d" % int(r.get("samples", 0))


func advertisement() -> Dictionary:
	_observe_clock()
	if _epoch == "":
		return {}
	var ad: Dictionary = {"epoch": _epoch, "bias_ms": _bias}
	if wall_offset != null:
		ad["wt"] = float(wall_offset)
	if not _aligned.is_empty():
		ad["air"] = _aligned.duplicate()
	return ad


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
			var ad: Dictionary = _ad_of(who, r)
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
				# rc3.check issue 2: while a bias slews, the two room instants
				# can differ by the offset's bound PLUS the residual gap.
				error = maxf(error, float(r.error_bound_ms) + peer_gap)
				if peer_gap > float(r.error_bound_ms):
					ready = false
					if why == "":
						why = "bias_gap"
	return {"ready": ready, "epoch": _epoch, "error_bound_ms": error if ready else null,
		"instant_ms": float(now) + _bias if ready else null, "members": _members.size(),
		"why": why if why != "" else "none", "err_ms": error if error > 0.0 else null,
		"gap_ms": gap, "source": _source(now), "epoch_why": _epoch_why if _epoch == "" else ""}


## A conversion snapshots today's affine mapping; callers should keep the
## returned bias if they need to invert an old conversion after a later slew.
func to_room(local_ms: float, now: int) -> Variant:
	return local_ms + _bias if status(now).ready else null


func to_local(room_ms: float, now: int) -> Variant:
	return room_ms - _bias if status(now).ready else null


# ── the air (lane ck1) ───────────────────────────────────────────────────────

## THIS PHONE'S OWN STAMPS of one pair round with `who`: AIR_SAMPLES own-train
## and AIR_SAMPLES other-train arrivals, microseconds on this phone's Clock
## base, and the ns-to-Clock pin's bracket `read_ms`. They ride in the next
## beacon (sent at once); the round completes when the peer's stamps of the
## same round id are held. false for a malformed hand-in.
func air_heard(who: String, round_id: String, self_us: Array, other_us: Array, read_ms: float, now: int) -> bool:
	_observe_clock()
	if who == "" or who == id or not _air_id_ok(round_id) or not _stamps_ok(self_us) or not _stamps_ok(other_us):
		return false
	if not (is_finite(read_ms) and read_ms >= 0.0):
		return false
	var s: Array = []
	var o: Array = []
	for v in self_us:
		s.append(int(roundf(float(v))))
	for v in other_us:
		o.append(int(roundf(float(v))))
	_air_own[who] = {"r": round_id, "s": s, "o": o, "u": snappedf(read_ms, 0.001), "at": now}
	if _next > now:
		_next = now
	_air_complete(who, now)
	return true


## The air's state with `who`, for the integration's proof line:
## {round: this phone's newest own round id, reading: the air reading this
## room uses ({} none), aligned, heard_peer}.
func air_status(who: String, now: int) -> Dictionary:
	_observe_clock()
	var used: Dictionary = _air_usable(who, now)
	var own: Dictionary = _air_own.get(who, {})
	return {"round": String(own.get("r", "")), "reading": used,
		"aligned": not used.is_empty(), "heard_peer": _air_peer.has(who)}


static func _air_id_ok(r: Variant) -> bool:
	return r is String and not (r as String).is_empty() and (r as String).length() <= AIR_ROUND_ID_MAX


static func _stamps_ok(a: Variant) -> bool:
	if not a is Array or (a as Array).size() != Chirp.AIR_SAMPLES:
		return false
	for v in a:
		if not ((v is int or v is float) and is_finite(float(v)) and float(v) >= 0.0):
			return false
	return true


## A signed beacon's air part and its advertisement, before the radio checks:
## the air must not wait on a radio round that failed.
func _air_take(who: String, packet: Dictionary, now: int) -> void:
	var room: Variant = packet.get("room", {})
	if room is Dictionary:
		_last_ad[who] = (room as Dictionary).duplicate(true)
	var air: Variant = packet.get("air", {})
	if not air is Dictionary:
		return
	var mine: Variant = (air as Dictionary).get(id)
	if not mine is Dictionary:
		return
	var m: Dictionary = mine
	if not _air_id_ok(m.get("r")) or not _stamps_ok(m.get("s")) or not _stamps_ok(m.get("o")):
		return
	var u: Variant = m.get("u", 0.0)
	if not ((u is int or u is float) and is_finite(float(u)) and float(u) >= 0.0):
		return
	_air_peer[who] = {"r": String(m.r), "s": (m.s as Array).duplicate(), "o": (m.o as Array).duplicate(), "u": float(u)}
	_air_complete(who, now)


func _air_complete(who: String, _now: int) -> void:
	if not _air_own.has(who) or not _air_peer.has(who):
		return
	var own: Dictionary = _air_own[who]
	var peer: Dictionary = _air_peer[who]
	if String(own.r) != String(peer.r):
		return
	var rounds: Dictionary = _air.get(who, {})
	if rounds.has(String(own.r)):
		return
	var c = Chirp.new()
	if not c.air_round(own.s, own.o, peer.s, peer.o, float(own.u) + float(peer.u), int(own.at)):
		return
	rounds[String(own.r)] = c
	while rounds.size() > AIR_ROUNDS:
		var oldest: String = ""
		for r in rounds:
			if oldest == "" or int(rounds[r]._air_at) < int(rounds[oldest]._air_at):
				oldest = r
		rounds.erase(oldest)
	_air[who] = rounds


## The air reading this room may use with `who`, or {}: the larger id uses
## the round it stepped to; the smaller uses the round the larger one's
## advertisement names. It carries its "round".
func _air_usable(who: String, now: int) -> Dictionary:
	if not _air.has(who):
		return {}
	var rounds: Dictionary = _air[who]
	var r: String = ""
	if id > who:
		r = String(_aligned.get(who, ""))
	else:
		var named: Variant = (_last_ad.get(who, {}) as Dictionary).get("air", {})
		if named is Dictionary:
			r = String((named as Dictionary).get(id, ""))
	if r == "" or not rounds.has(r):
		return {}
	var reading: Dictionary = rounds[r].air_reading(now)
	if not reading.is_empty():
		reading["round"] = r
	return reading


## The advertisement a reading is judged against: an air reading against the
## peer's newest signed one (the radio's copy is dropped with a failed radio
## round); a radio reading against the radio round's own, as before.
func _ad_of(who: String, reading: Dictionary) -> Dictionary:
	if String(reading.get("source", "")) == "air":
		return _last_ad.get(who, {})
	return _advertised.get(who, {})


## THE STEP. The larger id of a pair, holding a completed round it has not yet
## stepped to, steps its bias to (air offset + the smaller's advertised bias)
## and takes the smaller's epoch. With no epoch anywhere yet (the radio never
## settled), the smallest id of the room starts one at bias 0 once it holds a
## round with every other member, as discipline() does from the radio.
func _air_discipline(members: Array, now: int) -> void:
	var targets: Array[float] = []
	var epoch: String = ""
	var stepped: Array = []
	for who in members:
		if who == id or who > id or not _air.has(who):
			continue
		var newest: String = ""
		var newest_at: int = -1
		var rounds: Dictionary = _air[who]
		for r in rounds:
			if int(rounds[r]._air_at) > newest_at:
				newest_at = int(rounds[r]._air_at)
				newest = r
		if newest == "" or String(_aligned.get(who, "")) == newest:
			continue
		var ad: Dictionary = _last_ad.get(who, {})
		if String(ad.get("epoch", "")) == "" or not ad.has("bias_ms"):
			continue
		var reading: Dictionary = rounds[newest].air_reading(now)
		if reading.is_empty():
			continue
		targets.append(float(reading.offset_ms) + float(ad.bias_ms))
		if epoch == "" or String(ad.epoch) < epoch:
			epoch = String(ad.epoch)
		stepped.append([who, newest])
	if not targets.is_empty():
		targets.sort()
		_bias = (targets[(targets.size() - 1) / 2] + targets[targets.size() / 2]) / 2.0
		_epoch = epoch
		for pair in stepped:
			_aligned[pair[0]] = pair[1]
		return
	if _epoch != "":
		return
	var ordered: Array = members.duplicate()
	ordered.sort()
	if String(ordered[0]) != id:
		return
	for who in members:
		if who != id and not _air.has(who):
			return
	_epoch = id
	_bias = 0.0


## "air" when every other member's reading is the air's, "radio" otherwise.
func _source(now: int) -> String:
	var any: bool = false
	for who in _members:
		if who == id:
			continue
		any = true
		if _air_usable(who, now).is_empty():
			return "radio"
	return "air" if any else "radio"
