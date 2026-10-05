extends RefCounted
## ONE SHARED ACT, FROM ITS START TO ITS END (step B11, slices 3 to 5: the
## rhythm, the song, the shot -- the pure half that the three share). One phone's
## view of one act at a time.
##
## No radio, no file, no timer, no system clock. Times are handed in, in
## milliseconds of the ROOM'S clock (room_clock.gd's status().instant_ms; null
## when the clock is not ready); what must be sent is given back as plain
## dictionaries ({"to": peer, "msg": {...}}), and the mesh carries them (the same
## road as the match's wishes: Mesh.send_wallet out, Mesh.wallet_heard in, under
## the id of the phone that carried them). A rule another file owns is handed in
## or preloaded from this folder (beat.gd, shot_gate.gd, clean.gd).
##
## THE STATE IS A FUNCTION OF THE SET OF MESSAGES HELD, NEVER OF THEIR ORDER (the
## coordinator's decision 1). The mesh does not promise order or once-only
## arrival, so what a phone holds of an act is read off the messages, not
## accumulated by them. Every message of an act carries, signed: the act's id
## ("act"), its sender ("by"), a per-sender counter that only rises ("c": the
## sender's n-th message in this act; the start is the starter's number 1) and
## the sender's instant on the room's clock ("t"). The phone keeps, per sender,
## the counters it has heard of each kind (join, leave, stop, report) and reads:
##   roster     a sender is in it when its newest membership message (the start
##              and a join are joins, a leave is a leave; newest by counter) is a
##              join; roster_at(instant) reads it from the messages the senders
##              made at or before that instant (their "t"), so a leave after the
##              instant does not remove a phone from the record of a shot;
##   results    a sender's report is kept when it was sent while joined: the
##              newest membership message with a lower counter than the report's
##              is a join. A leave after the report keeps it; one before it
##              does not; of several reports the highest counter is the one;
##   end        the earliest stop sent while joined; a stop whose instant is not
##              after the start's instant CANCELS the act (nothing goes, on any
##              phone); after the start, a stop names an instant 500 ms out.
## A message that is heard twice, or an older counter that comes after a newer
## one, changes nothing; two phones that hold the same messages, in any order,
## hold the same roster, the same results and the same end.
##
## THE FLOW, from one phone's side:
##   start(kind, clock, members, args)
##       One tap says what the act will be. The start names an INSTANT of the
##       room's clock ahead of now (LEAD_MS: five seconds for a rhythm or a song,
##       the shot gate's own two for a shot: no caller names another). REFUSED,
##       with the reason, while the room's clock is not ready (`clock` is
##       room_clock.gd's status()), with no other Hexy in the room, while an
##       earlier act holds the room, and, for a shot, while an ally of this phone
##       in the room has a clock over the gate's limits (the late phone is named).
##   hear(start)
##       A phone whose starter is in its allies (it joined that Hexy's acts
##       before) joins by itself; otherwise the act is an OFFER (the answer
##       carries it for the shell to ask once) and nothing runs on this phone
##       until the tap. There is no other way into an act: a phone that did not
##       agree to an act is never put in it.
##   join_ally(peer, now, own)
##       The one tap, on that Hexy's node, once: that Hexy becomes an ally, and
##       the act on offer from it (if still joinable) is joined. Join is asked
##       once per ally, never per act. For a shot the phone is judged at its own
##       join by its own reading of the clock (`own`: {"ok", "jitter_ms",
##       "age_ms"}, shot_gate.gd clock_problem()): refused there, with the
##       reason, and the join is not sent.
##   countdown(now) / tick(now)
##       The seconds left to the instant, a whole number the shell says in the
##       chat and aloud; tick() says each number once, then "go" once.
##   plays / records / buzzes (now)
##       True only on a phone that joined, has not left, from the instant until
##       the act's end, the act not cancelled, the room's clock ready.
##   leave(now) / stop(now) / report(result, now)
##       Leave: one tap on any phone, that phone does nothing from then on in
##       this act, the others go on. Stop: any joined phone. Report: the result
##       only (a rhythm's {on_beat, judged}, a shot's {spread_us, covered}).
##   again(now)
##       The mesh does not promise arrival: this phone's newest message of each
##       kind (start, join, leave, stop, report) for the act on it, addressed,
##       to be sent once more on the next link or pump. Any of them heard twice
##       changes nothing, so a lost stop, report or leave is repaired.
##
## ONE ACT AT A TIME IN A ROOM, ONE WINNER EVERYWHERE (decision 3). Among starts
## the earliest instant wins, a tie goes to the smaller act id; this holds in
## every phase of the act a phone holds (offered, counting, running, left) and on
## every phone, whatever arrives first, so a phone that joined nothing keeps the
## winning offer and not the last to arrive. A phone whose own act loses ends it
## (the answer's "lost" says why) and then treats the winner like any other
## start. An act over (ended or cancelled) holds nothing.
##
## ACT IDS come from a handed-in source (the constructor's third argument, a
## Callable giving 32 hex characters); with none, from the key's own random
## bytes. The tests hand in fixed ids so the order is tested, not chance.
##
## SIGNED. Every message carries the sender's public key and a signature over all
## its fields, made the way the wallet's entries and the match's wishes are
## (journal/tangle.gd: SHA-256 over a fixed spelling, RSA-2048, the Hexy's id is
## the hash of the key). A message that is unsigned, whose id is not its key's
## hash, whose signature does not hold, or that is carried by a phone other than
## its signer, changes nothing. What may leave is exact: a start's arguments per
## kind (rhythm {period_ms}, song {track}, shot none), a report per kind, and the
## body of every message passes clean.gd (its signature envelope aside) before it
## is signed and again when it arrives.
##
## SOURCE of join, countdown and leave: the first prototype's HexCam,
## ix64-hexy scripts/net/cam_prefs.gd (the join kept once as a preference: its
## header lines 11-48; the phone answers a join without a press, but never
## records without the arm) and scripts/net/cam_session.gd: the join is
## answered once per ally (on_event 1272-1300, _on_join 1301-1320), the start is
## sane only inside FUTURE_SLACK_MS (line 184; _sane 1441-1451: 7000 ms ahead,
## 5000 ms past), two starts at once are settled by one total order and no
## election (beats 433-437, _outranks 1431-1436), a stop names an instant 500 ms
## out (stop 1204-1210) and the earliest wins (_arm_stop 1496-1502), a phone that
## leaves the rig does not stop the others (forget_peer 1616-1650). CHANGED: the
## rig's join is a one-hop advertisement with no signature; here it is signed,
## counted and read off the set; the order of two starts is the earlier instant,
## then the smaller id; the countdown is a number handed out, not a sentence
## spoken; Leave is for one act, not the rig.
##
## What this file does not do: carry a message; keep the allies across a restart
## (the shell does: allies() gives the set); choose who is in the room (the
## shell hands in `members`: room.gd's gathering); play, buzz or record (the
## shell reads plays/buzzes/records); keep a song's pieces or a shot's clips.

const Tangle := preload("res://scripts/logic/journal/tangle.gd")
const Beat := preload("res://scripts/logic/mesh/beat.gd")
const ShotGate := preload("res://scripts/logic/mesh/shot_gate.gd")
const Clean := preload("res://scripts/logic/mesh/clean.gd")

## Version 2: every message carries its counter ("c") and the sender's instant ("t").
const VERSION: int = 2

const KIND_RHYTHM: String = "rhythm"
const KIND_SONG: String = "song"
const KIND_SHOT: String = "shot"
const KINDS: PackedStringArray = ["rhythm", "song", "shot"]

const M_START: String = "act_start"
const M_JOIN: String = "act_join"
const M_LEAVE: String = "act_leave"
const M_STOP: String = "act_stop"
const M_REPORT: String = "act_report"
## The order again() says them in.
const SEND_ORDER: PackedStringArray = ["act_start", "act_join", "act_leave", "act_stop", "act_report"]

## HOW FAR AHEAD THE START NAMES ITS INSTANT, per kind, in milliseconds. A shot:
## the gate's two seconds (cam_session.gd line 151), exactly. A rhythm or a song:
## five seconds, chosen here (no source gives a countdown for them: the camera's
## is two seconds, the first prototype's pause 500 ms, session_reel.gd 131): long
## enough for a person to put the phone down or in a pocket and hear the count.
const LEAD_MS: Dictionary = {"rhythm": 5000, "song": 5000, "shot": ShotGate.ARM_LEAD_MS}
const MIN_LEAD_MS: int = 1000
## The longest countdown a rhythm or a song may name: under MAX_FUTURE_MS with a
## second to spare for the clocks' own error.
const MAX_LEAD_MS: int = 6000
## A start is believed only inside these two walls of the receiver's own clock
## (cam_session.gd _sane, lines 1441-1451): its instant at most this far PAST
## (FUTURE_SLACK_MS, line 184: 5000)...
const SLACK_MS: int = 5000
## ...and at most this far AHEAD (the source's LEAD_MS 2000 plus FUTURE_SLACK_MS
## 5000, line 1442).
const MAX_FUTURE_MS: int = 7000
## A stop names an instant this far out (cam_session.gd stop(), line 1207:
## LEAD_MS / 4; B11 `what`: "500 ms out").
const STOP_LEAD_MS: int = 500
## An act that is not given an end lasts until a stop; one given an end lasts at
## most this (an hour).
const MAX_LEN_MS: int = 3600000
## An offer (an act a phone has not joined) stands this long past its instant.
## Chosen here: the shell asks once, at the offer; a tap days later is not a join.
const OFFER_MS: int = 60000
## Who may join once the instant has passed: a rhythm and a song, yes (B11:
## "a phone arriving mid-song lands on the beat"); a shot, no (the camera must
## bind and settle before the shutter, so a phone that joins after the arm took
## no part in the moment).
const LATE_JOIN: Dictionary = {"rhythm": true, "song": true, "shot": false}

const NONCE_BYTES: int = 16
const MAX_MEMBERS: int = 16
## The highest counter a message may carry, and the most messages one sender may
## have held in one act (a bound on what a signer can make a phone remember).
const MAX_COUNTER: int = 1000000
const MAX_EVENTS: int = 32
const KEY_MAX: int = 1024
const SIG_MAX: int = 512

const REASON_CLOCK: String = "the room's clock is not ready"
const REASON_BUSY: String = "an earlier act holds the room"
const REASON_LOST: String = "lost to an earlier start"

const REQUIRED: Dictionary = {
	"act_start": ["m", "v", "by", "act", "kind", "at", "t", "c", "members", "args", "pk", "sg"],
	"act_join": ["m", "v", "by", "act", "t", "c", "pk", "sg"],
	"act_leave": ["m", "v", "by", "act", "t", "c", "pk", "sg"],
	"act_stop": ["m", "v", "by", "act", "t", "c", "at", "pk", "sg"],
	"act_report": ["m", "v", "by", "act", "t", "c", "result", "pk", "sg"],
}
const OPTIONAL: Dictionary = {"act_start": ["len_ms"]}

var _key: CryptoKey = null
var _pk: String = ""
var _me: String = ""
var _ids: Callable = Callable()
## ally id -> true: the Hexys whose acts this phone joins by itself.
var _allies: Dictionary = {}
## The one act this phone holds, {} for none. Fields: "act" (id), "kind", "by"
## (the starter), "at" (the instant, whole ms), "args", "members" (sorted ids),
## "len_ms" (absent until held), "me" ("joined" | "offered" | "left", this
## phone's own state), "log" (sender -> {"joins": {counter: t}, "leaves": {...},
## "reports": {counter: {"t", "result"}}, "stops": {counter: {"t", "at"}}}: the
## messages held, from which everything shared is read), "counter" (this phone's
## last counter), "sent" (kind -> this phone's newest message of it), "reported"
## (this phone has said its result), "leave_pending" (left with no clock: the
## leave is made when again() has one).
var _act: Dictionary = {}
## act id -> its instant: every act this phone has taken, until a start of it
## would be refused by time anyway (its instant more than SLACK_MS past).
var _seen: Dictionary = {}
var _said: int = -1
var _went: bool = false
var _finished: bool = false


## `p_key`: this phone's private key (Ledger.load_or_mint_key); its Hexy id is
## the SHA-256 of its public half. `p_allies`: the ids of the Hexys whose acts it
## has joined before (what allies() gave last time). `p_ids`: the source of act
## ids, a Callable giving 32 hex characters; invalid means the random bytes.
func _init(p_key: CryptoKey, p_allies: Array = [], p_ids: Callable = Callable()) -> void:
	_key = p_key
	_pk = Tangle.public_of(p_key)
	_me = Tangle.id_of_key(_pk)
	_ids = p_ids
	set_allies(p_allies)


func my_id() -> String:
	return _me


# -- the allies -------------------------------------------------------------------

## The Hexys whose acts this phone joins by itself, sorted: plain data for the
## shell to keep.
func allies() -> Array:
	var out: Array = _allies.keys()
	out.sort()
	return out


## Takes the set back. False, nothing changed, when anything in it is not the id
## of another Hexy.
func set_allies(ids: Array) -> bool:
	var taken: Dictionary = {}
	for v: Variant in ids:
		if not v is String or not Tangle.is_id(String(v)) or String(v) == _me:
			return false
		taken[String(v)] = true
	_allies = taken
	return true


# -- the signed spelling ----------------------------------------------------------

static func _field(s: String) -> String:
	return "%d:%s" % [s.to_utf8_buffer().size(), s]


## One value as the signature spells it; "" for a value that has no spelling
## (null, a number that is not whole, an object): such a message cannot be signed.
static func _spell(v: Variant) -> String:
	if v is bool:
		return "b1" if v else "b0"
	if v is String:
		return "s" + _field(String(v))
	if v is int or v is float:
		return "i%d" % int(v) if Tangle.is_whole(v) else ""
	if v is Array:
		var parts: PackedStringArray = PackedStringArray()
		for e: Variant in (v as Array):
			var s: String = _spell(e)
			if s == "":
				return ""
			parts.append(s)
		return "[" + ",".join(parts) + "]"
	if v is Dictionary:
		var d: Dictionary = v
		var keys: Array = d.keys()
		for k: Variant in keys:
			if not k is String:
				return ""
		keys.sort()
		var parts: PackedStringArray = PackedStringArray()
		for k: String in keys:
			var s: String = _spell(d[k])
			if s == "":
				return ""
			parts.append(_field(k) + "=" + s)
		return "{" + ",".join(parts) + "}"
	return ""


## The bytes a message is signed over: every field but the signature, in key
## order, so no two different messages share a spelling. "" when a field cannot
## be spelled.
static func _canonical(m: Dictionary) -> String:
	var keys: Array = m.keys()
	keys.sort()
	var parts: PackedStringArray = PackedStringArray(["hexy-act-v%d" % VERSION])
	for k: Variant in keys:
		if not k is String:
			return ""
		if String(k) == "sg":
			continue
		var s: String = _spell(m[k])
		if s == "":
			return ""
		parts.append(_field(String(k)) + "=" + s)
	return "|".join(parts)


static func _digest(m: Dictionary) -> PackedByteArray:
	var text: String = _canonical(m)
	return PackedByteArray() if text == "" else Tangle.sha256_hex(text).hex_decode()


static func _hex(s: String, length: int) -> bool:
	if s.length() != length:
		return false
	for c: String in s:
		if not Tangle.HEX.contains(c):
			return false
	return true


static func _is_num(v: Variant) -> bool:
	return Tangle.is_whole(v)


# -- the shape of a message --------------------------------------------------------

## What is wrong with a message itself, in words; "" when nothing: "not an act
## message" (its shape), "unsigned" (no signature or no key), "forged" (the id
## is not the key's hash, or the signature does not hold over the fields). Who
## it is addressed to, whether it was seen before and whether the act is on this
## phone are for the phone holding it.
static func message_error(msg: Variant) -> String:
	var which: Variant = (msg as Dictionary).get("m", null) if msg is Dictionary else null
	if not which is String or not REQUIRED.has(which):
		return "not an act message"
	var m: Dictionary = msg
	var sg: Variant = m.get("sg", "")
	var pk: Variant = m.get("pk", "")
	if not sg is String or String(sg) == "" or not pk is String or String(pk) == "":
		return "unsigned"
	if not _shape_ok(m):
		return "not an act message"
	if Tangle.id_of_key(String(pk)) != String(m["by"]):
		return "forged"
	var sig: PackedByteArray = Marshalls.base64_to_raw(String(sg))
	if sig.size() != Tangle.SIG_BYTES:
		return "forged"
	var pub: CryptoKey = CryptoKey.new()
	if pub.load_from_string(Tangle.to_pem(String(pk)), true) != OK:
		return "forged"
	var digest: PackedByteArray = _digest(m)
	if digest.is_empty() or not Crypto.new().verify(HashingContext.HASH_SHA256, digest, sig, pub):
		return "forged"
	return ""


static func _shape_ok(m: Dictionary) -> bool:
	var which: String = String(m["m"])
	var required: Array = REQUIRED[which]
	var optional: Array = OPTIONAL.get(which, [])
	for f: String in required:
		if not m.has(f):
			return false
	for k: Variant in m:
		if not k is String or (not required.has(String(k)) and not optional.has(String(k))):
			return false
	if not _is_num(m["v"]) or int(m["v"]) != VERSION:
		return false
	if not m["by"] is String or not Tangle.is_id(String(m["by"])) or not m["act"] is String or not _hex(String(m["act"]), NONCE_BYTES * 2):
		return false
	if String(m["pk"]).length() > KEY_MAX or String(m["sg"]).length() > SIG_MAX:
		return false
	if not _is_num(m["t"]) or int(m["t"]) < 0 or not _is_num(m["c"]) or int(m["c"]) < 1 or int(m["c"]) > MAX_COUNTER:
		return false
	match which:
		M_START:
			if not m["kind"] is String or not KINDS.has(String(m["kind"])):
				return false
			if not _is_num(m["at"]) or int(m["at"]) < 0 or int(m["c"]) != 1:
				return false
			var lead: int = int(m["at"]) - int(m["t"])
			if String(m["kind"]) == KIND_SHOT:
				if lead != ShotGate.ARM_LEAD_MS:
					return false
			elif lead < MIN_LEAD_MS or lead > MAX_LEAD_MS:
				return false
			if not _members_ok(m["members"], String(m["by"])):
				return false
			if _args_error(String(m["kind"]), m["args"]) != "":
				return false
			if m.has("len_ms") and (not _is_num(m["len_ms"]) or int(m["len_ms"]) < 1 or int(m["len_ms"]) > MAX_LEN_MS):
				return false
		M_STOP:
			if not _is_num(m["at"]) or int(m["at"]) - int(m["t"]) != STOP_LEAD_MS:
				return false
		M_REPORT:
			if not _flat_ok(m["result"], 4):
				return false
	return true


## The room of a start: ids of Hexys, sorted, no repeat, the starter among them,
## two at least.
static func _members_ok(members: Variant, by: String) -> bool:
	if not members is Array:
		return false
	var a: Array = members
	if a.size() < 2 or a.size() > MAX_MEMBERS or not a.has(by):
		return false
	for i in a.size():
		if not a[i] is String or not Tangle.is_id(String(a[i])):
			return false
		if i > 0 and String(a[i - 1]) >= String(a[i]):
			return false
	return true


## A dictionary of at most `limit` entries, keys short strings, values a bool or
## a whole number.
static func _flat_ok(d: Variant, limit: int) -> bool:
	if not d is Dictionary or (d as Dictionary).size() > limit:
		return false
	for k: Variant in (d as Dictionary):
		if not k is String or String(k) == "" or String(k).length() > 32:
			return false
		var v: Variant = (d as Dictionary)[k]
		if not (v is bool or _is_num(v)):
			return false
	return true


## "" when `args` is exactly what a start of `kind` carries and nothing else: a
## rhythm {period_ms} (a whole number the rhythm may have), a song {track} (the
## file's SHA-256: 64 lower-case hex characters), a shot none.
static func _args_error(kind: String, args: Variant) -> String:
	if not args is Dictionary:
		return "the args are not a dictionary"
	var a: Dictionary = args
	match kind:
		KIND_RHYTHM:
			if a.size() != 1 or not a.has("period_ms") or not Beat.valid_period(a["period_ms"]):
				return "a rhythm carries {period_ms} and nothing else (%d to %d ms)" % [Beat.MIN_PERIOD_MS, Beat.MAX_PERIOD_MS]
		KIND_SONG:
			if a.size() != 1 or not a.has("track") or not a["track"] is String or not Tangle.is_id(String(a["track"])):
				return "a song carries {track} (64 lower-case hex characters) and nothing else"
		KIND_SHOT:
			if not a.is_empty():
				return "a shot carries no args"
	return ""


## "" when `result` is what `kind` may report; else why not (the rhythm's two
## keys, the shot's two keys; a song reports nothing).
static func result_error(kind: String, result: Variant) -> String:
	match kind:
		KIND_RHYTHM:
			return Beat.result_error(result)
		KIND_SHOT:
			return ShotGate.result_error(result)
	return "a %s reports nothing" % kind


# -- making a message ---------------------------------------------------------------

## A signed message from its fields (without "pk" and "sg"), after clean.gd has
## looked at it. -> {"ok", "reason", "msg"}.
func _make(fields: Dictionary) -> Dictionary:
	if _key == null or _pk == "":
		return {"ok": false, "reason": "this phone holds no key", "msg": {}}
	var unclean: String = Clean.refusal(fields)
	if unclean != "":
		return {"ok": false, "reason": "an image- or audio-shaped value does not leave: " + unclean, "msg": {}}
	var m: Dictionary = fields.duplicate(true)
	m["pk"] = _pk
	var digest: PackedByteArray = _digest(m)
	if digest.is_empty():
		return {"ok": false, "reason": "the message cannot be spelled", "msg": {}}
	var sig: PackedByteArray = Crypto.new().sign(HashingContext.HASH_SHA256, digest, _key)
	if sig.size() != Tangle.SIG_BYTES:
		return {"ok": false, "reason": "the key could not sign", "msg": {}}
	m["sg"] = Marshalls.raw_to_base64(sig)
	return {"ok": true, "reason": "", "msg": m}


## This phone's next message of `kind` for the act it holds, with `extra` fields,
## made at `t` (whole ms of the room's clock): counted, signed, kept as the
## newest of its kind and read into the phone's own log. -> {"ok", "reason",
## "msg"}; nothing changes when it is not ok.
func _stamp(kind: String, extra: Dictionary, t: int) -> Dictionary:
	var c: int = int(_act["counter"]) + 1
	if c > MAX_COUNTER:
		return {"ok": false, "reason": "this phone has said all it may in this act", "msg": {}}
	var fields: Dictionary = {"m": kind, "v": VERSION, "by": _me, "act": String(_act["act"]), "t": t, "c": c}
	fields.merge(extra)
	var made: Dictionary = _make(fields)
	if not bool(made["ok"]):
		return made
	_act["counter"] = c
	(_act["sent"] as Dictionary)[kind] = made["msg"]
	_apply(_me, kind, c, fields)
	return made


## The room but this phone, as {"to", "msg"} rows for one message.
func _to_room(msg: Dictionary, members: Array) -> Array:
	var send: Array = []
	for id: Variant in members:
		if String(id) != _me:
			send.append({"to": String(id), "msg": msg.duplicate(true)})
	return send


static func _reply(ok: bool, reason: String, send: Array = []) -> Dictionary:
	return {"ok": ok, "reason": reason, "send": send, "offer": {}, "joined": false, "lost": {}}


static func _num(v: Variant) -> Variant:
	if (v is int or v is float) and is_finite(float(v)):
		return float(v)
	return null


## A flat dictionary with every whole number as an int (a message that went
## through JSON holds them as floats).
static func _whole(d: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: String in d:
		var v: Variant = d[k]
		out[k] = int(v) if (v is float and Tangle.is_whole(v)) else v
	return out


# -- the log: what is held, and what is read of it ---------------------------------

func _log_of(x: String) -> Dictionary:
	var logs: Dictionary = _act["log"]
	if not logs.has(x):
		logs[x] = {"joins": {}, "leaves": {}, "reports": {}, "stops": {}}
	return logs[x]


## Which kind of message of `x` uses counter `c`; "" for none.
func _counter_kind(x: String, c: int) -> String:
	var logs: Dictionary = _act["log"]
	if not logs.has(x):
		return ""
	var lg: Dictionary = logs[x]
	for kind: String in ["joins", "leaves", "reports", "stops"]:
		if (lg[kind] as Dictionary).has(c):
			return {"joins": M_JOIN, "leaves": M_LEAVE, "reports": M_REPORT, "stops": M_STOP}[kind]
	return ""


func _events_of(x: String) -> int:
	var logs: Dictionary = _act["log"]
	if not logs.has(x):
		return 0
	var lg: Dictionary = logs[x]
	return (lg["joins"] as Dictionary).size() + (lg["leaves"] as Dictionary).size() + (lg["reports"] as Dictionary).size() + (lg["stops"] as Dictionary).size()


## Reads one message into the log (the start is read as the starter's join,
## counter 1, by _new_act). `f` holds the message's fields.
func _apply(x: String, kind: String, c: int, f: Dictionary) -> void:
	var lg: Dictionary = _log_of(x)
	match kind:
		M_JOIN:
			(lg["joins"] as Dictionary)[c] = int(f["t"])
		M_LEAVE:
			(lg["leaves"] as Dictionary)[c] = int(f["t"])
		M_STOP:
			(lg["stops"] as Dictionary)[c] = {"t": int(f["t"]), "at": int(f["at"])}
		M_REPORT:
			(lg["reports"] as Dictionary)[c] = {"t": int(f["t"]), "result": _whole(f["result"] as Dictionary)}


## What `x`'s newest membership message with a counter below `below` is, among
## those made at or before `t_max` (null: all): "join", "leave", or "" for none.
func _newest(x: String, below: int, t_max: Variant) -> String:
	var logs: Dictionary = _act["log"]
	if not logs.has(x):
		return ""
	var lg: Dictionary = logs[x]
	var best_c: int = -1
	var best: String = ""
	for c: int in (lg["joins"] as Dictionary):
		if c < below and c > best_c and (t_max == null or float((lg["joins"] as Dictionary)[c]) <= float(t_max)):
			best_c = c
			best = "join"
	for c: int in (lg["leaves"] as Dictionary):
		if c < below and c > best_c and (t_max == null or float((lg["leaves"] as Dictionary)[c]) <= float(t_max)):
			best_c = c
			best = "leave"
	return best


## Who has joined the act on this phone, sorted: the senders whose newest
## membership message is a join. [] for no act.
func roster() -> Array:
	return _roster(null)


## The same read from the messages the senders made at or before `instant_ms`
## (their own "t"): who took part at that instant, whatever they did after it.
## A shot's record is made from this. [] when `instant_ms` is not a number.
func roster_at(instant_ms: Variant) -> Array:
	if _num(instant_ms) == null:
		return []
	return _roster(float(instant_ms))


func _roster(t_max: Variant) -> Array:
	var out: Array = []
	if _act.is_empty():
		return out
	for x: String in (_act["log"] as Dictionary):
		if _newest(x, MAX_COUNTER + 1, t_max) == "join":
			out.append(x)
	out.sort()
	return out


## The results said in the act on this phone, by id: each sender's report sent
## while joined (the newest membership message below its counter is a join), the
## highest counter when there are several. A detached copy.
func results() -> Dictionary:
	var out: Dictionary = {}
	if _act.is_empty():
		return out
	for x: String in (_act["log"] as Dictionary):
		var reports: Dictionary = (_act["log"][x] as Dictionary)["reports"]
		var best: int = -1
		for c: int in reports.keys():
			if c > best and _newest(x, c, null) == "join":
				best = c
		if best >= 0:
			out[x] = ((reports[best] as Dictionary)["result"] as Dictionary).duplicate(true)
	return out


## How the act ends, read from the stops sent while joined: {"cancelled": a stop
## names an instant not after the start's (the act never goes), "at": the
## earliest end after the start, or null; the act's length counts too}.
func _end() -> Dictionary:
	var cancelled: bool = false
	var end_at: Variant = null
	if _act.is_empty():
		return {"cancelled": false, "at": null}
	var start: int = int(_act["at"])
	if _act.has("len_ms"):
		end_at = start + int(_act["len_ms"])
	for x: String in (_act["log"] as Dictionary):
		var stops: Dictionary = (_act["log"][x] as Dictionary)["stops"]
		for c: int in stops.keys():
			if _newest(x, c, null) != "join":
				continue
			var at: int = int((stops[c] as Dictionary)["at"])
			if at <= start:
				cancelled = true
			elif end_at == null or at < int(end_at):
				end_at = at
	return {"cancelled": cancelled, "at": end_at}


func _is_over(t: float) -> bool:
	var e: Dictionary = _end()
	return bool(e["cancelled"]) or (e["at"] != null and t >= float(int(e["at"])))


# -- the start -----------------------------------------------------------------------

## ONE TAP STARTS AN ACT. `kind`: "rhythm", "song" or "shot". `clock`:
## room_clock.gd's status() for this phone ({"ready", "instant_ms", ...}).
## `members`: the ids of the Hexys in the room (room.gd's gathering), this phone
## among them or not. `args`: exactly what the kind carries (a rhythm
## {"period_ms": n}, a song {"track": the file's SHA-256}, a shot {}). `quality`:
## for a shot only, what this phone's clock knows of each other phone's
## (shot_gate.gd arm()): the gate checks the allies of this phone in the room.
## `lead_ms`: the countdown of a rhythm or a song, -1 for the kind's own; a
## shot's instant is the gate's own, so any other value is refused. `len_ms`:
## the act's length, -1 for none (it lasts until a stop).
## -> {"ok", "reason", "send", "act": the id, "at": the instant, "late": the ids
##    the shot gate named, "lost": the act of this phone's own that this one
##    outranked}; refused (ok false) with the reason otherwise.
func start(kind: String, clock: Variant, members: Array, args: Dictionary = {}, quality: Dictionary = {}, lead_ms: int = -1, len_ms: int = -1) -> Dictionary:
	var out: Dictionary = _reply(false, "")
	out["act"] = ""
	out["at"] = null
	out["late"] = []
	if _me == "":
		out["reason"] = "this phone holds no key"
		return out
	if not KINDS.has(kind):
		out["reason"] = "not a shared act"
		return out
	var now: Variant = null
	if clock is Dictionary and bool((clock as Dictionary).get("ready", false)):
		now = _num((clock as Dictionary).get("instant_ms", null))
	if now == null:
		out["reason"] = REASON_CLOCK
		return out
	_purge(float(now))
	var room: Array = []
	for v: Variant in members:
		if v is String and Tangle.is_id(String(v)) and not room.has(String(v)):
			room.append(String(v))
	if not room.has(_me):
		room.append(_me)
	room.sort()
	if room.size() < 2:
		out["reason"] = "no other Hexy is in the room"
		return out
	if room.size() > MAX_MEMBERS:
		out["reason"] = "too many Hexys for one act"
		return out
	var bad: String = _args_error(kind, args)
	if bad != "":
		out["reason"] = bad
		return out
	if len_ms != -1 and (len_ms < 1 or len_ms > MAX_LEN_MS):
		out["reason"] = "an act lasts 1 to %d ms" % MAX_LEN_MS
		return out
	var at: int = 0
	if kind == KIND_SHOT:
		if lead_ms != -1:
			out["reason"] = "a shot's instant is the gate's own: %d ms after the tap" % ShotGate.ARM_LEAD_MS
			return out
		var allies_here: Array = []
		for id: String in room:
			if id != _me and _allies.has(id):
				allies_here.append(id)
		# The allies in the room are the phones that will join by themselves; each
		# is checked here. A phone that joins by a tap judges its own clock at its
		# own join. With no ally in the room there is no clock to check.
		if not allies_here.is_empty():
			var gate: Dictionary = ShotGate.arm(now, allies_here, quality)
			if not bool(gate["ok"]):
				out["reason"] = String(gate["reason"])
				out["late"] = gate["late"]
				return out
			at = int(gate["at"])
		else:
			at = int(ShotGate.instant(now))
	else:
		var lead: int = int(LEAD_MS[kind]) if lead_ms < 0 else lead_ms
		if lead < MIN_LEAD_MS or lead > MAX_LEAD_MS:
			out["reason"] = "the countdown is %d to %d ms" % [MIN_LEAD_MS, MAX_LEAD_MS]
			return out
		at = int(roundf(float(now))) + lead
	var act: String = _new_id()
	if act == "":
		out["reason"] = "no act id could be made"
		return out
	var lost: Dictionary = {}
	if not _act.is_empty() and not _is_over(float(now)):
		if not _outranks(at, act):
			out["reason"] = REASON_BUSY
			return out
		lost = {"act": String(_act["act"]), "reason": REASON_LOST}
	var fields: Dictionary = {"m": M_START, "v": VERSION, "by": _me, "act": act, "kind": kind, "at": at,
		"t": int(roundf(float(now))), "c": 1, "members": room, "args": args.duplicate(true)}
	if len_ms != -1:
		fields["len_ms"] = len_ms
	var made: Dictionary = _make(fields)
	if not bool(made["ok"]):
		out["reason"] = String(made["reason"])
		return out
	var held: Dictionary = _new_act(fields, "joined")
	(held["sent"] as Dictionary)[M_START] = made["msg"]
	_hold(held)
	out["ok"] = true
	out["joined"] = true
	out["act"] = act
	out["at"] = at
	out["lost"] = lost
	out["send"] = _to_room(made["msg"], room)
	return out


func _new_id() -> String:
	if _ids.is_valid():
		var v: Variant = _ids.call()
		return String(v) if v is String and _hex(String(v), NONCE_BYTES * 2) else ""
	return Crypto.new().generate_random_bytes(NONCE_BYTES).hex_encode()


## A fresh act from a start's fields (own or heard); the starter's start is its
## join number 1.
func _new_act(f: Dictionary, me: String) -> Dictionary:
	var a: Dictionary = {"act": String(f["act"]), "kind": String(f["kind"]), "by": String(f["by"]),
		"at": int(f["at"]), "args": _whole(f["args"] as Dictionary),
		"members": (f["members"] as Array).duplicate(), "me": me,
		"log": {String(f["by"]): {"joins": {1: int(f["t"])}, "leaves": {}, "reports": {}, "stops": {}}},
		"counter": 1 if String(f["by"]) == _me else 0, "sent": {}, "reported": false, "leave_pending": false}
	if f.has("len_ms"):
		a["len_ms"] = int(f["len_ms"])
	return a


func _hold(a: Dictionary) -> void:
	_act = a
	_seen[String(a["act"])] = int(a["at"])
	_said = -1
	_went = false
	_finished = false


## Forgets the acts whose start would now be refused by time: an act id is
## remembered until its instant is more than SLACK_MS past, and not longer.
func _purge(now: float) -> void:
	for act: String in _seen.keys():
		if float(int(_seen[act]) + SLACK_MS) < now:
			_seen.erase(act)


## Does a start of this instant and id come before the act now held? The earlier
## instant; at the same instant, the smaller id.
func _outranks(at: int, act: String) -> bool:
	if _act.is_empty():
		return true
	if at != int(_act["at"]):
		return at < int(_act["at"])
	return act < String(_act["act"])


# -- hearing -------------------------------------------------------------------------

## A message of an act, from `peer` (the id of the phone that carried it), heard
## at `now` (the room's clock in ms, or null when it is not ready).
## -> {"ok", "reason", "send", "offer", "joined", "lost"}: ok false, with the
## reason, when it changed nothing; "offer" holds {"by", "kind", "act", "at"}
## when a start came from a Hexy this phone has not joined (the shell asks once);
## "joined" says this phone is in the act now; "lost" holds {"act", "reason"}
## when a start took the place of an act this phone held. A report heard that is
## kept now also gives "kept".
func hear(peer: String, msg: Variant, now: Variant) -> Dictionary:
	var bad: String = message_error(msg)
	if bad != "":
		return _reply(false, bad)
	var m: Dictionary = msg
	var body: Dictionary = m.duplicate(true)
	body.erase("pk")
	body.erase("sg")
	var unclean: String = Clean.refusal(body)
	if unclean != "":
		return _reply(false, "not clean: " + unclean)
	if _me == "" or peer == _me or String(m["by"]) == _me:
		return _reply(false, "from this phone itself")
	if String(m["by"]) != peer:
		return _reply(false, "carried by another phone")
	var t: Variant = _num(now)
	if t != null:
		_purge(float(t))
	if String(m["m"]) == M_START:
		return _hear_start(peer, m, t)
	return _hear_member(peer, m)


func _hear_start(peer: String, m: Dictionary, t: Variant) -> Dictionary:
	if not (m["members"] as Array).has(_me):
		return _reply(false, "not addressed to this phone")
	if _seen.has(String(m["act"])):
		return _reply(false, "replayed")
	if t == null:
		return _reply(false, REASON_CLOCK)
	var at: int = int(m["at"])
	if float(at) > float(t) + float(MAX_FUTURE_MS):
		return _reply(false, "not on a clock this room shares")
	if float(at) < float(t) - float(SLACK_MS):
		return _reply(false, "stale")
	var kind: String = String(m["kind"])
	if not bool(LATE_JOIN[kind]) and float(t) >= float(at):
		return _reply(false, "the take has begun")
	# One act at a time, one winner everywhere: the earlier instant, then the
	# smaller id, in every phase and whatever arrives first. The act held that
	# loses is ended; one over holds nothing.
	var lost: Dictionary = {}
	if not _act.is_empty() and not _is_over(float(t)):
		if not _outranks(at, String(m["act"])):
			return _reply(false, REASON_BUSY)
		lost = {"act": String(_act["act"]), "reason": REASON_LOST}
	# Only a starter this phone has joined before is joined by itself.
	var auto: bool = _allies.has(peer)
	var held: Dictionary = _new_act(m, "joined" if auto else "offered")
	var send: Array = []
	if auto:
		var prev: Dictionary = _act
		_act = held
		var made: Dictionary = _stamp(M_JOIN, {}, int(roundf(float(t))))
		_act = prev
		if not bool(made["ok"]):
			return _reply(false, String(made["reason"]))
		send = _to_room(made["msg"], held["members"])
	_hold(held)
	var out: Dictionary = _reply(true, "", send)
	out["joined"] = auto
	out["lost"] = lost
	if not auto:
		out["offer"] = {"by": peer, "kind": kind, "act": String(m["act"]), "at": at}
	return out


## A join, leave, stop or report: read into the log, in any order, any number of
## times. What it means is read off the log (roster(), results(), the end), never
## decided here by arrival.
func _hear_member(peer: String, m: Dictionary) -> Dictionary:
	if _act.is_empty() or String(_act["act"]) != String(m["act"]):
		return _reply(false, "no such act on this phone")
	if not (_act["members"] as Array).has(peer):
		return _reply(false, "not in this act's room")
	var kind: String = String(m["m"])
	var c: int = int(m["c"])
	if peer == String(_act["by"]) and c < 2:
		return _reply(false, "the starter's first message is its start")
	var used: String = _counter_kind(peer, c)
	if used == kind:
		return _reply(false, "already held")
	if used != "":
		return _reply(false, "that counter is used by another message")
	if _events_of(peer) >= MAX_EVENTS:
		return _reply(false, "too many messages from one phone")
	if kind == M_REPORT:
		var bad: String = result_error(String(_act["kind"]), m["result"])
		if bad != "":
			return _reply(false, bad)
	_apply(peer, kind, c, m)
	var out: Dictionary = _reply(true, "")
	if kind == M_REPORT:
		var kept: Dictionary = results()
		if kept.has(peer) and kept[peer] == _whole(m["result"] as Dictionary):
			out["kept"] = {"by": peer, "result": (kept[peer] as Dictionary).duplicate(true)}
	return out


# -- the taps ---------------------------------------------------------------------------

## THE JOIN TAP, on that Hexy's node: it becomes an ally, once. The act now on
## offer from it, if it is still joinable, is joined too. `own`: this phone's own
## reading of the room's clock ({"ok", "jitter_ms", "age_ms"}), asked for a shot
## only: a phone whose clock is not ready, over 1.0 ms of jitter or over 300000
## ms old is refused there, with the reason, and its join is not sent.
## -> {"ok": the ally is kept, "reason", "send", "joined": the act on offer was
## joined, "offer": {}, "lost": {}}.
func join_ally(peer: String, now: Variant, own: Variant = {}) -> Dictionary:
	if _me == "" or not Tangle.is_id(peer) or peer == _me:
		return _reply(false, "not another Hexy")
	_allies[peer] = true
	var out: Dictionary = _reply(true, "")
	if _act.is_empty() or String(_act["by"]) != peer:
		return out
	if String(_act["me"]) == "left":
		out["reason"] = "this phone left this act"
		return out
	if String(_act["me"]) != "offered":
		return out
	var t: Variant = _num(now)
	var why: String = _joinable(t, own)
	if why != "":
		out["reason"] = why
		return out
	var made: Dictionary = _stamp(M_JOIN, {}, int(roundf(float(t))))
	if not bool(made["ok"]):
		out["reason"] = String(made["reason"])
		return out
	_act["me"] = "joined"
	out["send"] = _to_room(made["msg"], _act["members"])
	out["joined"] = true
	return out


## "" when the act on offer may still be joined at `t`; else why not.
func _joinable(t: Variant, own: Variant) -> String:
	if t == null:
		return REASON_CLOCK
	var e: Dictionary = _end()
	if bool(e["cancelled"]):
		return "the act was cancelled"
	if e["at"] != null and float(t) >= float(int(e["at"])):
		return "the act is over"
	var at: float = float(int(_act["at"]))
	var kind: String = String(_act["kind"])
	if float(t) >= at and not bool(LATE_JOIN[kind]):
		return "the take has begun"
	if float(t) > at + float(OFFER_MS):
		return "the offer has lapsed"
	if kind == KIND_SHOT:
		var problem: String = ShotGate.clock_problem(own)
		if problem != "":
			return "this phone has " + problem
	return ""


## LEAVE, one tap: this phone plays and records nothing from now on, in this act;
## the others go on. A phone that had joined tells the room (its message needs
## the clock's instant: with none, it leaves at once and the message is made by
## again() when the clock is ready); one that only held the offer just declines
## it. The ally stays an ally.
func leave(now: Variant) -> Dictionary:
	if _act.is_empty() or String(_act["me"]) == "left":
		return _reply(false, "this phone is not in an act")
	var send: Array = []
	if String(_act["me"]) == "joined":
		var t: Variant = _num(now)
		if t == null:
			_act["leave_pending"] = true
		else:
			var made: Dictionary = _stamp(M_LEAVE, {}, int(roundf(float(t))))
			if not bool(made["ok"]):
				return _reply(false, String(made["reason"]))
			send = _to_room(made["msg"], _act["members"])
	_act["me"] = "left"
	return _reply(true, "", send)


## STOP: any joined phone ends the act for all, at one instant 500 ms out. In
## the countdown that instant is not after the start's: the act is cancelled and
## nothing goes, on any phone. After the start the earliest stop wins.
func stop(now: Variant) -> Dictionary:
	if _act.is_empty() or String(_act["me"]) != "joined":
		return _reply(false, "this phone is not in an act")
	var ph: String = phase(now)
	if ph != "counting" and ph != "running":
		return _reply(false, REASON_CLOCK if ph == "no_clock" else "the act is over")
	var t: int = int(roundf(float(_num(now))))
	var made: Dictionary = _stamp(M_STOP, {"at": t + STOP_LEAD_MS}, t)
	if not bool(made["ok"]):
		return _reply(false, String(made["reason"]))
	return _reply(true, "", _to_room(made["msg"], _act["members"]))


## THE RESULT, and only the result: a rhythm's {"on_beat", "judged"} or a shot's
## {"spread_us", "covered"} (a song reports nothing). Once per phone per act,
## once the act has begun and not cancelled.
func report(result: Dictionary, now: Variant) -> Dictionary:
	if _act.is_empty() or String(_act["me"]) != "joined":
		return _reply(false, "this phone is not in an act")
	var ph: String = phase(now)
	if ph == "cancelled":
		return _reply(false, "the act was cancelled")
	if ph != "running" and ph != "ended":
		return _reply(false, "the act has not begun" if ph == "counting" else REASON_CLOCK)
	if bool(_act["reported"]):
		return _reply(false, "already reported")
	var bad: String = result_error(String(_act["kind"]), result)
	if bad != "":
		return _reply(false, bad)
	var made: Dictionary = _stamp(M_REPORT, {"result": result.duplicate(true)}, int(roundf(float(_num(now)))))
	if not bool(made["ok"]):
		return _reply(false, String(made["reason"]))
	_act["reported"] = true
	return _reply(true, "", _to_room(made["msg"], _act["members"]))


## The mesh does not promise arrival or order: this phone's newest message of
## each kind (start, join, leave, stop, report) for the act it holds, addressed
## to the room, to be sent once more on the next link or pump. A message heard
## twice changes nothing, so what was lost is repaired and nothing is undone. A
## leave made with no clock is made now, if the clock is ready.
func again(now: Variant) -> Dictionary:
	if _act.is_empty():
		return _reply(true, "")
	var t: Variant = _num(now)
	if bool(_act["leave_pending"]) and t != null:
		var made: Dictionary = _stamp(M_LEAVE, {}, int(roundf(float(t))))
		if bool(made["ok"]):
			_act["leave_pending"] = false
	var send: Array = []
	var sent: Dictionary = _act["sent"]
	for kind: String in SEND_ORDER:
		if sent.has(kind):
			send.append_array(_to_room(sent[kind] as Dictionary, _act["members"]))
	return _reply(true, "", send)


# -- what the shell reads -----------------------------------------------------------------

## Where this phone stands in the act on it, at `now` (the room's clock in ms, or
## null when it is not ready): "idle" (no act), "offered" (not joined), "left",
## "cancelled" (a stop in the countdown: the act never goes), "no_clock" (joined,
## but the clock is not ready: it cannot know the instant), "counting" (before
## the instant), "running", "ended".
func phase(now: Variant) -> String:
	if _act.is_empty():
		return "idle"
	var me: String = String(_act["me"])
	if me == "offered" or me == "left":
		return me
	var e: Dictionary = _end()
	if bool(e["cancelled"]):
		return "cancelled"
	var t: Variant = _num(now)
	if t == null:
		return "no_clock"
	if e["at"] != null and float(t) >= float(int(e["at"])):
		return "ended"
	return "counting" if float(t) < float(int(_act["at"])) else "running"


## The seconds left to the instant, a whole number from 1 up while this phone is
## counting down; null at any other time (no act, not joined, left, cancelled, the
## instant has come, the clock is not ready).
func countdown(now: Variant) -> Variant:
	if phase(now) != "counting":
		return null
	return ceili((float(int(_act["at"])) - float(_num(now))) / 1000.0)


## The shell's beat: each whole second of the countdown once ("count"), the
## instant once ("go"), the end (or the cancel) once ("ended"). -> {"phase",
## "count": int or null, "go": bool, "ended": bool, "active": bool}.
func tick(now: Variant) -> Dictionary:
	var ph: String = phase(now)
	var out: Dictionary = {"phase": ph, "count": null, "go": false, "ended": false, "active": ph == "running"}
	if ph == "counting":
		var left: int = int(countdown(now))
		if left != _said:
			_said = left
			out["count"] = left
	elif ph == "running" and not _went:
		_went = true
		out["go"] = true
	elif (ph == "ended" or ph == "cancelled") and not _finished:
		_finished = true
		out["ended"] = true
	return out


## True on a phone that joined, has not left, from the act's instant until its
## end, the act not cancelled, with the room's clock ready: nothing before the
## starter's tap and the countdown's end, nothing on a phone that did not join.
func active(now: Variant) -> bool:
	return phase(now) == "running"


func plays(now: Variant) -> bool:
	return active(now) and String(_act["kind"]) == KIND_SONG


func records(now: Variant) -> bool:
	return active(now) and String(_act["kind"]) == KIND_SHOT


func buzzes(now: Variant) -> bool:
	return active(now) and String(_act["kind"]) == KIND_RHYTHM


## The act on this phone, detached: {"act", "kind", "by", "at", "args",
## "members", "state" ("joined" | "offered" | "left"), "cancelled", "end_at" and
## "len_ms" when held}; {} for none.
func current() -> Dictionary:
	if _act.is_empty():
		return {}
	var e: Dictionary = _end()
	var out: Dictionary = {"act": _act["act"], "kind": _act["kind"], "by": _act["by"], "at": _act["at"],
		"args": (_act["args"] as Dictionary).duplicate(true), "members": (_act["members"] as Array).duplicate(),
		"state": _act["me"], "cancelled": e["cancelled"]}
	if e["at"] != null:
		out["end_at"] = e["at"]
	if _act.has("len_ms"):
		out["len_ms"] = _act["len_ms"]
	return out
