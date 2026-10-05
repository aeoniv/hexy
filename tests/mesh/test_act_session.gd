extends SceneTree
## Step B11, slices 3 to 5 (the pure half the three acts share): scripts/logic/
## mesh/act_session.gd -- one shared act from its start to its end, with
## stand-in phones (one instance each, its own test key, passing dictionaries to
## each other as the mesh would, each message through a JSON round trip, a
## capture of every message put on the wire).
##
## Gates of B11 held here: a phone that did not join, or left with one tap, plays
## and records nothing; nothing plays or records before the starter's tap and the
## countdown; an ally that joined once joins the next act by itself, with no tap;
## a start is refused while the room's clock is not ready; a forged or unsigned
## start changes nothing; the shot's arm is refused naming the late phone, then
## accepted; only a result leaves a phone for a rhythm.

const Act := preload("res://scripts/logic/mesh/act_session.gd")
const Beat := preload("res://scripts/logic/mesh/beat.gd")
const Gate := preload("res://scripts/logic/mesh/shot_gate.gd")
const Clean := preload("res://scripts/logic/mesh/clean.gd")
const RoomClock := preload("res://scripts/logic/mesh/room_clock.gd")
const Tangle := preload("res://scripts/logic/journal/tangle.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const SRC := "res://scripts/logic/mesh/act_session.gd"

## Keys a message of an act may carry, at any depth (everything else is a leak).
const WIRE_KEYS: Array[String] = ["m", "v", "by", "act", "kind", "at", "members", "args", "len_ms", "pk", "sg",
	"result", "on_beat", "judged", "spread_us", "covered", "period_ms", "track"]
## Names a motion stream or a position would be carried under.
const MOTION_NAMES: Array[String] = ["step", "accel", "gyro", "position", "velocity", "motion", "stream", "times", "sample"]

var failures: int = 0
var checks: int = 0
var capture: Array = []
var phones: Dictionary = {}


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
	_test_roster_rules()
	_test_replay_and_time()
	_test_busy_and_order()
	_test_shot()
	_test_song_and_late_join()
	_test_end_and_cancel()
	_test_again()
	_test_allies_as_data()
	_test_clean_boundary()
	_test_source()
	print("--- %d checks, %d failed ---" % [checks, failures])
	quit(1 if failures > 0 else 0)


# -- the stand-in phones --------------------------------------------------------

## A phone: its own test key (0..7), the allies it already has (key indices).
func _phone(key_index: int, ally_ids: Array = []) -> Dictionary:
	var k: CryptoKey = Keys.key(key_index)
	var id: String = Tangle.id_of_key(Tangle.public_of(k))
	var p: Dictionary = {"id": id, "key": k, "s": Act.new(k, ally_ids)}
	phones[id] = p
	return p


func _reset() -> void:
	capture = []
	phones = {}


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


## Puts what `result` says must be sent on the wire, in order; each message is
## captured, carried through a JSON round trip and heard by its addressee at
## `now`; what that phone answers goes on the wire too. Returns every answer:
## [{"by": id, "m": kind, "from": id, "r": answer}].
func _deliver(from: Dictionary, result: Dictionary, now: Variant) -> Array:
	var queue: Array = []
	for item: Dictionary in result["send"]:
		queue.append([from["id"], item])
	var heard: Array = []
	while not queue.is_empty():
		var q: Array = queue.pop_front()
		var item: Dictionary = q[1]
		capture.append({"from": String(q[0]), "to": String(item["to"]), "msg": (item["msg"] as Dictionary).duplicate(true)})
		var wire: Dictionary = JSON.parse_string(JSON.stringify(item["msg"]))
		var dst: Dictionary = phones[String(item["to"])]
		var r: Dictionary = dst["s"].hear(String(q[0]), wire, now)
		heard.append({"by": dst["id"], "m": String(wire["m"]), "from": String(q[0]), "r": r})
		for s: Dictionary in r["send"]:
			queue.append([dst["id"], s])
	return heard


## The answer a phone gave to a message of a kind.
func _answer(heard: Array, p: Dictionary, kind: String) -> Dictionary:
	for h: Dictionary in heard:
		if String(h["by"]) == String(p["id"]) and String(h["m"]) == kind:
			return h["r"]
	return {}


func _kinds() -> Array:
	var out: Array = []
	for c: Dictionary in capture:
		out.append(String((c["msg"] as Dictionary)["m"]))
	return out


## One signed message of any key, made by hand (the way a forger or a phone that
## holds no act would make it); the session's own spelling and signature.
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


## The start message of a fresh act from `starter` to the room, as the wire has it.
func _start_msg(_starter: Dictionary, result: Dictionary, to: Dictionary) -> Dictionary:
	for item: Dictionary in result["send"]:
		if String(item["to"]) == String(to["id"]):
			return _wire(item["msg"])
	return {}


# -- the tests -----------------------------------------------------------------------

func _test_controls() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1)
	check(a["s"].my_id() == Tangle.id_of_key(Tangle.public_of(Keys.key(0))) and a["id"] != b["id"], "control: a phone's id is the hash of its key")
	var r: Dictionary = a["s"].start("rhythm", _clock(100000), [a["id"], b["id"]], {"period_ms": 600})
	var msg: Dictionary = _start_msg(a, r, b)
	check(bool(r["ok"]) and Act.message_error(msg) == "", "control: a genuine start holds against its own key (signature, id from key)")
	check(Act.message_error(null) == "not an act message" and Act.message_error({}) == "not an act message" and Act.message_error({"m": "match_wish"}) == "not an act message" and Act.message_error({"m": "act_start"}) == "unsigned",
		"control: null, empty, another message's kind are no act message; one with no signature is unsigned")
	check(String(msg["m"]) == "act_start" and int(msg["v"]) == 1 and msg["by"] == a["id"], "control: the start says what it is, its version and who made it")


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
	var alone: Dictionary = a["s"].start("song", _clock(100000), [a["id"]])
	check(not bool(alone["ok"]) and String(alone["reason"]).contains("no other Hexy"), "start: with no other Hexy in the room it is refused (%s)" % String(alone["reason"]))
	check(not bool(a["s"].start("song", _clock(100000), ["x", 5, null, a["id"]])["ok"]), "start: ids that are not Hexys do not make a room")
	check(not bool(a["s"].start("rhythm", _clock(100000), room)["ok"]) and String(a["s"].start("rhythm", _clock(100000), room)["reason"]).contains("period"), "start: a rhythm without its period is refused")
	for period: Variant in [499, 2001, 0, 600.5, "600", null, true]:
		check(not bool(a["s"].start("rhythm", _clock(100000), room, {"period_ms": period})["ok"]), "start: a rhythm with a period of %s is refused" % str(period))
	check(not bool(a["s"].start("song", _clock(100000), room, {}, {}, 999)["ok"]) and not bool(a["s"].start("song", _clock(100000), room, {}, {}, 10001)["ok"]), "start: a countdown under 1 s or over 10 s is refused")
	check(not bool(a["s"].start("song", _clock(100000), room, {}, {}, -1, 0)["ok"]) and not bool(a["s"].start("song", _clock(100000), room, {}, {}, -1, Act.MAX_LEN_MS + 1)["ok"]), "start: an act of no length, or longer than an hour, is refused")
	var nested: Dictionary = a["s"].start("song", _clock(100000), room, {"track": {"deep": 1}})
	var fractional: Dictionary = a["s"].start("song", _clock(100000), room, {"gain": 0.5})
	check(not bool(nested["ok"]) and not bool(fractional["ok"]) and String(nested["reason"]).contains("flat"), "start: the args are flat data: no nested dictionary, no fraction (%s)" % String(nested["reason"]))
	var leak: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600, "frame_rate": 30})
	check(not bool(leak["ok"]) and String(leak["reason"]).contains("image- or audio-shaped") and (leak["send"] as Array).is_empty() and (a["s"].current() as Dictionary).is_empty(),
		"start: the boundary check looks at what leaves: an arg named frame_rate is refused and nothing is held (%s)" % String(leak["reason"]))
	var crowd: Array = []
	for i in 17:
		crowd.append(("%02x" % (i + 1)).repeat(32))
	check(String(a["s"].start("song", _clock(100000), crowd)["reason"]) == "too many Hexys for one act" or not bool(a["s"].start("song", _clock(100000), crowd)["ok"]), "start: a room of more than 16 is refused")
	check(capture.is_empty() and (a["s"].current() as Dictionary).is_empty(), "start: none of the refusals sent or held anything")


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
	for cap: Dictionary in capture:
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
	check(no_motion and allowed, "flow: no message holds a key outside the act's own, none named a step, an acceleration, a position, a stream; every one passes the boundary check")
	# Leave: one tap
	var lv: Dictionary = c["s"].leave(107000)
	check(bool(lv["ok"]) and (lv["send"] as Array).size() == 3 and c["s"].phase(107000) == "left" and not bool(c["s"].buzzes(107000)) and not bool(c["s"].active(107000)),
		"flow: C leaves with one tap: C buzzes nothing from then on")
	_deliver(c, lv, 107010)
	var ab: Array = _sorted([a["id"], b["id"]])
	check(a["s"].roster() == ab and b["s"].roster() == ab and bool(a["s"].buzzes(107000)) and bool(b["s"].buzzes(107000)), "flow: the others go on: A and B still buzz, and no longer count C")
	check(c["s"].allies() == [a["id"]] and not bool(c["s"].buzzes(120000)) and String(c["s"].leave(107100)["reason"]) == "this phone is not in an act", "flow: C stays A's ally, stays out of this act to its end, and cannot leave twice")
	var dec: Dictionary = d["s"].leave(107000)
	check(bool(dec["ok"]) and (dec["send"] as Array).is_empty() and d["s"].phase(107000) == "left", "flow: D, who only held the offer, declines it: nothing is sent")
	# Stop: any joined phone, the earliest wins
	var sb: Dictionary = b["s"].stop(108000)
	var sa: Dictionary = a["s"].stop(108200)
	check(bool(sb["ok"]) and bool(sa["ok"]) and a["s"].current()["stop_at"] == 108700 and b["s"].current()["stop_at"] == 108500, "flow: B stops at 108000 (the end 500 ms out: 108500), A at 108200 (108700)")
	_deliver(b, sb, 108010)
	_deliver(a, sa, 108210)
	check(a["s"].current()["stop_at"] == 108500 and b["s"].current()["stop_at"] == 108500 and c["s"].current()["stop_at"] == 108500, "flow: the earliest stop wins on every phone, left or not")
	check(bool(a["s"].buzzes(108499)) and not bool(a["s"].buzzes(108500)) and a["s"].phase(108500) == "ended" and not bool(b["s"].buzzes(108500)), "flow: the act ends at that instant on A and B together")
	var end_a: Dictionary = a["s"].tick(108500)
	check(bool(end_a["ended"]) and not bool(a["s"].tick(108501)["ended"]), "flow: the end is said once")
	check(String(d["s"].stop(108000)["reason"]) == "this phone is not in an act" and String(c["s"].stop(108000)["reason"]) == "this phone is not in an act", "flow: a phone that left or declined does not stop it")
	# the next act: B, an ally now, joins by itself; C too, though it left the last; D is asked
	var s2: Dictionary = a["s"].start("rhythm", _clock(109000), room, {"period_ms": 800})
	check(bool(s2["ok"]) and s2["at"] == 114000, "flow: A starts the next act at 109000 (A's last one has ended)")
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


func _sorted(ids: Array) -> Array:
	var out: Array = ids.duplicate()
	out.sort()
	return out


func _test_forged_and_unsigned() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2)
	var d: Dictionary = _phone(3)
	var room: Array = _members([a, b, c])
	var s: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	var good: Dictionary = _start_msg(a, s, b)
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
	cases.append([m4, "forged", "the kind changed (a rhythm made a song)"])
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
	cases.append([_forge(Keys.key(2), {"m": "act_start", "v": 1, "by": a["id"], "act": "1".repeat(32), "kind": "rhythm", "at": 105000, "members": room, "args": {"period_ms": 600}}), "forged", "C's key under A's id"])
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
	m13["v"] = 2
	cases.append([m13, "not an act message", "another version"])
	var m14: Dictionary = good.duplicate(true)
	m14.erase("members")
	cases.append([m14, "not an act message", "a field less"])
	cases.append([_forge(Keys.key(0), {"m": "act_start", "v": 1, "by": a["id"], "act": "2".repeat(32), "kind": "karaoke", "at": 105000, "members": room, "args": {}}), "not an act message", "a kind that is no act, even properly signed"])
	cases.append([_forge(Keys.key(0), {"m": "act_start", "v": 1, "by": a["id"], "act": "3".repeat(32), "kind": "rhythm", "at": 105000, "members": [room[1], room[0], room[2]], "args": {"period_ms": 600}}), "not an act message", "a room not in order, even properly signed"])
	cases.append([_forge(Keys.key(0), {"m": "act_start", "v": 1, "by": a["id"], "act": "4".repeat(32), "kind": "rhythm", "at": 105000, "members": [b["id"], c["id"]], "args": {"period_ms": 600}}), "not an act message", "a room without its starter, even properly signed"])
	var m_frac: Dictionary = _forge(Keys.key(0), {"m": "act_start", "v": 1, "by": a["id"], "act": "5".repeat(32), "kind": "rhythm", "at": 105000, "members": room, "args": {"period_ms": 600}})
	m_frac["at"] = 105000.5
	cases.append([m_frac, "not an act message", "an instant that is not a whole number (signed whole)"])
	cases.append([_forge(Keys.key(0), {"m": "act_start", "v": 1, "by": a["id"], "act": "6".repeat(32), "kind": "rhythm", "at": 105000, "members": room, "args": {"period_ms": 100}}), "not an act message", "a rhythm with a period it may not have, even properly signed"])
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
	var rb_other: Dictionary = b2["s"].hear(String(d["id"]), _start_msg(d, elsewhere, a), 100100)
	check(not bool(rb_other["ok"]) and rb_other["reason"] == "not addressed to this phone" and (b2["s"].current() as Dictionary).is_empty(), "forged: a start whose room does not hold this phone is refused, nothing held")
	# none of that burned the genuine start
	var genuine: Dictionary = b2["s"].hear(String(a["id"]), good, 100100)
	check(bool(genuine["ok"]) and bool(genuine["joined"]) and b2["s"].phase(100100) == "counting", "forged: the genuine start is still taken afterwards (an ally: joined)")


## What each other message may and may not do, with hand-made signed ones.
func _test_roster_rules() -> void:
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
	# a join, leave, stop or report from a phone that is not in the act's room
	for item: Array in [
		[{"m": "act_join", "v": 1, "by": e["id"], "act": act}, "a join"],
		[{"m": "act_leave", "v": 1, "by": e["id"], "act": act}, "a leave"],
		[{"m": "act_stop", "v": 1, "by": e["id"], "act": act, "at": 106000}, "a stop"],
		[{"m": "act_report", "v": 1, "by": e["id"], "act": act, "result": {"on_beat": true, "judged": 9}}, "a report"],
	]:
		var r: Dictionary = b["s"].hear(String(e["id"]), _forge(Keys.key(4), item[0]), 106000)
		check(not bool(r["ok"]) and r["reason"] == "not in this act's room" and b["s"].roster() == _sorted([a["id"], b["id"], c["id"]]), "roster: %s from a phone not in the room changes nothing (%s)" % [String(item[1]), String(r["reason"])])
	# a stop and a report from a member of the room that has not joined
	var stop_d: Dictionary = b["s"].hear(String(d["id"]), _forge(Keys.key(3), {"m": "act_stop", "v": 1, "by": d["id"], "act": act, "at": 106000}), 106000)
	var report_d: Dictionary = b["s"].hear(String(d["id"]), _forge(Keys.key(3), {"m": "act_report", "v": 1, "by": d["id"], "act": act, "result": {"on_beat": true, "judged": 9}}), 106000)
	var leave_d: Dictionary = b["s"].hear(String(d["id"]), _forge(Keys.key(3), {"m": "act_leave", "v": 1, "by": d["id"], "act": act}), 106000)
	check(not bool(stop_d["ok"]) and stop_d["reason"] == "not in this act" and not bool(report_d["ok"]) and report_d["reason"] == "not in this act" and not bool(leave_d["ok"]), "roster: a stop, a report or a leave from a member who has not joined changes nothing")
	check(b["s"].current().get("stop_at") == null and b["s"].results().is_empty(), "roster: so no stop is held and no result is kept")
	# another act's number
	var other: Dictionary = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_join", "v": 1, "by": c["id"], "act": "9".repeat(32)}), 106000)
	check(not bool(other["ok"]) and other["reason"] == "no such act on this phone", "roster: a join for an act this phone does not hold changes nothing")
	# a stop before the act begins, or from far off the clock
	var early: Dictionary = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_stop", "v": 1, "by": c["id"], "act": act, "at": 104999}), 106000)
	var far: Dictionary = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_stop", "v": 1, "by": c["id"], "act": act, "at": 130000}), 106000)
	check(not bool(early["ok"]) and early["reason"] == "stops before the act begins" and not bool(far["ok"]) and far["reason"] == "not on a clock this room shares", "roster: a stop before the instant, or not on the room's clock, changes nothing")
	# a forged report: a result changed after it was signed
	var rep: Dictionary = c["s"].report({"on_beat": true, "judged": 12}, 106000)
	var wire: Dictionary = _wire((rep["send"] as Array)[0]["msg"])
	wire["result"]["judged"] = 40
	var forged: Dictionary = b["s"].hear(String(c["id"]), wire, 106000)
	check(not bool(forged["ok"]) and forged["reason"] == "forged" and b["s"].results().is_empty(), "roster: a result changed after signing is forged; nothing is kept")
	# a report that is not a result, properly signed by a joined phone
	var steps: Dictionary = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_report", "v": 1, "by": c["id"], "act": act, "result": {"on_beat": true, "judged": 9, "steps": 4}}), 106000)
	check(not bool(steps["ok"]) and b["s"].results().is_empty(), "roster: a properly signed report with a key more than the result's two is refused (%s)" % String(steps["reason"]))
	var nested: Dictionary = b["s"].hear(String(c["id"]), _forge(Keys.key(2), {"m": "act_report", "v": 1, "by": c["id"], "act": act, "result": {"on_beat": true, "judged": [100010, 100620]}}), 106000)
	check(not bool(nested["ok"]) and b["s"].results().is_empty(), "roster: and one that carries step times where a count belongs is refused")
	var good: Dictionary = b["s"].hear(String(c["id"]), _wire((rep["send"] as Array)[0]["msg"]), 106000)
	var twice: Dictionary = b["s"].hear(String(c["id"]), _wire((rep["send"] as Array)[0]["msg"]), 106001)
	check(bool(good["ok"]) and good["kept"] == {"by": c["id"], "result": {"on_beat": true, "judged": 12}} and not bool(twice["ok"]) and twice["reason"] == "already reported", "roster: the genuine report is kept once, a copy of it changes nothing")
	# a song reports nothing
	check(String(Act.result_error("song", {"on_beat": true, "judged": 1})) == "a song reports nothing" and Act.result_error("rhythm", {"on_beat": true, "judged": 1}) == "" and Act.result_error("shot", {"spread_us": 5, "covered": true}) == "",
		"roster: a song reports nothing; a rhythm and a shot each their own two keys")


func _test_replay_and_time() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var s: Dictionary = a["s"].start("rhythm", _clock(100000), _members([a, _phone(1), _phone(2)]), {"period_ms": 600})
	var b: Dictionary = phones[_id(1)]
	var msg: Dictionary = _start_msg(a, s, b)
	var first: Dictionary = b["s"].hear(String(a["id"]), msg, 100050)
	var second: Dictionary = b["s"].hear(String(a["id"]), msg, 150000)
	check(bool(first["ok"]) and not bool(second["ok"]) and second["reason"] == "replayed" and b["s"].current()["act"] == s["act"], "replay: the same start heard twice is refused the second time (even long after), the act is the first")
	# the room's clock: a phone that cannot read it
	_reset()
	a = _phone(0)
	b = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2)
	s = a["s"].start("rhythm", _clock(100000), _members([a, b, c]), {"period_ms": 600})
	msg = _start_msg(a, s, b)
	var blind: Dictionary = b["s"].hear(String(a["id"]), msg, null)
	check(not bool(blind["ok"]) and blind["reason"] == Act.REASON_CLOCK and (b["s"].current() as Dictionary).is_empty(), "time: a phone whose room clock is not ready takes no start, and holds nothing")
	var later: Dictionary = b["s"].hear(String(a["id"]), msg, 100100)
	check(bool(later["ok"]) and bool(later["joined"]), "time: the same start, once its clock is ready, is taken (the refusal did not burn it)")
	check(b["s"].phase(null) == "no_clock" and not bool(b["s"].buzzes(null)) and b["s"].countdown(null) == null and b["s"].tick(null)["phase"] == "no_clock", "time: a joined phone whose clock is lost cannot know the instant: no clock, nothing buzzes, no countdown")
	check(not bool(b["s"].buzzes(NAN)) and not bool(b["s"].buzzes("105000")) and bool(b["s"].buzzes(105000.4)), "time: a time that is not a number is no time")
	# too far ahead, too late
	var cases: Array = [[89999, false, "not on a clock this room shares"], [90000, true, ""], [110000, true, ""], [110001, false, "stale"]]
	for item: Array in cases:
		var p: Dictionary = _phone(1, [_id(0)])
		var r: Dictionary = p["s"].hear(String(a["id"]), msg, item[0])
		check(bool(r["ok"]) == bool(item[1]) and (item[1] or String(r["reason"]) == String(item[2])), "time: a rhythm start for 105000 heard at %d: %s" % [int(item[0]), "taken" if bool(item[1]) else String(r["reason"])])
		phones.erase(p["id"])
	# a rhythm late in time is joined mid-act (a rhythm takes late joiners)
	var late: Dictionary = _phone(1, [_id(0)])
	late["s"].hear(String(a["id"]), msg, 108000)
	check(bool(late["s"].buzzes(108000)) and late["s"].phase(108000) == "running", "time: a rhythm heard after its instant (within 5 s) is joined mid-act and buzzes at once")


func _test_busy_and_order() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2, [_id(0)])
	var room: Array = _members([a, b, c])
	var s: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	_deliver(a, s, 100050)
	# one act at a time
	var again_a: Dictionary = a["s"].start("song", _clock(101000), room)
	var again_b: Dictionary = b["s"].start("rhythm", _clock(101000), room, {"period_ms": 600})
	check(not bool(again_a["ok"]) and again_a["reason"] == Act.REASON_BUSY and not bool(again_b["ok"]) and again_b["reason"] == Act.REASON_BUSY, "busy: a phone in an act that is on, counting or running, cannot start another")
	check(not bool(a["s"].start("song", _clock(106000), room)["ok"]), "busy: nor while it is running")
	# two starts at once: the earlier instant wins on every phone, no election
	_reset()
	var p: Dictionary = _phone(0, [_id(1), _id(2)])
	var q: Dictionary = _phone(1, [_id(0), _id(2)])
	var r: Dictionary = _phone(2, [_id(0), _id(1)])
	var rm: Array = _members([p, q, r])
	var sp: Dictionary = p["s"].start("rhythm", _clock(100000), rm, {"period_ms": 600})
	var sq: Dictionary = q["s"].start("rhythm", _clock(99900), rm, {"period_ms": 700})
	check(sp["at"] == 105000 and sq["at"] == 104900, "order: P taps at 100000 (instant 105000), Q 100 ms earlier (instant 104900)")
	var heard: Array = _deliver(p, sp, 100100)
	heard.append_array(_deliver(q, sq, 100100))
	var acts: Array = [p["s"].current()["act"], q["s"].current()["act"], r["s"].current()["act"]]
	check(acts[0] == sq["act"] and acts[1] == sq["act"] and acts[2] == sq["act"], "order: all three end in Q's act, the earlier instant (P's own gave way)")
	check(bool(_answer(heard, q, "act_start")["ok"]) == false and String(_answer(heard, q, "act_start")["reason"]) == Act.REASON_BUSY, "order: Q, hearing P's later start, keeps its own: refused as busy")
	var all3: Array = _sorted([p["id"], q["id"], r["id"]])
	check(p["s"].roster() == all3 and q["s"].roster() == all3 and r["s"].roster() == all3, "order: and all three have joined it (P, who tapped Start, joined the winner by itself)")
	check(bool(p["s"].buzzes(104900)) and bool(q["s"].buzzes(104900)) and bool(r["s"].buzzes(104900)) and int(p["s"].current()["args"]["period_ms"]) == 700, "order: they buzz together at 104900 on Q's period (700)")
	# the same instant: the smaller act number
	_reset()
	p = _phone(0, [_id(1), _id(2)])
	q = _phone(1, [_id(0), _id(2)])
	r = _phone(2, [_id(0), _id(1)])
	rm = _members([p, q, r])
	sp = p["s"].start("song", _clock(100000), rm)
	sq = q["s"].start("song", _clock(100000), rm)
	_deliver(p, sp, 100100)
	_deliver(q, sq, 100100)
	var smaller: String = String(sp["act"]) if String(sp["act"]) < String(sq["act"]) else String(sq["act"])
	check(p["s"].current()["act"] == smaller and q["s"].current()["act"] == smaller and r["s"].current()["act"] == smaller, "order: two starts at the same instant: all three end in the one with the smaller number")
	# a running act does not give way
	_reset()
	p = _phone(0, [_id(1)])
	q = _phone(1, [_id(0)])
	r = _phone(2)
	rm = _members([p, q, r])
	sp = p["s"].start("rhythm", _clock(100000), rm, {"period_ms": 600})
	_deliver(p, sp, 100050)
	var intruder: Dictionary = r["s"].start("rhythm", _clock(106000), rm, {"period_ms": 600})
	var heard2: Array = _deliver(r, intruder, 106050)
	check(bool(intruder["ok"]) and String(_answer(heard2, p, "act_start")["reason"]) == Act.REASON_BUSY and String(_answer(heard2, q, "act_start")["reason"]) == Act.REASON_BUSY and p["s"].current()["act"] == sp["act"],
		"order: a start that comes while an act is running changes nothing on the phones in it")


func _test_shot() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2, [_id(0)])
	var d: Dictionary = _phone(3)
	var room: Array = _members([a, b, c, d])
	var q: Callable = func(jitter: float, age: int) -> Dictionary: return {"ok": true, "jitter_ms": jitter, "age_ms": age}
	var bad: Dictionary = {b["id"]: q.call(0.4, 1200), c["id"]: q.call(1.8, 3000), d["id"]: q.call(0.6, 900)}
	var refused: Dictionary = a["s"].start("shot", _clock(100000), room, {}, bad)
	check(not bool(refused["ok"]) and refused["late"] == [c["id"]] and String(refused["reason"]).contains(Gate.short(c["id"])) and String(refused["reason"]).contains("1.8"),
		"shot: the arm is refused while C's clock is over 1 ms of jitter, naming C (%s)" % String(refused["reason"]))
	check((refused["send"] as Array).is_empty() and a["s"].phase(100000) == "idle" and (a["s"].current() as Dictionary).is_empty() and capture.is_empty(), "shot: and nothing was sent or held")
	var old: Dictionary = {b["id"]: q.call(0.4, 1200), c["id"]: q.call(0.3, 600000), d["id"]: q.call(0.6, 900)}
	var refused_old: Dictionary = a["s"].start("shot", _clock(100000), room, {}, old)
	check(not bool(refused_old["ok"]) and refused_old["late"] == [c["id"]] and String(refused_old["reason"]).contains("10 minutes"), "shot: and while C's clock is over 5 minutes old (%s)" % String(refused_old["reason"]))
	check(not bool(a["s"].start("shot", _clock(100000), room)["ok"]), "shot: with nothing known of the other clocks it is refused too")
	var good: Dictionary = {b["id"]: q.call(0.4, 1200), c["id"]: q.call(0.7, 200), d["id"]: q.call(0.6, 900)}
	var s: Dictionary = a["s"].start("shot", _clock(100000), room, {}, good)
	check(bool(s["ok"]) and s["at"] == 102000 and (s["late"] as Array).is_empty(), "shot: C's clock mended, the arm goes, 2 s ahead (102000)")
	var heard: Array = _deliver(a, s, 100050)
	check(bool(_answer(heard, b, "act_start")["joined"]) and bool(_answer(heard, c, "act_start")["joined"]) and not bool(_answer(heard, d, "act_start")["joined"]), "shot: B and C, A's allies, join by themselves; D is asked")
	var rec_ok: bool = true
	for t: int in [100000, 101999]:
		for p: Dictionary in [a, b, c, d]:
			if p["s"].records(t):
				rec_ok = false
	check(rec_ok, "shot: nothing records before the instant, on any phone")
	check(bool(a["s"].records(102000)) and bool(b["s"].records(102000)) and bool(c["s"].records(102000)) and not bool(d["s"].records(102000)), "shot: at the instant A, B and C record; D, not joined, does not")
	check(not bool(b["s"].buzzes(102000)) and not bool(b["s"].plays(102000)), "shot: a shot is recorded, not played or buzzed")
	# the take has begun: too late to join
	var late: Dictionary = d["s"].join_ally(a["id"], 102500)
	check(bool(late["ok"]) and not bool(late["joined"]) and late["reason"] == "the take has begun" and d["s"].allies() == [a["id"]] and not bool(d["s"].records(103000)),
		"shot: D taps after the instant: A is its ally for the next, this take is not joined (%s)" % String(late["reason"]))
	var late_b: Object = Act.new(Keys.key(1), [a["id"]])
	var rl: Dictionary = late_b.hear(String(a["id"]), _start_msg(a, s, b), 102000)
	check(not bool(rl["ok"]) and rl["reason"] == "the take has begun", "shot: a phone that hears the start at its instant takes no part (the camera could not have bound)")
	# a rhythm's result is not a shot's, and a shot's is two keys and no more
	check(not bool(a["s"].report({"spread_us": 5, "covered": true, "frames": [1.0]}, 102600)["ok"]) and not bool(a["s"].report({"on_beat": true, "judged": 1}, 102600)["ok"]) and not bool(a["s"].report({"spread_us": 5, "covered": true, "at_ms": 102001.0}, 102600)["ok"]),
		"shot: a result with a frame list or a time stamp more, or a rhythm's result, is refused")
	# every phone keeps the frame nearest the instant, and says its spread
	var frames: Dictionary = {}
	var starts: Array = [101100.0, 101318.0, 101487.5]
	var who: Array = [a, b, c]
	for i in 3:
		var f: Array = []
		for k in 60:
			f.append(float(starts[i]) + float(k) * (1000.0 / 30.0))
		frames[who[i]["id"]] = f
	for p: Dictionary in who:
		var kept: Dictionary = Gate.nearest(frames[p["id"]], 102000.0)
		var rep: Dictionary = p["s"].report(Gate.result_of(kept), 102500)
		check(bool(rep["ok"]), "shot: %s says its spread (%d us)" % [String(p["id"]).substr(0, 4), int(Gate.result_of(kept)["spread_us"])])
		_deliver(p, rep, 102510)
	var moments: Array = []
	for p: Dictionary in who:
		moments.append(Gate.moment(102000, p["s"].roster(), p["s"].results()))
	check(moments[0] == moments[1] and moments[1] == moments[2] and bool((moments[0] as Dictionary)["complete"]) and (moments[0] as Dictionary)["who"] == _sorted([a["id"], b["id"], c["id"]]),
		"shot: the moment (who took part, the instant, each spread) is the same record on A, B and C")
	check(not (d["s"].roster() as Array).has(d["id"]), "shot: D did not take part and is not in it")
	# only the spread and whether it covered: no frame, no stamp
	var shots_ok: bool = true
	for cap: Dictionary in capture:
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
	var track: String = "ab".repeat(32)
	var s: Dictionary = a["s"].start("song", _clock(100000), room, {"track": track})
	check(bool(s["ok"]) and s["at"] == 105000, "song: a song starts five seconds ahead too")
	_deliver(a, s, 100050)
	check(b["s"].current()["args"] == {"track": track} and not bool(b["s"].plays(104999)) and bool(b["s"].plays(105000)) and not bool(b["s"].records(105000)) and not bool(b["s"].buzzes(105000)), "song: B plays from the instant; it names its track; it does not record or buzz")
	check(String(b["s"].report({"on_beat": true, "judged": 1}, 106000)["reason"]) == "a song reports nothing", "song: a song reports nothing")
	check(not bool(d["s"].plays(106000)), "song: D, not joined, plays nothing")
	# a late joiner lands mid-song (a song takes late joiners)
	var tap: Dictionary = d["s"].join_ally(a["id"], 120000)
	check(bool(tap["ok"]) and bool(tap["joined"]) and bool(d["s"].plays(120000)), "song: D taps 15 s into the song and joins it: it plays at once")
	# an offer lapses
	_reset()
	a = _phone(0)
	d = _phone(3)
	var s2: Dictionary = a["s"].start("song", _clock(100000), _members([a, d]))
	_deliver(a, s2, 100050)
	var lapsed: Dictionary = d["s"].join_ally(a["id"], 105000 + Act.OFFER_MS + 1)
	check(bool(lapsed["ok"]) and not bool(lapsed["joined"]) and lapsed["reason"] == "the offer has lapsed" and d["s"].allies() == [a["id"]], "song: a tap a minute past the instant makes an ally but joins nothing (%s)" % String(lapsed["reason"]))
	# a tap with no clock
	_reset()
	a = _phone(0)
	d = _phone(3)
	s2 = a["s"].start("song", _clock(100000), _members([a, d]))
	_deliver(a, s2, 100050)
	var blind: Dictionary = d["s"].join_ally(a["id"], null)
	check(bool(blind["ok"]) and not bool(blind["joined"]) and blind["reason"] == Act.REASON_CLOCK and d["s"].allies() == [a["id"]], "song: a tap while the room's clock is not ready makes an ally; the act is joined when the next one comes")
	# a tap on a Hexy with no act on offer
	var other: Dictionary = d["s"].join_ally(_id(6), 100100)
	check(bool(other["ok"]) and not bool(other["joined"]) and (other["send"] as Array).is_empty() and d["s"].allies() == _sorted([a["id"], _id(6)]), "song: a tap on another Hexy's node, with no act of its on offer, only makes it an ally")


func _test_end_and_cancel() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2, [_id(0)])
	var room: Array = _members([a, b, c])
	var s: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600}, {}, -1, 3000)
	check(bool(s["ok"]), "end: a rhythm of 3 s")
	_deliver(a, s, 100050)
	check(b["s"].current()["len_ms"] == 3000 and b["s"].phase(107999) == "running" and b["s"].phase(108000) == "ended" and not bool(b["s"].buzzes(108000)), "end: it ends by itself at its instant plus its length, on every phone")
	check(bool(b["s"].tick(108000)["ended"]) and not bool(b["s"].tick(108001)["ended"]), "end: and says so once")
	check(String(a["s"].stop(109000)["reason"]) == "the act is over", "end: a stop after the end is refused")
	# a stop in the countdown cancels the act: it never begins
	_reset()
	a = _phone(0)
	b = _phone(1, [_id(0)])
	c = _phone(2, [_id(0)])
	var d: Dictionary = _phone(3)
	room = _members([a, b, c, d])
	s = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	_deliver(a, s, 100050)
	var cancel: Dictionary = b["s"].stop(101000)
	check(bool(cancel["ok"]) and b["s"].current()["stop_at"] == 105000, "cancel: a stop in the countdown ends the act at its own instant: it never begins")
	_deliver(b, cancel, 101050)
	var any_play: bool = false
	for p: Dictionary in [a, b, c]:
		for t: int in [104999, 105000, 105001, 120000]:
			if p["s"].buzzes(t):
				any_play = true
	check(not any_play and a["s"].phase(105000) == "ended" and c["s"].phase(104999) == "counting", "cancel: no phone ever buzzes")
	var tk: Dictionary = c["s"].tick(105000)
	check(bool(tk["ended"]) and not bool(tk["go"]), "cancel: C says the act is over, never go")
	var late_tap: Dictionary = d["s"].join_ally(a["id"], 102000)
	check(bool(late_tap["ok"]) and not bool(late_tap["joined"]) and late_tap["reason"] == "the act was cancelled" and d["s"].allies() == [a["id"]] and not bool(d["s"].buzzes(106000)),
		"cancel: D, only offered, taps after the cancel: A is its ally, the act is not joined (%s)" % String(late_tap["reason"]))
	# after the end a new act may start from anyone
	var s2: Dictionary = c["s"].start("song", _clock(106000), room)
	check(bool(s2["ok"]), "cancel: and a new act can then start")


func _test_again() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1, [_id(0)])
	var c: Dictionary = _phone(2, [_id(0)])
	var room: Array = _members([a, b, c])
	var s: Dictionary = a["s"].start("rhythm", _clock(100000), room, {"period_ms": 600})
	# the start to B is lost on the way; C gets its start, but C's join never reaches A
	var join_c: Dictionary = c["s"].hear(String(a["id"]), _start_msg(a, s, c), 100050)
	check(bool(join_c["joined"]) and (join_c["send"] as Array).size() == 2 and a["s"].roster() == [a["id"]], "again: C joined by itself; its join was lost, A holds only itself")
	var say: Dictionary = a["s"].again(100500)
	check(bool(say["ok"]) and (say["send"] as Array).size() == 2 and _wire((say["send"] as Array)[0]["msg"]) == _wire((s["send"] as Array)[0]["msg"]), "again: A says its start once more, the very same signed start, to the others")
	var heard2: Array = _deliver(a, say, 100550)
	check(bool(_answer(heard2, b, "act_start")["joined"]) and String(_answer(heard2, c, "act_start")["reason"]) == "replayed", "again: B, who lacked it, takes it and joins; C, who had it, refuses the copy as replayed")
	var cj: Dictionary = c["s"].again(100600)
	check(bool(cj["ok"]) and (cj["send"] as Array).size() == 2, "again: C says its join once more")
	var heard3: Array = _deliver(c, cj, 100650)
	check(a["s"].roster() == _sorted([a["id"], b["id"], c["id"]]) and bool(_answer(heard3, a, "act_join")["ok"]), "again: A now holds C; a join heard twice changes nothing more")
	check(a["s"].roster() == b["s"].roster() and b["s"].roster() == c["s"].roster(), "again: the three rosters agree")
	check(not (a["s"].again(108000)["send"] as Array).is_empty(), "again: a running act is still said")
	# nothing to say after the end, after leaving, or for an offer, or with no act
	var lv: Dictionary = c["s"].leave(101000)
	check((c["s"].again(101100)["send"] as Array).is_empty(), "again: a phone that left says nothing")
	var s2: Dictionary = a["s"].stop(101000)
	check((a["s"].again(200000)["send"] as Array).is_empty(), "again: nothing is said once the act has ended")
	var fresh: Dictionary = _phone(3)
	check((fresh["s"].again(100000)["send"] as Array).is_empty() and bool(lv["ok"]) and bool(s2["ok"]), "again: nor on a phone with no act")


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
	check(none.my_id() == "" and not bool(none.start("song", _clock(1000), [_id(0), _id(1)])["ok"]) and String(none.start("song", _clock(1000), [_id(0), _id(1)])["reason"]) == "this phone holds no key", "allies: a phone with no key starts nothing")


func _test_clean_boundary() -> void:
	_reset()
	var a: Dictionary = _phone(0)
	var b: Dictionary = _phone(1, [_id(0)])
	var room: Array = _members([a, b, _phone(2)])
	# a start that carries an image-shaped arg and is properly signed is refused on arrival
	var smuggled: Dictionary = _forge(Keys.key(0), {"m": "act_start", "v": 1, "by": a["id"], "act": "7".repeat(32), "kind": "song", "at": 105000, "members": room, "args": {"frame": 1}})
	check(Act.message_error(smuggled) == "", "boundary: control: the smuggled start is well made and well signed")
	var r: Dictionary = b["s"].hear(String(a["id"]), smuggled, 100100)
	check(not bool(r["ok"]) and String(r["reason"]).begins_with("not clean") and (b["s"].current() as Dictionary).is_empty(), "boundary: and still refused on arrival: an arg named frame is image-shaped (%s)" % String(r["reason"]))
	var audio: Dictionary = _forge(Keys.key(0), {"m": "act_start", "v": 1, "by": a["id"], "act": "8".repeat(32), "kind": "song", "at": 105000, "members": room, "args": {"pcm_gain": 1}})
	check(not bool(b["s"].hear(String(a["id"]), audio, 100100)["ok"]), "boundary: so is an arg named for a sound")
	var fine: Dictionary = _forge(Keys.key(0), {"m": "act_start", "v": 1, "by": a["id"], "act": "a".repeat(32), "kind": "song", "at": 105000, "members": room, "args": {"track": "ab".repeat(32), "gain": 3}})
	check(bool(b["s"].hear(String(a["id"]), fine, 100100)["ok"]), "boundary: control: the same start with plain args is taken")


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
	check(clockless, "source: no system time, no clock, no file, no timer, no randomness but the key's own and the act's number")
