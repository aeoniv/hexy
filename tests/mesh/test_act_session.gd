extends SceneTree
## Step B11, slices 3 to 5 (the pure half the three acts share): scripts/logic/
## mesh/act_session.gd -- the acts of a room, with stand-in phones (one instance
## each, its own test key, passing {to, msg} rows to each other through a small
## router that can drop, delay, shuffle and re-deliver, every message through a
## JSON round trip, a capture of every message put on the wire). Act ids are
## handed in (the constructor's source of ids), so the order of two starts is
## tested with fixed ids, not chance.
##
## Gates of B11 held here: a phone that did not join, or left with one tap, plays
## and records nothing; nothing plays or records before the starter's tap and the
## countdown; an ally that joined once joins the next act by itself, with no tap;
## a start is refused while the room's clock is not ready; a forged or unsigned
## start changes nothing; only a result leaves a phone for a rhythm; every phone
## that takes a shot passed its own clock gate.
##
## The third round (sa1c) changes the shape and proves it by a property: hearing
## only adds a valid message to the held set; one pure function of the held set
## and the instant gives every reader's answer. _test_convergence runs 200 seeded
## scripts of three to five phones and delivers each script's messages in two
## seeded orders with duplicates: every reader is equal on every phone, at three
## instants. The three counterexamples of the second check each have a case with
## its numbers.
##
## The fourth round (sa1d): no eviction by arrival (the bound is two signed
## counters: _test_live_starts), an act is its id and its starter
## (_test_key_binding), again() repairs every act (_test_again_every_act), and the
## property has a second form on a FROZEN CORPUS: run 1 is recorded (every message
## any phone made, and each hearing of it with its instant); run 2 is fresh
## phones with the same keys that make nothing and hear the corpus, each in its
## own seeded order with duplicates (_replay): every reader equal to run 1's.

const Act := preload("res://scripts/logic/mesh/act_session.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")
const Beat := preload("res://scripts/logic/mesh/beat.gd")
const Gate := preload("res://scripts/logic/mesh/shot_gate.gd")
const Clean := preload("res://scripts/logic/mesh/clean.gd")
const RoomClock := preload("res://scripts/logic/mesh/room_clock.gd")
const Tangle := preload("res://scripts/logic/journal/tangle.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const SRC := "res://scripts/logic/mesh/act_session.gd"

## Keys a message of an act may carry, at any depth (everything else is a leak).
const WIRE_KEYS: Array[String] = ["m", "v", "by", "act", "of", "n", "kind", "at", "t", "c", "members", "args", "len_ms", "pk", "sg",
	"result", "on_beat", "judged", "spread_us", "covered", "period_ms", "track"]
## Names a motion stream or a position would be carried under.
const MOTION_NAMES: Array[String] = ["step", "accel", "gyro", "position", "velocity", "motion", "stream", "times", "sample"]
const TRACK := "ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12"
## This phone's own reading of the room's clock: good, and over 1 ms of jitter.
const OWN_OK: Dictionary = {"ok": true, "jitter_ms": 0.4, "age_ms": 1000}
const OWN_BAD: Dictionary = {"ok": true, "jitter_ms": 1.8, "age_ms": 1000}
## The three instants every reader is compared at in the convergence property:
## before any act can go, while acts run, after they have all ended.
const INSTANTS: Array = [101500, 108000, 135000]
const SCRIPTS: int = 200


## The small router: rows {n, from, to, msg} waiting to be heard. It can deliver
## one, deliver all, drop rows, shuffle them (a fixed seed), and deliver a row
## again. What a phone answers goes on the wire too. `nows`: a phone's own
## instant of the room's clock where it is not the one handed in (null: no clock).
class Router extends RefCounted:
	var phones: Dictionary = {}
	var queue: Array = []
	var capture: Array = []
	var heard: Array = []
	var nows: Dictionary = {}
	var _n: int = 0

	func put(from_id: String, result: Dictionary) -> Array:
		var rows: Array = []
		for item: Dictionary in result["send"]:
			rows.append(_enqueue(from_id, String(item["to"]), item["msg"]))
		return rows

	func _enqueue(from_id: String, to_id: String, msg: Dictionary) -> Dictionary:
		_n += 1
		var row: Dictionary = {"n": _n, "from": from_id, "to": to_id, "msg": JSON.parse_string(JSON.stringify(msg))}
		capture.append({"from": from_id, "to": to_id, "msg": msg.duplicate(true)})
		queue.append(row)
		return row

	## The same row once more, to be delivered later.
	func requeue(row: Dictionary) -> void:
		_n += 1
		queue.append({"n": _n, "from": row["from"], "to": row["to"], "msg": (row["msg"] as Dictionary).duplicate(true)})

	func deliver(row: Dictionary, now: Variant) -> Dictionary:
		for i in queue.size():
			if int((queue[i] as Dictionary)["n"]) == int(row["n"]):
				queue.remove_at(i)
				break
		return redeliver(row, now)

	## Heard again (or for the first time), the row staying where it is.
	func redeliver(row: Dictionary, now: Variant) -> Dictionary:
		var dst: Dictionary = phones[String(row["to"])]
		var at: Variant = nows[String(dst["id"])] if nows.has(String(dst["id"])) else now
		var r: Dictionary = dst["s"].hear(String(row["from"]), (row["msg"] as Dictionary).duplicate(true), at, dst.get("own", {}))
		heard.append({"by": dst["id"], "m": String((row["msg"] as Dictionary)["m"]), "from": String(row["from"]), "r": r, "at": at, "msg": (row["msg"] as Dictionary).duplicate(true)})
		put(String(dst["id"]), r)
		return r

	func flush(now: Variant) -> void:
		while not queue.is_empty():
			deliver(queue[0], now)

	## Delivers in an order the generator `rng` picks, and now and then a row a
	## second time (at most as many as there were rows to begin with).
	func flush_random(rng: RandomNumberGenerator, now: Variant) -> void:
		var budget: int = queue.size()
		while not queue.is_empty():
			var row: Dictionary = queue[rng.randi() % queue.size()]
			deliver(row, now)
			if budget > 0 and rng.randf() < 0.3:
				budget -= 1
				requeue(row)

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
var failed: Array = []
var checks: int = 0
var phones: Dictionary = {}
var router: Router = Router.new()


func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		failed.append(label)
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
	_test_cancel_and_competing()
	_test_consent()
	_test_one_stop()
	_test_counter_bound()
	_test_live_starts()
	_test_key_binding()
	_test_start_size()
	_test_shot_gates()
	_test_shot_record()
	_test_leave_without_clock()
	_test_song_and_late_join()
	_test_end_and_cancel()
	_test_again()
	_test_again_every_act()
	_test_allies_as_data()
	_test_exact_args()
	_test_convergence()
	_test_source()
	for label: String in failed:
		print("FAILED AGAIN: ", label)
	print("--- %d checks, %d failed, %d ms ---" % [checks, failures, Time.get_ticks_msec()])
	quit(1 if failures > 0 else 0)


# -- the stand-in phones --------------------------------------------------------

## A fixed act id: 32 hex characters, the smaller number the smaller id.
func _aid(n: int) -> String:
	return "%032x" % n


## A phone: its own test key (0..7), the allies it already has (ids), the act ids
## it will make, in order (none given: "<key number><counter>", fixed and
## distinct), the reading of its own clock it judges itself by (a shot).
func _phone(key_index: int, ally_ids: Array = [], act_ids: Array = [], own: Dictionary = OWN_OK) -> Dictionary:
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
	var p: Dictionary = {"id": id, "key": k, "s": Act.new(k, ally_ids, source), "own": own}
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
	if String(m.get("m", "")) != "act_start" and not m.has("of"):
		m["of"] = _starter_of(String(m.get("act", "")), String(m.get("by", "")))
	m["pk"] = Tangle.public_of(key)
	var sig: PackedByteArray = Crypto.new().sign(HashingContext.HASH_SHA256, Act._digest(m), key)
	m["sg"] = Marshalls.raw_to_base64(sig)
	return JSON.parse_string(JSON.stringify(m))


## The starter of act id `act` among the phones made so far (the first whose
## held set has it), `fallback` when none holds it: a hand-made join or stop names
## the act by its id and this starter ("of"), as a phone's own would.
func _starter_of(act: String, fallback: String) -> String:
	for id: String in phones:
		for key: String in (phones[id]["s"] as Object)._held:
			if key.begins_with(act + ":"):
				return key.substr(act.length() + 1)
	return fallback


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
	return {"m": "act_start", "v": 2, "by": by_id, "act": act, "kind": kind, "at": at, "t": t, "c": 1, "n": 1, "members": members, "args": args}


## What a receiver reads of the act it holds, as one comparable value.
func _state_of(s: Object) -> Dictionary:
	var cur: Dictionary = s.current()
	return {"roster": s.roster(), "results": s.results(), "end_at": cur.get("end_at", null), "cancelled": cur.get("cancelled", null)}


## Every reader of a phone at the three instants: what the property compares.
func _readers(s: Object) -> Dictionary:
	var out: Dictionary = {"held": s.held_keys()}
	for t: int in INSTANTS:
		var f: float = float(t)
		out["phase%d" % t] = s.phase(f)
		out["countdown%d" % t] = s.countdown(f)
		out["active%d" % t] = [s.active(f), s.plays(f), s.records(f), s.buzzes(f)]
		out["current%d" % t] = s.current(f)
		out["roster%d" % t] = s.roster(f)
		out["roster_at%d" % t] = s.roster_at(103000.0, f)
		out["results%d" % t] = s.results(f)
		out["lost%d" % t] = s.lost(f)
	return out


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
	check(Clean.is_clean(msg), "control: the signed message passes the boundary check whole, its envelope included (pk 392, sg 344 characters)")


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
		if bool(a["s"].start(String(item[0]), _clock(100000), room, item[1], OWN_OK)["ok"]):
			let_through += 1
	check(let_through == 0, "start: arguments are exact per kind: an unknown key, a birth key, a frame key, a track that is not 64 lower-case hex, a shot with any arg: all refused (%d of %d let through)" % [let_through, odd_args.size()])
	check(a["s"].start("song", _clock(100000), room, {"track": TRACK}, {}, 999)["ok"] == false and a["s"].start("song", _clock(100000), room, {"track": TRACK}, {}, 6001)["ok"] == false,
		"start: a countdown under 1 s or over 6 s (the receivers' 7 s wall less a second) is refused")
	var override: Dictionary = a["s"].start("shot", _clock(100000), room, {}, OWN_OK, 5000)
	check(not bool(override["ok"]) and String(override["reason"]).contains("gate's own") and not bool(a["s"].start("shot", _clock(100000), room, {}, OWN_OK, Gate.ARM_LEAD_MS)["ok"]),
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
		if not Clean.is_clean(msg):
			allowed = false
	check(reports == 6 and only, "flow: every report on the wire (6) holds on_beat and judged and nothing else")
	check(no_motion and allowed, "flow: no message holds a key outside the act's own, none named a step, an acceleration, a position, a stream; every one passes the boundary check whole")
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
			and (fresh["s"].current() as Dictionary).is_empty() and fresh["s"].phase(100100) == "idle" and (fresh["s"].held_keys() as Array).is_empty(),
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
	var natural: int = 105000 + Act.MAX_LEN_MS
	# a join, leave, stop or report from a phone that is not in the act's room is
	# held (a start may still come that names it) and means nothing
	for item: Array in [
		[{"m": "act_join", "v": 2, "by": e["id"], "act": act, "t": 106000, "c": 1}, "a join"],
		[{"m": "act_leave", "v": 2, "by": e["id"], "act": act, "t": 106000, "c": 1}, "a leave"],
		[{"m": "act_stop", "v": 2, "by": e["id"], "act": act, "t": 106000, "c": 1, "at": 106500}, "a stop"],
		[{"m": "act_report", "v": 2, "by": e["id"], "act": act, "t": 106000, "c": 1, "result": {"on_beat": true, "judged": 9}}, "a report"],
	]:
		var fresh: Object = Act.new(Keys.key(1), [a["id"]])
		fresh.hear(a["id"], _msg_to(s, b["id"]), 100050)
		var r: Dictionary = fresh.hear(String(e["id"]), _forge(Keys.key(4), item[0]), 106000)
		check(fresh.roster() == _sorted([a["id"], b["id"]]), "member: %s from a phone not in the room: the roster is as it was" % String(item[1]))
		check(fresh.results().is_empty() and fresh.current()["end_at"] == natural and not bool(fresh.current()["cancelled"]), "member: and it keeps nothing, ends nothing (%s)" % String(r["reason"]))
	# a member that has not joined: its messages are held, and mean nothing
	var stop_d: Dictionary = b["s"].hear(String(d["id"]), _forge(Keys.key(3), {"m": "act_stop", "v": 2, "by": d["id"], "act": act, "t": 106000, "c": 2, "at": 106500}), 106000)
	var report_d: Dictionary = b["s"].hear(String(d["id"]), _forge(Keys.key(3), {"m": "act_report", "v": 2, "by": d["id"], "act": act, "t": 106000, "c": 3, "result": {"on_beat": true, "judged": 9}}), 106000)
	var leave_d: Dictionary = b["s"].hear(String(d["id"]), _forge(Keys.key(3), {"m": "act_leave", "v": 2, "by": d["id"], "act": act, "t": 106000, "c": 4}), 106000)
	check(bool(stop_d["ok"]) and bool(report_d["ok"]) and bool(leave_d["ok"]) and not report_d.has("kept"), "member: a stop, a report and a leave from a room member who has not joined are held (a join may still come before them)")
	check(b["s"].current()["end_at"] == natural and not bool(b["s"].current()["cancelled"]) and b["s"].results().is_empty() and b["s"].roster() == all3, "member: but they end nothing, keep nothing and remove no one")
	var join_d: Dictionary = b["s"].hear(String(d["id"]), _forge(Keys.key(3), {"m": "act_join", "v": 2, "by": d["id"], "act": act, "t": 105500, "c": 1}), 106000)
	check(bool(join_d["ok"]) and b["s"].roster() == all3 and b["s"].current()["end_at"] == 106500 and b["s"].results().has(d["id"]),
		"member: when D's join (counter 1) comes after them, its stop (2) and report (3) count, being sent while joined; its leave (4) is the newest, so D is not in the roster")
	# another act's number: held, but it belongs to an act this phone has not heard of
	var other: Dictionary = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_join", "v": 2, "by": c["id"], "act": "9".repeat(32), "t": 106000, "c": 5}), 106000)
	check(bool(other["ok"]) and b["s"].current()["act"] == act and b["s"].roster() == all3, "member: a join for an act whose start has not come is held and changes nothing of the act on this phone")
	# a stop names an instant 500 ms out, no other
	var bad_stop: Dictionary = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_stop", "v": 2, "by": c["id"], "act": act, "t": 106000, "c": 7, "at": 107000}), 106000)
	check(not bool(bad_stop["ok"]) and bad_stop["reason"] == "not an act message", "member: a stop whose instant is not 500 ms after the sender's is no message of the act")
	# the starter's number 1 is its start
	var as_start: Dictionary = b["s"].hear(String(a["id"]), _forge(Keys.key(0), {"m": "act_join", "v": 2, "by": a["id"], "act": act, "t": 106000, "c": 1}), 106000)
	check(not bool(as_start["ok"]) and as_start["reason"] == "already held" and b["s"].roster() == all3 and b["s"].current()["act"] == act, "member: the starter's own join with counter 1 never displaces its start (a start stays before anything else): the act is as it was")
	# a message from the future by more than 7 s is not valid
	var future: Dictionary = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_join", "v": 2, "by": c["id"], "act": act, "t": 113001, "c": 6}), 106000)
	var edge: Dictionary = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_join", "v": 2, "by": c["id"], "act": act, "t": 113000, "c": 6}), 106000)
	check(not bool(future["ok"]) and future["reason"] == "not on a clock this room shares" and bool(edge["ok"]), "member: a message that names an instant more than 7000 ms ahead of the room's now is not valid; 7000 is")
	# a report changed after signing is forged
	var rep: Dictionary = c["s"].report({"on_beat": true, "judged": 12}, 106000)
	var wire: Dictionary = _wire((rep["send"] as Array)[0]["msg"])
	wire["result"]["judged"] = 40
	var forged: Dictionary = b["s"].hear(String(c["id"]), wire, 106000)
	check(not bool(forged["ok"]) and forged["reason"] == "forged" and not b["s"].results().has(c["id"]), "member: a result changed after signing is forged; nothing is kept")
	var steps: Dictionary = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_report", "v": 2, "by": c["id"], "act": act, "t": 106000, "c": 8, "result": {"on_beat": true, "judged": 9, "steps": 4}}), 106000)
	check(bool(steps["ok"]) and not b["s"].results().has(c["id"]), "member: a properly signed report with a key more than the result's two is held (it is a message of the act) and never kept: a result is exactly two keys")
	var nested: Dictionary = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_report", "v": 2, "by": c["id"], "act": act, "t": 106000, "c": 9, "result": {"on_beat": true, "judged": [100010, 100620]}}), 106000)
	check(not bool(nested["ok"]) and not b["s"].results().has(c["id"]), "member: and one that carries step times where a count belongs is no message of the act")
	var good: Dictionary = b["s"].hear(String(c["id"]), _wire((rep["send"] as Array)[0]["msg"]), 106000)
	var twice: Dictionary = b["s"].hear(String(c["id"]), _wire((rep["send"] as Array)[0]["msg"]), 106001)
	check(bool(good["ok"]) and good["lost"].is_empty() and b["s"].results().get(c["id"]) == {"on_beat": true, "judged": 12} and not bool(twice["ok"]) and twice["reason"] == "already held",
		"member: the genuine report is kept, a copy of it changes nothing")
	# two messages of one sender with one counter: the smaller signature stays, whichever came first
	var one: Dictionary = _forge(Keys.key(2), {"m": "act_report", "v": 2, "by": c["id"], "act": act, "t": 106100, "c": 10, "result": {"on_beat": true, "judged": 3}})
	var two: Dictionary = _forge(Keys.key(2), {"m": "act_report", "v": 2, "by": c["id"], "act": act, "t": 106100, "c": 10, "result": {"on_beat": false, "judged": 3}})
	var first_order: Object = Act.new(Keys.key(1), [a["id"]])
	var second_order: Object = Act.new(Keys.key(1), [a["id"]])
	for r: Object in [first_order, second_order]:
		r.hear(a["id"], _msg_to(s, b["id"]), 100050)
		r.hear(c["id"], _forge(Keys.key(2), {"m": "act_join", "v": 2, "by": c["id"], "act": act, "t": 100060, "c": 1}), 100060)
	first_order.hear(c["id"], one, 106200)
	first_order.hear(c["id"], two, 106200)
	second_order.hear(c["id"], two, 106200)
	second_order.hear(c["id"], one, 106200)
	check(first_order.held_keys() == second_order.held_keys() and first_order.results() == second_order.results() and first_order.results().has(c["id"]),
		"member: two different messages with one sender and one counter leave the same held set in either order")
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
		if not (rcv.results() as Dictionary).is_empty() or rcv.current()["end_at"] != 105000 + Act.MAX_LEN_MS or not (rcv.roster() as Array).has(b["id"]):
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
	# a member message that comes BEFORE its start is held, and counts once the start has come
	var early_ok: bool = true
	for perm: Array in _permutations(["start", "join", "report"]):
		var rcv: Object = Act.new(Keys.key(2), [a["id"]])
		for kind: String in perm:
			if kind == "start":
				rcv.hear(a["id"], start_wire, 100050)
			else:
				rcv.hear(b["id"], msgs[kind], 108100)
		if (rcv.roster() as Array) != _sorted([a["id"], r_id, b["id"]]) or not (rcv.results() as Dictionary).has(b["id"]):
			early_ok = false
	check(early_ok, "order: B's join and report heard before A's start, between or after it, give the same roster and results")
	# the router drops, delays and shuffles: whatever order the rows come in, the phones agree
	var ids_seen: Array = []
	for seed_value: int in [1, 2, 3, 4, 5, 6]:
		_reset()
		var pa: Dictionary = _phone(0, [], [_aid(1)])
		var pb: Dictionary = _phone(1, [pa["id"]])
		var pc: Dictionary = _phone(2, [pa["id"]])
		var rm: Array = _members([pa, pb, pc])
		var st: Dictionary = pa["s"].start("rhythm", _clock(100000), rm, {"period_ms": 600})
		_deliver(pa, st, 100050)
		router.put(String(pb["id"]), pb["s"].report({"on_beat": true, "judged": 7}, 106000))
		router.put(String(pc["id"]), pc["s"].report({"on_beat": false, "judged": 9}, 106000))
		router.put(String(pc["id"]), pc["s"].leave(106500))
		router.put(String(pb["id"]), pb["s"].stop(107000))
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
	check(bool(first["ok"]) and not bool(second["ok"]) and second["reason"] == "already held" and b["s"].current()["act"] == s["act"], "replay: the same start heard twice changes nothing the second time, the act is the first")
	# an act id is remembered as long as the act is held; no count, and a start is refused by time
	check(not (b["s"].get_script() as GDScript).get_script_constant_map().has("SEEN_MAX") and b["s"]._held.has(Act.key_of(String(s["act"]), String(a["id"]))), "replay: the act is held with its messages; there is no fixed count of acts remembered")
	var late: Dictionary = b["s"].hear(String(a["id"]), msg, 110001)
	check(not bool(late["ok"]) and late["reason"] == "stale", "replay: once its instant is more than 5 s past, a copy of the start is refused by time (%s)" % String(late["reason"]))
	# the room's clock: a phone that cannot read it hears nothing
	_reset()
	a = _phone(0)
	b = _phone(1, [_id(0)])
	c = _phone(2)
	s = a["s"].start("rhythm", _clock(100000), _members([a, b, c]), {"period_ms": 600})
	msg = _msg_to(s, b["id"])
	var blind: Dictionary = b["s"].hear(String(a["id"]), msg, null)
	check(not bool(blind["ok"]) and blind["reason"] == Act.REASON_CLOCK and (b["s"].current() as Dictionary).is_empty() and (b["s"].held_keys() as Array).is_empty(), "time: a phone whose room clock is not ready hears nothing, and holds nothing")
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
	# an act is forgotten KEEP_AFTER_MS after its end, and its messages with it
	_reset()
	a = _phone(0)
	b = _phone(1, [_id(0)])
	s = a["s"].start("rhythm", _clock(100000), _members([a, b]), {"period_ms": 600}, {}, -1, 3000)
	_deliver(a, s, 100050)
	check(b["s"].current(108000)["act"] == s["act"] and not (b["s"].held_keys() as Array).is_empty(), "memory: B holds the act at its end (108000)")
	b["s"].tick(119000)
	check(not (b["s"].current(119000) as Dictionary).is_empty() and (b["s"].current(119001) as Dictionary).is_empty(), "memory: ... and for 11 s after it (until 119000)")
	b["s"].hear(a["id"], _wire((s["send"] as Array)[0]["msg"]), 119001)
	check((b["s"].held_keys() as Array).is_empty() and (b["s"].current(119001) as Dictionary).is_empty() and b["s"].phase(119001) == "idle", "memory: then the act and its messages are forgotten, and a copy of its start is refused by time")


func _test_busy() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2, [_id(0)])
	var room: Array = _members([a, b, c])
	var s: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	_deliver(a, s, 100050)
	# an act that outranks it, and would still be on, holds the room
	var again_a: Dictionary = a["s"].start("song", _clock(101000), room, {"track": TRACK})
	var again_b: Dictionary = b["s"].start("rhythm", _clock(101000), room, {"period_ms": 600})
	check(not bool(again_a["ok"]) and again_a["reason"] == Act.REASON_BUSY and not bool(again_b["ok"]) and again_b["reason"] == Act.REASON_BUSY, "busy: a phone that reads an act as on, counting or running, cannot start a later one")
	check(not bool(a["s"].start("song", _clock(106000), room, {"track": TRACK})["ok"]), "busy: nor while it is running")
	check((a["s"].current()["act"] == s["act"]) and (b["s"].current()["act"] == s["act"]), "busy: and the act held is the same")
	# a start that comes while the act runs is lost to it, on every phone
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
	check(p["s"].current(106050)["act"] == sp["act"] and q["s"].current(106050)["act"] == sp["act"] and bool(p["s"].buzzes(106050)) and (p["s"].lost(106050) as Array).size() == 1 and p["s"].lost(106050)[0]["act"] == intruder["act"],
		"busy: a start that comes while an act is running is lost to it on the phones in it (%d answers)" % heard.size())
	var rr: Dictionary = r["s"].start("song", _clock(106100), rm, {"track": TRACK})
	check(not bool(rr["ok"]) and rr["reason"] == Act.REASON_BUSY, "busy: and R, holding its own act, cannot start a later one over it")
	# an offer holds the room too: a phone that was offered an act, and has not joined it, cannot start a later one over it
	_reset()
	var o1: Dictionary = _phone(0)
	var o2: Dictionary = _phone(1)
	var orm: Array = _members([o1, o2])
	_deliver(o1, o1["s"].start("rhythm", _clock(100000), orm, {"period_ms": 600}), 100050)
	check(o2["s"].phase(100050) == "offered" and String(o2["s"].start("song", _clock(100100), orm, {"track": TRACK})["reason"]) == Act.REASON_BUSY, "busy: O2, offered O1's act, cannot start a later one over it")
	# an act that is over holds nothing: one that begins after its end does not compete
	_reset()
	var f1: Dictionary = _phone(0)
	var f2: Dictionary = _phone(1, [_id(0)])
	var frm: Array = _members([f1, f2])
	_deliver(f1, f1["s"].start("rhythm", _clock(100000), frm, {"period_ms": 600}, {}, -1, 3000), 100050)
	check(not bool(f2["s"].start("song", _clock(107000), frm, {"track": TRACK})["ok"]), "busy: while the first still runs (until 108000) a later start is refused")
	var after_end: Dictionary = f2["s"].start("song", _clock(108000), frm, {"track": TRACK})
	check(bool(after_end["ok"]) and (after_end["lost"] as Dictionary).is_empty(), "busy: once its end has come, a start is taken, and nothing is lost")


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
			for i: int in order:
				router.deliver(rows[i], 100100)
			router.flush(100100)
			var winner_id: String = String(cfg["q_id"]) if String(cfg["winner"]) == "q" else String(cfg["p_id"])
			var loser_id: String = String(cfg["p_id"]) if String(cfg["winner"]) == "q" else String(cfg["q_id"])
			var acts: Array = [p["s"].current(100100)["act"], q["s"].current(100100)["act"], r["s"].current(100100)["act"]]
			if acts[0] == winner_id and acts[1] == winner_id and acts[2] == winner_id:
				one_act += 1
			var loser: Dictionary = p if String(cfg["winner"]) == "q" else q
			var winner: Dictionary = q if String(cfg["winner"]) == "q" else p
			var told: bool = false
			for h: Dictionary in router.heard:
				if String(h["by"]) == String(loser["id"]) and not (h["r"]["lost"] as Dictionary).is_empty():
					told = (h["r"]["lost"] as Dictionary) == {"act": loser_id, "by": loser["id"], "to": winner_id, "to_by": winner["id"], "reason": Act.REASON_LOST}
			if told and (loser["s"].lost(100100) as Array).size() == 1:
				lost_told += 1
			var states: Array = [p["s"].current(100100)["state"], q["s"].current(100100)["state"], r["s"].current(100100)["state"]]
			if allied:
				if states == ["joined", "joined", "joined"] and p["s"].roster(100100) == _sorted([p["id"], q["id"], r["id"]]):
					joined_ok += 1
			else:
				# nobody agreed to the winner but its starter: the others hold it as an offer
				var want_states: Array = ["offered", "joined", "offered"] if String(cfg["winner"]) == "q" else ["joined", "offered", "offered"]
				if states == want_states and winner["s"].roster(100100) == [winner["id"]]:
					joined_ok += 1
		check(one_act == 24, "competing (%s): in all 24 arrival orders of the four starts, all three phones read the one winner's act: %d of 24" % [String(cfg["name"]), one_act])
		check(lost_told == 24, "competing (%s): and the phone whose own act lost reads it as lost, with the winner named, in every order: %d of 24" % [String(cfg["name"]), lost_told])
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
		check(p2["s"].current(106000)["act"] == _aid(4) and q2["s"].current(106000)["act"] == _aid(4) and bool(p2["s"].buzzes(106000)) and bool(q2["s"].buzzes(106000)),
			"running: two phones already running their own acts, hearing each other's start in order %s, both end in the earlier one (P's)" % str(order))
	# a song against a shot, the shot's instant the earlier: the same order, the same winner
	for order: Array in [[0, 1], [1, 0]]:
		_reset()
		var sp3: Dictionary = _phone(0, [_id(1)], [_aid(6)], OWN_OK)
		var sq3: Dictionary = _phone(1, [_id(0)], [_aid(7)], OWN_OK)
		var rm3: Array = _members([sp3, sq3, _phone(2)])
		var song: Dictionary = sp3["s"].start("song", _clock(100000), rm3, {"track": TRACK})
		var shot: Dictionary = sq3["s"].start("shot", _clock(101500), rm3, {}, OWN_OK)
		var rows3: Array = []
		rows3.append(router.put(String(sp3["id"]), {"send": [(song["send"] as Array).filter(func(i: Dictionary) -> bool: return String(i["to"]) == String(sq3["id"]))[0]]})[0])
		rows3.append(router.put(String(sq3["id"]), {"send": [(shot["send"] as Array).filter(func(i: Dictionary) -> bool: return String(i["to"]) == String(sp3["id"]))[0]]})[0])
		for i: int in order:
			router.deliver(rows3[i], 101600)
		router.flush(101600)
		check(song["at"] == 105000 and shot["at"] == 103500 and sp3["s"].current(101600)["act"] == _aid(7) and sq3["s"].current(101600)["act"] == _aid(7) and bool(sp3["s"].records(103600)) and bool(sq3["s"].records(103600)),
			"competing: a song (instant 105000) and a shot (103500) in order %s: the shot wins on both, and both ally phones, having passed their own gate, record it" % str(order))


## The second check's third counterexample: X outranks Y; one receiver hears X,
## the cancel of X, then Y; another hears Y, X, then the cancel. Y is lost on both
## when its life overlapped X's, and is not when it began after X's end.
func _test_cancel_and_competing() -> void:
	_reset()
	var p: Dictionary = _phone(0, [], [_aid(10)])
	var q: Dictionary = _phone(1, [], [_aid(20)])
	var q2: Dictionary = _phone(3, [], [_aid(30)])
	var rid: String = _id(2)
	var room: Array = _sorted([p["id"], q["id"], q2["id"], rid])
	var x: Dictionary = p["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	var y: Dictionary = q["s"].start("rhythm", _clock(100800), room, {"period_ms": 600})
	var y2: Dictionary = q2["s"].start("rhythm", _clock(101600), room, {"period_ms": 600})
	var cx: Dictionary = p["s"].stop(101000)
	check(x["at"] == 105000 and y["at"] == 105800 and y2["at"] == 106600 and bool(cx["ok"]) and cx["at"] == 101500 and p["s"].current()["cancelled"] == true,
		"cancel: X (made at 100000, instant 105000) outranks Y (100800, 105800) and Y2 (101600, 106600); P cancels X at 101000, naming 101500")
	var mx: Dictionary = _msg_to(x, rid)
	var my: Dictionary = _msg_to(y, rid)
	var my2: Dictionary = _msg_to(y2, rid)
	var mc: Dictionary = _msg_to(cx, rid)
	# Y's life (from 100800) overlaps X's (to 101500)
	var r1: Object = Act.new(Keys.key(2), [p["id"], q["id"], q2["id"]])
	var r2: Object = Act.new(Keys.key(2), [p["id"], q["id"], q2["id"]])
	for step: Array in [[p, mx], [p, mc], [q, my]]:
		r1.hear(String(step[0]["id"]), step[1], 102000)
	for step: Array in [[q, my], [p, mx], [p, mc]]:
		r2.hear(String(step[0]["id"]), step[1], 102000)
	var same: bool = true
	for t: int in INSTANTS:
		if _readers(r1)["current%d" % t] != _readers(r2)["current%d" % t]:
			same = false
	check(_readers(r1) == _readers(r2), "cancel: Y overlaps X's life: the receiver that hears X, X's cancel, Y and the one that hears Y, X, the cancel read the same at 101500, 108000 and 126000")
	check(same and r1.current(102000)["act"] == _aid(10) and r1.current(102000)["cancelled"] == true and (r1.lost(102000) as Array).size() == 1 and r1.lost(102000)[0]["act"] == _aid(20) and r1.lost(102000)[0]["to"] == _aid(10),
		"cancel: and both read X, cancelled, as the act held, and Y as lost to it: Y stays lost although X was cancelled")
	check(r2.current(130000)["act"] == _aid(10) and r1.current(130000)["act"] == _aid(10), "cancel: and both still read X as the act held after Y's would-be end of life (Y stays lost)")
	# Y2 began (101600) after X's end (101500): it does not compete
	var s1: Object = Act.new(Keys.key(2), [p["id"], q["id"], q2["id"]])
	var s2: Object = Act.new(Keys.key(2), [p["id"], q["id"], q2["id"]])
	for step: Array in [[p, mx], [p, mc], [q2, my2]]:
		s1.hear(String(step[0]["id"]), step[1], 102000)
	for step: Array in [[q2, my2], [p, mx], [p, mc]]:
		s2.hear(String(step[0]["id"]), step[1], 102000)
	check(_readers(s1) == _readers(s2) and s1.current(102000)["act"] == _aid(30) and (s1.lost(102000) as Array).is_empty() and s2.current(102000)["act"] == _aid(30),
		"cancel: Y2, made after X's end, does not compete with X: it is not lost, and is the act held, on both receivers in either order")
	# the same with the receiver an ally of every starter: it has joined all three, the answer is the same
	var t1: Object = Act.new(Keys.key(2), [p["id"], q["id"], q2["id"]])
	for step: Array in [[q, my], [p, mx], [p, mc]]:
		t1.hear(String(step[0]["id"]), step[1], 102000)
	check(t1.current(102000)["state"] == "joined" and (t1.roster(102000) as Array).has(rid), "cancel: an ally receiver has joined the act it reads as held")


## A phone is never put in an act it did not agree to.
func _test_consent() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var s_phone: Dictionary = _phone(3)
	var room: Array = _members([a, s_phone, _phone(1)])
	var sa: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	var ss: Dictionary = s_phone["s"].start("shot", _clock(100000), room, {}, OWN_OK)
	check(bool(sa["ok"]) and bool(ss["ok"]) and ss["at"] == 102000 and sa["at"] == 105000, "consent: A counts down its own rhythm (105000); a stranger starts a shot, earlier (102000)")
	var heard: Array = _deliver(s_phone, ss, 100100)
	var ra: Dictionary = _answer(heard, a, "act_start")
	check(bool(ra["ok"]) and not bool(ra["joined"]) and not (ra["offer"] as Dictionary).is_empty() and ra["lost"] == {"act": sa["act"], "by": a["id"], "to": ss["act"], "to_by": s_phone["id"], "reason": Act.REASON_LOST},
		"consent: A, who never joined the stranger's acts, is not put in its shot: it holds it as an offer, and reads its own act as lost to it")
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
	var shot: Dictionary = st["s"].start("shot", _clock(100000), rm, {}, OWN_OK)
	var hx: Array = _deliver(st, shot, 100100)
	check(not bool(_answer(hx, x, "act_start")["joined"]) and not bool(x["s"].records(102000)) and not bool(x["s"].records(103000)), "consent: an idle phone is offered a stranger's shot, and never records it before the tap")
	# the tap, with its own clock reading, is the one way in
	var tap: Dictionary = x["s"].join_ally(st["id"], 101000, OWN_OK)
	check(bool(tap["joined"]) and bool(x["s"].records(102000)), "consent: after the tap on that Hexy's node it is in, and records at the instant")


## A phone sends at most one stop in an act; the earliest is the one again()
## repeats; a lost earliest stop is repaired (the second check's first counterexample).
func _test_one_stop() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2, [_id(0)])
	var room: Array = _members([a, b, c])
	var s: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	_deliver(a, s, 100050)
	# B stops at 107000 naming 107500; A hears it, C misses it
	var first: Dictionary = b["s"].stop(107000)
	router.put(String(b["id"]), first)
	router.drop(func(row: Dictionary) -> bool: return String(row["to"]) == String(c["id"]))
	router.flush(107010)
	check(bool(first["ok"]) and first["at"] == 107500 and not bool(first["repeat"]) and a["s"].current()["end_at"] == 107500 and c["s"].current()["end_at"] != 107500,
		"one stop: B stops at 107000, naming 107500; A hears it, C does not")
	# B stops again at 107100 (it would name 107600): the first one's instant, no new message
	var stops_before: int = _kinds().filter(func(k: String) -> bool: return k == "act_stop").size()
	var second: Dictionary = b["s"].stop(107100)
	check(bool(second["ok"]) and second["at"] == 107500 and bool(second["repeat"]) and (second["send"] as Array).is_empty() and _kinds().filter(func(k: String) -> bool: return k == "act_stop").size() == stops_before,
		"one stop: a second stop() at 107100 answers with the first one's instant (107500) and makes no new message")
	# forty more, within the 500 ms: still one message
	var many: int = 0
	for i in 40:
		var r: Dictionary = b["s"].stop(107120 + i * 5)
		if not (r["send"] as Array).is_empty():
			many += 1
	check(many == 0 and b["s"].current()["end_at"] == 107500, "one stop: forty more calls inside the 500 ms make no message, and B's end stays 107500")
	# what B repeats is the first stop: C ends at 107500 like A
	_deliver(b, b["s"].again(107200), 107210)
	check(c["s"].current()["end_at"] == 107500 and a["s"].current()["end_at"] == 107500 and not bool(c["s"].buzzes(107500)) and bool(c["s"].buzzes(107499)),
		"one stop: B's again() repeats the earliest stop: C reads 107500 too, and C stops buzzing at 107500, as A")
	# the later stop of another phone cannot undo an earlier one, whatever the order
	var late_stop: Dictionary = c["s"].stop(107600)
	check(not bool(late_stop["ok"]) and late_stop["reason"] == "the act is over", "one stop: C stopping after the end is told so")
	var early: Object = Act.new(Keys.key(2), [a["id"]])
	var rev: Object = Act.new(Keys.key(2), [a["id"]])
	var stop_b: Dictionary = _forge(Keys.key(1), {"m": "act_stop", "v": 2, "by": b["id"], "act": s["act"], "t": 107000, "c": 2, "at": 107500})
	var stop_a: Dictionary = _forge(Keys.key(0), {"m": "act_stop", "v": 2, "by": a["id"], "act": s["act"], "t": 107200, "c": 2, "at": 107700})
	var join_b: Dictionary = _forge(Keys.key(1), {"m": "act_join", "v": 2, "by": b["id"], "act": s["act"], "t": 100050, "c": 1})
	for r: Object in [early, rev]:
		r.hear(a["id"], _msg_to(s, _id(2)), 100050)
	for m: Dictionary in [join_b, stop_b, stop_a]:
		early.hear(String(m["by"]), m, 107300)
	for m: Dictionary in [stop_a, stop_b, join_b]:
		rev.hear(String(m["by"]), m, 107300)
	check(early.current()["end_at"] == 107500 and rev.current()["end_at"] == 107500, "one stop: the earliest valid stop among all senders wins, in either order of arrival")


## The signed counter is the bound on how many messages one sender adds to one
## act: every phone refuses alike, and the sender's own calls refuse (the second
## check's second counterexample).
func _test_counter_bound() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1)
	var room: Array = _sorted([a["id"], b["id"], _id(2)])
	var s: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	var act: String = String(s["act"])
	check(Act.MAX_COUNTER == 32, "counter: the bound is the counter itself: 32")
	var at_bound: Dictionary = _forge(Keys.key(1), {"m": "act_join", "v": 2, "by": b["id"], "act": act, "t": 100100, "c": Act.MAX_COUNTER})
	var over: Dictionary = _forge(Keys.key(1), {"m": "act_join", "v": 2, "by": b["id"], "act": act, "t": 100100, "c": Act.MAX_COUNTER + 1})
	var c_phone: Dictionary = _phone(2)
	var results: Array = []
	for who: Dictionary in [a, c_phone]:
		var ok_one: Dictionary = who["s"].hear(String(b["id"]), at_bound, 100200)
		var over_one: Dictionary = who["s"].hear(String(b["id"]), over, 100200)
		results.append([ok_one, over_one])
	var alike: bool = true
	for r: Array in results:
		if not (bool(r[0]["ok"]) and not bool(r[1]["ok"]) and String(r[1]["reason"]) == "not an act message"):
			alike = false
	check(alike, "counter: a message with counter 32 is valid and 33 is refused, by every phone alike (the starter and a receiver)")
	# thirty-two messages in two different orders: the same held set; the 33rd is refused by both
	var set_msgs: Array = []
	for c in range(1, Act.MAX_COUNTER + 1):
		set_msgs.append(_forge(Keys.key(1), {"m": "act_join", "v": 2, "by": b["id"], "act": act, "t": 100100 + c, "c": c}))
	var one: Object = Act.new(Keys.key(2), [])
	var two: Object = Act.new(Keys.key(2), [])
	one.hear(a["id"], _msg_to(s, _id(2)), 100050)
	two.hear(a["id"], _msg_to(s, _id(2)), 100050)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var order_b: Array = set_msgs.duplicate()
	for i in range(order_b.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: Variant = order_b[i]
		order_b[i] = order_b[j]
		order_b[j] = tmp
	for m: Dictionary in set_msgs:
		one.hear(b["id"], m, 100500)
	for m: Dictionary in order_b:
		two.hear(b["id"], m, 100500)
	var refused_one: Dictionary = one.hear(b["id"], over, 100500)
	var refused_two: Dictionary = two.hear(b["id"], over, 100500)
	check(one.held_keys() == two.held_keys() and (one.held_keys() as Array).size() == 1 + Act.MAX_COUNTER and not bool(refused_one["ok"]) and not bool(refused_two["ok"]),
		"counter: B's 32 messages heard in two different orders leave two receivers with the same held set (%d messages); the 33rd is refused by both" % (one.held_keys() as Array).size())
	# the sender's own calls refuse to make a message over the bound
	var made: int = 0
	var last: Dictionary = {}
	for i in 40:
		last = a["s"]._stamp(Act.key_of(act, String(a["id"])), "act_join", {}, 100300 + i)
		if bool(last["ok"]):
			made += 1
	check(made == Act.MAX_COUNTER - 1 and not bool(last["ok"]) and String(last["reason"]) == "this phone has said all it may in this act",
		"counter: and a phone's own calls stop making messages at counter 32 (%d made after its start, the rest refused)" % made)


## A start's fields for act `act` by phone `by` (key index `ki`), made at `t`,
## with start counter `n`: a rhythm for `t` + 5000, to `room`.
func _rhythm_start(ki: int, act: String, t: int, n: int, room: Array, extra: Dictionary = {}) -> Dictionary:
	var f: Dictionary = _start_fields(_id(ki), act, "rhythm", t + 5000, t, room, {"period_ms": 600})
	f["n"] = n
	f.merge(extra)
	return _forge(Keys.key(ki), f)


## NO EVICTION BY ARRIVAL. Memory is bounded by two signed counters, the same on
## every phone: a sender's start counter ends its starts four behind, whatever
## order they came in; and nothing is dropped for how many came.
func _test_live_starts() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var room: Array = _sorted([_id(0), _id(1), _id(2)])
	check(Act.LIVE_STARTS == 4 and not (Act as GDScript).get_script_constant_map().has("MAX_ACTS"), "live starts: four live starts a sender; the count-of-acts guard is gone")
	# the 5th live start of one sender ends its 1st, on every phone, in both orders
	var starts: Array = []
	for n in range(1, 6):
		starts.append(_rhythm_start(0, _aid(n), 100000 + 10 * n, n, room))
	var fwd: Object = Act.new(Keys.key(2), [])
	var rev: Object = Act.new(Keys.key(2), [])
	for m: Dictionary in starts:
		fwd.hear(a["id"], m, 100100)
	for i in range(starts.size() - 1, -1, -1):
		rev.hear(a["id"], starts[i], 100100)
	var four: Object = Act.new(Keys.key(2), [])
	for m: Dictionary in starts.slice(0, 4):
		four.hear(a["id"], m, 100100)
	var key1: String = Act.key_of(_aid(1), a["id"])
	var ends_fwd: Dictionary = (fwd._read(100100)["acts"] as Dictionary)[key1]
	var ends_rev: Dictionary = (rev._read(100100)["acts"] as Dictionary)[key1]
	var ends_four: Dictionary = (four._read(100100)["acts"] as Dictionary)[key1]
	check(int(ends_fwd["end"]) == 100050 and bool(ends_fwd["cancelled"]) and int(ends_rev["end"]) == 100050 and bool(ends_rev["cancelled"]), "live starts: the 5th start (made at 100050) ends the 1st at 100050, which is before its instant 105000: cancelled, on both receivers, in either order")
	check(int(ends_four["end"]) > 100050 and not bool(ends_four["cancelled"]), "live starts: with only four starts the 1st is live (ends at %d)" % int(ends_four["end"]))
	check(_readers(fwd) == _readers(rev) and fwd.held_keys().size() == 5 and fwd.current(100100)["act"] == _aid(5), "live starts: every reader equal in both orders, all five starts held, the 5th is the act held (%s)" % str(fwd.current(100100).get("act", "")))
	# the check's counterexample: 64 filler starts from one sender and an orphan stop; the stop's act is the same either way
	var filler: Array = []
	for n in range(1, 65):
		filler.append(_rhythm_start(1, "%032x" % (1000 + n), 100000, n, room, {"at": 106000}))
	var x_start: Dictionary = _rhythm_start(0, _aid(500), 100000, 1, room)
	var x_stop: Dictionary = _forge(Keys.key(0), {"m": "act_stop", "v": 2, "by": a["id"], "act": _aid(500), "of": a["id"], "t": 100100, "c": 2, "at": 100600})
	var first: Object = Act.new(Keys.key(2), [])
	var second: Object = Act.new(Keys.key(2), [])
	var tail_one: Array = [x_stop, x_stop, x_start, x_start]
	var tail_two: Array = [x_start, x_start, x_stop, x_stop]
	for m: Dictionary in filler:
		first.hear(_id(1), m, 100200)
		first.hear(_id(1), m, 100200)
		second.hear(_id(1), m, 100200)
		second.hear(_id(1), m, 100200)
	for m: Dictionary in tail_one:
		first.hear(_id(0), m, 100200)
	for m: Dictionary in tail_two:
		second.hear(_id(0), m, 100200)
	check(first.held_keys().size() == 66 and second.held_keys().size() == 66 and first.held_keys() == second.held_keys(), "live starts: 64 filler starts from one sender evict nothing: both receivers hold all 66 messages (%d, %d)" % [first.held_keys().size(), second.held_keys().size()])
	check(_readers(first) == _readers(second) and first.current(100200)["act"] == _aid(500) and bool(first.current(100200)["cancelled"]) and int(first.current(100200)["end_at"]) == 100600,
		"live starts: and X's stop counts in either order: both read X cancelled with end 100600, the same as each other")


## AN ACT IS ITS ID AND ITS STARTER. A join given to one starter's act is never
## read into another's, so no phone can be put in a shot it did not judge.
func _test_key_binding() -> void:
	_reset()
	var a: Dictionary = _phone(0, [], [_aid(40)])
	var b: Dictionary = _phone(1, [_id(0)], [], OWN_BAD)
	var c: Dictionary = _phone(2)
	var room: Array = _members([a, b, c])
	var rhythm: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	var to_b: Dictionary = _msg_to(rhythm, b["id"])
	# C's shot, made with the SAME act id and a signature that may well be smaller
	var shot: Dictionary = _forge(Keys.key(2), _start_fields(c["id"], _aid(40), "shot", 102000, 100000, room, {}))
	var receivers: Array = []
	for steps: Array in [[[a["id"], to_b], [c["id"], shot]], [[c["id"], shot], [a["id"], to_b]]]:
		var rb: Object = Act.new(Keys.key(1), [_id(0)])
		for step: Array in steps:
			rb.hear(String(step[0]), step[1], 100100, OWN_BAD)
		receivers.append(rb)
	check(_readers(receivers[0]) == _readers(receivers[1]) and (receivers[0].held_keys() as Array).size() == 3, "key: two starts with one id from two senders are two acts: both orders hold the same three messages and read the same (%d)" % (receivers[0].held_keys() as Array).size())
	var rb0: Object = receivers[0]
	check(rb0.current(102500)["by"] == c["id"] and rb0.current(102500)["kind"] == "shot" and rb0.roster_at(102000, 102500) == [c["id"]] and not (rb0.roster(102500) as Array).has(b["id"]),
		"key: B joined A's rhythm, not C's shot: the shot's record at 102000 is C alone (%s)" % str(rb0.roster_at(102000, 102500)))
	check(not bool(rb0.records(102500)) and rb0.phase(102500) == "offered", "key: B, whose clock fails the gate, is not recording the shot at 102500: it is only offered it (%s)" % rb0.phase(102500))
	var lost_rows: Array = rb0.lost(102500)
	check(lost_rows.size() == 1 and lost_rows[0]["by"] == a["id"] and lost_rows[0]["act"] == _aid(40) and lost_rows[0]["to_by"] == c["id"], "key: and A's rhythm is the act lost to C's shot, named by its starter too (%s)" % str(lost_rows))
	# a join that names the starter binds to that starter's act only
	var join_b: Dictionary = _forge(Keys.key(1), {"m": "act_join", "v": 2, "by": b["id"], "act": _aid(40), "of": a["id"], "t": 100100, "c": 1})
	var fresh: Object = Act.new(Keys.key(0), [])
	fresh.hear(c["id"], shot, 100100)
	fresh.hear(b["id"], join_b, 100100)
	check(fresh.roster_at(102000, 102500) == [c["id"]] and (fresh.held_keys() as Array).size() == 2, "key: B's join of A's act, heard beside C's shot, is held (2 messages) and C's shot does not count it")
	# a repeat of the same start (same key, same sender) changes nothing
	var repeat: Dictionary = fresh.hear(c["id"], shot, 100200)
	check(not bool(repeat["ok"]) and repeat["reason"] == "already held", "key: a second start with the same key from the same sender changes nothing")
	# a start has a start counter and the others name the starter, or they are not messages
	var no_n: Dictionary = _start_fields(_id(0), _aid(41), "rhythm", 105000, 100000, room, {"period_ms": 600})
	no_n.erase("n")
	var no_of: Dictionary = join_b.duplicate()
	no_of.erase("of")
	check(Act.message_error(_forge(Keys.key(0), no_n)) == "not an act message" and Act.message_error(no_of) == "not an act message" and Act.message_error(_forge(Keys.key(1), {"m": "act_join", "v": 2, "by": b["id"], "act": _aid(40), "of": "not an id", "t": 100100, "c": 1})) == "not an act message",
		"key: a start with no start counter, a join with no starter or one that is not an id are no message of an act")


## The biggest start a room can send passes the boundary check whole (its
## serialized text is under Clean's aggregate bound).
func _test_start_size() -> void:
	var ids: Array = [_id(0)]
	for i in 15:
		ids.append("%064x" % (i + 1))
	ids.sort()
	var f: Dictionary = _start_fields(_id(0), _aid(77), "song", 105000, 100000, ids, {"track": TRACK})
	f["len_ms"] = Act.MAX_LEN_MS
	var big: Dictionary = _forge(Keys.key(0), f)
	var bare: Dictionary = big.duplicate()
	bare.erase("pk")
	bare.erase("sg")
	var size: int = JSON.stringify(bare).to_utf8_buffer().size()
	check(Act.message_error(big) == "" and Clean.refusal(big) == "" and size < Clean.MAX_BYTES, "size: a start for sixteen Hexys with a song and a length is %d bytes without its envelope, under Clean's %d, and passes whole" % [size, Clean.MAX_BYTES])


func _shot_room(own_a: Dictionary = OWN_OK) -> Array:
	_reset()
	var a: Dictionary = _phone(0, [], [_aid(11), _aid(12)], own_a)
	var b: Dictionary = _phone(1, [_id(0)], [], OWN_OK)
	var c: Dictionary = _phone(2, [_id(0)], [], OWN_BAD)
	var d: Dictionary = _phone(3, [], [], OWN_BAD)
	return [a, b, c, d, _members([a, b, c, d])]


## The shot's gate is each phone's own (decision 3 of the third round): the
## starter judges its own clock at its start; every phone that joins judges its
## own at its join, by itself or by a tap; the starter judges nobody else's.
func _test_shot_gates() -> void:
	var rm: Array = _shot_room(OWN_BAD)
	var a: Dictionary = rm[0]
	var b: Dictionary = rm[1]
	var c: Dictionary = rm[2]
	var d: Dictionary = rm[3]
	var room: Array = rm[4]
	# a starter with no allies and a bad clock: no road round the gate
	var bad_start: Dictionary = a["s"].start("shot", _clock(100000), room, {}, OWN_BAD)
	check(not bool(bad_start["ok"]) and String(bad_start["reason"]).contains("1.8") and String(bad_start["reason"]).begins_with("this phone has") and (bad_start["send"] as Array).is_empty() and (a["s"].current() as Dictionary).is_empty(),
		"shot gate: a starter with no allies and a clock over 1 ms of jitter is refused, naming its own clock (%s)" % String(bad_start["reason"]))
	var no_reading: Dictionary = a["s"].start("shot", _clock(100000), room, {})
	var old_reading: Dictionary = a["s"].start("shot", _clock(100000), room, {}, {"ok": true, "jitter_ms": 0.2, "age_ms": 300001})
	var not_ready: Dictionary = a["s"].start("shot", _clock(100000), room, {}, {"ok": false})
	check(String(no_reading["reason"]).contains("no clock") and String(old_reading["reason"]).contains("minutes") and String(not_ready["reason"]).contains("no clock") and not bool(no_reading["ok"]) and not bool(old_reading["ok"]) and not bool(not_ready["ok"]),
		"shot gate: and with no reading of its own, one over 5 minutes old, or one not ready, it starts nothing (nothing is filled in)")
	check(bool(a["s"].start("shot", _clock(100000), room, {}, {"ok": true, "jitter_ms": 1.0, "age_ms": 300000})["ok"]) == true, "shot gate: exactly 1.0 ms of jitter and exactly 5 minutes old pass")
	# a starter that passes its own gate; the allies in ONE direction only
	var rm2: Array = _shot_room(OWN_OK)
	a = rm2[0]
	b = rm2[1]
	c = rm2[2]
	d = rm2[3]
	room = rm2[4]
	var s: Dictionary = a["s"].start("shot", _clock(100000), room, {}, OWN_OK)
	check(bool(s["ok"]) and s["at"] == 102000 and s["at"] == Gate.instant(100000), "shot gate: a starter whose own clock passes starts at the gate's own instant, 102000; it does not judge anyone else's clock")
	check(a["s"].allies().is_empty() and b["s"].allies() == [a["id"]] and c["s"].allies() == [a["id"]], "shot gate: A has no allies; B and C have A: the relation runs one way only")
	var heard: Array = _deliver(a, s, 100050)
	var rb: Dictionary = _answer(heard, b, "act_start")
	var rc: Dictionary = _answer(heard, c, "act_start")
	check(bool(rb["joined"]) and not bool(rc["joined"]) and String(rc["declined"]).contains("1.8") and rc["declined"].begins_with("this phone has") and c["s"].phase(100050) == "offered",
		"shot gate: B, whose own clock passes, joins by itself; C, an ally whose own clock is over 1 ms of jitter, does not, and says why (%s)" % String(rc["declined"]))
	check(not bool(_answer(heard, d, "act_start")["joined"]), "shot gate: D, not an ally, is only offered")
	# by a tap
	var bad_tap: Dictionary = d["s"].join_ally(a["id"], 101000, OWN_BAD)
	check(bool(bad_tap["ok"]) and not bool(bad_tap["joined"]) and (bad_tap["send"] as Array).is_empty() and String(bad_tap["reason"]).contains("1.8") and d["s"].phase(101000) == "offered" and d["s"].allies() == [a["id"]],
		"shot gate: D taps with a clock over 1 ms of jitter: refused there, with the reason, no join is sent, A is its ally for the next (%s)" % String(bad_tap["reason"]))
	var no_own: Dictionary = d["s"].join_ally(a["id"], 101100)
	var old_own: Dictionary = d["s"].join_ally(a["id"], 101200, {"ok": true, "jitter_ms": 0.2, "age_ms": 400000})
	var unready_own: Dictionary = d["s"].join_ally(a["id"], 101300, {"ok": false, "jitter_ms": 0.2, "age_ms": 100})
	check(not bool(no_own["joined"]) and String(no_own["reason"]).contains("no clock") and not bool(old_own["joined"]) and String(old_own["reason"]).contains("minutes") and not bool(unready_own["joined"]) and String(unready_own["reason"]).contains("no clock"),
		"shot gate: with no reading of its own, a reading over 5 minutes old, or a clock not ready, D does not join")
	var good_tap: Dictionary = d["s"].join_ally(a["id"], 101500, OWN_OK)
	check(bool(good_tap["joined"]) and (good_tap["send"] as Array).size() == 3, "shot gate: with a good reading of its own D joins, and says so")
	_deliver(d, good_tap, 101550)
	# who takes the shot is exactly the phones that passed their own gate
	var taking: Array = _sorted([a["id"], b["id"], d["id"]])
	check(a["s"].roster_at(102000) == taking and b["s"].roster_at(102000) == taking and c["s"].roster_at(102000) == taking and d["s"].roster_at(102000) == taking,
		"shot gate: on every phone the shot is taken by A, B and D, the three that passed their own gate; C, which failed it, is not in")
	check(bool(a["s"].records(102000)) and bool(b["s"].records(102000)) and bool(d["s"].records(102000)) and not bool(c["s"].records(102000)) and not bool(c["s"].records(110000)),
		"shot gate: A, B and D record at the instant; C records nothing, then or later")
	var rec_ok: bool = true
	for t: int in [100000, 101999]:
		for p: Dictionary in [a, b, c, d]:
			if p["s"].records(t):
				rec_ok = false
	check(rec_ok and not bool(b["s"].buzzes(102000)) and not bool(b["s"].plays(102000)), "shot gate: nothing records before the instant; a shot is recorded, not played or buzzed")
	# a lead cannot be handed in
	check(not bool(a["s"].start("shot", _clock(100000), room, {}, OWN_OK, 4000)["ok"]), "shot gate: no caller can hand in another lead")
	# the take has begun: too late to join, by itself or by a tap
	var late_b: Object = Act.new(Keys.key(1), [a["id"]])
	var rl: Dictionary = late_b.hear(String(a["id"]), _msg_to(s, b["id"]), 102000, OWN_OK)
	check(bool(rl["ok"]) and not bool(rl["joined"]) and rl["declined"] == "the take has begun" and late_b.phase(102000) == "offered", "shot gate: a phone that hears the start at its instant holds it but does not join: the take has begun (the camera could not have bound)")
	var late_tap: Dictionary = c["s"].join_ally(a["id"], 102500, OWN_OK)
	check(bool(late_tap["ok"]) and not bool(late_tap["joined"]) and late_tap["reason"] == "the take has begun" and c["s"].allies() == [a["id"]] and not bool(c["s"].records(103000)),
		"shot gate: C taps after the instant, with a good clock: A is its ally for the next, this take is not joined (%s)" % String(late_tap["reason"]))
	# own_quality: the reading a phone makes from room_clock.gd's answers
	var good_readings: Array = [{"ready": true, "spread_ms": 0.3, "age_ms": 500}, {"ready": true, "spread_ms": 0.9, "age_ms": 1500}]
	check(Gate.own_quality(true, good_readings) == {"ok": true, "jitter_ms": 0.9, "age_ms": 1500.0} and Gate.clock_problem(Gate.own_quality(true, good_readings)) == "",
		"shot gate: the reading a phone makes of its own clock is the worst spread and the oldest age of its offsets to the others")
	check(Gate.own_quality(false, good_readings) == {"ok": false} and Gate.own_quality(true, []) == {"ok": false} and Gate.own_quality(true, [good_readings[0], {}]) == {"ok": false}
		and Gate.own_quality(true, [good_readings[0], {"ready": false, "spread_ms": 0.1, "age_ms": 1}]) == {"ok": false} and Gate.own_quality(true, [{"ready": true, "spread_ms": 0.1}]) == {"ok": false},
		"shot gate: with a clock not ready, no other phone, a missing or not ready offset, or no age, the reading is not ok and says nothing more")


## The shot's record is read at the instant: a phone that left after it is named.
func _test_shot_record() -> void:
	_reset()
	var a: Dictionary = _phone(0, [_id(1), _id(2)], [_aid(11)])
	var b: Dictionary = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2, [_id(0)])
	var d: Dictionary = _phone(3)
	var room: Array = _members([a, b, c, d])
	var s: Dictionary = a["s"].start("shot", _clock(100000), room, {}, OWN_OK)
	_deliver(a, s, 100050)
	_deliver(d, d["s"].join_ally(a["id"], 101500, OWN_OK), 101550)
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
	var shots_ok: bool = true
	for cap: Dictionary in router.capture:
		var msg: Dictionary = cap["msg"]
		if String(msg["m"]) == "act_report":
			var names: Array = (msg["result"] as Dictionary).keys()
			names.sort()
			if names != ["covered", "spread_us"]:
				shots_ok = false
	check(shots_ok, "shot: what a phone says of its frames is the two keys: no frame, no time stamp, no clip")


## A phone that leaves while it has no room clock stops at once; its leave
## carries the last instant of the clock it held, not the instant of the retry.
func _test_leave_without_clock() -> void:
	for case_name: String in ["before the instant", "after the instant"]:
		_reset()
		var a: Dictionary = _phone(0, [], [_aid(11)])
		var b: Dictionary = _phone(1, [_id(0)])
		var c: Dictionary = _phone(2, [_id(0)])
		var room: Array = _members([a, b, c])
		var s: Dictionary = a["s"].start("shot", _clock(100000), room, {}, OWN_OK)
		_deliver(a, s, 100050)
		var before: bool = case_name == "before the instant"
		var last: int = 101500 if before else 103000
		# C's clock is last seen at `last`, then lost; C leaves with no clock
		c["s"].tick(last)
		var lv: Dictionary = c["s"].leave(null)
		check(bool(lv["ok"]) and (lv["send"] as Array).is_empty() and c["s"].phase(null) == "left" and c["s"].phase(last + 100) == "left", "no clock (%s): C leaves with no clock: it stops at once, and has no message to send yet" % case_name)
		check(not bool(c["s"].records(102500)) and not bool(c["s"].records(110000)) and String(c["s"].report({"spread_us": 3, "covered": true}, 102600)["reason"]) == "this phone is not in an act" and String(c["s"].report({"spread_us": 3, "covered": true}, null)["reason"]) == "this phone is not in an act",
			"no clock (%s): and it records nothing and reports nothing after" % case_name)
		check((c["s"].again(null)["send"] as Array).filter(func(i: Dictionary) -> bool: return String((i["msg"] as Dictionary)["m"]) == "act_leave").is_empty(), "no clock (%s): with still no clock there is still no leave to send" % case_name)
		var told: Dictionary = c["s"].again(110000)
		var leave_rows: Array = (told["send"] as Array).filter(func(i: Dictionary) -> bool: return String((i["msg"] as Dictionary)["m"]) == "act_leave")
		check(leave_rows.size() == 2 and int((leave_rows[0]["msg"] as Dictionary)["t"]) == last, "no clock (%s): when the clock is back, the leave is made carrying the last instant C held (%d), not the instant of the retry (110000)" % [case_name, last])
		_deliver(c, told, 110010)
		# the shot's instant is 102000
		var at_instant: Array = a["s"].roster_at(102000, 110010)
		check(at_instant.has(c["id"]) == (not before), "no clock (%s): so A reads C %s the shot at its instant" % [case_name, "out of" if before else "in"])
		check(not (a["s"].roster(110010) as Array).has(c["id"]) and (a["s"].roster_at(last - 1) as Array).has(c["id"]) and not (a["s"].roster_at(last) as Array).has(c["id"]),
			"no clock (%s): and never counts C after the last moment it knew (%d)" % [case_name, last])
		check(a["s"].roster_at(102000, 110010) == b["s"].roster_at(102000, 110010) and b["s"].roster_at(102000, 110010) == c["s"].roster_at(102000, 110010), "no clock (%s): and A, B and C read the same record" % case_name)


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
	check(bool(cancel["ok"]) and b["s"].current()["cancelled"] == true and b["s"].phase(101000) == "cancelled" and b["s"].current()["end_at"] == 101500, "cancel: a stop made in the countdown (its instant, 101500, is not after the start's 105000) cancels the act at once on the phone that made it")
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
	check(bool(cs["ok"]) and (cs["send"] as Array).size() == 4, "again: C says its newest message of each kind once more (its join and its report, to the two others)")
	for item: Dictionary in cs["send"]:
		check(room.has(String(item["to"])) and String(item["to"]) != String(c["id"]) and ["act_join", "act_report"].has(String((item["msg"] as Dictionary)["m"])), "again: each row is addressed to another phone of the room (%s)" % String((item["msg"] as Dictionary)["m"]))
	_deliver(c, cs, 106110)
	check(a["s"].results() == {c["id"]: {"on_beat": true, "judged": 12}} and a["s"].roster() == b["s"].roster(), "again: the lost report reaches A on the next pump, the copy B had before changes nothing")
	# a lost stop
	var stp: Dictionary = b["s"].stop(107000)
	router.put(String(b["id"]), stp)
	router.drop(func(row: Dictionary) -> bool: return String(row["to"]) == String(c["id"]))
	router.flush(107010)
	check(a["s"].current()["end_at"] == 107500 and c["s"].current()["end_at"] != 107500, "again: B's stop reaches A and not C, which would go on")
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
	var before: Dictionary = _readers(a["s"])
	var heard: Array = _deliver(c, c["s"].again(107400), 107410)
	var all_held: bool = true
	for h: Dictionary in heard:
		if bool(h["r"]["ok"]):
			all_held = false
	check(all_held and _readers(a["s"]) == before, "again: a copy heard again is 'already held' and changes nothing, a join after a leave included")
	# the starter says its start again; a phone that has it changes nothing
	var sa: Dictionary = a["s"].again(107500)
	var kinds: Array = []
	for item: Dictionary in sa["send"]:
		kinds.append(String((item["msg"] as Dictionary)["m"]))
	check(kinds.has("act_start"), "again: the starter's start is among what it says again")
	var again_heard: Array = _deliver(a, sa, 107510)
	var replayed: bool = true
	for h: Dictionary in again_heard:
		if String(h["m"]) == "act_start" and String(h["r"]["reason"]) != "already held":
			replayed = false
	check(replayed, "again: a start heard again changes nothing")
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
	# a phone that left with no clock tells the room when it can, with the instant it last knew
	var lv_blind: Dictionary = c["s"].leave(null)
	check(bool(lv_blind["ok"]) and (lv_blind["send"] as Array).is_empty() and c["s"].phase(100600) == "left" and not bool(c["s"].buzzes(106000)), "again: a phone with no clock still leaves at once, and plays nothing")
	check((c["s"].again(null)["send"] as Array).filter(func(i: Dictionary) -> bool: return String((i["msg"] as Dictionary)["m"]) == "act_leave").is_empty(), "again: and with still no clock there is no leave message to send")
	var told: Dictionary = c["s"].again(100700)
	_deliver(c, told, 100710)
	check(not a["s"].roster().has(c["id"]) and a["s"].roster() == b["s"].roster(), "again: with a clock the leave is made and sent, and A and B drop C")
	check(a["s"].roster_at(100500).has(c["id"]) and not a["s"].roster_at(100600).has(c["id"]), "again: it carries the last instant C held (100550), not the retry's (100700)")
	# nothing to say with no act
	var fresh: Dictionary = _phone(3)
	check((fresh["s"].again(100000)["send"] as Array).is_empty(), "again: a phone with no act says nothing")


## again() repairs EVERY act this phone has a message in, not only the current
## one: the pending leave of an act that is no longer current is sent with the
## instant it was made at.
func _test_again_every_act() -> void:
	_reset()
	var a: Dictionary = _phone(0, [], [_aid(60), _aid(61)])
	var b: Dictionary = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2, [_id(0)])
	var room: Array = _members([a, b, c])
	var x: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600}, {}, -1, 3000)
	_deliver(a, x, 100050)
	b["s"].tick(101500)
	var gone: Dictionary = b["s"].leave(null)
	check(bool(gone["ok"]) and (gone["send"] as Array).is_empty() and b["s"].phase(null) == "left", "every act: B leaves X with no clock (its last instant 101500): nothing to send yet")
	# X ends at 108000; A makes Y after it: Y is the act B reads as current
	var y: Dictionary = a["s"].start("rhythm", _clock(109000), room, {"period_ms": 600}, {}, -1, 3000)
	_deliver(a, y, 109050)
	check(b["s"].current(109100)["act"] == _aid(61) and b["s"].phase(109100) == "counting", "every act: B hears Y and joins it: Y is the current act, X is not")
	var told: Dictionary = b["s"].again(109200)
	var leaves: Array = (told["send"] as Array).filter(func(i: Dictionary) -> bool: return String((i["msg"] as Dictionary)["m"]) == "act_leave")
	check(leaves.size() == 2 and int((leaves[0]["msg"] as Dictionary)["t"]) == 101500 and String((leaves[0]["msg"] as Dictionary)["act"]) == _aid(60) and String((leaves[0]["msg"] as Dictionary)["of"]) == String(a["id"]),
		"every act: again() with Y current delivers X's leave (two rows, to A and C) with the saved instant 101500, naming X by its id and A as its starter")
	var kinds_by_act: Dictionary = {}
	for item: Dictionary in told["send"]:
		var m: Dictionary = item["msg"]
		kinds_by_act[String(m["act"]) + String(m["m"])] = true
	check(kinds_by_act.has(_aid(60) + "act_join") and kinds_by_act.has(_aid(61) + "act_join") and kinds_by_act.has(_aid(60) + "act_leave"), "every act: and it says again B's join of X and of Y, each for its own act")
	var heard: Array = _deliver(b, told, 109210)
	check(_answer(heard, a, "act_leave").get("reason", "x") == "" and not (b["s"]._left_at as Dictionary).has(Act.key_of(_aid(60), String(a["id"]))), "every act: A takes X's leave as new, and B has nothing pending (%s)" % str(_answer(heard, a, "act_leave").get("reason", "")))
	check((b["s"].again(109300)["send"] as Array).filter(func(i: Dictionary) -> bool: return String((i["msg"] as Dictionary)["m"]) == "act_leave").size() == 2, "every act: the made leave is among what B says again later (once, for X)")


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


## What may leave: the body of a message is exact and clean, and so is the whole
## signed message, its envelope included.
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
	check(Act.message_error(_forge(Keys.key(0), _start_fields(a["id"], "9".repeat(32), "song", 105000, 100000, room, {"track": "a".repeat(300)}))) == "not an act message", "exact: a 300-character track is no start")
	# the signed envelope is longer than 256 characters and is judged as what it is
	var made: Dictionary = _forge(Keys.key(0), _start_fields(a["id"], "6".repeat(32), "song", 105000, 100000, room, {"track": TRACK}))
	check(String(made["pk"]).length() == Clean.PK_CHARS and String(made["sg"]).length() == Clean.SG_CHARS and Clean.PK_CHARS > Clean.MAX_TEXT and Clean.is_clean(made),
		"exact: the envelope (pk 392, sg 344 characters) is longer than 256 characters and passes the boundary check as an envelope")
	var rb: Dictionary = b["s"].hear(String(a["id"]), made, 100100)
	check(bool(rb["ok"]) and bool(rb["joined"]), "exact: so the signed message is taken whole")
	var smuggled: Dictionary = made.duplicate(true)
	smuggled["data"] = String(made["pk"])
	check(not Clean.is_clean(smuggled), "exact: the same 392 characters under any other name are refused")
	_reset()
	var a3: Dictionary = _phone(0)
	var b3: Dictionary = _phone(1, [_id(0)])
	var c3: Dictionary = _phone(2, [_id(0)])
	var sent: Dictionary = a3["s"].start("rhythm", _clock(100000), _members([a3, b3, c3]), {"period_ms": 600})
	_deliver(a3, sent, 100050)
	_deliver(b3, b3["s"].report({"on_beat": true, "judged": 12}, 106000), 106010)
	check(router.capture.size() >= 8, "exact: control: the exchange put %d messages on the wire" % router.capture.size())
	var bodies_ok: bool = true
	for cap: Dictionary in router.capture:
		if not Clean.is_clean(cap["msg"]):
			bodies_ok = false
	check(bodies_ok, "exact: every message sent in this test passes the boundary check whole")


# -- the property ----------------------------------------------------------------------

## A script of three to five phones, the same whichever order its messages come in:
## who is whose ally, whose own clock is good, and the steps: at each, a few
## actions (starts of every kind, taps, leaves with and without a clock, reports,
## stops), some phones with no clock, perhaps a pump (again) after it.
func _plan(seed_value: int) -> Dictionary:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var n: int = 3 + rng.randi() % 3
	var allies: Array = []
	var good: Array = []
	for i in n:
		var mine: Array = []
		for j in n:
			if j != i and rng.randf() < 0.5:
				mine.append(j)
		allies.append(mine)
		good.append(rng.randf() < 0.75)
	var steps: Array = []
	var count: int = 7 + rng.randi() % 3
	for k in count:
		var actions: Array = []
		for a in 1 + rng.randi() % 3:
			var roll: float = rng.randf()
			var act: Dictionary = {"p": rng.randi() % n}
			if roll < 0.22:
				act["type"] = "start"
				act["kind"] = ["rhythm", "song", "shot"][rng.randi() % 3]
				act["len"] = 3000 + 500 * (rng.randi() % 10)
				act["period"] = 500 + 100 * (rng.randi() % 16)
			elif roll < 0.38:
				act["type"] = "tap"
				act["q"] = (int(act["p"]) + 1 + rng.randi() % (n - 1)) % n
			elif roll < 0.45:
				act["type"] = "leave"
			elif roll < 0.51:
				act["type"] = "leave_blind"
			elif roll < 0.75:
				act["type"] = "report"
				act["on_beat"] = rng.randf() < 0.5
				act["judged"] = rng.randi() % 20
				act["spread"] = rng.randi() % 30000
				act["covered"] = rng.randf() < 0.5
			elif roll < 0.86:
				act["type"] = "stop"
			else:
				act["type"] = "pump"
			actions.append(act)
		var blind: Array = []
		for i in n:
			if rng.randf() < 0.12:
				blind.append(i)
		steps.append({"actions": actions, "blind": blind, "pump_after": rng.randf() < 0.2})
	return {"seed": seed_value, "n": n, "allies": allies, "good": good, "steps": steps}


## One run of a script: fresh phones, the script's actions at its instants, and
## the messages delivered in the order `delivery_seed` picks, some twice. Returns
## the readers of every phone and what happened (for the coverage count).
func _run(plan: Dictionary, delivery_seed: int) -> Dictionary:
	_reset()
	var n: int = int(plan["n"])
	var ps: Array = []
	for i in n:
		var ally_ids: Array = []
		for j: int in plan["allies"][i]:
			ally_ids.append(_id(j))
		ps.append(_phone(i, ally_ids, [], OWN_OK if bool(plan["good"][i]) else OWN_BAD))
	var members: Array = _members(ps)
	var drng: RandomNumberGenerator = RandomNumberGenerator.new()
	drng.seed = delivery_seed
	var made: Dictionary = {"starts": 0, "left": 0, "left_blind": 0, "reports": 0, "stops": 0}
	var k: int = 0
	for step: Dictionary in plan["steps"]:
		var now: int = 100000 + k * 1500
		k += 1
		router.nows = {}
		for i: int in step["blind"]:
			router.nows[ps[i]["id"]] = null
		for act: Dictionary in step["actions"]:
			var p: Dictionary = ps[int(act["p"])]
			var nowp: Variant = null if (step["blind"] as Array).has(int(act["p"])) else float(now)
			var status: Dictionary = {"ready": nowp != null, "instant_ms": nowp}
			var r: Dictionary = {}
			match String(act["type"]):
				"start":
					var args: Dictionary = {}
					match String(act["kind"]):
						"rhythm":
							args = {"period_ms": int(act["period"])}
						"song":
							args = {"track": TRACK}
					r = p["s"].start(String(act["kind"]), status, members, args, p["own"], -1, int(act["len"]))
					if bool(r["ok"]):
						made["starts"] += 1
				"tap":
					r = p["s"].join_ally(ps[int(act["q"])]["id"], nowp, p["own"])
				"leave":
					r = p["s"].leave(nowp)
					if bool(r["ok"]):
						made["left"] += 1
				"leave_blind":
					r = p["s"].leave(null)
					if bool(r["ok"]):
						made["left_blind"] += 1
				"report":
					var cur: Dictionary = p["s"].current(nowp)
					var result: Dictionary = {}
					if not cur.is_empty() and String(cur["kind"]) == "rhythm":
						result = {"on_beat": bool(act["on_beat"]), "judged": int(act["judged"])}
					elif not cur.is_empty() and String(cur["kind"]) == "shot":
						result = {"spread_us": int(act["spread"]), "covered": bool(act["covered"])}
					r = p["s"].report(result, nowp)
					if bool(r["ok"]):
						made["reports"] += 1
				"stop":
					r = p["s"].stop(nowp)
					if bool(r["ok"]) and not bool(r.get("repeat", false)):
						made["stops"] += 1
				"pump":
					for qi in n:
						router.put(String(ps[qi]["id"]), ps[qi]["s"].again(null if (step["blind"] as Array).has(qi) else float(now)))
			if r.has("send"):
				router.put(String(p["id"]), r)
		router.flush_random(drng, float(now))
		if bool(step["pump_after"]):
			for i in n:
				router.put(String(ps[i]["id"]), ps[i]["s"].again(null if (step["blind"] as Array).has(i) else float(now + 100)))
			router.flush_random(drng, float(now + 100))
	# the last pump: every phone has its clock, and says again what it has said
	router.nows = {}
	var final_now: float = float(100000 + k * 1500)
	for i in n:
		router.put(String(ps[i]["id"]), ps[i]["s"].again(final_now))
	router.flush_random(drng, final_now)
	var readers: Array = []
	for i in n:
		readers.append(_readers(ps[i]["s"]))
	return {"readers": readers, "made": made, "log": router.heard.duplicate(), "ps": ps}


## Which reader first differs between two runs of one script: "" for none.
func _first_difference(a: Array, b: Array) -> String:
	for i in a.size():
		var ra: Dictionary = a[i]
		var rb: Dictionary = b[i]
		for key: String in ra:
			if ra[key] != rb.get(key):
				return "phone %d, %s: %s != %s" % [i, key, str(ra[key]).substr(0, 300), str(rb.get(key)).substr(0, 300)]
	return ""


## Run 2 of the frozen corpus: fresh phones with run 1's keys, allies and own
## readings, that MAKE NOTHING. Each is handed what run 1's phone itself made and
## held (its own messages, and its two local facts: an offer it declined, a leave
## it made with no clock), then hears every message run 1's phone heard, at the
## instant it heard it, the messages of each instant in an order `order_seed`
## picks, some twice. Returns every phone's readers.
func _replay(plan: Dictionary, first: Dictionary, order_seed: int) -> Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = order_seed
	var readers: Array = []
	for i in int(plan["n"]):
		var me: String = _id(i)
		var src: Object = (first["ps"][i] as Dictionary)["s"]
		var ally_ids: Array = []
		for j: int in plan["allies"][i]:
			ally_ids.append(_id(j))
		var fresh: Object = Act.new(Keys.key(i), ally_ids)
		for key: String in src._held:
			var slots: Dictionary = (src._held[key] as Dictionary)["slots"]
			if slots.has(me):
				var counters: Array = (slots[me] as Dictionary).keys()
				counters.sort()
				for c: int in counters:
					fresh._put((slots[me] as Dictionary)[c])
		fresh._declined = src._declined.duplicate()
		fresh._left_at = src._left_at.duplicate()
		var own: Dictionary = OWN_OK if bool(plan["good"][i]) else OWN_BAD
		var entries: Array = (first["log"] as Array).filter(func(h: Dictionary) -> bool: return String(h["by"]) == me)
		var k: int = 0
		while k < entries.size():
			var end: int = k
			while end < entries.size() and entries[end]["at"] == entries[k]["at"]:
				end += 1
			var group: Dictionary = {}
			for h: Dictionary in entries.slice(k, end):
				group[str((h["msg"] as Dictionary)["sg"]) + String(h["from"])] = h
			var deck: Array = group.values()
			for h: Dictionary in group.values():
				if rng.randf() < 0.3:
					deck.append(h)
			for x in range(deck.size() - 1, 0, -1):
				var y: int = rng.randi_range(0, x)
				var tmp: Variant = deck[x]
				deck[x] = deck[y]
				deck[y] = tmp
			for h: Dictionary in deck:
				fresh.hear(String(h["from"]), (h["msg"] as Dictionary).duplicate(true), h["at"], own)
			k = end
		readers.append(_readers(fresh))
	return readers


## THE PROPERTY, in two forms. 200 seeded scripts; each is run twice, the messages
## of each run delivered in a different seeded order with duplicates (the live
## form: phones answer as they hear, so replies and repairs are in it), and run 1
## is then FROZEN as a corpus and heard by fresh phones that make nothing, each
## in its own seeded order with duplicates (the replay). On every phone every
## reader, at three instants, must be equal in all three. A failure prints the seed.
func _test_convergence() -> void:
	var started: int = Time.get_ticks_msec()
	var bad: Array = []
	var bad_frozen: Array = []
	var shown: int = 0
	var seen: Dictionary = {"scripts_with_start": 0, "lost": 0, "cancelled": 0, "results": 0, "left": 0, "left_blind": 0, "stops": 0, "joined_two": 0, "shot": 0, "offered": 0}
	var held_total: int = 0
	var heard_total: int = 0
	for i in SCRIPTS:
		var plan: Dictionary = _plan(1000 + i)
		var one: Dictionary = _run(plan, 7 * (1000 + i) + 1)
		var two: Dictionary = _run(plan, 11 * (1000 + i) + 2)
		var diff: String = _first_difference(one["readers"], two["readers"])
		if diff != "":
			bad.append(1000 + i)
			if shown < 3:
				shown += 1
				print("FAIL: convergence seed %d: %s" % [1000 + i, diff])
		var frozen: String = _first_difference(one["readers"], _replay(plan, one, 13 * (1000 + i) + 3))
		if frozen != "":
			bad_frozen.append(1000 + i)
			if shown < 3:
				shown += 1
				print("FAIL: frozen corpus seed %d: %s" % [1000 + i, frozen])
		heard_total += (one["log"] as Array).size()
		var made: Dictionary = one["made"]
		if int(made["starts"]) > 0:
			seen["scripts_with_start"] += 1
		if int(made["left"]) > 0:
			seen["left"] += 1
		if int(made["left_blind"]) > 0:
			seen["left_blind"] += 1
		if int(made["stops"]) > 0:
			seen["stops"] += 1
		var any_lost: bool = false
		var any_cancel: bool = false
		var any_result: bool = false
		var any_two: bool = false
		var any_shot: bool = false
		var any_offer: bool = false
		for r: Dictionary in one["readers"]:
			held_total += (r["held"] as Array).size()
			for t: int in INSTANTS:
				if not (r["lost%d" % t] as Array).is_empty():
					any_lost = true
				var cur: Dictionary = r["current%d" % t]
				if not cur.is_empty():
					if bool(cur["cancelled"]):
						any_cancel = true
					if String(cur["kind"]) == "shot" and (r["roster%d" % t] as Array).size() >= 2:
						any_shot = true
					if String(cur["state"]) == "offered":
						any_offer = true
				if not (r["results%d" % t] as Dictionary).is_empty():
					any_result = true
				if (r["roster%d" % t] as Array).size() >= 2:
					any_two = true
		for pair: Array in [["lost", any_lost], ["cancelled", any_cancel], ["results", any_result], ["joined_two", any_two], ["shot", any_shot], ["offered", any_offer]]:
			if bool(pair[1]):
				seen[pair[0]] += 1
	check(bad.is_empty(), "convergence (live): %d seeded scripts of three to five phones, each delivered in two different seeded orders with duplicates, the phones answering as they hear: every reader equal on every phone at three instants (failing seeds: %s)" % [SCRIPTS, str(bad)])
	check(bad_frozen.is_empty(), "convergence (frozen corpus): the same %d scripts, run 1 recorded and heard again by fresh phones that make nothing, each in its own seeded order with duplicates (%d hearings): every reader equal to run 1's on every phone (failing seeds: %s)" % [SCRIPTS, heard_total, str(bad_frozen)])
	print("convergence coverage: %s, %d messages held in all, %d ms" % [str(seen), held_total, Time.get_ticks_msec() - started])
	check(int(seen["scripts_with_start"]) >= 150 and int(seen["lost"]) >= 20 and int(seen["cancelled"]) >= 20 and int(seen["results"]) >= 30 and int(seen["left"]) >= 20 and int(seen["left_blind"]) >= 10 and int(seen["joined_two"]) >= 80 and int(seen["shot"]) >= 10 and int(seen["offered"]) >= 20,
		"convergence: the scripts are not empty: starts, lost acts, cancels, kept results, leaves with and without a clock, rosters of two or more, shots taken by two or more, offers (%s)" % str(seen))
	# the same script run twice in the SAME order gives the same answers too (the run itself is deterministic)
	var plan0: Dictionary = _plan(1000)
	check(_first_difference(_run(plan0, 5)["readers"], _run(plan0, 5)["readers"]) == "", "convergence: control: one script, one delivery order, run twice: identical")


func _test_source() -> void:
	var expected: Array = [Spine.RADIO.act_start, Spine.RADIO.act_join, Spine.RADIO.act_leave,
		Spine.RADIO.act_stop, Spine.RADIO.act_report]
	var actual: Array = Act.REQUIRED.keys()
	actual.sort()
	expected.sort()
	check(actual == expected and Array(Act.SEND_ORDER) == [Spine.RADIO.act_start, Spine.RADIO.act_join,
		Spine.RADIO.act_leave, Spine.RADIO.act_stop, Spine.RADIO.act_report]
		and Act.OPTIONAL.keys() == [Spine.RADIO.act_start],
		"act wire schema uses exactly the named radio kinds")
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
	check(loaded == ["res://scripts/logic/floor/spine.gd", "res://scripts/logic/journal/tangle.gd", "res://scripts/logic/mesh/beat.gd", "res://scripts/logic/mesh/clean.gd", "res://scripts/logic/mesh/shot_gate.gd"],
		"source: it loads Spine, the wallet's signing, and beat, shot gate and boundary check of this folder, nothing else %s" % str(loaded))
	var clockless: bool = true
	for call: String in ["Time.", "OS.", "Clock", "randi", "randf", "FileAccess", "DirAccess", "await", "Timer", "Input."]:
		if text.contains(call):
			clockless = false
	check(clockless, "source: no system time, no clock, no file, no timer, no randomness but the key's own (the act id's default)")
	check(text.contains("generate_random_bytes") and text.count("generate_random_bytes") == 1 and text.contains("_ids.is_valid()"), "source: the one random source is the act id's default, behind the handed-in source")
