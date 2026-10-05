extends SceneTree
## Step B11, slices 3 to 5 (the pure half the three acts share): scripts/logic/
## mesh/act_session.gd -- one shared act from its start to its end, with
## stand-in phones (one instance each, its own test key, passing {to, msg} rows
## to each other through a small router that can drop, delay, shuffle and
## re-deliver, every message through a JSON round trip, a capture of every
## message put on the wire). Act ids are handed in (the constructor's source of
## ids), so the order of two starts is tested with fixed ids, not chance.
##
## Gates of B11 held here: a phone that did not join, or left with one tap, plays
## and records nothing; nothing plays or records before the starter's tap and the
## countdown; an ally that joined once joins the next act by itself, with no tap;
## a start is refused while the room's clock is not ready; a forged or unsigned
## start changes nothing; the shot's arm is refused naming the late phone, then
## accepted; only a result leaves a phone for a rhythm.
##
## The fix round (sa1b) adds what an independent check found, each as a test that
## fails on the first commit: the state is the same whatever order the messages
## come in (every permutation of a join, a report, a stop and a leave), a replayed
## join does not undo a leave, a stranger's earlier start never makes a phone
## join or record, two competing starts in every arrival order end in one winner
## everywhere, a lost stop, report or leave is repaired by again(), a shot's
## record names a phone that left after the instant, the shot's instant is the
## gate's own, start arguments are exact.

const Act := preload("res://scripts/logic/mesh/act_session.gd")
const Beat := preload("res://scripts/logic/mesh/beat.gd")
const Gate := preload("res://scripts/logic/mesh/shot_gate.gd")
const Clean := preload("res://scripts/logic/mesh/clean.gd")
const RoomClock := preload("res://scripts/logic/mesh/room_clock.gd")
const Tangle := preload("res://scripts/logic/journal/tangle.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const SRC := "res://scripts/logic/mesh/act_session.gd"

## Keys a message of an act may carry, at any depth (everything else is a leak).
const WIRE_KEYS: Array[String] = ["m", "v", "by", "act", "kind", "at", "t", "c", "members", "args", "len_ms", "pk", "sg",
	"result", "on_beat", "judged", "spread_us", "covered", "period_ms", "track"]
## Names a motion stream or a position would be carried under.
const MOTION_NAMES: Array[String] = ["step", "accel", "gyro", "position", "velocity", "motion", "stream", "times", "sample"]
const TRACK := "ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12"


## The small router: rows {n, from, to, msg} waiting to be heard. It can deliver
## one, deliver all, drop rows, shuffle them (a fixed seed), and deliver a row
## again. What a phone answers goes on the wire too.
class Router extends RefCounted:
	var phones: Dictionary = {}
	var queue: Array = []
	var capture: Array = []
	var heard: Array = []
	var _n: int = 0

	func put(from_id: String, result: Dictionary) -> Array:
		var rows: Array = []
		for item: Dictionary in result["send"]:
			_n += 1
			var row: Dictionary = {"n": _n, "from": from_id, "to": String(item["to"]), "msg": JSON.parse_string(JSON.stringify(item["msg"]))}
			capture.append({"from": from_id, "to": row["to"], "msg": (item["msg"] as Dictionary).duplicate(true)})
			queue.append(row)
			rows.append(row)
		return rows

	func deliver(row: Dictionary, now: Variant) -> Dictionary:
		for i in queue.size():
			if int((queue[i] as Dictionary)["n"]) == int(row["n"]):
				queue.remove_at(i)
				break
		return redeliver(row, now)

	## Heard again (or for the first time), the row staying where it is.
	func redeliver(row: Dictionary, now: Variant) -> Dictionary:
		var dst: Dictionary = phones[String(row["to"])]
		var r: Dictionary = dst["s"].hear(String(row["from"]), (row["msg"] as Dictionary).duplicate(true), now)
		heard.append({"by": dst["id"], "m": String((row["msg"] as Dictionary)["m"]), "from": String(row["from"]), "r": r})
		put(String(dst["id"]), r)
		return r

	func flush(now: Variant) -> void:
		while not queue.is_empty():
			deliver(queue[0], now)

	func drop(pred: Callable) -> int:
		var kept: Array = []
		var dropped: int = 0
		for row: Dictionary in queue:
			if bool(pred.call(row)):
				dropped += 1
			else:
				kept.append(row)
		queue = kept
		return dropped

	func shuffle(seed_value: int) -> void:
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = seed_value
		for i in range(queue.size() - 1, 0, -1):
			var j: int = rng.randi_range(0, i)
			var tmp: Variant = queue[i]
			queue[i] = queue[j]
			queue[j] = tmp


var failures: int = 0
var checks: int = 0
var phones: Dictionary = {}
var router: Router = Router.new()


func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST ACT SESSION (B11, pure half) ---")
	_test_controls()
	_test_start_refusals()
	_test_flow()
	_test_forged_and_unsigned()
	_test_member_messages()
	_test_order_independence()
	_test_replay_and_time()
	_test_busy()
	_test_competing_starts()
	_test_consent()
	_test_shot()
	_test_song_and_late_join()
	_test_end_and_cancel()
	_test_again()
	_test_allies_as_data()
	_test_exact_args()
	_test_source()
	print("--- %d checks, %d failed ---" % [checks, failures])
	quit(1 if failures > 0 else 0)


# -- the stand-in phones --------------------------------------------------------

## A fixed act id: 32 hex characters, the smaller number the smaller id.
func _aid(n: int) -> String:
	return "%032x" % n


## A phone: its own test key (0..7), the allies it already has (ids), the act ids
## it will make, in order (none given: "<key number><counter>", fixed and distinct).
func _phone(key_index: int, ally_ids: Array = [], act_ids: Array = []) -> Dictionary:
	var k: CryptoKey = Keys.key(key_index)
	var id: String = Tangle.id_of_key(Tangle.public_of(k))
	var source: Callable
	if act_ids.is_empty():
		var counter: Array = [0]
		source = func() -> String:
			counter[0] = int(counter[0]) + 1
			return "%02x%030x" % [key_index + 1, int(counter[0])]
	else:
		var queue: Array = act_ids.duplicate()
		source = func() -> Variant: return queue.pop_front()
	var p: Dictionary = {"id": id, "key": k, "s": Act.new(k, ally_ids, source)}
	phones[id] = p
	return p


func _reset() -> void:
	phones = {}
	router = Router.new()
	router.phones = phones


func _id(key_index: int) -> String:
	return Tangle.id_of_key(Tangle.public_of(Keys.key(key_index)))


## What room_clock.gd's status() says when it is ready, at `now`.
func _clock(now: float) -> Dictionary:
	return {"ready": true, "epoch": "e", "error_bound_ms": 1.2, "instant_ms": now}


func _members(list: Array) -> Array:
	var out: Array = []
	for p: Dictionary in list:
		out.append(p["id"])
	out.sort()
	return out


func _sorted(ids: Array) -> Array:
	var out: Array = ids.duplicate()
	out.sort()
	return out


## Puts what `result` says must be sent on the wire and delivers everything, in
## order, at `now`; what the phones answer goes on the wire too. Returns every
## answer: [{"by": id, "m": kind, "from": id, "r": answer}].
func _deliver(from: Dictionary, result: Dictionary, now: Variant) -> Array:
	var before: int = router.heard.size()
	router.put(String(from["id"]), result)
	router.flush(now)
	return router.heard.slice(before)


## The answer a phone gave to a message of a kind.
func _answer(heard: Array, p: Dictionary, kind: String) -> Dictionary:
	for h: Dictionary in heard:
		if String(h["by"]) == String(p["id"]) and String(h["m"]) == kind:
			return h["r"]
	return {}


func _kinds() -> Array:
	var out: Array = []
	for c: Dictionary in router.capture:
		out.append(String((c["msg"] as Dictionary)["m"]))
	return out


## One signed message of any key, made by hand (the way a forger, a phone that
## holds no act or a phone that wants a message sent in another order would make
## it); the session's own spelling and signature. Returned as the wire has it.
func _forge(key: CryptoKey, fields: Dictionary) -> Dictionary:
	var m: Dictionary = fields.duplicate(true)
	m["pk"] = Tangle.public_of(key)
	var sig: PackedByteArray = Crypto.new().sign(HashingContext.HASH_SHA256, Act._digest(m), key)
	m["sg"] = Marshalls.raw_to_base64(sig)
	return JSON.parse_string(JSON.stringify(m))


func _wire(msg: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(msg))


func _keys_of(v: Variant, out: Array) -> Array:
	if v is Dictionary:
		for k: Variant in (v as Dictionary):
			out.append(str(k))
			_keys_of((v as Dictionary)[k], out)
	elif v is Array:
		for e: Variant in (v as Array):
			_keys_of(e, out)
	return out


## The message of a result that is addressed to `to_id`, as the wire has it.
func _msg_to(result: Dictionary, to_id: String) -> Dictionary:
	for item: Dictionary in result["send"]:
		if String(item["to"]) == to_id:
			return _wire(item["msg"])
	return {}


## The fields of a start by `by_id` (a forged one is made of these).
func _start_fields(by_id: String, act: String, kind: String, at: int, t: int, members: Array, args: Dictionary) -> Dictionary:
	return {"m": "act_start", "v": 2, "by": by_id, "act": act, "kind": kind, "at": at, "t": t, "c": 1, "members": members, "args": args}


## What a receiver reads of an act, as one comparable value.
func _state_of(s: Object) -> Dictionary:
	var cur: Dictionary = s.current()
	return {"roster": s.roster(), "results": s.results(), "end_at": cur.get("end_at", null), "cancelled": cur.get("cancelled", null)}


# -- the tests -----------------------------------------------------------------------

func _test_controls() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1)
	check(a["s"].my_id() == Tangle.id_of_key(Tangle.public_of(Keys.key(0))) and a["id"] != b["id"], "control: a phone's id is the hash of its key")
	var r: Dictionary = a["s"].start("rhythm", _clock(100000), [a["id"], b["id"]], {"period_ms": 600})
	var msg: Dictionary = _msg_to(r, b["id"])
	check(bool(r["ok"]) and Act.message_error(msg) == "", "control: a genuine start holds against its own key (signature, id from key)")
	check(Act.message_error(null) == "not an act message" and Act.message_error({}) == "not an act message" and Act.message_error({"m": "match_wish"}) == "not an act message" and Act.message_error({"m": "act_start"}) == "unsigned",
		"control: null, empty, another message's kind are no act message; one with no signature is unsigned")
	check(String(msg["m"]) == "act_start" and int(msg["v"]) == 2 and msg["by"] == a["id"] and int(msg["c"]) == 1 and int(msg["t"]) == 100000 and int(msg["at"]) == 105000,
		"control: the start says what it is, its version, who made it, its counter (1) and the sender's instant")
	check(msg["act"] == "01" + "0".repeat(29) + "1", "control: the act id is the one the phone's id source gave")


func _test_start_refusals() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1)
	var c: Dictionary = _phone(2)
	var room: Array = _members([a, b, c])
	# the room's clock is not ready: asked of room_clock.gd itself
	var not_ready: Dictionary = RoomClock.new().status(0)
	check(not bool(not_ready["ready"]), "control: a room clock that has heard nobody is not ready")
	var r: Dictionary = a["s"].start("rhythm", not_ready, room, {"period_ms": 600})
	check(not bool(r["ok"]) and String(r["reason"]) == Act.REASON_CLOCK and (r["send"] as Array).is_empty() and r["at"] == null, "start: refused, with the reason, while the room's clock is not ready (%s)" % String(r["reason"]))
	check(a["s"].phase(null) == "idle" and (a["s"].current() as Dictionary).is_empty(), "start: and nothing is held")
	for odd: Variant in [null, {}, {"ready": false, "instant_ms": 5.0}, {"ready": true}, {"ready": true, "instant_ms": null}, {"ready": true, "instant_ms": NAN}, "ready", 5]:
		check(not bool(a["s"].start("rhythm", odd, room, {"period_ms": 600})["ok"]), "start: a clock answer that is %s does not start an act" % str(odd))
	check(String(a["s"].start("karaoke", _clock(100000), room)["reason"]) == "not a shared act", "start: an act that is not a rhythm, a song or a shot is refused")
	var alone: Dictionary = a["s"].start("song", _clock(100000), [a["id"]], {"track": TRACK})
	check(not bool(alone["ok"]) and String(alone["reason"]).contains("no other Hexy"), "start: with no other Hexy in the room it is refused (%s)" % String(alone["reason"]))
	check(not bool(a["s"].start("song", _clock(100000), ["x", 5, null, a["id"]], {"track": TRACK})["ok"]), "start: ids that are not Hexys do not make a room")
	check(String(a["s"].start("rhythm", _clock(100000), room)["reason"]).contains("period_ms"), "start: a rhythm without its period is refused")
	for period: Variant in [499, 2001, 0, 600.5, "600", null, true]:
		check(not bool(a["s"].start("rhythm", _clock(100000), room, {"period_ms": period})["ok"]), "start: a rhythm with a period of %s is refused" % str(period))
	# exact arguments: nothing else passes
	var odd_args: Array = [
		["rhythm", {"period_ms": 600, "gain": 1}], ["rhythm", {"period_ms": 600, "birth_bits": 42}], ["rhythm", {"period_ms": 600, "frame_rate": 30}],
		["song", {}], ["song", {"track": TRACK, "gain": 3}], ["song", {"track": TRACK.to_upper()}], ["song", {"track": TRACK.substr(0, 63)}],
		["song", {"track": TRACK + "0"}], ["song", {"track": 5}], ["song", {"track": {"deep": 1}}], ["song", {"gain": 0.5}],
		["shot", {"gain": 1}], ["shot", {"track": TRACK}],
	]
	var let_through: int = 0
	for item: Array in odd_args:
		if bool(a["s"].start(String(item[0]), _clock(100000), room, item[1])["ok"]):
			let_through += 1
	check(let_through == 0, "start: arguments are exact per kind: an unknown key, a birth key, a frame key, a track that is not 64 lower-case hex, a shot with any arg: all refused (%d of %d let through)" % [let_through, odd_args.size()])
	check(a["s"].start("song", _clock(100000), room, {"track": TRACK}, {}, 999)["ok"] == false and a["s"].start("song", _clock(100000), room, {"track": TRACK}, {}, 6001)["ok"] == false,
		"start: a countdown under 1 s or over 6 s (the receivers' 7 s wall less a second) is refused")
	var override: Dictionary = a["s"].start("shot", _clock(100000), room, {}, {}, 5000)
	check(not bool(override["ok"]) and String(override["reason"]).contains("gate's own") and not bool(a["s"].start("shot", _clock(100000), room, {}, {}, Gate.ARM_LEAD_MS)["ok"]),
		"start: a shot's instant is the gate's own: no lead can be handed in, not even the gate's own number (%s)" % String(override["reason"]))
	check(not bool(a["s"].start("song", _clock(100000), room, {"track": TRACK}, {}, -1, 0)["ok"]) and not bool(a["s"].start("song", _clock(100000), room, {"track": TRACK}, {}, -1, Act.MAX_LEN_MS + 1)["ok"]), "start: an act of no length, or longer than an hour, is refused")
	var crowd: Array = []
	for i in 17:
		crowd.append(("%02x" % (i + 1)).repeat(32))
	check(String(a["s"].start("song", _clock(100000), crowd, {"track": TRACK})["reason"]) == "too many Hexys for one act", "start: a room of more than 16 is refused")
	var no_id: Object = Act.new(Keys.key(0), [], func() -> String: return "xyz")
	check(String(no_id.start("song", _clock(100000), room, {"track": TRACK})["reason"]) == "no act id could be made" and (no_id.current() as Dictionary).is_empty(), "start: an id source that gives no 32 hex characters starts nothing")
	check(router.capture.is_empty() and (a["s"].current() as Dictionary).is_empty(), "start: none of the refusals sent or held anything")


## Three phones, one ally and a stranger: the whole flow.
func _test_flow() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1)
	var c: Dictionary = _phone(2, [_id(0)])
	var d: Dictionary = _phone(3)
	var room: Array = _members([a, b, c, d])
	check(c["s"].allies() == [a["id"]] and b["s"].allies().is_empty(), "flow: C joined A's acts before; B and D never did")
	# nothing before the tap
	for p: Dictionary in [a, b, c, d]:
		check(not bool(p["s"].buzzes(100000)) and not bool(p["s"].plays(100000)) and not bool(p["s"].records(100000)) and p["s"].phase(100000) == "idle" and p["s"].countdown(100000) == null,
			"flow: before the starter's tap, a phone plays, buzzes and records nothing and has no countdown")
	# A's tap
	var s: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	var act: String = String(s["act"])
	check(bool(s["ok"]) and s["at"] == 105000 and act.length() == 32 and (s["send"] as Array).size() == 3, "flow: A's tap makes a start, 5 s ahead on the room's clock (105000), to the three others")
	check(a["s"].phase(100000) == "counting" and a["s"].countdown(100000) == 5 and not bool(a["s"].buzzes(100000)) and not bool(a["s"].buzzes(104999)) and bool(a["s"].buzzes(105000)),
		"flow: A counts down 5 and buzzes from the instant, not before")
	var heard: Array = _deliver(a, s, 100050)
	var rb: Dictionary = _answer(heard, b, "act_start")
	var rc: Dictionary = _answer(heard, c, "act_start")
	var rd: Dictionary = _answer(heard, d, "act_start")
	check(bool(rc["ok"]) and bool(rc["joined"]) and (rc["offer"] as Dictionary).is_empty(), "flow: C, an ally of A, joins by itself: no offer, no tap")
	check(bool(rb["ok"]) and not bool(rb["joined"]) and (rb["send"] as Array).is_empty() and rb["offer"] == {"by": a["id"], "kind": "rhythm", "act": act, "at": 105000},
		"flow: B, who never joined A's acts, is offered the act once (by, kind, act, instant) and sends nothing (%s)" % str(rb["offer"]))
	check(bool(rd["ok"]) and not bool(rd["joined"]) and not (rd["offer"] as Dictionary).is_empty(), "flow: D is offered it too")
	check(_kinds() == ["act_start", "act_start", "act_start", "act_join", "act_join", "act_join"], "flow: the wire holds three starts, then C's join to the three others %s" % str(_kinds()))
	check(a["s"].roster() == _sorted([a["id"], c["id"]]), "flow: A holds C as joined (and itself)")
	check(b["s"].roster() == _sorted([a["id"], c["id"]]) and d["s"].roster() == _sorted([a["id"], c["id"]]), "flow: B and D follow who has joined, though they have not")
	check(c["s"].current()["state"] == "joined" and b["s"].current()["state"] == "offered" and b["s"].phase(100050) == "offered", "flow: C is joined, B is only offered")
	# a phone that did not join plays and records nothing, ever
	var idle_ok: bool = true
	for t: int in [100050, 104999, 105000, 105001, 108000, 130000]:
		for p: Dictionary in [b, d]:
			if p["s"].buzzes(t) or p["s"].plays(t) or p["s"].records(t) or p["s"].active(t):
				idle_ok = false
	check(idle_ok, "flow: B and D, who did not join, buzz, play and record nothing, before, at and long after the instant")
	# the countdown, said once a second
	var told: Array = []
	for t: int in [100050, 100100, 101000, 101999, 102000, 103000, 104000, 104999]:
		var tk: Dictionary = c["s"].tick(t)
		if tk["count"] != null:
			told.append(tk["count"])
		check(not bool(tk["active"]) and not bool(tk["go"]) and not bool(c["s"].buzzes(t)), "flow: C at %d: counting, nothing buzzes" % t)
	check(told == [5, 4, 3, 2, 1], "flow: C says 5, 4, 3, 2, 1, each once (%s)" % str(told))
	check(c["s"].countdown(100050) == 5 and c["s"].countdown(101000) == 4 and c["s"].countdown(103001) == 2 and c["s"].countdown(104999) == 1 and c["s"].countdown(105000) == null,
		"flow: the countdown is the seconds left, rounded up: 5 at 100050, 4 at 101000, 2 at 103001, 1 at 104999, none at the instant")
	var go: Dictionary = c["s"].tick(105000)
	var after: Dictionary = c["s"].tick(105001)
	check(bool(go["go"]) and bool(go["active"]) and go["phase"] == "running" and not bool(after["go"]) and bool(after["active"]) and bool(c["s"].buzzes(105000)) and not bool(c["s"].plays(105000)) and not bool(c["s"].records(105000)),
		"flow: at the instant C says go once and buzzes (a rhythm: not plays, not records)")
	check(b["s"].tick(100100)["count"] == null and b["s"].countdown(100100) == null and d["s"].tick(100100)["count"] == null, "flow: B and D, only offered, hear no countdown")
	# B's one tap
	var tap: Dictionary = b["s"].join_ally(a["id"], 101000)
	check(bool(tap["ok"]) and bool(tap["joined"]) and (tap["send"] as Array).size() == 3 and b["s"].allies() == [a["id"]] and b["s"].phase(101000) == "counting",
		"flow: B taps A's node once: A is an ally, the act on offer is joined")
	_deliver(b, tap, 101050)
	var all3: Array = _sorted([a["id"], b["id"], c["id"]])
	check(a["s"].roster() == all3 and b["s"].roster() == all3 and c["s"].roster() == all3 and d["s"].roster() == all3, "flow: every phone holds the three as joined")
	check(bool(b["s"].buzzes(105000)) and not bool(b["s"].buzzes(104999)) and not bool(d["s"].buzzes(106000)), "flow: B buzzes from the instant; D, still not joined, does not")
	# the rhythm: three phones, one beat
	var period: int = int(a["s"].current()["args"]["period_ms"])
	var beats: Array = []
	for p: Dictionary in [a, b, c]:
		var cur: Dictionary = p["s"].current()
		beats.append(Beat.instants(int(cur["args"]["period_ms"]), int(cur["at"]), 105000.0, 108000.0))
	check(period == 600 and beats[0] == beats[1] and beats[1] == beats[2] and (beats[0] as Array).size() == 6, "flow: the three phones hold one period and one instant: the same 6 beat instants (%s)" % str(beats[0]))
	# the results: only the result leaves
	var rr: Dictionary = c["s"].report({"on_beat": true, "judged": 12}, 106000)
	check(bool(rr["ok"]) and (rr["send"] as Array).size() == 3, "flow: C's report goes to the room")
	var got: Array = _deliver(c, rr, 106010)
	check(a["s"].results() == {c["id"]: {"on_beat": true, "judged": 12}} and b["s"].results() == a["s"].results(), "flow: A and B keep C's result (on the beat, 12 beats)")
	check(String(c["s"].report({"on_beat": false, "judged": 1}, 106500)["reason"]) == "already reported", "flow: a phone reports once")
	for bad: Dictionary in [{"on_beat": true, "judged": 3, "steps": [1.0, 2.0]}, {"on_beat": "yes", "judged": 3}, {"on_beat": true}, {"judged": 3}, {"on_beat": true, "judged": 3, "hits": 2}, {"steps": [100010.0, 100620.0]}, {}]:
		var refused: Dictionary = a["s"].report(bad, 106000)
		check(not bool(refused["ok"]) and (refused["send"] as Array).is_empty(), "flow: A will not report %s: only {on_beat, judged} is a rhythm's result" % str(bad))
	check(String(a["s"].report({"on_beat": true, "judged": 3}, 104000)["reason"]) == "the act has not begun", "flow: nothing is reported before the act begins")
	check(String(d["s"].report({"on_beat": true, "judged": 3}, 106000)["reason"]) == "this phone is not in an act", "flow: D, not joined, reports nothing")
	var lying: Dictionary = a["s"].report({"on_beat": false, "judged": 12}, 106000)
	_deliver(a, lying, 106020)
	check(b["s"].results() == {c["id"]: {"on_beat": true, "judged": 12}, a["id"]: {"on_beat": false, "judged": 12}}, "flow: and A's, lying still (not on the beat), is kept the same way")
	check(got.size() == 3, "flow: the report was heard by the three others")
	# only the result left: every report on the wire is the two keys; no key anywhere names a step, a motion, a stream
	var reports: int = 0
	var only: bool = true
	var no_motion: bool = true
	var allowed: bool = true
	for cap: Dictionary in router.capture:
		var msg: Dictionary = cap["msg"]
		if String(msg["m"]) == "act_report":
			reports += 1
			var names: Array = (msg["result"] as Dictionary).keys()
			names.sort()
			if names != ["judged", "on_beat"]:
				only = false
		for k: String in _keys_of(msg, []):
			if not WIRE_KEYS.has(k):
				allowed = false
			for word: String in MOTION_NAMES:
				if k.to_lower().contains(word):
					no_motion = false
		var body: Dictionary = (msg as Dictionary).duplicate(true)
		body.erase("pk")
		body.erase("sg")
		if not Clean.is_clean(body):
			allowed = false
	check(reports == 6 and only, "flow: every report on the wire (6) holds on_beat and judged and nothing else")
	check(no_motion and allowed, "flow: no message holds a key outside the act's own, none named a step, an acceleration, a position, a stream; the body of every one passes the boundary check")
	# Leave: one tap
	var lv: Dictionary = c["s"].leave(107000)
	check(bool(lv["ok"]) and (lv["send"] as Array).size() == 3 and c["s"].phase(107000) == "left" and not bool(c["s"].buzzes(107000)) and not bool(c["s"].active(107000)),
		"flow: C leaves with one tap: C buzzes nothing from then on")
	_deliver(c, lv, 107010)
	var ab: Array = _sorted([a["id"], b["id"]])
	check(a["s"].roster() == ab and b["s"].roster() == ab and bool(a["s"].buzzes(107000)) and bool(b["s"].buzzes(107000)), "flow: the others go on: A and B still buzz, and no longer count C")
	check(a["s"].results().has(c["id"]) and b["s"].results().has(c["id"]), "flow: a leave after a report keeps the report")
	check(c["s"].allies() == [a["id"]] and not bool(c["s"].buzzes(120000)) and String(c["s"].leave(107100)["reason"]) == "this phone is not in an act", "flow: C stays A's ally, stays out of this act to its end, and cannot leave twice")
	var dec: Dictionary = d["s"].leave(107000)
	check(bool(dec["ok"]) and (dec["send"] as Array).is_empty() and d["s"].phase(107000) == "left", "flow: D, who only held the offer, declines it: nothing is sent")
	# Stop: any joined phone, the earliest wins
	var sb: Dictionary = b["s"].stop(108000)
	var sa: Dictionary = a["s"].stop(108200)
	check(bool(sb["ok"]) and bool(sa["ok"]) and a["s"].current()["end_at"] == 108700 and b["s"].current()["end_at"] == 108500, "flow: B stops at 108000 (the end 500 ms out: 108500), A at 108200 (108700)")
	_deliver(b, sb, 108010)
	_deliver(a, sa, 108210)
	check(a["s"].current()["end_at"] == 108500 and b["s"].current()["end_at"] == 108500 and c["s"].current()["end_at"] == 108500, "flow: the earliest stop wins on every phone, left or not")
	check(bool(a["s"].buzzes(108499)) and not bool(a["s"].buzzes(108500)) and a["s"].phase(108500) == "ended" and not bool(b["s"].buzzes(108500)), "flow: the act ends at that instant on A and B together")
	var end_a: Dictionary = a["s"].tick(108500)
	check(bool(end_a["ended"]) and not bool(a["s"].tick(108501)["ended"]), "flow: the end is said once")
	check(String(d["s"].stop(108000)["reason"]) == "this phone is not in an act" and String(c["s"].stop(108000)["reason"]) == "this phone is not in an act", "flow: a phone that left or declined does not stop it")
	# the next act: B, an ally now, joins by itself; C too, though it left the last; D is asked
	var s2: Dictionary = a["s"].start("rhythm", _clock(109000), room, {"period_ms": 800})
	check(bool(s2["ok"]) and s2["at"] == 114000 and (s2["lost"] as Dictionary).is_empty(), "flow: A starts the next act at 109000 (A's last one has ended: nothing is lost)")
	var heard2: Array = _deliver(a, s2, 109050)
	var rb2: Dictionary = _answer(heard2, b, "act_start")
	var rc2: Dictionary = _answer(heard2, c, "act_start")
	var rd2: Dictionary = _answer(heard2, d, "act_start")
	check(bool(rb2["joined"]) and (rb2["offer"] as Dictionary).is_empty() and bool(rc2["joined"]) and (rc2["offer"] as Dictionary).is_empty(), "flow: B joins the next act by itself, with no tap; C too, though it left the last: leaving was for one act")
	check(b["s"].allies() == [a["id"]] and bool(b["s"].buzzes(114000)) and bool(c["s"].buzzes(114000)), "flow: B's allies are as they were: Join is asked once per ally, not per act")
	check(not bool(rd2["joined"]) and not (rd2["offer"] as Dictionary).is_empty() and not bool(d["s"].buzzes(115000)), "flow: D, who never tapped, is asked again for this one and buzzes nothing")
	check(a["s"].roster() == _sorted([a["id"], b["id"], c["id"]]), "flow: the three have joined the next act")
	# the starter leaves: the others go on
	var lv2: Dictionary = a["s"].leave(115000)
	_deliver(a, lv2, 115010)
	check(not bool(a["s"].buzzes(115000)) and bool(b["s"].buzzes(115000)) and bool(c["s"].buzzes(115000)) and b["s"].roster() == _sorted([b["id"], c["id"]]), "flow: the starter leaves with one tap: the others go on")


func _test_forged_and_unsigned() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2)
	var d: Dictionary = _phone(3)
	var room: Array = _members([a, b, c])
	var s: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	var good: Dictionary = _msg_to(s, b["id"])
	var cases: Array = []
	var m1: Dictionary = good.duplicate(true)
	var sg: String = String(m1["sg"])
	m1["sg"] = sg.substr(0, 10) + ("B" if sg[10] != "B" else "C") + sg.substr(11)
	cases.append([m1, "forged", "a signature changed"])
	var m2: Dictionary = good.duplicate(true)
	m2["at"] = int(good["at"]) + 1
	cases.append([m2, "forged", "the instant moved by 1 ms"])
	var m3: Dictionary = good.duplicate(true)
	m3["act"] = "0".repeat(32)
	cases.append([m3, "forged", "the act's number changed"])
	var m4: Dictionary = good.duplicate(true)
	m4["kind"] = "song"
	cases.append([m4, "not an act message", "the kind changed (a rhythm made a song: its args are not a song's)"])
	var m5: Dictionary = good.duplicate(true)
	m5["args"] = {"period_ms": 700}
	cases.append([m5, "forged", "the period changed"])
	var m6: Dictionary = good.duplicate(true)
	m6["members"] = _sorted([a["id"], b["id"]])
	cases.append([m6, "forged", "the room changed"])
	var m7: Dictionary = good.duplicate(true)
	m7["by"] = c["id"]
	cases.append([m7, "forged", "another id on A's key"])
	var m8: Dictionary = good.duplicate(true)
	m8["len_ms"] = 1000
	cases.append([m8, "forged", "a length added to a start that had none"])
	var m_t: Dictionary = good.duplicate(true)
	m_t["t"] = int(good["t"]) + 1
	cases.append([m_t, "forged", "the sender's instant changed"])
	cases.append([_forge(Keys.key(2), _start_fields(a["id"], "1".repeat(32), "rhythm", 105000, 100000, room, {"period_ms": 600})), "forged", "C's key under A's id"])
	var m9: Dictionary = good.duplicate(true)
	m9.erase("sg")
	cases.append([m9, "unsigned", "no signature"])
	var m10: Dictionary = good.duplicate(true)
	m10["sg"] = ""
	cases.append([m10, "unsigned", "an empty signature"])
	var m11: Dictionary = good.duplicate(true)
	m11.erase("pk")
	cases.append([m11, "unsigned", "no key"])
	var m12: Dictionary = good.duplicate(true)
	m12["audio"] = 1
	cases.append([m12, "not an act message", "a field more (an audio one)"])
	var m13: Dictionary = good.duplicate(true)
	m13["v"] = 3
	cases.append([m13, "not an act message", "another version"])
	var m14: Dictionary = good.duplicate(true)
	m14.erase("members")
	cases.append([m14, "not an act message", "a field less"])
	for gone: String in ["t", "c"]:
		var mg: Dictionary = good.duplicate(true)
		mg.erase(gone)
		cases.append([mg, "not an act message", "no '%s' (the counter and the sender's instant are part of every message)" % gone])
	var shaped: Array = [
		["kind", "karaoke", "a kind that is no act"],
		["members", [room[1], room[0], room[2]], "a room not in order"],
		["members", [b["id"], c["id"]], "a room without its starter"],
		["at", 105000.5, "an instant that is not a whole number"],
		["args", {"period_ms": 100}, "a rhythm with a period it may not have"],
		["args", {"period_ms": 600, "gain": 1}, "an unknown argument key"],
		["args", {"period_ms": 600, "birth_bits": 42}, "a birth key among the arguments"],
		["args", {}, "a rhythm with no period"],
		["c", 2, "a start that is not the starter's message number 1"],
		["at", 107000, "a lead of 7 s (over the 6 s a countdown may be)"],
		["at", 100500, "a lead of 0.5 s (under the 1 s a countdown may be)"],
	]
	for item: Array in shaped:
		var f: Dictionary = _start_fields(a["id"], "2".repeat(32), "rhythm", 105000, 100000, room, {"period_ms": 600})
		f[String(item[0])] = item[1]
		var made: Dictionary = f.duplicate(true)
		if String(item[0]) == "at" and float(item[1]) != floorf(float(item[1])):
			# a message with a fraction cannot be spelled and signed: it is signed whole, then changed
			f["at"] = 105000
			made = _forge(Keys.key(0), f)
			made["at"] = item[1]
		else:
			made = _forge(Keys.key(0), f)
		cases.append([made, "not an act message", "%s, even properly signed" % String(item[2])])
	var song_args: Array = [
		[{"track": TRACK.to_upper()}, "a track in upper case"], [{"track": TRACK.substr(0, 63)}, "a track of 63 characters"], [{"track": TRACK, "gain": 1}, "a song with an unknown argument key"], [{}, "a song with no track"],
	]
	for item: Array in song_args:
		cases.append([_forge(Keys.key(0), _start_fields(a["id"], "3".repeat(32), "song", 105000, 100000, room, item[0])), "not an act message", "%s, even properly signed" % String(item[1])])
	cases.append([_forge(Keys.key(0), _start_fields(a["id"], "4".repeat(32), "shot", 105000, 100000, room, {})), "not an act message", "a shot with a 5 s lead (its instant is the gate's own: 2 s), even properly signed"])
	cases.append([_forge(Keys.key(0), _start_fields(a["id"], "5".repeat(32), "shot", 102000, 100000, room, {"x": 1})), "not an act message", "a shot with an arg, even properly signed"])
	for item: Array in cases:
		var fresh: Dictionary = _phone(1, [a["id"]])
		var r: Dictionary = fresh["s"].hear(String(a["id"]), item[0], 100100)
		check(not bool(r["ok"]) and String(r["reason"]) == String(item[1]) and (r["send"] as Array).is_empty() and (r["offer"] as Dictionary).is_empty() and not bool(r["joined"])
			and (fresh["s"].current() as Dictionary).is_empty() and fresh["s"].phase(100100) == "idle",
			"forged: %s changes nothing (%s)" % [String(item[2]), String(r["reason"])])
		phones.erase(fresh["id"])
	# carried by another phone, addressed to another, from itself
	var b2: Dictionary = _phone(1, [a["id"]])
	var carried: Dictionary = b2["s"].hear(String(c["id"]), good, 100100)
	check(not bool(carried["ok"]) and carried["reason"] == "carried by another phone" and (b2["s"].current() as Dictionary).is_empty(), "forged: A's start carried by C is refused: the signer must be the carrier")
	var echo: Dictionary = a["s"].hear(String(a["id"]), good, 100100)
	check(not bool(echo["ok"]) and echo["reason"] == "from this phone itself", "forged: a phone's own start heard back changes nothing")
	var elsewhere: Dictionary = d["s"].start("rhythm", _clock(100000), _members([c, d, a]), {"period_ms": 600})
	var rb_other: Dictionary = b2["s"].hear(String(d["id"]), _msg_to(elsewhere, a["id"]), 100100)
	check(not bool(rb_other["ok"]) and rb_other["reason"] == "not addressed to this phone" and (b2["s"].current() as Dictionary).is_empty(), "forged: a start whose room does not hold this phone is refused, nothing held")
	# none of that burned the genuine start
	var genuine: Dictionary = b2["s"].hear(String(a["id"]), good, 100100)
	check(bool(genuine["ok"]) and bool(genuine["joined"]) and b2["s"].phase(100100) == "counting", "forged: the genuine start is still taken afterwards (an ally: joined)")


## Join, leave, stop and report from a member: the rules each has, and what a
## member who has not joined, or is not in the room, can do (nothing).
func _test_member_messages() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2, [_id(0)])
	var d: Dictionary = _phone(3)
	var e: Dictionary = _phone(4)
	var room: Array = _members([a, b, c, d])
	var s: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	_deliver(a, s, 100050)
	var act: String = String(s["act"])
	var all3: Array = _sorted([a["id"], b["id"], c["id"]])
	# a join, leave, stop or report from a phone that is not in the act's room
	for item: Array in [
		[{"m": "act_join", "v": 2, "by": e["id"], "act": act, "t": 106000, "c": 1}, "a join"],
		[{"m": "act_leave", "v": 2, "by": e["id"], "act": act, "t": 106000, "c": 1}, "a leave"],
		[{"m": "act_stop", "v": 2, "by": e["id"], "act": act, "t": 106000, "c": 1, "at": 106500}, "a stop"],
		[{"m": "act_report", "v": 2, "by": e["id"], "act": act, "t": 106000, "c": 1, "result": {"on_beat": true, "judged": 9}}, "a report"],
	]:
		var r: Dictionary = b["s"].hear(String(e["id"]), _forge(Keys.key(4), item[0]), 106000)
		check(not bool(r["ok"]) and r["reason"] == "not in this act's room" and b["s"].roster() == all3, "member: %s from a phone not in the room changes nothing (%s)" % [String(item[1]), String(r["reason"])])
	# a member that has not joined: its messages are held, and mean nothing
	var stop_d: Dictionary = b["s"].hear(String(d["id"]), _forge(Keys.key(3), {"m": "act_stop", "v": 2, "by": d["id"], "act": act, "t": 106000, "c": 2, "at": 106500}), 106000)
	var report_d: Dictionary = b["s"].hear(String(d["id"]), _forge(Keys.key(3), {"m": "act_report", "v": 2, "by": d["id"], "act": act, "t": 106000, "c": 3, "result": {"on_beat": true, "judged": 9}}), 106000)
	var leave_d: Dictionary = b["s"].hear(String(d["id"]), _forge(Keys.key(3), {"m": "act_leave", "v": 2, "by": d["id"], "act": act, "t": 106000, "c": 4}), 106000)
	check(bool(stop_d["ok"]) and bool(report_d["ok"]) and bool(leave_d["ok"]) and not report_d.has("kept"), "member: a stop, a report and a leave from a room member who has not joined are held (a join may still come before them)")
	check(b["s"].current().get("end_at") == null and not bool(b["s"].current()["cancelled"]) and b["s"].results().is_empty() and b["s"].roster() == all3, "member: but they end nothing, keep nothing and remove no one")
	var join_d: Dictionary = b["s"].hear(String(d["id"]), _forge(Keys.key(3), {"m": "act_join", "v": 2, "by": d["id"], "act": act, "t": 105500, "c": 1}), 106000)
	check(bool(join_d["ok"]) and b["s"].roster() == all3 and b["s"].current().get("end_at") == 106500 and b["s"].results().has(d["id"]),
		"member: when D's join (counter 1) comes after them, its stop (2) and report (3) count, being sent while joined; its leave (4) is the newest, so D is not in the roster")
	# another act's number
	var other: Dictionary = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_join", "v": 2, "by": c["id"], "act": "9".repeat(32), "t": 106000, "c": 5}), 106000)
	check(not bool(other["ok"]) and other["reason"] == "no such act on this phone", "member: a join for an act this phone does not hold changes nothing")
	# a stop names an instant 500 ms out, no other
	var bad_stop: Dictionary = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_stop", "v": 2, "by": c["id"], "act": act, "t": 106000, "c": 7, "at": 107000}), 106000)
	check(not bool(bad_stop["ok"]) and bad_stop["reason"] == "not an act message", "member: a stop whose instant is not 500 ms after the sender's is no message of the act")
	# the starter's number 1 is its start
	var as_start: Dictionary = b["s"].hear(String(a["id"]), _forge(Keys.key(0), {"m": "act_join", "v": 2, "by": a["id"], "act": act, "t": 106000, "c": 1}), 106000)
	check(not bool(as_start["ok"]) and as_start["reason"] == "the starter's first message is its start", "member: the starter's counter 1 is its start: a message of its own with 1 is refused")
	# a report changed after signing is forged
	var rep: Dictionary = c["s"].report({"on_beat": true, "judged": 12}, 106000)
	var wire: Dictionary = _wire((rep["send"] as Array)[0]["msg"])
	wire["result"]["judged"] = 40
	var forged: Dictionary = b["s"].hear(String(c["id"]), wire, 106000)
	check(not bool(forged["ok"]) and forged["reason"] == "forged" and not b["s"].results().has(c["id"]), "member: a result changed after signing is forged; nothing is kept")
	var steps: Dictionary = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_report", "v": 2, "by": c["id"], "act": act, "t": 106000, "c": 8, "result": {"on_beat": true, "judged": 9, "steps": 4}}), 106000)
	check(not bool(steps["ok"]) and not b["s"].results().has(c["id"]), "member: a properly signed report with a key more than the result's two is refused (%s)" % String(steps["reason"]))
	var nested: Dictionary = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_report", "v": 2, "by": c["id"], "act": act, "t": 106000, "c": 9, "result": {"on_beat": true, "judged": [100010, 100620]}}), 106000)
	check(not bool(nested["ok"]) and not b["s"].results().has(c["id"]), "member: and one that carries step times where a count belongs is refused")
	var good: Dictionary = b["s"].hear(String(c["id"]), _wire((rep["send"] as Array)[0]["msg"]), 106000)
	var twice: Dictionary = b["s"].hear(String(c["id"]), _wire((rep["send"] as Array)[0]["msg"]), 106001)
	check(bool(good["ok"]) and good["kept"] == {"by": c["id"], "result": {"on_beat": true, "judged": 12}} and not bool(twice["ok"]) and twice["reason"] == "already held", "member: the genuine report is kept, a copy of it changes nothing")
	# a counter belongs to one message
	var clash: Dictionary = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_leave", "v": 2, "by": c["id"], "act": act, "t": 106500, "c": 2}), 106000)
	check(not bool(clash["ok"]) and clash["reason"] == "that counter is used by another message" and b["s"].roster().has(c["id"]), "member: a leave that takes the counter of C's report is refused")
	# what one sender may make a phone remember is bounded
	var held: int = 0
	var last: Dictionary = {}
	for n in 40:
		last = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_join", "v": 2, "by": c["id"], "act": act, "t": 106000, "c": 100 + n}), 106000)
		if bool(last["ok"]):
			held += 1
	check(held < 40 and last["reason"] == "too many messages from one phone", "member: one phone's messages in one act are bounded (%d held of 40)" % held)
	# a song reports nothing
	check(String(Act.result_error("song", {"on_beat": true, "judged": 1})) == "a song reports nothing" and Act.result_error("rhythm", {"on_beat": true, "judged": 1}) == "" and Act.result_error("shot", {"spread_us": 5, "covered": true}) == "",
		"member: a song reports nothing; a rhythm and a shot each their own two keys")


## The state is a function of the set of messages held, never of their order.
func _test_order_independence() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1, [_id(0)])
	var r_id: String = _id(2)
	var room: Array = _sorted([a["id"], b["id"], r_id])
	var s: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	var start_wire: Dictionary = _msg_to(s, r_id)
	var act: String = String(s["act"])
	# B's own messages, made through its API: join (1), report (2), stop (3), leave (4)
	var hb: Dictionary = b["s"].hear(a["id"], _msg_to(s, b["id"]), 100050)
	var rep: Dictionary = b["s"].report({"on_beat": true, "judged": 12}, 106000)
	var stp: Dictionary = b["s"].stop(107000)
	var lvb: Dictionary = b["s"].leave(108000)
	var msgs: Dictionary = {"join": _msg_to(hb, r_id), "report": _msg_to(rep, r_id), "stop": _msg_to(stp, r_id), "leave": _msg_to(lvb, r_id)}
	check(int(msgs["join"]["c"]) == 1 and int(msgs["report"]["c"]) == 2 and int(msgs["stop"]["c"]) == 3 and int(msgs["leave"]["c"]) == 4, "order: B's counters rise with each message: join 1, report 2, stop 3, leave 4")
	var perms: Array = _permutations(["join", "report", "stop", "leave"])
	check(perms.size() == 24, "order: all 24 orders of the four messages are tried")
	var states: Array = []
	for perm: Array in perms:
		var rcv: Object = Act.new(Keys.key(2), [a["id"]])
		rcv.hear(a["id"], start_wire, 100050)
		for kind: String in perm:
			rcv.hear(b["id"], msgs[kind], 108100)
		states.append(_state_of(rcv))
	var want: Dictionary = {"roster": _sorted([a["id"], r_id]), "results": {b["id"]: {"on_beat": true, "judged": 12}}, "end_at": 107500, "cancelled": false}
	var same: int = 0
	for st: Dictionary in states:
		if st == want:
			same += 1
	check(same == 24, "order: in every one of the 24 orders of join, report, stop and leave the receiver ends with the same roster (B has left), results (B's report is kept: a leave after it keeps it) and end (107500): %d of 24" % same)
	# every message twice, the second copies in the opposite order: nothing more happens
	var twice: Object = Act.new(Keys.key(2), [a["id"]])
	twice.hear(a["id"], start_wire, 100050)
	for kind: String in ["leave", "join", "stop", "report"]:
		twice.hear(b["id"], msgs[kind], 108100)
	var second: Array = []
	for kind: String in ["report", "stop", "join", "leave"]:
		second.append(twice.hear(b["id"], msgs[kind], 108100))
	var unchanged: bool = _state_of(twice) == want
	for r: Dictionary in second:
		if bool(r["ok"]) or String(r["reason"]) != "already held":
			unchanged = false
	check(unchanged, "order: every message heard a second time is 'already held' and changes nothing")
	# a rejoin after a leave, and old messages coming back late
	var rejoin: Array = [
		_forge(Keys.key(1), {"m": "act_join", "v": 2, "by": b["id"], "act": act, "t": 100050, "c": 1}),
		_forge(Keys.key(1), {"m": "act_leave", "v": 2, "by": b["id"], "act": act, "t": 107000, "c": 2}),
		_forge(Keys.key(1), {"m": "act_join", "v": 2, "by": b["id"], "act": act, "t": 108000, "c": 3}),
	]
	var rj_states: Array = []
	for perm: Array in _permutations([0, 1, 2]):
		var rcv: Object = Act.new(Keys.key(2), [a["id"]])
		rcv.hear(a["id"], start_wire, 100050)
		for i: int in perm:
			rcv.hear(b["id"], rejoin[i], 108100)
		rj_states.append(_state_of(rcv))
	var rj_same: bool = true
	for st: Dictionary in rj_states:
		if st != rj_states[0]:
			rj_same = false
	check(rj_same and (rj_states[0]["roster"] as Array).has(b["id"]), "order: join 1, leave 2, join 3 in any order: B is in, its newest join being newer than its newest leave")
	var late_old: Object = Act.new(Keys.key(2), [a["id"]])
	late_old.hear(a["id"], start_wire, 100050)
	late_old.hear(b["id"], rejoin[0], 108100)
	late_old.hear(b["id"], rejoin[1], 108100)
	var left_state: Dictionary = _state_of(late_old)
	var replay: Dictionary = late_old.hear(b["id"], rejoin[0], 108200)
	check(not (left_state["roster"] as Array).has(b["id"]) and not bool(replay["ok"]) and _state_of(late_old) == left_state and not (late_old.roster() as Array).has(b["id"]),
		"order: a join replayed after the leave does not bring B back")
	# a report sent after the leave is not kept, wherever it comes
	var after_leave: Array = [
		_forge(Keys.key(1), {"m": "act_join", "v": 2, "by": b["id"], "act": act, "t": 100050, "c": 1}),
		_forge(Keys.key(1), {"m": "act_leave", "v": 2, "by": b["id"], "act": act, "t": 107000, "c": 2}),
		_forge(Keys.key(1), {"m": "act_report", "v": 2, "by": b["id"], "act": act, "t": 108000, "c": 3, "result": {"on_beat": true, "judged": 5}}),
	]
	var al_ok: bool = true
	for perm: Array in _permutations([0, 1, 2]):
		var rcv: Object = Act.new(Keys.key(2), [a["id"]])
		rcv.hear(a["id"], start_wire, 100050)
		for i: int in perm:
			rcv.hear(b["id"], after_leave[i], 108100)
		if not (rcv.results() as Dictionary).is_empty() or (rcv.roster() as Array).has(b["id"]):
			al_ok = false
	check(al_ok, "order: a report sent after the sender's leave is kept by no receiver, in any order")
	# a report before the join, and a stop before the join, mean nothing in any order
	var before_join: Array = [
		_forge(Keys.key(1), {"m": "act_stop", "v": 2, "by": b["id"], "act": act, "t": 106000, "c": 1, "at": 106500}),
		_forge(Keys.key(1), {"m": "act_report", "v": 2, "by": b["id"], "act": act, "t": 106000, "c": 2, "result": {"on_beat": true, "judged": 5}}),
		_forge(Keys.key(1), {"m": "act_join", "v": 2, "by": b["id"], "act": act, "t": 106100, "c": 3}),
	]
	var bj_ok: bool = true
	for perm: Array in _permutations([0, 1, 2]):
		var rcv: Object = Act.new(Keys.key(2), [a["id"]])
		rcv.hear(a["id"], start_wire, 100050)
		for i: int in perm:
			rcv.hear(b["id"], before_join[i], 108100)
		if not (rcv.results() as Dictionary).is_empty() or rcv.current().get("end_at") != null or not (rcv.roster() as Array).has(b["id"]):
			bj_ok = false
	check(bj_ok, "order: a stop and a report with counters below the sender's join end nothing and keep nothing, in any order")
	# a stop in the countdown cancels, in any order
	var cancel: Array = [
		_forge(Keys.key(1), {"m": "act_join", "v": 2, "by": b["id"], "act": act, "t": 100050, "c": 1}),
		_forge(Keys.key(1), {"m": "act_stop", "v": 2, "by": b["id"], "act": act, "t": 101000, "c": 2, "at": 101500}),
	]
	var cancel_ok: bool = true
	for perm: Array in _permutations([0, 1]):
		var rcv: Object = Act.new(Keys.key(2), [a["id"]])
		rcv.hear(a["id"], start_wire, 100050)
		for i: int in perm:
			rcv.hear(b["id"], cancel[i], 100100)
		if not bool(rcv.current()["cancelled"]) or rcv.phase(100100) != "cancelled" or bool(rcv.buzzes(105000)) or bool(rcv.buzzes(110000)):
			cancel_ok = false
	check(cancel_ok, "order: a stop made in the countdown cancels the act on every receiver, in either order: nothing goes")
	# the router drops, delays and shuffles: whatever order the rows come in, two receivers agree
	var ids_seen: Array = []
	for seed_value: int in [1, 2, 3, 4, 5, 6]:
		_reset()
		var pa: Dictionary = _phone(0, [], [_aid(1)])
		var pb: Dictionary = _phone(1, [pa["id"]])
		var pc: Dictionary = _phone(2, [pa["id"]])
		var rm: Array = _members([pa, pb, pc])
		var st: Dictionary = pa["s"].start("rhythm", _clock(100000), rm, {"period_ms": 600})
		_deliver(pa, st, 100050)
		var rows: Array = []
		rows.append_array(router.put(String(pb["id"]), pb["s"].report({"on_beat": true, "judged": 7}, 106000)))
		rows.append_array(router.put(String(pc["id"]), pc["s"].report({"on_beat": false, "judged": 9}, 106000)))
		rows.append_array(router.put(String(pc["id"]), pc["s"].leave(106500)))
		rows.append_array(router.put(String(pb["id"]), pb["s"].stop(107000)))
		router.shuffle(seed_value)
		router.flush(108000)
		ids_seen.append([_state_of(pa["s"]), _state_of(pb["s"]), _state_of(pc["s"])])
	var shuffle_ok: bool = true
	for trio: Array in ids_seen:
		if trio[0] != trio[1] or trio[1] != trio[2] or trio[0] != (ids_seen[0] as Array)[0]:
			shuffle_ok = false
	check(shuffle_ok and (ids_seen[0][0]["results"] as Dictionary).size() == 2, "order: through the router, rows shuffled six ways: A, B and C always hold one roster, two results and one end")


## Every order of `items`.
func _permutations(items: Array) -> Array:
	if items.size() <= 1:
		return [items.duplicate()]
	var out: Array = []
	for i in items.size():
		var rest: Array = items.duplicate()
		var head: Variant = rest[i]
		rest.remove_at(i)
		for tail: Array in _permutations(rest):
			var one: Array = [head]
			one.append_array(tail)
			out.append(one)
	return out


func _test_replay_and_time() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1)
	var c: Dictionary = _phone(2)
	var room: Array = _members([a, b, c])
	var s: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	var msg: Dictionary = _msg_to(s, b["id"])
	var first: Dictionary = b["s"].hear(String(a["id"]), msg, 100050)
	var second: Dictionary = b["s"].hear(String(a["id"]), msg, 104000)
	check(bool(first["ok"]) and not bool(second["ok"]) and second["reason"] == "replayed" and b["s"].current()["act"] == s["act"], "replay: the same start heard twice is refused the second time, the act is the first")
	# an act id is remembered until its start would be refused by time; no count
	check(not (b["s"].get_script() as GDScript).get_script_constant_map().has("SEEN_MAX") and b["s"]._seen.has(s["act"]), "replay: the act id is held; there is no fixed count of acts remembered")
	var late: Dictionary = b["s"].hear(String(a["id"]), msg, 110001)
	check(not bool(late["ok"]) and late["reason"] == "stale" and not b["s"]._seen.has(s["act"]), "replay: once its instant is 5 s past, the id is forgotten and the start is refused by time (%s)" % String(late["reason"]))
	# the room's clock: a phone that cannot read it
	_reset()
	a = _phone(0)
	b = _phone(1, [_id(0)])
	c = _phone(2)
	s = a["s"].start("rhythm", _clock(100000), _members([a, b, c]), {"period_ms": 600})
	msg = _msg_to(s, b["id"])
	var blind: Dictionary = b["s"].hear(String(a["id"]), msg, null)
	check(not bool(blind["ok"]) and blind["reason"] == Act.REASON_CLOCK and (b["s"].current() as Dictionary).is_empty(), "time: a phone whose room clock is not ready takes no start, and holds nothing")
	var later: Dictionary = b["s"].hear(String(a["id"]), msg, 100100)
	check(bool(later["ok"]) and bool(later["joined"]), "time: the same start, once its clock is ready, is taken (the refusal did not burn it)")
	check(b["s"].phase(null) == "no_clock" and not bool(b["s"].buzzes(null)) and b["s"].countdown(null) == null and b["s"].tick(null)["phase"] == "no_clock", "time: a joined phone whose clock is lost cannot know the instant: no clock, nothing buzzes, no countdown")
	check(not bool(b["s"].buzzes(NAN)) and not bool(b["s"].buzzes("105000")) and bool(b["s"].buzzes(105000.4)), "time: a time that is not a number is no time")
	# too far ahead (the source's 7 s), too late (5 s)
	var cases: Array = [[97999, false, "not on a clock this room shares"], [98000, true, ""], [110000, true, ""], [110001, false, "stale"]]
	for item: Array in cases:
		var p: Dictionary = _phone(1, [_id(0)])
		var r: Dictionary = p["s"].hear(String(a["id"]), msg, item[0])
		check(bool(r["ok"]) == bool(item[1]) and (item[1] or String(r["reason"]) == String(item[2])), "time: a rhythm start for 105000 heard at %d: %s" % [int(item[0]), "taken" if bool(item[1]) else String(r["reason"])])
		phones.erase(p["id"])
	check(Act.MAX_FUTURE_MS == 7000 and Act.SLACK_MS == 5000 and Act.MAX_LEAD_MS < Act.MAX_FUTURE_MS, "time: the walls are the source's: 7000 ms ahead, 5000 ms past (cam_session.gd 1441-1451); no 15000")
	# a rhythm late in time is joined mid-act (a rhythm takes late joiners)
	var late_b: Dictionary = _phone(1, [_id(0)])
	late_b["s"].hear(String(a["id"]), msg, 108000)
	check(bool(late_b["s"].buzzes(108000)) and late_b["s"].phase(108000) == "running", "time: a rhythm heard after its instant (within 5 s) is joined mid-act and buzzes at once")


func _test_busy() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2, [_id(0)])
	var room: Array = _members([a, b, c])
	var s: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	_deliver(a, s, 100050)
	# an act that is on holds the room: a later start is refused
	var again_a: Dictionary = a["s"].start("song", _clock(101000), room, {"track": TRACK})
	var again_b: Dictionary = b["s"].start("rhythm", _clock(101000), room, {"period_ms": 600})
	check(not bool(again_a["ok"]) and again_a["reason"] == Act.REASON_BUSY and not bool(again_b["ok"]) and again_b["reason"] == Act.REASON_BUSY, "busy: a phone in an act that is on, counting or running, cannot start a later one")
	check(not bool(a["s"].start("song", _clock(106000), room, {"track": TRACK})["ok"]), "busy: nor while it is running")
	check((a["s"].current()["act"] == s["act"]) and (b["s"].current()["act"] == s["act"]), "busy: and the act held is the same")
	# a running act does not give way to a start that comes while it runs
	_reset()
	var p: Dictionary = _phone(0, [_id(1)])
	var q: Dictionary = _phone(1, [_id(0)])
	var r: Dictionary = _phone(2)
	var rm: Array = _members([p, q, r])
	var sp: Dictionary = p["s"].start("rhythm", _clock(100000), rm, {"period_ms": 600})
	# R never gets P's start (it is lost on the way): P and Q go on without it
	router.put(String(p["id"]), sp)
	router.drop(func(row: Dictionary) -> bool: return String(row["to"]) == String(r["id"]))
	router.flush(100050)
	var intruder: Dictionary = r["s"].start("rhythm", _clock(106000), rm, {"period_ms": 600})
	check(bool(intruder["ok"]) and (intruder["lost"] as Dictionary).is_empty(), "busy: R, which holds nothing, may start its own act")
	var heard: Array = _deliver(r, intruder, 106050)
	check(String(_answer(heard, p, "act_start")["reason"]) == Act.REASON_BUSY and String(_answer(heard, q, "act_start")["reason"]) == Act.REASON_BUSY and p["s"].current()["act"] == sp["act"] and bool(p["s"].buzzes(106050)),
		"busy: a start that comes while an act is running changes nothing on the phones in it")
	var rr: Dictionary = r["s"].start("song", _clock(106100), rm, {"track": TRACK})
	check(not bool(rr["ok"]) and rr["reason"] == Act.REASON_BUSY, "busy: and R, holding its own act, cannot start a later one over it")
	# an offer holds the room too: a phone that was offered an act, and has not joined it, cannot start a later one over it
	_reset()
	var o1: Dictionary = _phone(0)
	var o2: Dictionary = _phone(1)
	var orm: Array = _members([o1, o2])
	_deliver(o1, o1["s"].start("rhythm", _clock(100000), orm, {"period_ms": 600}), 100050)
	check(o2["s"].phase(100050) == "offered" and String(o2["s"].start("song", _clock(100100), orm, {"track": TRACK})["reason"]) == Act.REASON_BUSY, "busy: O2, offered O1's act, cannot start a later one over it")


## Two phones start at once; three phones; every order the four starts can come
## in: one winner everywhere. The earlier instant wins, a tie the smaller id.
func _test_competing_starts() -> void:
	var orders: Array = _permutations([0, 1, 2, 3])
	var configs: Array = [
		{"name": "allies, Q earlier", "allied": true, "p_clock": 100000, "q_clock": 99900, "p_id": _aid(1), "q_id": _aid(9), "winner": "q"},
		{"name": "strangers, Q earlier", "allied": false, "p_clock": 100000, "q_clock": 99900, "p_id": _aid(1), "q_id": _aid(9), "winner": "q"},
		{"name": "allies, the same instant, Q's id smaller", "allied": true, "p_clock": 100000, "q_clock": 100000, "p_id": _aid(9), "q_id": _aid(2), "winner": "q"},
		{"name": "strangers, the same instant, P's id smaller", "allied": false, "p_clock": 100000, "q_clock": 100000, "p_id": _aid(3), "q_id": _aid(8), "winner": "p"},
	]
	for cfg: Dictionary in configs:
		var good: int = 0
		var lost_told: int = 0
		var joined_ok: int = 0
		var one_act: int = 0
		for order: Array in orders:
			_reset()
			var allied: bool = bool(cfg["allied"])
			var p: Dictionary = _phone(0, [_id(1), _id(2)] if allied else [], [cfg["p_id"]])
			var q: Dictionary = _phone(1, [_id(0), _id(2)] if allied else [], [cfg["q_id"]])
			var r: Dictionary = _phone(2, [_id(0), _id(1)] if allied else [], [])
			var rm: Array = _members([p, q, r])
			var sp: Dictionary = p["s"].start("rhythm", _clock(float(cfg["p_clock"])), rm, {"period_ms": 600})
			var sq: Dictionary = q["s"].start("rhythm", _clock(float(cfg["q_clock"])), rm, {"period_ms": 700})
			var rows: Array = []
			rows.append_array(router.put(String(p["id"]), sp))
			rows.append_array(router.put(String(q["id"]), sq))
			# rows: 0 P->Q, 1 P->R, 2 Q->P, 3 Q->R (the order of the sends, whichever of Q and P is smaller)
			var by_name: Array = []
			for row: Dictionary in rows:
				by_name.append(row)
			for i: int in order:
				router.deliver(by_name[i], 100100)
			router.flush(100100)
			var winner_id: String = String(cfg["q_id"]) if String(cfg["winner"]) == "q" else String(cfg["p_id"])
			var acts: Array = [p["s"].current()["act"], q["s"].current()["act"], r["s"].current()["act"]]
			if acts[0] == winner_id and acts[1] == winner_id and acts[2] == winner_id:
				one_act += 1
			var loser: Dictionary = p if String(cfg["winner"]) == "q" else q
			var winner: Dictionary = q if String(cfg["winner"]) == "q" else p
			var told: bool = false
			for h: Dictionary in router.heard:
				if String(h["by"]) == String(loser["id"]) and not (h["r"]["lost"] as Dictionary).is_empty():
					told = (h["r"]["lost"] as Dictionary) == {"act": String(cfg["p_id"]) if String(loser["id"]) == String(p["id"]) else String(cfg["q_id"]), "reason": Act.REASON_LOST}
			if told:
				lost_told += 1
			var states: Array = [p["s"].current()["state"], q["s"].current()["state"], r["s"].current()["state"]]
			if allied:
				if states == ["joined", "joined", "joined"] and p["s"].roster() == _sorted([p["id"], q["id"], r["id"]]):
					joined_ok += 1
			else:
				# nobody agreed to the winner but its starter: the others hold it as an offer
				var want_states: Array = ["offered", "joined", "offered"] if String(cfg["winner"]) == "q" else ["joined", "offered", "offered"]
				if states == want_states and winner["s"].roster() == [winner["id"]]:
					joined_ok += 1
			good += 1
		check(one_act == 24, "competing (%s): in all 24 arrival orders of the four starts, all three phones end in the one winner's act: %d of 24" % [String(cfg["name"]), one_act])
		check(lost_told == 24, "competing (%s): and the phone whose own act lost is told so, with the reason, in every order: %d of 24" % [String(cfg["name"]), lost_told])
		check(joined_ok == 24, "competing (%s): and who joined it is what the allies say, in every order: %d of 24" % [String(cfg["name"]), joined_ok])
	# both already running when they hear each other: the earlier instant still wins, on both
	for order: Array in [[0, 1], [1, 0]]:
		_reset()
		var p2: Dictionary = _phone(0, [_id(1)], [_aid(4)])
		var q2: Dictionary = _phone(1, [_id(0)], [_aid(5)])
		var rm2: Array = _members([p2, q2, _phone(2)])
		var sp2: Dictionary = p2["s"].start("rhythm", _clock(100000), rm2, {"period_ms": 600})
		var sq2: Dictionary = q2["s"].start("rhythm", _clock(100500), rm2, {"period_ms": 700})
		var rows2: Array = []
		rows2.append(router.put(String(p2["id"]), {"send": [(sp2["send"] as Array).filter(func(i: Dictionary) -> bool: return String(i["to"]) == String(q2["id"]))[0]]})[0])
		rows2.append(router.put(String(q2["id"]), {"send": [(sq2["send"] as Array).filter(func(i: Dictionary) -> bool: return String(i["to"]) == String(p2["id"]))[0]]})[0])
		check(bool(p2["s"].buzzes(105000)) and bool(q2["s"].buzzes(105500)), "running: control: both phones are running their own act")
		for i: int in order:
			router.deliver(rows2[i], 106000)
		router.flush(106000)
		check(p2["s"].current()["act"] == _aid(4) and q2["s"].current()["act"] == _aid(4) and bool(p2["s"].buzzes(106000)) and bool(q2["s"].buzzes(106000)),
			"running: two phones already running their own acts, hearing each other's start in order %s, both end in the earlier one (P's)" % str(order))


## A phone is never put in an act it did not agree to.
func _test_consent() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var s_phone: Dictionary = _phone(3)
	var room: Array = _members([a, s_phone, _phone(1)])
	var sa: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	var ss: Dictionary = s_phone["s"].start("shot", _clock(100000), room, {}, {})
	check(bool(sa["ok"]) and bool(ss["ok"]) and ss["at"] == 102000 and sa["at"] == 105000, "consent: A counts down its own rhythm (105000); a stranger starts a shot, earlier (102000)")
	var heard: Array = _deliver(s_phone, ss, 100100)
	var ra: Dictionary = _answer(heard, a, "act_start")
	check(bool(ra["ok"]) and not bool(ra["joined"]) and not (ra["offer"] as Dictionary).is_empty() and ra["lost"] == {"act": sa["act"], "reason": Act.REASON_LOST},
		"consent: A, who never joined the stranger's acts, is not put in its shot: it holds it as an offer, and is told its own act is lost")
	var recording: bool = false
	for t: int in [100100, 101999, 102000, 102001, 103000, 110000, 200000]:
		if a["s"].records(t) or a["s"].plays(t) or a["s"].buzzes(t) or a["s"].active(t):
			recording = true
	check(not recording and a["s"].phase(103000) == "offered", "consent: A records, plays and buzzes nothing, before, at and long after the stranger's instant")
	check((a["s"].roster() as Array) == [s_phone["id"]] and (router.capture.filter(func(c: Dictionary) -> bool: return String(c["from"]) == String(a["id"]) and String(c["msg"]["m"]) == "act_join")).is_empty(),
		"consent: and it said nothing: no join was sent")
	# the same when the phone holds nothing: an offer, never a join
	_reset()
	var x: Dictionary = _phone(0)
	var st: Dictionary = _phone(3)
	var rm: Array = _members([x, st])
	var shot: Dictionary = st["s"].start("shot", _clock(100000), rm, {}, {})
	var hx: Array = _deliver(st, shot, 100100)
	check(not bool(_answer(hx, x, "act_start")["joined"]) and not bool(x["s"].records(102000)) and not bool(x["s"].records(103000)), "consent: an idle phone is offered a stranger's shot, and never records it before the tap")
	# the tap, with its own clock reading, is the one way in
	var tap: Dictionary = x["s"].join_ally(st["id"], 101000, {"ok": true, "jitter_ms": 0.4, "age_ms": 1000})
	check(bool(tap["joined"]) and bool(x["s"].records(102000)), "consent: after the tap on that Hexy's node it is in, and records at the instant")


func _test_shot() -> void:
	_reset()
	var a: Dictionary = _phone(0, [_id(1), _id(2)], [_aid(11), _aid(12)])
	var b: Dictionary = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2, [_id(0)])
	var d: Dictionary = _phone(3)
	var room: Array = _members([a, b, c, d])
	var q: Callable = func(jitter: float, age: int) -> Dictionary: return {"ok": true, "jitter_ms": jitter, "age_ms": age}
	var bad: Dictionary = {b["id"]: q.call(0.4, 1200), c["id"]: q.call(1.8, 3000)}
	var refused: Dictionary = a["s"].start("shot", _clock(100000), room, {}, bad)
	check(not bool(refused["ok"]) and refused["late"] == [c["id"]] and String(refused["reason"]).contains(Gate.short(c["id"])) and String(refused["reason"]).contains("1.8"),
		"shot: the arm is refused while C's clock is over 1 ms of jitter, naming C (%s)" % String(refused["reason"]))
	check((refused["send"] as Array).is_empty() and a["s"].phase(100000) == "idle" and (a["s"].current() as Dictionary).is_empty() and router.capture.is_empty(), "shot: and nothing was sent or held")
	var old: Dictionary = {b["id"]: q.call(0.4, 1200), c["id"]: q.call(0.3, 600000)}
	var refused_old: Dictionary = a["s"].start("shot", _clock(100000), room, {}, old)
	check(not bool(refused_old["ok"]) and refused_old["late"] == [c["id"]] and String(refused_old["reason"]).contains("10 minutes"), "shot: and while C's clock is over 5 minutes old (%s)" % String(refused_old["reason"]))
	check(not bool(a["s"].start("shot", _clock(100000), room)["ok"]), "shot: with nothing known of the allies' clocks it is refused too")
	var good: Dictionary = {b["id"]: q.call(0.4, 1200), c["id"]: q.call(0.7, 200)}
	var override: Dictionary = a["s"].start("shot", _clock(100000), room, {}, good, 4000)
	check(not bool(override["ok"]) and (a["s"].current() as Dictionary).is_empty(), "shot: no caller can hand in another lead: the start is refused and nothing is held")
	# D is not an ally of A: its clock is not the starter's gate's business (it judges its own at its own join)
	var s: Dictionary = a["s"].start("shot", _clock(100000), room, {}, good)
	check(bool(s["ok"]) and s["at"] == 102000 and (s["late"] as Array).is_empty() and s["at"] == Gate.instant(100000), "shot: the allies' clocks mended, the arm goes at the gate's own instant, 2 s ahead (102000); D, not an ally, was not asked for a reading")
	var heard: Array = _deliver(a, s, 100050)
	check(bool(_answer(heard, b, "act_start")["joined"]) and bool(_answer(heard, c, "act_start")["joined"]) and not bool(_answer(heard, d, "act_start")["joined"]), "shot: B and C, which have A as an ally, join by themselves; D is asked")
	var rec_ok: bool = true
	for t: int in [100000, 101999]:
		for p: Dictionary in [a, b, c, d]:
			if p["s"].records(t):
				rec_ok = false
	check(rec_ok, "shot: nothing records before the instant, on any phone")
	# D joins by a tap: judged by its own reading, at its own join
	var bad_own: Dictionary = d["s"].join_ally(a["id"], 101000, {"ok": true, "jitter_ms": 1.8, "age_ms": 100})
	check(bool(bad_own["ok"]) and not bool(bad_own["joined"]) and (bad_own["send"] as Array).is_empty() and String(bad_own["reason"]).contains("1.8") and d["s"].phase(101000) == "offered" and d["s"].allies() == [a["id"]],
		"shot: D taps with its own clock over 1 ms of jitter: refused there, with the reason, no join is sent, A is its ally for the next act (%s)" % String(bad_own["reason"]))
	var no_own: Dictionary = d["s"].join_ally(a["id"], 101100)
	var old_own: Dictionary = d["s"].join_ally(a["id"], 101200, {"ok": true, "jitter_ms": 0.2, "age_ms": 400000})
	var unready_own: Dictionary = d["s"].join_ally(a["id"], 101300, {"ok": false, "jitter_ms": 0.2, "age_ms": 100})
	check(not bool(no_own["joined"]) and String(no_own["reason"]).contains("no clock") and not bool(old_own["joined"]) and String(old_own["reason"]).contains("minutes") and not bool(unready_own["joined"]) and String(unready_own["reason"]).contains("no clock"),
		"shot: with no reading of its own, a reading over 5 minutes old, or a clock not ready, D does not join (nothing is filled in)")
	var good_own: Dictionary = d["s"].join_ally(a["id"], 101500, {"ok": true, "jitter_ms": 0.6, "age_ms": 2000})
	check(bool(good_own["joined"]) and (good_own["send"] as Array).size() == 3, "shot: with a good reading of its own D joins, and says so")
	_deliver(d, good_own, 101550)
	check(bool(a["s"].records(102000)) and bool(b["s"].records(102000)) and bool(c["s"].records(102000)) and bool(d["s"].records(102000)), "shot: at the instant A, B, C and D record")
	check(not bool(b["s"].buzzes(102000)) and not bool(b["s"].plays(102000)), "shot: a shot is recorded, not played or buzzed")
	# the take has begun: too late to join
	var late_b: Object = Act.new(Keys.key(1), [a["id"]])
	var rl: Dictionary = late_b.hear(String(a["id"]), _msg_to(s, b["id"]), 102000)
	check(not bool(rl["ok"]) and rl["reason"] == "the take has begun", "shot: a phone that hears the start at its instant takes no part (the camera could not have bound)")
	# a phone that never got to it
	_reset()
	var a2: Dictionary = _phone(0, [_id(1)])
	var d2: Dictionary = _phone(3)
	var s2: Dictionary = a2["s"].start("shot", _clock(100000), _members([a2, d2]), {}, {_id(1): q.call(0.3, 10)})
	check(bool(s2["ok"]), "shot: control: a shot with an ally that is not in the room starts (the gate checks the allies in the room, there are none)")
	_deliver(a2, s2, 100050)
	var too_late: Dictionary = d2["s"].join_ally(a2["id"], 102500, {"ok": true, "jitter_ms": 0.1, "age_ms": 1})
	check(bool(too_late["ok"]) and not bool(too_late["joined"]) and too_late["reason"] == "the take has begun" and d2["s"].allies() == [a2["id"]] and not bool(d2["s"].records(103000)),
		"shot: D taps after the instant: A is its ally for the next, this take is not joined (%s)" % String(too_late["reason"]))
	# the frames, the spreads, the record -- on the first act again
	_reset()
	a = _phone(0, [_id(1), _id(2)], [_aid(11)])
	b = _phone(1, [_id(0)])
	c = _phone(2, [_id(0)])
	d = _phone(3)
	room = _members([a, b, c, d])
	s = a["s"].start("shot", _clock(100000), room, {}, good)
	_deliver(a, s, 100050)
	_deliver(d, d["s"].join_ally(a["id"], 101500, {"ok": true, "jitter_ms": 0.6, "age_ms": 2000}), 101550)
	# a rhythm's result is not a shot's, and a shot's is two keys and no more
	check(not bool(a["s"].report({"spread_us": 5, "covered": true, "frames": [1.0]}, 102600)["ok"]) and not bool(a["s"].report({"on_beat": true, "judged": 1}, 102600)["ok"]) and not bool(a["s"].report({"spread_us": 5, "covered": true, "at_ms": 102001.0}, 102600)["ok"]),
		"shot: a result with a frame list or a time stamp more, or a rhythm's result, is refused")
	check(Gate.result_of({"spread_ms": 1}).is_empty() and not bool(a["s"].report(Gate.result_of({"spread_ms": 1}), 102600)["ok"]), "shot: a kept frame without its coverage gives an empty answer: nothing is filled in, and nothing is reported")
	var frames: Dictionary = {}
	var starts: Array = [101100.0, 101318.0, 101487.5, 101700.0]
	var who: Array = [a, b, c, d]
	for i in 4:
		var f: Array = []
		for k in 60:
			f.append(float(starts[i]) + float(k) * (1000.0 / 30.0))
		frames[who[i]["id"]] = f
	for p: Dictionary in who:
		var kept: Dictionary = Gate.nearest(frames[p["id"]], 102000.0)
		var rep: Dictionary = p["s"].report(Gate.result_of(kept), 102500)
		check(bool(rep["ok"]), "shot: %s says its spread (%d us)" % [String(p["id"]).substr(0, 4), int(Gate.result_of(kept)["spread_us"])])
		_deliver(p, rep, 102510)
	# C leaves after the instant: it still took part
	_deliver(c, c["s"].leave(103000), 103010)
	var all4: Array = _sorted([a["id"], b["id"], c["id"], d["id"]])
	check(not (a["s"].roster() as Array).has(c["id"]) and not (b["s"].roster() as Array).has(c["id"]), "shot: control: C has left, the roster of now no longer holds it")
	var moments: Array = []
	for p: Dictionary in who:
		moments.append(Gate.moment(102000, p["s"].roster_at(102000), p["s"].results()))
	check(moments[0] == moments[1] and moments[1] == moments[2] and moments[2] == moments[3] and bool((moments[0] as Dictionary)["complete"]) and (moments[0] as Dictionary)["who"] == all4,
		"shot: the moment (who took part, the instant, each spread) is the same record on A, B, C and D, and it still names C, who left after the instant")
	var wrong: Dictionary = Gate.moment(102000, a["s"].roster(), a["s"].results())
	check(not (wrong["who"] as Array).has(c["id"]), "shot: control: the record made from the roster of now would have lost C")
	check(a["s"].roster_at(101400) == _sorted([a["id"], b["id"], c["id"]]) and a["s"].roster_at(101500) == all4 and a["s"].roster_at(null).is_empty(),
		"shot: who took part is read at the instant: D joined at 101500, so it is in the shot at 101500 and not at 101400")
	# only the spread and whether it covered: no frame, no stamp
	var shots_ok: bool = true
	for cap: Dictionary in router.capture:
		var msg: Dictionary = cap["msg"]
		if String(msg["m"]) == "act_report":
			var names: Array = (msg["result"] as Dictionary).keys()
			names.sort()
			if names != ["covered", "spread_us"]:
				shots_ok = false
	check(shots_ok, "shot: what a phone says of its frames is the two keys: no frame, no time stamp, no clip")


func _test_song_and_late_join() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2, [_id(0)])
	var d: Dictionary = _phone(3)
	var room: Array = _members([a, b, c, d])
	var s: Dictionary = a["s"].start("song", _clock(100000), room, {"track": TRACK})
	check(bool(s["ok"]) and s["at"] == 105000, "song: a song starts five seconds ahead too")
	_deliver(a, s, 100050)
	check(b["s"].current()["args"] == {"track": TRACK} and not bool(b["s"].plays(104999)) and bool(b["s"].plays(105000)) and not bool(b["s"].records(105000)) and not bool(b["s"].buzzes(105000)), "song: B plays from the instant; it names its track; it does not record or buzz")
	check(String(b["s"].report({"on_beat": true, "judged": 1}, 106000)["reason"]) == "a song reports nothing", "song: a song reports nothing")
	check(not bool(d["s"].plays(106000)), "song: D, not joined, plays nothing")
	# a late joiner lands mid-song (a song takes late joiners)
	var tap: Dictionary = d["s"].join_ally(a["id"], 120000)
	check(bool(tap["ok"]) and bool(tap["joined"]) and bool(d["s"].plays(120000)), "song: D taps 15 s into the song and joins it: it plays at once")
	_deliver(d, tap, 120050)
	check(a["s"].roster().has(d["id"]) and a["s"].roster_at(120000).has(d["id"]) and not a["s"].roster_at(110000).has(d["id"]), "song: and the others hold it as joined from 120000, not before")
	# an offer lapses
	_reset()
	a = _phone(0)
	d = _phone(3)
	var s2: Dictionary = a["s"].start("song", _clock(100000), _members([a, d]), {"track": TRACK})
	_deliver(a, s2, 100050)
	var lapsed: Dictionary = d["s"].join_ally(a["id"], 105000 + Act.OFFER_MS + 1)
	check(bool(lapsed["ok"]) and not bool(lapsed["joined"]) and lapsed["reason"] == "the offer has lapsed" and d["s"].allies() == [a["id"]], "song: a tap a minute past the instant makes an ally but joins nothing (%s)" % String(lapsed["reason"]))
	# a tap with no clock
	_reset()
	a = _phone(0)
	d = _phone(3)
	s2 = a["s"].start("song", _clock(100000), _members([a, d]), {"track": TRACK})
	_deliver(a, s2, 100050)
	var blind: Dictionary = d["s"].join_ally(a["id"], null)
	check(bool(blind["ok"]) and not bool(blind["joined"]) and blind["reason"] == Act.REASON_CLOCK and d["s"].allies() == [a["id"]], "song: a tap while the room's clock is not ready makes an ally; the act is joined when the next one comes")
	# a tap on a Hexy with no act on offer
	var other: Dictionary = d["s"].join_ally(_id(6), 100100)
	check(bool(other["ok"]) and not bool(other["joined"]) and (other["send"] as Array).is_empty() and d["s"].allies() == _sorted([a["id"], _id(6)]), "song: a tap on another Hexy's node, with no act of its on offer, only makes it an ally")
	# a phone that left this act cannot be put back in it by a tap
	var gone: Dictionary = d["s"].leave(100200)
	var back: Dictionary = d["s"].join_ally(a["id"], 100300)
	check(bool(gone["ok"]) and not bool(back["joined"]) and back["reason"] == "this phone left this act", "song: a phone that declined the act is not put back in it by a tap on the same Hexy")


func _test_end_and_cancel() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2, [_id(0)])
	var d: Dictionary = _phone(3)
	var room: Array = _members([a, b, c])
	var s: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600}, {}, -1, 3000)
	check(bool(s["ok"]), "end: a rhythm of 3 s")
	_deliver(a, s, 100050)
	check(b["s"].current()["len_ms"] == 3000 and b["s"].current()["end_at"] == 108000 and b["s"].phase(107999) == "running" and b["s"].phase(108000) == "ended" and not bool(b["s"].buzzes(108000)),
		"end: it ends by itself at its instant plus its length, on every phone")
	check(bool(b["s"].tick(108000)["ended"]) and not bool(b["s"].tick(108001)["ended"]), "end: and says so once")
	check(String(a["s"].stop(109000)["reason"]) == "the act is over", "end: a stop after the end is refused")
	# a stop whose instant is not after the start's instant cancels the act
	_reset()
	a = _phone(0)
	b = _phone(1, [_id(0)])
	c = _phone(2, [_id(0)])
	d = _phone(3)
	room = _members([a, b, c, d])
	s = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	_deliver(a, s, 100050)
	var cancel: Dictionary = b["s"].stop(101000)
	check(bool(cancel["ok"]) and b["s"].current()["cancelled"] == true and b["s"].phase(101000) == "cancelled" and not bool(b["s"].current().has("end_at")), "cancel: a stop made in the countdown (its instant, 101500, is not after the start's 105000) cancels the act at once on the phone that made it")
	_deliver(b, cancel, 101050)
	var any_play: bool = false
	for p: Dictionary in [a, b, c]:
		for t: int in [101100, 104999, 105000, 105001, 120000]:
			if p["s"].buzzes(t) or p["s"].active(t):
				any_play = true
	check(not any_play and a["s"].phase(105000) == "cancelled" and c["s"].phase(104999) == "cancelled" and a["s"].current()["cancelled"] == true, "cancel: no phone ever buzzes, and every joined phone reads the act as cancelled")
	check(c["s"].countdown(102000) == null, "cancel: and the countdown stops")
	var tk: Dictionary = c["s"].tick(105000)
	check(bool(tk["ended"]) and not bool(tk["go"]) and tk["phase"] == "cancelled" and not bool(c["s"].tick(105001)["ended"]), "cancel: C says the act is over, once, never go")
	var late_tap: Dictionary = d["s"].join_ally(a["id"], 102000)
	check(bool(late_tap["ok"]) and not bool(late_tap["joined"]) and late_tap["reason"] == "the act was cancelled" and d["s"].allies() == [a["id"]] and not bool(d["s"].buzzes(106000)),
		"cancel: D, only offered, taps after the cancel: A is its ally, the act is not joined (%s)" % String(late_tap["reason"]))
	check(String(a["s"].report({"on_beat": true, "judged": 1}, 106000)["reason"]) == "the act was cancelled", "cancel: a cancelled act takes no report")
	var next_act: Dictionary = c["s"].start("song", _clock(106000), room, {"track": TRACK})
	check(bool(next_act["ok"]) and (next_act["lost"] as Dictionary).is_empty(), "cancel: and a new act can then start: the cancelled one holds nothing")
	# the edge: a stop whose instant IS the start's cancels; one a millisecond after runs a millisecond
	for item: Array in [[104500, true], [104501, false]]:
		_reset()
		var p: Dictionary = _phone(0)
		var q: Dictionary = _phone(1, [_id(0)])
		var rm: Array = _members([p, q])
		var sp: Dictionary = p["s"].start("rhythm", _clock(100000), rm, {"period_ms": 600})
		_deliver(p, sp, 100050)
		var st: Dictionary = q["s"].stop(int(item[0]))
		_deliver(q, st, int(item[0]) + 10)
		var cancelled: bool = bool(p["s"].current()["cancelled"])
		check(cancelled == bool(item[1]) and (cancelled or (p["s"].current()["end_at"] == int(item[0]) + 500 and bool(p["s"].buzzes(105000)) and not bool(p["s"].buzzes(105001)))),
			"cancel: a stop at %d (its instant %d, the start 105000): %s" % [int(item[0]), int(item[0]) + 500, "cancels" if cancelled else "runs from 105000 to 105001"])
	# after the start: the source's 500 ms, the earliest wins
	_reset()
	var p3: Dictionary = _phone(0)
	var q3: Dictionary = _phone(1, [_id(0)])
	var r3: Dictionary = _phone(2, [_id(0)])
	var rm3: Array = _members([p3, q3, r3])
	var sp3: Dictionary = p3["s"].start("rhythm", _clock(100000), rm3, {"period_ms": 600})
	_deliver(p3, sp3, 100050)
	var s_late: Dictionary = q3["s"].stop(108000)
	var s_later: Dictionary = r3["s"].stop(108300)
	_deliver(r3, s_later, 108310)
	_deliver(q3, s_late, 108320)
	check(p3["s"].current()["end_at"] == 108500 and q3["s"].current()["end_at"] == 108500 and r3["s"].current()["end_at"] == 108500 and not bool(p3["s"].current()["cancelled"]), "end: after the start, a stop names 500 ms out and the earliest wins, whichever arrives first")


func _test_again() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2, [_id(0)])
	var room: Array = _members([a, b, c])
	var s: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	_deliver(a, s, 100050)
	# a lost report, a lost stop, a lost leave: each repaired by again()
	var rep: Dictionary = c["s"].report({"on_beat": true, "judged": 12}, 106000)
	router.put(String(c["id"]), rep)
	check(router.drop(func(row: Dictionary) -> bool: return String(row["to"]) == String(a["id"])) == 1, "again: control: C's report to A is lost on the way (B gets it)")
	router.flush(106010)
	check(not a["s"].results().has(c["id"]) and b["s"].results().has(c["id"]), "again: A does not hold C's report, B does")
	var cs: Dictionary = c["s"].again(106100)
	check(bool(cs["ok"]) and (cs["send"] as Array).size() == 4 and _kinds().filter(func(k: String) -> bool: return k == "act_report").size() == 2, "again: C says its newest message of each kind once more (its join and its report, to the two others)")
	for item: Dictionary in cs["send"]:
		check(room.has(String(item["to"])) and String(item["to"]) != String(c["id"]) and ["act_join", "act_report"].has(String((item["msg"] as Dictionary)["m"])), "again: each row is addressed to another phone of the room (%s)" % String((item["msg"] as Dictionary)["m"]))
	_deliver(c, cs, 106110)
	check(a["s"].results() == {c["id"]: {"on_beat": true, "judged": 12}} and a["s"].roster() == b["s"].roster(), "again: the lost report reaches A on the next pump, the copy B had before changes nothing")
	# a lost stop
	var stp: Dictionary = b["s"].stop(107000)
	router.put(String(b["id"]), stp)
	router.drop(func(row: Dictionary) -> bool: return String(row["to"]) == String(c["id"]))
	router.flush(107010)
	check(a["s"].current()["end_at"] == 107500 and c["s"].current().get("end_at") == null, "again: B's stop reaches A and not C, which would go on")
	check(bool(c["s"].buzzes(107600)), "again: control: C still buzzes at 107600")
	var bs: Dictionary = b["s"].again(107100)
	_deliver(b, bs, 107110)
	check(c["s"].current()["end_at"] == 107500 and not bool(c["s"].buzzes(107600)) and a["s"].current()["end_at"] == 107500, "again: B's stop is repaired: C ends at 107500 too")
	# a lost leave
	var lv: Dictionary = c["s"].leave(107200)
	router.put(String(c["id"]), lv)
	router.drop(func(row: Dictionary) -> bool: return String(row["to"]) == String(a["id"]))
	router.flush(107210)
	check(a["s"].roster().has(c["id"]) and not b["s"].roster().has(c["id"]), "again: C's leave reaches B and not A, which still counts C")
	_deliver(c, c["s"].again(107300), 107310)
	check(not a["s"].roster().has(c["id"]) and a["s"].roster() == b["s"].roster() and a["s"].results().has(c["id"]), "again: the leave is repaired on A, and the report C made before it is still kept")
	# the same copies again change nothing
	var before: Dictionary = _state_of(a["s"])
	var heard: Array = _deliver(c, c["s"].again(107400), 107410)
	var all_held: bool = true
	for h: Dictionary in heard:
		if (String(h["m"]) == "act_join" or String(h["m"]) == "act_leave" or String(h["m"]) == "act_report") and bool(h["r"]["ok"]):
			all_held = false
	check(all_held and _state_of(a["s"]) == before, "again: a copy heard again is 'already held' and changes nothing, a join after a leave included")
	# the starter says its start again; a phone that has it refuses the copy as replayed
	var sa: Dictionary = a["s"].again(107500)
	var kinds: Array = []
	for item: Dictionary in sa["send"]:
		kinds.append(String((item["msg"] as Dictionary)["m"]))
	check(kinds.has("act_start"), "again: the starter's start is among what it says again")
	var again_heard: Array = _deliver(a, sa, 107510)
	var replayed: bool = true
	for h: Dictionary in again_heard:
		if String(h["m"]) == "act_start" and String(h["r"]["reason"]) != "replayed":
			replayed = false
	check(replayed, "again: a start heard again is refused as replayed")
	# a phone that never got the start is repaired by it
	_reset()
	a = _phone(0)
	b = _phone(1, [_id(0)])
	c = _phone(2, [_id(0)])
	room = _members([a, b, c])
	s = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	router.put(String(a["id"]), s)
	router.drop(func(row: Dictionary) -> bool: return String(row["to"]) == String(b["id"]))
	router.flush(100050)
	check(b["s"].phase(100050) == "idle" and c["s"].phase(100050) == "counting", "again: control: B never got the start")
	_deliver(a, a["s"].again(100500), 100550)
	check(b["s"].phase(100550) == "counting" and a["s"].roster() == _sorted([a["id"], b["id"], c["id"]]), "again: it is given on the next pump: B joins (an ally) and all three agree")
	# a phone that left with no clock tells the room when it can
	var lv_blind: Dictionary = c["s"].leave(null)
	check(bool(lv_blind["ok"]) and (lv_blind["send"] as Array).is_empty() and c["s"].phase(100600) == "left" and not bool(c["s"].buzzes(106000)), "again: a phone with no clock still leaves at once, and plays nothing")
	check((c["s"].again(null)["send"] as Array).filter(func(i: Dictionary) -> bool: return String((i["msg"] as Dictionary)["m"]) == "act_leave").is_empty(), "again: and with still no clock there is no leave message to send")
	var told: Dictionary = c["s"].again(100700)
	_deliver(c, told, 100710)
	check(not a["s"].roster().has(c["id"]) and a["s"].roster() == b["s"].roster(), "again: with a clock the leave is made and sent, and A and B drop C")
	# nothing to say with no act, or for an offer that never said anything
	var fresh: Dictionary = _phone(3)
	check((fresh["s"].again(100000)["send"] as Array).is_empty(), "again: a phone with no act says nothing")


func _test_allies_as_data() -> void:
	_reset()
	var ids: Array = [_id(1), _id(2), _id(0)]
	var a: Object = Act.new(Keys.key(3), ids)
	check(a.allies() == _sorted(ids), "allies: given in at the start as plain data, given out sorted")
	check(JSON.parse_string(JSON.stringify(a.allies())) == a.allies(), "allies: plain data: it goes through JSON and comes back as it was")
	check(not a.set_allies(["x"]) and a.allies() == _sorted(ids), "allies: a set that holds something that is not a Hexy's id is refused, nothing changed")
	check(not a.set_allies([_id(1), a.my_id()]) and a.allies() == _sorted(ids), "allies: a phone is not its own ally")
	check(not a.set_allies([5]) and not a.set_allies([null]) and a.allies() == _sorted(ids), "allies: nor a number, nor null")
	check(a.set_allies([_id(4)]) and a.allies() == [_id(4)] and a.set_allies([]) and a.allies().is_empty(), "allies: a new set replaces the old; an empty one is none")
	check(not bool(a.join_ally("nobody", 1)["ok"]) and not bool(a.join_ally(a.my_id(), 1)["ok"]) and a.allies().is_empty(), "allies: the tap on something that is not another Hexy joins nothing")
	var first: Dictionary = a.join_ally(_id(5), 100000)
	var second: Dictionary = a.join_ally(_id(5), 100001)
	check(bool(first["ok"]) and bool(second["ok"]) and a.allies() == [_id(5)], "allies: a Hexy is an ally once, however often it is tapped")
	var detached: Array = a.allies()
	detached.append("x")
	check(a.allies() == [_id(5)], "allies: what is handed out is a copy")
	var none: Object = Act.new(null)
	check(none.my_id() == "" and not bool(none.start("song", _clock(1000), [_id(0), _id(1)], {"track": TRACK})["ok"]) and String(none.start("song", _clock(1000), [_id(0), _id(1)], {"track": TRACK})["reason"]) == "this phone holds no key", "allies: a phone with no key starts nothing")


## What may leave: the body of a message is exact and clean; the 12-number and
## 256-character limits apply to it, its signature envelope aside.
func _test_exact_args() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1, [_id(0)])
	var room: Array = _members([a, b, _phone(2)])
	var shaped: Array = [
		[_start_fields(a["id"], "6".repeat(32), "song", 105000, 100000, room, {"track": TRACK}), true, "a song with its track"],
		[_start_fields(a["id"], "7".repeat(32), "rhythm", 105000, 100000, room, {"period_ms": 600}), true, "a rhythm with its period"],
		[_start_fields(a["id"], "8".repeat(32), "shot", 102000, 100000, room, {}), true, "a shot with nothing"],
	]
	for item: Array in shaped:
		check(Act.message_error(_forge(Keys.key(0), item[0])) == "", "exact: %s is well made and well signed" % String(item[2]))
	var song_len: Dictionary = _start_fields(a["id"], "6".repeat(32), "song", 105000, 100000, room, {"track": TRACK})
	song_len["len_ms"] = 180000
	check(Act.message_error(_forge(Keys.key(0), song_len)) == "", "exact: a song's length in ms is a field of the start, not an arg")
	# a text longer than 256 or a list of more than 12 numbers is no body of an act
	var body_ok: Dictionary = {"m": "act_join", "v": 2, "by": a["id"], "act": "6".repeat(32), "t": 100000, "c": 2}
	check(Clean.is_clean(body_ok), "exact: control: a join's body is clean")
	check(Act.message_error(_forge(Keys.key(0), _start_fields(a["id"], "9".repeat(32), "song", 105000, 100000, room, {"track": "a".repeat(300)}))) == "not an act message", "exact: a 300-character track is no start")
	# the signed envelope is longer than 256 characters and is not what Clean looks at
	var made: Dictionary = _forge(Keys.key(0), _start_fields(a["id"], "6".repeat(32), "song", 105000, 100000, room, {"track": TRACK}))
	check(String(made["pk"]).length() > Clean.MAX_TEXT and String(made["sg"]).length() > Clean.MAX_TEXT and not Clean.is_clean(made), "exact: control: the envelope (pk, sg) is longer than 256 characters, so Clean on the whole message would refuse it")
	var rb: Dictionary = b["s"].hear(String(a["id"]), made, 100100)
	check(bool(rb["ok"]) and bool(rb["joined"]), "exact: and the act's own check is on the body, so the signed message is taken")
	_reset()
	var a3: Dictionary = _phone(0)
	var b3: Dictionary = _phone(1, [_id(0)])
	var c3: Dictionary = _phone(2, [_id(0)])
	var sent: Dictionary = a3["s"].start("rhythm", _clock(100000), _members([a3, b3, c3]), {"period_ms": 600})
	_deliver(a3, sent, 100050)
	_deliver(b3, b3["s"].report({"on_beat": true, "judged": 12}, 106000), 106010)
	check(router.capture.size() >= 8, "exact: control: the exchange put %d messages on the wire" % router.capture.size())
	# what the session sends is clean in body, at the limits
	var bodies_ok: bool = true
	for cap: Dictionary in router.capture:
		var body: Dictionary = (cap["msg"] as Dictionary).duplicate(true)
		body.erase("pk")
		body.erase("sg")
		if not Clean.is_clean(body):
			bodies_ok = false
	check(bodies_ok, "exact: every message sent in this test had a clean body")


func _test_source() -> void:
	var text: String = FileAccess.get_file_as_string(SRC)
	check(text != "" and not text.contains("res://scripts/logic/q6") and not text.contains("res://scripts/integration") and not text.contains("res://ui"),
		"source: the file loads nothing from the q6 folder, the shell or the ui")
	var re: RegEx = RegEx.new()
	re.compile("res://[A-Za-z0-9_./]+")
	var loaded: Array = []
	for m: RegExMatch in re.search_all(text):
		var path: String = m.get_string()
		if not loaded.has(path):
			loaded.append(path)
	loaded.sort()
	check(loaded == ["res://scripts/logic/journal/tangle.gd", "res://scripts/logic/mesh/beat.gd", "res://scripts/logic/mesh/clean.gd", "res://scripts/logic/mesh/shot_gate.gd"],
		"source: it loads the wallet's signing, and beat, shot gate and boundary check of this folder, nothing else %s" % str(loaded))
	var clockless: bool = true
	for call: String in ["Time.", "OS.", "Clock", "randi", "randf", "FileAccess", "DirAccess", "await", "Timer", "Input."]:
		if text.contains(call):
			clockless = false
	check(clockless, "source: no system time, no clock, no file, no timer, no randomness but the key's own (the act id's default)")
	check(text.contains("generate_random_bytes") and text.count("generate_random_bytes") == 1 and text.contains("_ids.is_valid()"), "source: the one random source is the act id's default, behind the handed-in source")
