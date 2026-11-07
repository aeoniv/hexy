class_name Deck
extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## Pure player decisions, all times already on the room clock, in ms.
## The shell sets pitch BEFORE applying a seek/play action. No audio here.
const Lag := preload("res://scripts/logic/mesh/speaker_lag.gd")
const RAVE_LEAD_MS := 3000 # chirp_sync.gd:126
const RAVE_SLACK_MS := 2000 # chirp_sync.gd:136,1728
const MAX_LATE_MS := 1500 # rave_deck.gd:55,231-244
const PAUSE_LEAD_MS := 500 # session_reel.gd:131,301-337
const RATE_MAX_PPM := 200.0 # chirp_clock.gd:731-734

var _id: String
var _lag: RefCounted
var _track: Variant = null
var _length: float = 0.0
var _armed: Dictionary = {}
var _flip: Dictionary = {}
var _mode := "empty"
var _at: float = 0.0
var _pos: float = 0.0
var _generation: int = 0
var _starter_lag: Variant = null
var _boundary: float = 0.0
var _boundary_pos: float = 0.0
var _end_at: float = 0.0
var _author := ""
var _bend: Dictionary = {"rate": 1.0, "bend_case": "unknown drift"}

func _init(id: String = "", lag_ns: Variant = null) -> void:
	_id = id
	_lag = Lag.new(lag_ns)

## NaN/absence unknown; infinities are outside range, as in the source.
static func pitch_bend(ppm: Variant) -> Dictionary:
	if not (ppm is int or ppm is float) or is_nan(float(ppm)):
		return {"rate": 1.0, "bend_case": "unknown drift"}
	if absf(float(ppm)) > RATE_MAX_PPM:
		return {"rate": 1.0, "bend_case": "outside 200 ppm"}
	return {"rate": 1.0 + float(ppm) * 1e-6, "bend_case": "bent"}

## Stage 1: bounds, reject a late cue, map the audible instant to this phone's command time, arm.
## chirp_sync.gd:591-592,1720-1758. Offset conversion is already done by caller.
func accept_cue(track: String, length_ms: float, instant_ms: float, now_ms: float,
		starter_lag_ns: Variant = null, drift_ppm: Variant = null, starter: bool = false) -> Dictionary:
	if track == "" or not _finite(length_ms) or length_ms <= 0 or not _finite(instant_ms) or not _finite(now_ms):
		return _answer("refuse", "invalid cue")
	var delay := instant_ms - now_ms
	if delay < -RAVE_SLACK_MS or delay > RAVE_LEAD_MS + RAVE_SLACK_MS:
		return _answer("refuse", "cue outside clock lead and slack")
	if delay < 0:
		return _answer("refuse", "cue arrived after its instant")
	var correction: Dictionary = _lag.correction_for(starter_lag_ns)
	_starter_lag = starter_lag_ns if Lag.valid(starter_lag_ns) else null
	if starter:
		correction = {"corrected": false, "reason": "starter schedules plainly", "ns": null}
	var due: float = instant_ms + (float(correction.ns) / 1000000.0 if correction.corrected else 0.0)
	_track = track
	_length = length_ms
	_bend = pitch_bend(0.0 if starter else drift_ppm)
	_armed = {"due_ms": due, "at_ms": instant_ms}
	_boundary = instant_ms + (float(_starter_lag) / 1000000.0 if _starter_lag != null else 0.0)
	_boundary_pos = 0.0
	_end_at = due + length_ms
	_flip.clear()
	_generation = 0
	_author = ""
	_mode = "armed"
	var out := _answer("armed")
	out.merge({"due_ms": due, "wait_ms": maxf(0.0, due - now_ms), "lag": correction})
	return out

## Starter arms locally and offers the exact same room instant to joined peers.
func start(track: String, length_ms: float, instant_ms: float, now_ms: float, joined: Array) -> Dictionary:
	if not joined.has(_id):
		return _answer("refuse", "starter not joined")
	var out := accept_cue(track, length_ms, instant_ms, now_ms, _lag.self_lag(), null, true)
	if not out.ok:
		return out
	out.send = _broadcast({"m": Spine.RADIO.song_cue, "track": track, "length_ms": length_ms,
		"instant_ms": instant_ms, "lag_ns": _lag.self_lag()}, joined)
	return out

## Stage 2: disarm once due, refuse >1500 ms late, otherwise seek by lateness.
func playback_due(now_ms: float) -> Dictionary:
	if _armed.is_empty():
		return _answer("none")
	var due: float = _armed.due_ms
	if now_ms < due:
		var waiting := _answer("wait")
		waiting["wait_ms"] = due - now_ms
		return waiting
	_armed.clear()
	if now_ms - due > MAX_LATE_MS:
		_mode = "stopped"
		return _answer("refuse", "playback more than 1500 ms late")
	_at = due
	_pos = 0.0
	_end_at = due + _length
	_mode = "playing"
	return _placement(now_ms)

## Stage 3: mid-song arrival has no cue-lateness cap. Source rave_deck seek
## arithmetic:110-124; session_reel position_at and state synchronization.
## (gd6, build 776: the late joiner said at=0) the start stays the room's: the boundary is the
## song's start, and the pair's speaker correction (Loop_starter - Loop_self) moves this
## phone's start as accept_cue moves a cued one, so the joiner seeks to
## room_now - start - correction (rave_deck.gd seek_seconds, chirp_sync.gd pair_shift_ms).
func join_song(track: String, length_ms: float, instant_ms: float, now_ms: float,
		drift_ppm: Variant = null, starter_lag_ns: Variant = null) -> Dictionary:
	if track == "" or not _finite(length_ms) or length_ms <= 0 or not _finite(instant_ms) or not _finite(now_ms):
		return _answer("refuse", "invalid song state")
	var correction: Dictionary = _lag.correction_for(starter_lag_ns)
	_starter_lag = starter_lag_ns if Lag.valid(starter_lag_ns) else null
	_track = track
	_length = length_ms
	_at = instant_ms + (float(correction.ns) / 1000000.0 if correction.corrected else 0.0)
	_boundary = instant_ms + (float(_starter_lag) / 1000000.0 if _starter_lag != null else 0.0)
	_boundary_pos = 0.0
	_end_at = _at + length_ms
	_pos = 0.0
	_mode = "playing"
	_bend = pitch_bend(drift_ppm)
	_armed.clear()
	_flip.clear()
	_generation = 0
	_author = ""
	if now_ms < _at:
		_armed = {"due_ms": _at, "at_ms": instant_ms}
		_mode = "armed"
		return playback_due(now_ms)
	return _placement(now_ms)

## Any joined requester stamps ONCE at its press. Receiving phones keep that
## instant and position, never replace it by their delivery time plus 500.
func request_pause(requester: String, now_ms: float, joined: Array) -> Dictionary:
	return _request(requester, false, now_ms, joined)

func request_resume(requester: String, now_ms: float, joined: Array) -> Dictionary:
	return _request(requester, true, now_ms, joined)

func on_event(src: String, msg: Dictionary, now_ms: float, joined: Array,
		drift_ppm: Variant = null) -> Dictionary:
	if not joined.has(src):
		return _answer("refuse", "phone not joined")
	if msg.get("m") == Spine.RADIO.song_cue:
		if not msg.get("track") is String or not _finite(msg.get("length_ms")) or not _finite(msg.get("instant_ms")):
			return _answer("refuse", "invalid cue")
		return accept_cue(msg.track, msg.length_ms, msg.instant_ms, now_ms, msg.get("lag_ns"), drift_ppm)
	if msg.get("m") != Spine.RADIO.song_flip or _track == null or msg.get("track") != _track:
		return _answer("refuse", "no matching song")
	if not _finite(msg.get("at_ms")) or not _finite(msg.get("position_ms")) or not msg.get("playing") is bool:
		return _answer("refuse", "invalid transport command")
	if msg.position_ms < 0 or msg.position_ms > _length or not _whole_generation(msg.get("generation")):
		return _answer("refuse", "invalid transport position or generation")
	# Deterministic source reel ordering: generation, then author on a tie.
	if int(msg.generation) < _generation or (int(msg.generation) == _generation and src <= _author):
		return _answer("none", "old transport command")
	_generation = int(msg.generation)
	_author = src
	_flip = msg.duplicate(true)
	var correction: Dictionary = _lag.correction_for(_starter_lag)
	_flip["due_ms"] = float(msg.at_ms) + (float(correction.ns) / 1000000.0 if correction.corrected else 0.0)
	return _answer("armed flip")

func tick(now_ms: float) -> Dictionary:
	if not _flip.is_empty() and now_ms >= float(_flip.due_ms):
		_at = float(_flip.due_ms)
		_pos = float(_flip.position_ms)
		_end_at = _at + maxf(0.0, _length - _pos)
		_mode = "playing" if _flip.playing else "paused"
		if _flip.playing:
			_boundary = float(_flip.at_ms) + (float(_starter_lag) / 1000000.0 if _starter_lag != null else 0.0)
			_boundary_pos = float(_flip.position_ms)
		_flip.clear()
		_armed.clear()
		return _placement(now_ms)
	if not _armed.is_empty():
		return playback_due(now_ms)
	if _mode == "playing" and position(now_ms) >= _length:
		return _placement(now_ms)
	return _answer("none")

func position(now_ms: float) -> Variant:
	if _track == null:
		return null
	return clampf(_pos + (maxf(0.0, now_ms - _at) if _mode == "playing" else 0.0), 0.0, _length)

func state(now_ms: float) -> Dictionary:
	return {"track": _track, "mode": _mode, "position_ms": position(now_ms),
		"due_ms": _armed.get("due_ms"), "flip_ms": _flip.get("at_ms"),
		"rate": _bend.rate, "bend_case": _bend.bend_case}

func generation() -> int:
	return _generation

func boundary_at() -> float:
	return _boundary

func boundary_position() -> float:
	return _boundary_pos

func end_at() -> float:
	return _end_at

func _request(requester: String, playing: bool, now: float, joined: Array) -> Dictionary:
	# Check membership BEFORE tick: an outsider changes absolutely nothing.
	if requester != _id or not joined.has(requester):
		return _answer("refuse", "requester not this joined phone")
	if _track == null or not _flip.is_empty() or _mode != ("paused" if playing else "playing"):
		return _answer("refuse", "song not ready for this transport request")
	var at := now + PAUSE_LEAD_MS
	var correction: Dictionary = _lag.correction_for(_starter_lag)
	var command_at: float = at + (float(correction.ns) / 1000000.0 if correction.corrected else 0.0)
	var pos: float = _pos if playing else float(position(command_at))
	var msg := {"m": Spine.RADIO.song_flip, "track": _track, "at_ms": at,
		"position_ms": pos, "playing": playing, "generation": _generation + 1}
	var out := on_event(requester, msg, now, joined)
	if out.ok:
		out.send = _broadcast(msg, joined)
		out["instant_ms"] = at
		out["position_ms"] = pos
	return out

func _placement(now: float) -> Dictionary:
	var pos: float = position(now)
	if pos >= _length:
		_pos = _length
		_mode = "stopped"
	var out := _answer("stop" if _mode == "stopped" else ("pause" if _mode == "paused" else "seek"))
	out["seek_ms"] = pos
	return out

func _broadcast(msg: Dictionary, joined: Array) -> Array:
	var out: Array = []
	var seen: Array = []
	for peer: Variant in joined:
		if peer is String and peer != "" and peer != _id and not seen.has(peer):
			seen.append(peer)
			out.append({"to": peer, "msg": msg.duplicate(true)})
	return out

func _answer(action: String, reason: String = "") -> Dictionary:
	return {"ok": action != "refuse", "action": action, "reason": reason, "send": [],
		"rate": _bend.rate, "bend_case": _bend.bend_case}

static func _finite(v: Variant) -> bool:
	return (v is int or v is float) and is_finite(float(v))

static func _whole_generation(v: Variant) -> bool:
	return _finite(v) and float(v) >= 0.0 and float(v) <= 1000000.0 and float(v) == floor(float(v))
