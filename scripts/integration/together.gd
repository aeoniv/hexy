extends RefCounted
## ACTS TOGETHER, THE ONE HOLDER (step B11 slices 3 to 5; lane ws: the session
## and the rhythm). The phone's one ActSession (scripts/logic/mesh/act_session.gd,
## report sa1d section 6) and everything the shell does around it:
##   build     the session is made with the mesh's own key at the first tick that
##             has one; the allies are read from the phone's own file (SafeWrite
##             envelope: used only when ok and an Array) and written back when a
##             join changes them
##   send      every {to, msg} row an answer holds goes out in _send, the one
##             road: Clean.refusal(msg, to) first, then mesh.send_wallet
##   hear      a wallet message whose "m" begins "act_", from a Hexy linked to
##             this phone (anything else changes nothing)
##   again     on a new link and on the mesh's pump (once per AGAIN_MS)
##   tick      the session's beat on the room's clock; the rhythm's buzz while
##             buzzes(room_now) holds, one per beat (Beat.next_instant); at the
##             end, this phone's result and one journal entry
## The room's time is mesh.room_time() (Wmn: room_clock.status(local_now));
## instant_ms null = not ready, and the session refuses with its own reason.
##
## THE PERIOD of a rhythm. No source holds one: no beat detection exists in
## the original or the first prototype (beat.gd header, B11 slice 3 "new"), so
## the tempo is the starter's own cadence: 60000 / steps_per_min of the motion
## telemetry (the reading locomotion.gd uses), handed in by the host. A cadence
## the phone does not hold, or one outside 30 to 120 a minute, refuses the
## start with the reason: no tempo is made up.
## THE STEPS. The port holds no step stamp (held_acts.gd step() gives sustained
## episodes, locomotion.gd a cadence): the host's step source answers [] and the
## judge counts nothing as hit. No step is made up.
##
## The host (actions.gd; a test's stand-in) answers: together_journal(entry) ->
## {ok, ...}, together_happened() (journey corner 8), together_cadence() ->
## steps a minute or null, together_steps(from_ms, to_ms) -> room instants.

const ActSessionScript = preload("res://scripts/logic/mesh/act_session.gd")
const BeatScript = preload("res://scripts/logic/mesh/beat.gd")
const CleanScript = preload("res://scripts/logic/mesh/clean.gd")
const SafeWriteScript = preload("res://scripts/logic/journal/safe_write.gd")
const IxVoiceAdapterScript = preload("res://scripts/logic/senses/adapters/ixvoice_adapter.gd")

## How often the pump repeats this phone's messages (the match's own retry).
const AGAIN_MS: int = 5000
## One beat's buzz, ms (acts.gd clamps to its own HAPTIC_MAX_MS).
const BUZZ_MS: int = 60
const SEAM_NOT_BUILT: Dictionary = {"ready": false, "why": "not built"}
const NO_CADENCE: String = "no step cadence on this phone"

var mesh: Object = null
var session = null
var allies_path: String = ""
var _host: WeakRef = null
## Buzz one beat: (ms) -> bool. The product's goes through HexyActs' haptic
## door; a test hands in a counter.
var buzz: Callable = Callable()
var _haptic: Node = null
## Say one line aloud: (line) -> bool. The product's goes through
## IxVoiceAdapter.say (false, nothing said, while no voice is there: the chat
## line, said by the screen model, stays); a test hands in a recorder.
var voice: Callable = Callable()
var _voice: RefCounted = null
var _why: Variant = null
var _again_ms: int = -1
var _beat_key: String = ""
var _next_beat: Variant = null
var _done: Dictionary = {}


func _init(p_mesh: Object, p_allies_path: String, host: Object = null) -> void:
	mesh = p_mesh
	allies_path = p_allies_path
	_host = weakref(host) if host != null else null
	buzz = _buzz_door
	voice = _voice_door


func host() -> Object:
	return _host.get_ref() if _host != null else null


## The session, made once the mesh holds its key; false while it cannot be.
func ensure() -> bool:
	if session != null:
		return true
	if mesh == null or mesh.key == null:
		return false
	session = ActSessionScript.new(mesh.key)
	var rd: Dictionary = SafeWriteScript.read_json(allies_path)
	if bool(rd.get("ok", false)) and rd.get("value") is Array:
		session.set_allies(rd["value"])
	mesh.wallet_heard.connect(_heard)
	mesh.linked.connect(_linked)
	mesh.pumped.connect(_pumped)
	return true


func close() -> void:
	if mesh != null:
		for pair: Array in [[mesh.wallet_heard, _heard], [mesh.linked, _linked], [mesh.pumped, _pumped]]:
			if (pair[0] as Signal).is_connected(pair[1]):
				(pair[0] as Signal).disconnect(pair[1])
	if _haptic != null and is_instance_valid(_haptic):
		_haptic.free()
	_haptic = null
	session = null


## The room's clock now: its instant in ms, null while it is not ready.
func room_now() -> Variant:
	var st: Variant = mesh.room_time() if mesh != null else null
	if st is Dictionary and bool((st as Dictionary).get("ready", false)):
		return (st as Dictionary).get("instant_ms")
	return null


func _clock() -> Dictionary:
	var st: Variant = mesh.room_time()
	return st if st is Dictionary else {"ready": false, "instant_ms": null}


# -- the two seams of the next slices ---------------------------------------------------

## The song's file and player (next slice): nothing yet, and it says so.
func song_seam() -> Dictionary:
	return SEAM_NOT_BUILT.duplicate()


## The shot's camera (the slice after): nothing yet, and it says so.
func shot_seam() -> Dictionary:
	return SEAM_NOT_BUILT.duplicate()


## {song, shot}: each seam's answer, for the handles.
func seams() -> Dictionary:
	return {"song": song_seam(), "shot": shot_seam()}


# -- the one send road ------------------------------------------------------------------

## Every row an answer holds, after the boundary check. A row refused by the check
## is not sent and its reason is the holder's why.
func _send(answer: Dictionary) -> void:
	for row: Variant in answer.get("send", []):
		if not (row is Dictionary):
			continue
		var to: String = String((row as Dictionary).get("to", ""))
		var msg: Variant = (row as Dictionary).get("msg")
		var bad: String = CleanScript.refusal(msg, to)
		if bad != "":
			_why = "not clean: " + bad
			continue
		mesh.send_wallet(to, msg)


## Keep a refusal's reason (null on success) and give the answer back.
func _answer(answer: Dictionary) -> Dictionary:
	_send(answer)
	var ok: bool = bool(answer.get("ok", false))
	var reason: String = String(answer.get("reason", ""))
	_why = null if ok and reason == "" else (reason if reason != "" else null)
	return {"ok": ok, "reason": reason}


func _refuse(reason: String) -> Dictionary:
	_why = reason
	return {"ok": false, "reason": reason}


# -- hearing, repair -------------------------------------------------------------------

func _heard(peer: String, msg: Dictionary) -> void:
	if session == null or not String(msg.get("m", "")).begins_with("act_") or not bool(mesh.is_linked(peer)):
		return
	_send(session.hear(peer, msg, room_now(), {}))


func _linked(_peer: String) -> void:
	if session != null:
		_send(session.again(room_now()))


func _pumped(now_ms: int) -> void:
	if session == null or (_again_ms >= 0 and now_ms - _again_ms < AGAIN_MS):
		return
	_again_ms = now_ms
	_send(session.again(room_now()))


# -- the taps (actions.gd act_start / act_join / act_leave / act_stop) --------------------

## Start an act of `kind` with the room's members. A rhythm's period is the
## starter's own cadence; a song and a shot wait for their seams.
func start(kind: String, args: Dictionary = {}) -> Dictionary:
	if not ensure():
		return _refuse("this phone holds no key")
	if kind == ActSessionScript.KIND_SONG or kind == ActSessionScript.KIND_SHOT:
		var seam: Dictionary = song_seam() if kind == ActSessionScript.KIND_SONG else shot_seam()
		if not bool(seam.get("ready", false)):
			return _refuse(String(seam.get("why", "not built")))
	var a: Dictionary = args.duplicate(true)
	if kind == ActSessionScript.KIND_RHYTHM:
		var h: Object = host()
		var spm: Variant = h.together_cadence() if h != null else null
		if not ((spm is int or spm is float) and is_finite(float(spm)) and float(spm) > 0.0):
			return _refuse(NO_CADENCE)
		var period: int = int(roundf(60000.0 / float(spm)))
		if not BeatScript.valid_period(period):
			return _refuse("a cadence of %d a minute is outside %d to %d" % [int(roundf(float(spm))),
				60000 / BeatScript.MAX_PERIOD_MS, 60000 / BeatScript.MIN_PERIOD_MS])
		a = {"period_ms": period}
	var who: Variant = (mesh.gathering() as Dictionary).get("who", [])
	return _answer(session.start(kind, _clock(), who if who is Array else [], a, {}))


## The one accept of an ally's offer: that Hexy becomes an ally (kept in the
## phone's file), and the act on offer is joined when it still can be.
func join(by: String) -> Dictionary:
	if not ensure():
		return _refuse("this phone holds no key")
	var before: Array = session.allies()
	var answer: Dictionary = session.join_ally(by, room_now(), {})
	if bool(answer.get("ok", false)) and session.allies() != before:
		SafeWriteScript.write_json(allies_path, session.allies())
	return _answer(answer)


func leave() -> Dictionary:
	return _answer(session.leave(room_now())) if ensure() else _refuse("this phone holds no key")


func stop() -> Dictionary:
	return _answer(session.stop(room_now())) if ensure() else _refuse("this phone holds no key")


# -- the tick ---------------------------------------------------------------------------

## Once per ring tick: the session's beat, the buzz, the end; -> the tick's key
## `together`: null while the holder is not built, else {phase, kind, by, count,
## go, roster, offer, results, why}, all from the session's own readers.
func tick(_now_ms: int) -> Variant:
	if not ensure():
		return null
	var now: Variant = room_now()
	var t: Dictionary = session.tick(now)
	var cur: Dictionary = session.current(now)
	# The count aloud, at the instant the session's beat names it: each whole
	# second once, then "go" once (the same beat the chat line is said on).
	if t.get("count") is int:
		voice.call(str(t["count"]))
	if bool(t.get("go", false)):
		voice.call("go")
	_beat(now, cur)
	if bool(t.get("ended", false)) and String(t.get("phase", "")) == "ended":
		_end(now, cur)
	var offer: Variant = null
	if not cur.is_empty() and String(cur.get("state", "")) == "offered":
		offer = {"by": cur["by"], "kind": cur["kind"], "act": cur["act"], "at": cur["at"]}
	return {"phase": String(t["phase"]), "kind": cur.get("kind"), "by": cur.get("by"),
		"count": session.countdown(now), "go": bool(t["go"]), "roster": session.roster(now),
		"offer": offer, "results": session.results(now), "why": _why}


## One short buzz per beat of the rhythm, only while buzzes(room_now) holds.
func _beat(now: Variant, cur: Dictionary) -> void:
	if now == null or cur.is_empty() or not session.buzzes(now):
		return
	var key: String = ActSessionScript.key_of(String(cur["act"]), String(cur["by"]))
	var period: int = int((cur["args"] as Dictionary).get("period_ms", 0))
	if key != _beat_key:
		_beat_key = key
		_next_beat = BeatScript.next_instant(period, int(cur["at"]), now)
	if _next_beat != null and float(now) >= float(_next_beat):
		buzz.call(BUZZ_MS)
		_next_beat = BeatScript.next_instant(period, int(cur["at"]), float(now) + 1.0)


## The end, once per act on a phone that took part to it: the rhythm's result
## sent, one journal entry (after the boundary check), journey corner 8.
func _end(now: Variant, cur: Dictionary) -> void:
	if cur.is_empty() or now == null:
		return
	var key: String = ActSessionScript.key_of(String(cur["act"]), String(cur["by"]))
	if _done.has(key):
		return
	_done[key] = true
	var h: Object = host()
	var at: int = int(cur["at"])
	var to: float = minf(float(cur["end_at"]), float(now))
	var result: Dictionary = {}
	if String(cur["kind"]) == ActSessionScript.KIND_RHYTHM:
		var steps: Variant = h.together_steps(float(at), to) if h != null else []
		result = BeatScript.judge(steps if steps is Array else [], int((cur["args"] as Dictionary).get("period_ms", 0)), at, float(at), to)
		if not result.is_empty():
			_send(session.report(result, now))
	var entry: Dictionary = {"kind": "sensed", "act": "together " + String(cur["kind"]), "line": 6,
		"addon": "people", "source": "mesh", "feeds": false,
		"evidence": {"act": String(cur["act"]), "by": String(cur["by"]), "at": at, "end_at": int(to),
			"roster": session.roster_at(at, now), "result": result},
		"completion_id": "together:" + key}
	var bad: String = CleanScript.refusal(entry)
	if bad != "":
		_why = "not clean: " + bad
		return
	if h != null and bool((h.together_journal(entry) as Dictionary).get("ok", false)):
		h.together_happened()


func _voice_door(line: String) -> bool:
	if _voice == null:
		_voice = IxVoiceAdapterScript.new()
	return bool(_voice.say(line))


func _buzz_door(ms: int) -> bool:
	if _haptic == null:
		_haptic = HexyActs.new()
	return bool(_haptic.perform({"kind": HexyMsg.KIND_ACT, "door": "haptic", "value": ms}))
