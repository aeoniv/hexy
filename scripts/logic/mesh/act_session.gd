extends RefCounted
## ONE SHARED ACT, FROM ITS START TO ITS END (step B11, slices 3 to 5: the
## rhythm, the song, the shot -- the pure half that the three share). One phone's
## view of one act at a time, as a state machine.
##
## No radio, no file, no timer, no system clock. Times are handed in, in
## milliseconds of the ROOM'S clock (room_clock.gd's status().instant_ms; null
## when the clock is not ready); what must be sent is given back as plain
## dictionaries ({"to": peer, "msg": {...}}), and the mesh carries them (the same
## road as the match's wishes: Mesh.send_wallet out, Mesh.wallet_heard in, under
## the id of the phone that carried them). A rule another file owns is handed in
## or preloaded from this folder (beat.gd, shot_gate.gd, clean.gd).
##
## THE FLOW, from one phone's side:
##   start(kind, clock, members, args)
##       One tap says what the act will be. The start names an INSTANT of the
##       room's clock ahead of now (LEAD_MS: five seconds for a rhythm or a song,
##       the shot gate's two for a shot), signed and sent to the room. REFUSED,
##       with the reason, while the room's clock is not ready (`clock` is
##       room_clock.gd's status(): ready false, or no instant), while another act
##       is on, with no other Hexy in the room, and, for a shot, while any
##       phone's clock is over the gate's limits (the late phone is named).
##   hear(start)
##       A phone that has joined THAT Hexy's acts before (it is in the allies)
##       joins by itself: no tap, never asked again. A phone that has not holds
##       the act as an OFFER (the answer carries it for the shell to ask once)
##       and plays and records nothing.
##   join_ally(peer, now)
##       The one tap, on that Hexy's node, once: that Hexy becomes an ally, and
##       the act on offer from it (if still joinable) is joined. Join is asked
##       once per ally, never per act. allies() / set_allies() hand the set out
##       and in as plain data so the shell can keep it.
##   countdown(now) / tick(now)
##       The seconds left to the instant, a whole number the shell says in the
##       chat and aloud; tick() says each number once, then "go" once.
##   plays / records / buzzes (now)
##       True only on a phone that joined, has not left, and only from the
##       instant until the act's end. Never before the starter's tap and the
##       countdown's end; never on a phone that did not join; never on a phone
##       whose room's clock is not ready (it cannot know the instant).
##   leave(now)
##       One tap on any phone: that phone plays and records nothing from then on
##       (for this act); the others go on. stop(now): any joined phone ends the
##       act for all, at one instant 500 ms out (the earliest stop wins).
##   report(result, now)
##       A phone sends only its RESULT (a rhythm's {"on_beat", "judged"}, a
##       shot's {"spread_us", "covered"}); anything else is refused here, and
##       every message that leaves passes clean.gd first.
##   again(now)
##       The mesh does not promise arrival or order: what is pending is given
##       back to be said once more (the start by its starter, the join by a
##       joiner). A copy that comes twice is refused as "replayed" (a start) or
##       changes nothing (a join).
##
## SIGNED. Every message carries the sender's public key and a signature over
## all its fields, made the way the wallet's entries and the match's wishes are
## (journal/tangle.gd: SHA-256 over a fixed spelling, RSA-2048, the Hexy's id is
## the hash of the key). A message that is unsigned, whose id is not its key's
## hash, or whose signature does not hold, changes nothing; so does one carried
## by a phone other than its signer.
##
## SOURCE of join, countdown and leave: the first prototype's HexCam,
## ix64-hexy scripts/net/cam_prefs.gd (the join kept once as a preference: its
## header lines 11-48; the phone answers a join without a press, but never
## records without the arm) and scripts/net/cam_session.gd: the join is
## answered once per ally (on_event 1272-1300, _on_join 1301-1320), the start is
## sane only inside FUTURE_SLACK_MS (line 184; _sane 1441-1451), two starts at
## once are settled by one total order and no election (beats 433-437,
## _outranks 1431-1436), a stop names an instant out (stop 1204-1210) and the
## earliest wins (_arm_stop 1496-1502), a phone that leaves the rig does not
## stop the others (forget_peer 1626). CHANGED: the rig's join is a one-hop
## advertisement with no signature; here it is signed; the countdown is a number
## handed out, not a sentence spoken; Leave is for one act, not the rig.
##
## What this file does not do: carry a message; keep the allies across a restart
## (the shell does: allies() gives the set); choose who is in the room (the
## shell hands in `members`: room.gd's gathering); play, buzz or record (the
## shell reads plays/buzzes/records); keep a song's pieces or a shot's clips.

const Tangle := preload("res://scripts/logic/journal/tangle.gd")
const Beat := preload("res://scripts/logic/mesh/beat.gd")
const ShotGate := preload("res://scripts/logic/mesh/shot_gate.gd")
const Clean := preload("res://scripts/logic/mesh/clean.gd")

const VERSION: int = 1

const KIND_RHYTHM: String = "rhythm"
const KIND_SONG: String = "song"
const KIND_SHOT: String = "shot"
const KINDS: PackedStringArray = ["rhythm", "song", "shot"]

const M_START: String = "act_start"
const M_JOIN: String = "act_join"
const M_LEAVE: String = "act_leave"
const M_STOP: String = "act_stop"
const M_REPORT: String = "act_report"

## HOW FAR AHEAD THE START NAMES ITS INSTANT, per kind, in milliseconds. A shot:
## the gate's two seconds (cam_session.gd line 151). A rhythm or a song: five
## seconds, chosen here (no source gives a countdown for them: the camera's is
## two seconds, the first prototype's pause 500 ms, session_reel.gd 131): long
## enough for a person to put the phone down or in a pocket and hear the count.
const LEAD_MS: Dictionary = {"rhythm": 5000, "song": 5000, "shot": ShotGate.ARM_LEAD_MS}
const MIN_LEAD_MS: int = 1000
const MAX_LEAD_MS: int = 10000
## An instant this far past, or this far beyond the longest lead, is not an
## instant of a clock we share (cam_session.gd FUTURE_SLACK_MS, line 184).
const SLACK_MS: int = 5000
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
## The acts seen, oldest dropped first.
const SEEN_MAX: int = 64
const MAX_MEMBERS: int = 16
const MAX_ARGS: int = 8
const ARG_KEY_MAX: int = 32
const ARG_TEXT_MAX: int = 128
const KEY_MAX: int = 1024
const SIG_MAX: int = 512

const REASON_CLOCK: String = "the room's clock is not ready"
const REASON_BUSY: String = "an act is already on"

const REQUIRED: Dictionary = {
	"act_start": ["m", "v", "by", "act", "kind", "at", "members", "args", "pk", "sg"],
	"act_join": ["m", "v", "by", "act", "pk", "sg"],
	"act_leave": ["m", "v", "by", "act", "pk", "sg"],
	"act_stop": ["m", "v", "by", "act", "at", "pk", "sg"],
	"act_report": ["m", "v", "by", "act", "result", "pk", "sg"],
}
const OPTIONAL: Dictionary = {"act_start": ["len_ms"]}

var _key: CryptoKey = null
var _pk: String = ""
var _me: String = ""
## ally id -> true: the Hexys whose acts this phone joins by itself.
var _allies: Dictionary = {}
## The one act this phone holds, {} for none. Fields: "act" (id), "kind", "by"
## (the starter), "at" (the instant, whole ms), "args", "members" (sorted ids),
## "me" ("joined" | "offered" | "left"), "roster" (id -> true: who has joined,
## heard or own), "stop_at" and "len_ms" (absent until held), "reports" (id ->
## result), "start_msg" (this phone's own start), "join_msg" (this phone's own
## join), "reported" (this phone has said its result).
var _act: Dictionary = {}
## act id -> true, in the order accepted.
var _seen: Dictionary = {}
var _said: int = -1
var _went: bool = false
var _finished: bool = false


## `p_key`: this phone's private key (Ledger.load_or_mint_key); its Hexy id is
## the SHA-256 of its public half. `p_allies`: the ids of the Hexys whose acts it
## has joined before (what allies() gave last time).
func _init(p_key: CryptoKey, p_allies: Array = []) -> void:
	_key = p_key
	_pk = Tangle.public_of(p_key)
	_me = Tangle.id_of_key(_pk)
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
	match which:
		M_START:
			if not m["kind"] is String or not KINDS.has(String(m["kind"])):
				return false
			if not _is_num(m["at"]) or int(m["at"]) < 0:
				return false
			if not _members_ok(m["members"], String(m["by"])):
				return false
			if _args_error(String(m["kind"]), m["args"]) != "":
				return false
			if m.has("len_ms") and (not _is_num(m["len_ms"]) or int(m["len_ms"]) < 1 or int(m["len_ms"]) > MAX_LEN_MS):
				return false
		M_STOP:
			if not _is_num(m["at"]) or int(m["at"]) < 0:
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


## A dictionary of at most `limit` entries, keys short strings, values a bool, a
## whole number or (when `text` is true) a short string.
static func _flat_ok(d: Variant, limit: int, text: bool = false) -> bool:
	if not d is Dictionary or (d as Dictionary).size() > limit:
		return false
	for k: Variant in (d as Dictionary):
		if not k is String or String(k) == "" or String(k).length() > ARG_KEY_MAX:
			return false
		var v: Variant = (d as Dictionary)[k]
		if v is bool or _is_num(v):
			continue
		if text and v is String and String(v).length() <= ARG_TEXT_MAX:
			continue
		return false
	return true


## "" when `args` is what a start of `kind` may carry: a flat dictionary (at most
## MAX_ARGS entries of a bool, a whole number or a short text); a rhythm
## names its period, one the rhythm may have.
static func _args_error(kind: String, args: Variant) -> String:
	if not _flat_ok(args, MAX_ARGS, true):
		return "the args are not flat data"
	if kind == KIND_RHYTHM:
		var a: Dictionary = args
		if not a.has("period_ms") or not Beat.valid_period(a["period_ms"]):
			return "a rhythm names its period (%d to %d ms)" % [Beat.MIN_PERIOD_MS, Beat.MAX_PERIOD_MS]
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


## The room but this phone, as {"to", "msg"} rows for one message.
func _to_room(msg: Dictionary, members: Array) -> Array:
	var send: Array = []
	for id: Variant in members:
		if String(id) != _me:
			send.append({"to": String(id), "msg": msg.duplicate(true)})
	return send


static func _reply(ok: bool, reason: String, send: Array = []) -> Dictionary:
	return {"ok": ok, "reason": reason, "send": send, "offer": {}, "joined": false}


static func _num(v: Variant) -> Variant:
	if (v is int or v is float) and is_finite(float(v)):
		return float(v)
	return null


# -- the start -----------------------------------------------------------------------

## ONE TAP STARTS AN ACT. `kind`: "rhythm", "song" or "shot". `clock`:
## room_clock.gd's status() for this phone ({"ready", "instant_ms", ...}).
## `members`: the ids of the Hexys in the room (room.gd's gathering), this phone
## among them or not. `args`: flat data the act needs (a rhythm: {"period_ms":
## n}; a song: what it names; a shot: nothing). `quality`: for a shot only, what
## this phone's clock knows of each other phone's (shot_gate.gd arm()). `lead_ms`:
## the countdown, -1 for the kind's own. `len_ms`: the act's length, -1 for none
## (it lasts until a stop).
## -> {"ok", "reason", "send", "act": the id, "at": the instant, "late": the ids
##    the shot gate named}; refused (ok false) with the reason otherwise.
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
	var ph: String = phase(now)
	if ph == "counting" or ph == "running":
		out["reason"] = REASON_BUSY
		return out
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
	var lead: int = int(LEAD_MS[kind]) if lead_ms < 0 else lead_ms
	if lead < MIN_LEAD_MS or lead > MAX_LEAD_MS:
		out["reason"] = "the countdown is %d to %d ms" % [MIN_LEAD_MS, MAX_LEAD_MS]
		return out
	if len_ms != -1 and (len_ms < 1 or len_ms > MAX_LEN_MS):
		out["reason"] = "an act lasts 1 to %d ms" % MAX_LEN_MS
		return out
	if kind == KIND_SHOT:
		var others: Array = room.duplicate()
		others.erase(_me)
		var gate: Dictionary = ShotGate.arm(now, others, quality)
		if not bool(gate["ok"]):
			out["reason"] = String(gate["reason"])
			out["late"] = gate["late"]
			return out
	var at: int = int(roundf(float(now))) + lead
	var act: String = Crypto.new().generate_random_bytes(NONCE_BYTES).hex_encode()
	var fields: Dictionary = {"m": M_START, "v": VERSION, "by": _me, "act": act, "kind": kind, "at": at,
		"members": room, "args": args.duplicate(true)}
	if len_ms != -1:
		fields["len_ms"] = len_ms
	var made: Dictionary = _make(fields)
	if not bool(made["ok"]):
		out["reason"] = String(made["reason"])
		return out
	var held: Dictionary = _new_act(fields, "joined")
	held["start_msg"] = made["msg"]
	_hold(held)
	out["ok"] = true
	out["joined"] = true
	out["act"] = act
	out["at"] = at
	out["send"] = _to_room(made["msg"], room)
	return out


func _new_act(f: Dictionary, me: String) -> Dictionary:
	var a: Dictionary = {"act": String(f["act"]), "kind": String(f["kind"]), "by": String(f["by"]),
		"at": int(f["at"]), "args": _whole(f["args"] as Dictionary),
		"members": (f["members"] as Array).duplicate(), "me": me,
		"roster": {String(f["by"]): true}, "reports": {}, "reported": false}
	if f.has("len_ms"):
		a["len_ms"] = int(f["len_ms"])
	if me == "joined":
		(a["roster"] as Dictionary)[_me] = true
	return a


## A flat dictionary with every whole number as an int (a message that went
## through JSON holds them as floats).
static func _whole(d: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: String in d:
		var v: Variant = d[k]
		out[k] = int(v) if (v is float and Tangle.is_whole(v)) else v
	return out


func _hold(a: Dictionary) -> void:
	_act = a
	_seen[String(a["act"])] = true
	while _seen.size() > SEEN_MAX:
		_seen.erase(_seen.keys()[0])
	_said = -1
	_went = false
	_finished = false


# -- hearing -------------------------------------------------------------------------

## A message of an act, from `peer` (the id of the phone that carried it), heard
## at `now` (the room's clock in ms, or null when it is not ready).
## -> {"ok", "reason", "send", "offer", "joined"}: ok false, with the reason,
## when it changed nothing; "offer" holds {"by", "kind", "act", "at"} when a
## start came from a Hexy this phone has not joined (the shell asks once);
## "joined" says this phone is in the act now. A report heard also gives "kept".
func hear(peer: String, msg: Variant, now: Variant) -> Dictionary:
	var bad: String = message_error(msg)
	if bad != "":
		return _reply(false, bad)
	var m: Dictionary = msg
	var unclean: String = Clean.refusal(m)
	if unclean != "":
		return _reply(false, "not clean: " + unclean)
	if _me == "" or peer == _me or String(m["by"]) == _me:
		return _reply(false, "from this phone itself")
	if String(m["by"]) != peer:
		return _reply(false, "carried by another phone")
	var t: Variant = _num(now)
	match String(m["m"]):
		M_START:
			return _hear_start(peer, m, t)
		M_JOIN:
			return _hear_join(peer, m)
		M_LEAVE:
			return _hear_leave(peer, m)
		M_STOP:
			return _hear_stop(peer, m, t)
		M_REPORT:
			return _hear_report(peer, m)
	return _reply(false, "not an act message")


func _hear_start(peer: String, m: Dictionary, t: Variant) -> Dictionary:
	if not (m["members"] as Array).has(_me):
		return _reply(false, "not addressed to this phone")
	if _seen.has(String(m["act"])):
		return _reply(false, "replayed")
	if t == null:
		return _reply(false, REASON_CLOCK)
	var at: int = int(m["at"])
	if float(at) > float(t) + float(MAX_LEAD_MS + SLACK_MS):
		return _reply(false, "not on a clock this room shares")
	if float(at) < float(t) - float(SLACK_MS):
		return _reply(false, "stale")
	var kind: String = String(m["kind"])
	if not bool(LATE_JOIN[kind]) and float(t) >= float(at):
		return _reply(false, "the take has begun")
	# One act at a time. Two starts at once are settled by one order every phone
	# computes alike (the earlier instant, then the smaller id): the one that
	# is still counting down gives way; one that is running does not.
	var took_own: bool = false
	var ph: String = phase(t)
	if ph == "counting" or ph == "running":
		if ph == "running" or not _outranks(at, String(m["act"])):
			return _reply(false, REASON_BUSY)
		took_own = String(_act["by"]) == _me
	var auto: bool = _allies.has(peer) or took_own
	var held: Dictionary = _new_act(m, "joined" if auto else "offered")
	var send: Array = []
	if auto:
		var made: Dictionary = _make({"m": M_JOIN, "v": VERSION, "by": _me, "act": String(m["act"])})
		if not bool(made["ok"]):
			return _reply(false, String(made["reason"]))
		held["join_msg"] = made["msg"]
		send = _to_room(made["msg"], held["members"])
	_hold(held)
	var out: Dictionary = _reply(true, "", send)
	out["joined"] = auto
	if not auto:
		out["offer"] = {"by": peer, "kind": kind, "act": String(m["act"]), "at": at}
	return out


## Does a start of this instant and id come before the act now held?
func _outranks(at: int, act: String) -> bool:
	if _act.is_empty():
		return true
	if at != int(_act["at"]):
		return at < int(_act["at"])
	return act < String(_act["act"])


## A join heard is taken as said: whether the joiner was in time is its own
## phone's rule (LATE_JOIN, applied where it joins), and a phone that joined
## before the instant must not be dropped because its message came late.
func _hear_join(peer: String, m: Dictionary) -> Dictionary:
	var why: String = _known(peer, m)
	if why != "":
		return _reply(false, why)
	(_act["roster"] as Dictionary)[peer] = true
	return _reply(true, "")


func _hear_leave(peer: String, m: Dictionary) -> Dictionary:
	var why: String = _known(peer, m)
	if why != "":
		return _reply(false, why)
	if not (_act["roster"] as Dictionary).erase(peer):
		return _reply(false, "not in this act")
	return _reply(true, "")


func _hear_stop(peer: String, m: Dictionary, t: Variant) -> Dictionary:
	var why: String = _known(peer, m)
	if why != "":
		return _reply(false, why)
	if not (_act["roster"] as Dictionary).has(peer):
		return _reply(false, "not in this act")
	if t == null:
		return _reply(false, REASON_CLOCK)
	var at: int = int(m["at"])
	if at < int(_act["at"]):
		return _reply(false, "stops before the act begins")
	if float(at) > float(t) + float(MAX_LEAD_MS + SLACK_MS):
		return _reply(false, "not on a clock this room shares")
	_set_stop(at)
	return _reply(true, "")


func _hear_report(peer: String, m: Dictionary) -> Dictionary:
	var why: String = _known(peer, m)
	if why != "":
		return _reply(false, why)
	if not (_act["roster"] as Dictionary).has(peer):
		return _reply(false, "not in this act")
	var bad: String = result_error(String(_act["kind"]), m["result"])
	if bad != "":
		return _reply(false, bad)
	var reports: Dictionary = _act["reports"]
	if reports.has(peer):
		return _reply(false, "already reported")
	var kept: Dictionary = _whole(m["result"] as Dictionary)
	reports[peer] = kept
	var out: Dictionary = _reply(true, "")
	out["kept"] = {"by": peer, "result": kept.duplicate(true)}
	return out


## "" when the act this message names is the one on this phone and the sender is
## in its room; else why not.
func _known(peer: String, m: Dictionary) -> String:
	if _act.is_empty() or String(_act["act"]) != String(m["act"]):
		return "no such act on this phone"
	if not (_act["members"] as Array).has(peer):
		return "not in this act's room"
	return ""


func _set_stop(at: int) -> void:
	if not _act.has("stop_at") or at < int(_act["stop_at"]):
		_act["stop_at"] = at


# -- the taps ---------------------------------------------------------------------------

## THE JOIN TAP, on that Hexy's node: it becomes an ally, once. The act now on
## offer from it, if it is still joinable, is joined too. -> {"ok": the ally is
## kept, "reason", "send", "joined": the act on offer was joined, "offer": {}}.
func join_ally(peer: String, now: Variant) -> Dictionary:
	if _me == "" or not Tangle.is_id(peer) or peer == _me:
		return _reply(false, "not another Hexy")
	_allies[peer] = true
	var out: Dictionary = _reply(true, "")
	if _act.is_empty() or String(_act["me"]) != "offered" or String(_act["by"]) != peer:
		return out
	var why: String = _joinable(_num(now))
	if why != "":
		out["reason"] = why
		return out
	var made: Dictionary = _make({"m": M_JOIN, "v": VERSION, "by": _me, "act": String(_act["act"])})
	if not bool(made["ok"]):
		out["reason"] = String(made["reason"])
		return out
	_act["me"] = "joined"
	(_act["roster"] as Dictionary)[_me] = true
	_act["join_msg"] = made["msg"]
	out["send"] = _to_room(made["msg"], _act["members"])
	out["joined"] = true
	return out


## "" when the act on offer may still be joined at `t`; else why not.
func _joinable(t: Variant) -> String:
	if t == null:
		return REASON_CLOCK
	if _is_over(float(t)):
		return "the act is over"
	if _act.has("stop_at") and int(_act["stop_at"]) <= int(_act["at"]):
		return "the act was cancelled"
	var at: float = float(int(_act["at"]))
	if float(t) >= at and not bool(LATE_JOIN[String(_act["kind"])]):
		return "the take has begun"
	if float(t) > at + float(OFFER_MS):
		return "the offer has lapsed"
	return ""


## LEAVE, one tap: this phone plays and records nothing from now on, in this act;
## the others go on. A phone that had joined tells the room; one that only held
## the offer just declines it. The ally stays an ally.
func leave(_now: Variant) -> Dictionary:
	if _act.is_empty() or String(_act["me"]) == "left":
		return _reply(false, "this phone is not in an act")
	var was_joined: bool = String(_act["me"]) == "joined"
	var send: Array = []
	if was_joined:
		var made: Dictionary = _make({"m": M_LEAVE, "v": VERSION, "by": _me, "act": String(_act["act"])})
		if not bool(made["ok"]):
			return _reply(false, String(made["reason"]))
		send = _to_room(made["msg"], _act["members"])
	_act["me"] = "left"
	(_act["roster"] as Dictionary).erase(_me)
	return _reply(true, "", send)


## STOP: any joined phone ends the act for all, at one instant 500 ms out (not
## before the act's own instant: a stop in the countdown cancels it). The
## earliest stop heard or made wins.
func stop(now: Variant) -> Dictionary:
	if _act.is_empty() or String(_act["me"]) != "joined":
		return _reply(false, "this phone is not in an act")
	var ph: String = phase(now)
	if ph != "counting" and ph != "running":
		return _reply(false, REASON_CLOCK if ph == "no_clock" else "the act is over")
	var at: int = maxi(int(roundf(float(_num(now)))) + STOP_LEAD_MS, int(_act["at"]))
	var made: Dictionary = _make({"m": M_STOP, "v": VERSION, "by": _me, "act": String(_act["act"]), "at": at})
	if not bool(made["ok"]):
		return _reply(false, String(made["reason"]))
	_set_stop(at)
	return _reply(true, "", _to_room(made["msg"], _act["members"]))


## THE RESULT, and only the result: a rhythm's {"on_beat", "judged"} or a shot's
## {"spread_us", "covered"} (a song reports nothing). Once per phone per act,
## once the act has begun.
func report(result: Dictionary, now: Variant) -> Dictionary:
	if _act.is_empty() or String(_act["me"]) != "joined":
		return _reply(false, "this phone is not in an act")
	var ph: String = phase(now)
	if ph != "running" and ph != "ended":
		return _reply(false, "the act has not begun" if ph == "counting" else REASON_CLOCK)
	if bool(_act["reported"]):
		return _reply(false, "already reported")
	var bad: String = result_error(String(_act["kind"]), result)
	if bad != "":
		return _reply(false, bad)
	var made: Dictionary = _make({"m": M_REPORT, "v": VERSION, "by": _me, "act": String(_act["act"]), "result": result.duplicate(true)})
	if not bool(made["ok"]):
		return _reply(false, String(made["reason"]))
	_act["reported"] = true
	(_act["reports"] as Dictionary)[_me] = result.duplicate(true)
	return _reply(true, "", _to_room(made["msg"], _act["members"]))


## The mesh does not promise arrival or order: what this phone says once more
## for the act on it -- its start while it is the starter, its join while it is a
## joiner -- until the act is over or it has left. A copy that arrives twice is
## refused as replayed, or changes nothing.
func again(now: Variant) -> Dictionary:
	if _act.is_empty() or String(_act["me"]) != "joined":
		return _reply(true, "")
	var ph: String = phase(now)
	if ph == "ended":
		return _reply(true, "")
	var msg: Variant = _act.get("start_msg", _act.get("join_msg", null))
	if msg == null:
		return _reply(true, "")
	return _reply(true, "", _to_room(msg as Dictionary, _act["members"]))


# -- what the shell reads -----------------------------------------------------------------

## Where this phone stands in the act on it, at `now` (the room's clock in ms, or
## null when it is not ready): "idle" (no act), "offered" (not joined),
## "left", "no_clock" (joined, but the clock is not ready: it cannot know the
## instant), "counting" (before the instant), "running", "ended".
func phase(now: Variant) -> String:
	if _act.is_empty():
		return "idle"
	var me: String = String(_act["me"])
	if me == "offered" or me == "left":
		return me
	var t: Variant = _num(now)
	if t == null:
		return "no_clock"
	if _is_over(float(t)):
		return "ended"
	return "counting" if float(t) < float(int(_act["at"])) else "running"


func _is_over(t: float) -> bool:
	if _act.has("stop_at") and t >= float(int(_act["stop_at"])):
		return true
	return _act.has("len_ms") and t >= float(int(_act["at"]) + int(_act["len_ms"]))


## The seconds left to the instant, a whole number from 1 up while this phone is
## counting down; null at any other time (no act, not joined, left, the instant
## has come, the clock is not ready).
func countdown(now: Variant) -> Variant:
	if phase(now) != "counting":
		return null
	return ceili((float(int(_act["at"])) - float(_num(now))) / 1000.0)


## The shell's beat: each whole second of the countdown once ("count"), the
## instant once ("go"), the end once ("ended"). -> {"phase", "count": int or
## null, "go": bool, "ended": bool, "active": bool}.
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
	elif ph == "ended" and not _finished:
		_finished = true
		out["ended"] = true
	return out


## True on a phone that joined, has not left, from the act's instant until its
## end, with the room's clock ready: nothing before the starter's tap and the
## countdown's end, nothing on a phone that did not join.
func active(now: Variant) -> bool:
	return phase(now) == "running"


func plays(now: Variant) -> bool:
	return active(now) and String(_act["kind"]) == KIND_SONG


func records(now: Variant) -> bool:
	return active(now) and String(_act["kind"]) == KIND_SHOT


func buzzes(now: Variant) -> bool:
	return active(now) and String(_act["kind"]) == KIND_RHYTHM


## The act on this phone, detached: {"act", "kind", "by", "at", "args",
## "members", "state" ("joined" | "offered" | "left"), "stop_at" and "len_ms"
## when held}; {} for none.
func current() -> Dictionary:
	if _act.is_empty():
		return {}
	var out: Dictionary = {"act": _act["act"], "kind": _act["kind"], "by": _act["by"], "at": _act["at"],
		"args": (_act["args"] as Dictionary).duplicate(true), "members": (_act["members"] as Array).duplicate(),
		"state": _act["me"]}
	for k: String in ["stop_at", "len_ms"]:
		if _act.has(k):
			out[k] = _act[k]
	return out


## Who has joined the act on this phone (heard and own), sorted: the phones that
## take part. [] for none.
func roster() -> Array:
	if _act.is_empty():
		return []
	var out: Array = (_act["roster"] as Dictionary).keys()
	out.sort()
	return out


## The results said so far in the act on this phone (own and heard), by id.
func results() -> Dictionary:
	if _act.is_empty():
		return {}
	return (_act["reports"] as Dictionary).duplicate(true)
