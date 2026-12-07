extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## ONE SHARED ACT, FROM ITS START TO ITS END (step B11, slices 3 to 5: the
## rhythm, the song, the shot -- the pure half that the three share). One phone's
## view of the acts of a room.
##
## No radio, no file, no timer, no system clock. Times are handed in, in
## milliseconds of the ROOM'S clock (room_clock.gd's status().instant_ms; null
## when the clock is not ready); what must be sent is given back as plain
## dictionaries ({"to": peer, "msg": {...}}), and the mesh carries them (the same
## road as the match's wishes: Mesh.send_wallet out, Mesh.wallet_heard in, under
## the id of the phone that carried them). A rule another file owns is handed in
## or preloaded from this folder (beat.gd, shot_gate.gd, clean.gd).
##
## THE SHAPE (sa1c, sa1d). Hearing a message decides one thing: is it valid by
## itself (its signature, its act key, its sender's counter inside the bound, its
## instants sane against the room's now: a start's instant at most MAX_FUTURE_MS
## ahead and SLACK_MS past, any message's own instant not further ahead than
## that). A valid message is added to the held set and nothing else is decided
## at arrival: no field of any act is updated by it, and nothing is ever dropped
## because of what else had come (no eviction by arrival: memory is bounded by
## the two signed counters below, the same on every phone). Everything a reader
## returns -- phase, current, countdown, roster, roster_at, results, lost, the
## end, the winner among competing starts -- comes from ONE pure function of the
## held set and the present instant (_read). A message heard twice changes
## nothing; the same set heard in any order gives the same answers. The held set
## is the messages heard and made, and this phone's own two local facts (it
## declined an offer; it left with no clock and the message is not yet made).
## Allies are not an input to any reader: they decide only whether this phone
## MAKES a join of its own when it hears a start.
##
## AN ACT IS ITS ID AND ITS STARTER. Two signed starts with one id from two
## senders are two acts: the act's KEY is its id with the starter's id (the
## fingerprint of its key: Tangle.id_of_key), "<act>:<by>". Every join, leave,
## stop and report names the act by that key ("act" and "of", the starter); a
## message naming a key whose start is not yet held is held until it is, never
## refused for arriving first. A second start with the same key from the same
## sender (a repeat) changes nothing. So a join given to one starter's act can
## never be read into another's.
##
## EVERY MESSAGE carries, signed: the act's id ("act"), its sender ("by"), a
## per-sender counter ("c": the sender's n-th message in this act, the start is
## the starter's number 1, at most MAX_COUNTER: a message over the bound is
## refused by every phone alike and the sender's own calls refuse to make it)
## and the sender's instant on the room's clock ("t"). A START also carries its
## sender's START COUNTER ("n": its n-th start in this run), and a sender holds
## at most LIVE_STARTS live starts: a start with counter k ENDS every start of
## that sender with counter at most k - LIVE_STARTS, at the newer start's own
## instant ("t"), an end read from the held set like a stop (not after the
## older's instant: cancelled). So a room of n phones holds at most 4n live acts
## and 32 messages per sender per act, whatever the order. The function reads:
##   roster     a sender is in it when its newest membership message (the start
##              and a join are joins, a leave is a leave; newest by counter) is a
##              join; roster_at(instant) reads it from the messages made at or
##              before that instant (their "t");
##   results    a sender's report is kept when it was sent while joined (the
##              newest membership message below its counter is a join); of
##              several, the highest counter;
##   end        the earliest of: a stop sent while joined, the starter's newer
##              start (its start counter LIVE_STARTS or more above), the act's
##              length, MAX_LEN_MS after its instant. An end not after the
##              start's instant CANCELS the act (nothing goes, on any phone);
##              otherwise a stop names an instant 500 ms out. A phone sends at
##              most one stop in an act.
## Two messages of one sender with one counter (an honest phone never makes them)
## keep the one with the smaller signature, so the held set does not depend on
## which came first.
##
## COMPETING STARTS are ordered by instant ("at"), then by the smaller key.
## An act's LIFE runs from its start's own instant ("t", when it was made) to its
## end as the held messages give it (its stop, its cancel, or its natural end).
## Two acts compete when their lives overlap; of two competing acts the outranked
## one is LOST (an act already lost does not outrank another), and stays lost
## when the other is cancelled or ends later. An act that begins after another's
## end does not compete with it. It is the same on every phone. An act is
## forgotten (and its messages dropped) KEEP_AFTER_MS after its end, and not
## before an act that competes with it and ranks after it is: so a lost act does
## not come back to life when the one that beat it is forgotten.
##
## THE FLOW, from one phone's side:
##   start(kind, clock, members, args, own)
##       One tap says what the act will be. The start names an INSTANT of the
##       room's clock ahead of now (LEAD_MS: five seconds for a rhythm or a song,
##       the shot gate's own two for a shot: no caller names another). REFUSED,
##       with the reason, while the room's clock is not ready, with no other
##       Hexy in the room, while an act that outranks it would still be on, and,
##       for a shot, while THIS PHONE's own clock fails the gate (`own`: always
##       asked: there is no way round it).
##   hear(peer, msg, now, own)
##       A phone whose starter is in its allies (it joined that Hexy's acts
##       before) joins by itself (never a shot with ask_shots: always asked); otherwise the act is an OFFER (the answer
##       carries it) and nothing runs on this phone until the tap. There is no
##       other way into an act. A shot is joined only by a phone whose own clock
##       passes the gate at its own join (`own`), and not after its instant.
##   join_ally(peer, now, own)
##       The one tap, on that Hexy's node, once: that Hexy becomes an ally, and
##       the act on offer from it is joined (a shot: the same own gate).
##   countdown(now) / tick(now)
##       The seconds left to the instant, a whole number; tick() says each number
##       once, then "go" once.
##   plays / records / buzzes (now)
##       True only on a phone that joined, has not left, from the instant until
##       the act's end, the act not cancelled, the room's clock ready.
##   leave(now) / stop(now) / report(result, now)
##       Leave: one tap, this phone does nothing from then on in this act; with
##       no clock it still stops at once, and its leave message, made when it can
##       be, carries the last instant of the room's clock this phone held (the
##       act's start instant if it never held one). Stop and report as above.
##   again(now)
##       The mesh does not promise arrival: this phone's newest message of each
##       kind (start, join, leave, stop, report) for EVERY act it has a message
##       in, addressed; a leave made with no clock is made now, for its own act,
##       whatever act is current. Any of them heard twice changes nothing.
##
## SHOT. Who takes it is exactly the phones that passed their own gate: the
## starter at its start, every other phone at its own join, by itself or by a tap.
## The starter does not judge anyone else's clock, so an ally relation in one
## direction only cannot put an unjudged phone in.
##
## ACT IDS come from a handed-in source (the constructor's third argument, a
## Callable giving 32 hex characters); with none, from the key's own random
## bytes. The tests hand in fixed ids so the order is tested, not chance.
##
## SIGNED. Every message carries the sender's public key ("pk") and a signature
## ("sg") over all its fields, made the way the wallet's entries and the match's
## wishes are (journal/tangle.gd: SHA-256 over a fixed spelling, RSA-2048, the
## Hexy's id is the hash of the key). An unsigned message, one whose id is not its
## key's hash, whose signature does not hold, or that is carried by a phone other
## than its signer, is not valid. What may leave is exact: a start's arguments
## per kind (rhythm {period_ms}, song {track}, shot none), a report per kind, and
## every message, envelope included, passes clean.gd before it is signed and again
## when it arrives.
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
## counted and read off the held set; the order of two starts is the earlier
## instant, then the smaller id; the countdown is a number handed out, not a
## sentence spoken; Leave is for one act, not the rig.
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

const KIND_RHYTHM: String = Spine.RADIO.rhythm
const KIND_SONG: String = Spine.RADIO.song
const KIND_SHOT: String = Spine.RADIO.shot
const KINDS: PackedStringArray = Spine.TOGETHER

const M_START: String = Spine.RADIO.act_start
const M_JOIN: String = Spine.RADIO.act_join
const M_LEAVE: String = Spine.RADIO.act_leave
const M_STOP: String = Spine.RADIO.act_stop
const M_REPORT: String = Spine.RADIO.act_report
## The order again() says them in.
const SEND_ORDER: PackedStringArray = [Spine.RADIO.act_start, Spine.RADIO.act_join, Spine.RADIO.act_leave, Spine.RADIO.act_stop, Spine.RADIO.act_report]

## HOW FAR AHEAD THE START NAMES ITS INSTANT, per kind, in milliseconds. A shot:
## the gate's own ARM_LEAD_MS (four seconds since build 720), exactly. A rhythm or a song:
## five seconds, chosen here (no source gives a countdown for them: the camera's
## is two seconds, the first prototype's pause 500 ms, session_reel.gd 131): long
## enough for a person to put the phone down or in a pocket and hear the count.
const LEAD_MS: Dictionary = {Spine.DOOR_RHYTHM: 5000, Spine.DOOR_SONG: 5000, Spine.DOOR_SHOT: ShotGate.ARM_LEAD_MS}
const MIN_LEAD_MS: int = 1000
## The longest countdown a rhythm or a song may name: under MAX_FUTURE_MS with a
## second to spare for the clocks' own error.
const MAX_LEAD_MS: int = 6000
## A start is believed only inside these two walls of the receiver's own clock
## (cam_session.gd _sane, lines 1441-1451): its instant at most this far PAST
## (FUTURE_SLACK_MS, line 184: 5000)...
const SLACK_MS: int = 5000
## ...and at most this far AHEAD (the source's LEAD_MS 2000 plus FUTURE_SLACK_MS
## 5000, line 1442). No message of an act may name an instant of its own further
## ahead than this either.
const MAX_FUTURE_MS: int = 7000
## An act is forgotten this long after its end: the walls above plus the longest
## countdown, so no start that is still valid can fall on an act forgotten.
const KEEP_AFTER_MS: int = 11000
## A stop names an instant this far out (cam_session.gd stop(), line 1207:
## LEAD_MS / 4; B11 `what`: "500 ms out").
const STOP_LEAD_MS: int = 500
## An act that is not given a length lasts until a stop, at most this (an hour).
const MAX_LEN_MS: int = 3600000
## An offer (an act a phone has not joined) stands this long past its instant.
## Chosen here: the shell asks once, at the offer; a tap days later is not a join.
const OFFER_MS: int = 60000
## Who may join once the instant has passed: a rhythm and a song, yes (B11:
## "a phone arriving mid-song lands on the beat"); a shot, no (the camera must
## bind and settle before the shutter).
const LATE_JOIN: Dictionary = {Spine.DOOR_RHYTHM: true, Spine.DOOR_SONG: true, Spine.DOOR_SHOT: false}

const NONCE_BYTES: int = 16
const MAX_MEMBERS: int = 16
## The bound on how many messages one sender may add to one act: the signed
## counter itself. Chosen here; an honest phone says four or five things.
const MAX_COUNTER: int = 32
## How many starts of one sender are live at once: its start with counter k ends
## its starts with counter k - LIVE_STARTS and below. Chosen here (sa1d-fix.md
## section 1): a phone starts one act at a time; four leave room for the ones
## it lost and the ones still in their keep.
const LIVE_STARTS: int = 4
## What the two caches below hold at most (a message heard again is not verified
## again, one made again is not signed again).
const CACHE_MAX: int = 512
const KEY_MAX: int = 1024
const SIG_MAX: int = 512

const REASON_CLOCK: String = "the room's clock is not ready"
## (ck1, rc3.check issue 1) THE CLOCK'S OWN BOUND IS READ, NOT JUST ITS READY.
## Two phones whose room instants may differ by more than half of SLACK_MS
## cannot both judge a start "not stale" and "not too far ahead" the same way,
## so a start is refused while the room's stated error bound is past this.
const MAX_CLOCK_ERR_MS: float = SLACK_MS / 2.0
const REASON_CLOCK_WIDE: String = "the room's clock is only good to %d ms"
const REASON_BUSY: String = "an earlier act holds the room"
const REASON_LOST: String = "lost to an earlier start"

## A start carries its sender's start counter ("n"); every other message names
## the act's starter ("of"): the act's key is "act:of" (the start's "act:by").
const REQUIRED: Dictionary = {
	Spine.RADIO.act_start: ["m", "v", "by", "act", "kind", "at", "t", "c", "n", "members", "args", "pk", "sg"],
	Spine.RADIO.act_join: ["m", "v", "by", "act", "of", "t", "c", "pk", "sg"],
	Spine.RADIO.act_leave: ["m", "v", "by", "act", "of", "t", "c", "pk", "sg"],
	Spine.RADIO.act_stop: ["m", "v", "by", "act", "of", "t", "c", "at", "pk", "sg"],
	Spine.RADIO.act_report: ["m", "v", "by", "act", "of", "t", "c", "result", "pk", "sg"],
}
const OPTIONAL: Dictionary = {Spine.RADIO.act_start: ["len_ms"]}

## Verified messages (digest + signature -> true) and made signatures (key id +
## digest -> signature): both are deterministic, so a cache changes no answer.
static var _verified: Dictionary = {}
static var _signed: Dictionary = {}
## Messages that have passed message_error() AND the boundary check (digest +
## signature -> true): the same two pure answers, asked once.
static var _vetted: Dictionary = {}

var _key: CryptoKey = null
var _pk: String = ""
var _me: String = ""
var _ids: Callable = Callable()
## ally id -> true: the Hexys whose acts this phone joins by itself.
var _allies: Dictionary = {}
## (2026-12-07, owner) true: an ally's shot is an offer too, never joined by itself (the
## receiving phone always answers before its camera takes the picture). together.gd sets it.
var ask_shots: bool = false
## THE HELD SET. act key ("act:starter") -> {"start": the held start ({} when it
## has not come), "slots": {sender: {counter: message}}, "max_t": the newest
## instant in it}.
var _held: Dictionary = {}
## Local fact: act key -> true, this phone declined the offer.
var _declined: Dictionary = {}
## Local fact: act key -> the instant this phone left it with no clock (its
## leave message is made by again() when there is one).
var _left_at: Dictionary = {}
## The newest instant of the room's clock this phone has seen (for a leave made
## with none): set by every call that takes `now` and is not a reader (hear,
## start, join_ally, leave, stop, report, again, tick); only ever read to make a
## message, never by a reader.
var _last_now: Variant = null
## This phone's start counter in this run: its n-th start carries n.
var _start_n: int = 0
var _version: int = 0
var _cache_key: String = ""
var _cache: Dictionary = {}
var _tick_act: String = ""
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
## it is addressed to and what it means are for the phone holding it.
static func message_error(msg: Variant) -> String:
	var which: Variant = (msg as Dictionary).get("m", null) if msg is Dictionary else null
	if not which is String or not REQUIRED.has(which):
		return "not an act message"
	var m: Dictionary = msg
	var sg: Variant = m.get("sg", "")
	var pk: Variant = m.get("pk", "")
	if not sg is String or String(sg) == "" or not pk is String or String(pk) == "":
		return "unsigned"
	var digest: PackedByteArray = _digest(m)
	var ckey: String = digest.hex_encode() + String(sg)
	if not digest.is_empty() and _verified.has(ckey):
		return ""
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
	if digest.is_empty() or not Crypto.new().verify(HashingContext.HASH_SHA256, digest, sig, pub):
		return "forged"
	if _verified.size() >= CACHE_MAX:
		_verified.clear()
	_verified[ckey] = true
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
	if which != M_START and (not m["of"] is String or not Tangle.is_id(String(m["of"]))):
		return false
	match which:
		M_START:
			if not m["kind"] is String or not KINDS.has(String(m["kind"])):
				return false
			if not _is_num(m["at"]) or int(m["at"]) < 0 or int(m["c"]) != 1:
				return false
			if not _is_num(m["n"]) or int(m["n"]) < 1:
				return false
			var lead: int = int(m["at"]) - int(m["t"])
			if String(m["kind"]) == KIND_SHOT:
				var held: bool = m["args"] is Dictionary and bool((m["args"] as Dictionary).get("hold", false))
				if lead != (ShotGate.HOLD_LEAD_MS if held else ShotGate.ARM_LEAD_MS):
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
			# (owner 2026-11-14) a held shot is a video: {hold: true}; a tap a photo: none
			if not a.is_empty() and not (a.size() == 1 and a.get("hold") is bool and bool(a["hold"])):
				return "a shot carries no args, or {hold: true}"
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
## looked at it, before and after the envelope is on. -> {"ok", "reason", "msg"}.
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
	var skey: String = _me + "|" + digest.hex_encode()
	var sg: String = String(_signed.get(skey, ""))
	if sg == "":
		var sig: PackedByteArray = Crypto.new().sign(HashingContext.HASH_SHA256, digest, _key)
		if sig.size() != Tangle.SIG_BYTES:
			return {"ok": false, "reason": "the key could not sign", "msg": {}}
		sg = Marshalls.raw_to_base64(sig)
		if _signed.size() >= CACHE_MAX:
			_signed.clear()
		_signed[skey] = sg
	m["sg"] = sg
	var whole: String = Clean.refusal(m)
	if whole != "":
		return {"ok": false, "reason": "the signed message does not pass the boundary check: " + whole, "msg": {}}
	return {"ok": true, "reason": "", "msg": m}


## The key of an act: its id with its starter's id.
static func key_of(act: String, starter: String) -> String:
	return act + ":" + starter


## This phone's next message of `kind` in the act with key `key`, with `extra`
## fields, made at `t` (whole ms of the room's clock): counted, signed, naming
## the act by its id and its starter ("of") and added to the held set.
## -> {"ok", "reason", "msg"}; nothing changes when it is not ok.
func _stamp(key: String, kind: String, extra: Dictionary, t: int) -> Dictionary:
	var c: int = _next_counter(key)
	if c > MAX_COUNTER:
		return {"ok": false, "reason": "this phone has said all it may in this act", "msg": {}}
	var fields: Dictionary = {"m": kind, "v": VERSION, "by": _me, "act": key.substr(0, NONCE_BYTES * 2), "of": key.substr(NONCE_BYTES * 2 + 1), "t": t, "c": c}
	fields.merge(extra)
	var made: Dictionary = _make(fields)
	if not bool(made["ok"]):
		return made
	_put(made["msg"])
	return made


## This phone's next counter in an act: one more than its highest.
func _next_counter(key: String) -> int:
	var top: int = 0
	if _held.has(key):
		var slots: Dictionary = (_held[key] as Dictionary)["slots"]
		if slots.has(_me):
			for c: int in (slots[_me] as Dictionary).keys():
				top = maxi(top, c)
	return top + 1


## The room but this phone, as {"to", "msg"} rows for one message.
func _to_room(msg: Dictionary, members: Array) -> Array:
	var send: Array = []
	for id: Variant in members:
		if String(id) != _me:
			send.append({"to": String(id), "msg": msg.duplicate(true)})
	return send


static func _reply(ok: bool, reason: String, send: Array = []) -> Dictionary:
	return {"ok": ok, "reason": reason, "send": send, "offer": {}, "joined": false, "lost": {}, "declined": ""}


static func _num(v: Variant) -> Variant:
	if (v is int or v is float) and is_finite(float(v)):
		return float(v)
	return null


func _see(t: Variant) -> void:
	if t != null and (_last_now == null or float(t) > float(_last_now)):
		_last_now = t


## A flat dictionary with every whole number as an int (a message that went
## through JSON holds them as floats).
static func _whole(d: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: String in d:
		var v: Variant = d[k]
		out[k] = int(v) if (v is float and Tangle.is_whole(v)) else v
	return out


# -- the held set -------------------------------------------------------------------

## The key of the act a valid message belongs to: a start is its own act's (id,
## its sender), every other message names its act's starter ("of").
static func _key_of_msg(m: Dictionary) -> String:
	return key_of(String(m["act"]), String(m["by"]) if String(m["m"]) == M_START else String(m["of"]))


## Adds a valid message. False when the held set already has it (or one of the
## same sender and counter with a smaller signature): nothing changes then.
func _put(m: Dictionary) -> bool:
	var key: String = _key_of_msg(m)
	var by: String = String(m["by"])
	var c: int = int(m["c"])
	if not _held.has(key):
		_held[key] = {"start": {}, "slots": {}, "max_t": 0}
	var h: Dictionary = _held[key]
	var slots: Dictionary = h["slots"]
	if not slots.has(by):
		slots[by] = {}
	var mine: Dictionary = slots[by]
	if mine.has(c) and _slot_key(mine[c] as Dictionary) <= _slot_key(m):
		return false
	mine[c] = m.duplicate(true)
	h["max_t"] = maxi(int(h["max_t"]), int(m["t"]))
	_restart(key, h)
	_version += 1
	return true


## Which of two messages of one sender and one counter stays: a start before
## anything else, then the smaller signature.
static func _slot_key(m: Dictionary) -> String:
	return ("0" if String(m["m"]) == M_START else "1") + String(m["sg"])


## The held start of an act: its starter's message number 1, when it is a start
## (an act is its id and its starter: no other sender's start is in this act).
func _restart(key: String, h: Dictionary) -> void:
	var m: Variant = ((h["slots"] as Dictionary).get(key.substr(NONCE_BYTES * 2 + 1), {}) as Dictionary).get(1, null)
	h["start"] = m if m is Dictionary and String((m as Dictionary)["m"]) == M_START else {}


## Drops what is forgotten at `now`: the acts past their keep (see the header) and
## the messages of acts whose start never came and could not now. Nothing is ever
## dropped for how many came or in what order.
func _prune(now: float) -> void:
	var snap: Dictionary = _read(now)
	var gone: Array = []
	for id: String in _held:
		var h: Dictionary = _held[id]
		if (h["start"] as Dictionary).is_empty():
			if float(int(h["max_t"]) + KEEP_AFTER_MS) < now:
				gone.append(id)
		elif snap["acts"].has(id) and not bool((snap["acts"][id] as Dictionary)["alive"]):
			gone.append(id)
	if gone.is_empty():
		return
	for id: String in gone:
		_held.erase(id)
		_declined.erase(id)
		_left_at.erase(id)
	_version += 1


## For tests and diagnostics: what the held set holds, one line per message,
## sorted: "act:starter:sender:counter:signature".
func held_keys() -> Array:
	var out: Array = []
	for act: String in _held:
		for by: String in ((_held[act] as Dictionary)["slots"] as Dictionary):
			for c: int in (((_held[act] as Dictionary)["slots"] as Dictionary)[by] as Dictionary):
				out.append("%s:%s:%d:%s" % [act, by, c, String(((((_held[act] as Dictionary)["slots"] as Dictionary)[by] as Dictionary)[c] as Dictionary)["sg"]).substr(0, 24)])
	out.sort()
	return out


# -- THE ONE FUNCTION: the held set and an instant give every answer -----------------

## What `x`'s newest membership event among `events` ([counter, "join" | "leave",
## t], sorted by counter) with a counter below `below` is, among those made at or
## before `t_max` (null: all): "join", "leave", or "" for none.
static func _newest(events: Array, below: int, t_max: Variant) -> String:
	var best_c: int = -1
	var best: String = ""
	for e: Array in events:
		var c: int = int(e[0])
		if c < below and c > best_c and (t_max == null or float(int(e[2])) <= float(t_max)):
			best_c = c
			best = String(e[1])
	return best


## One act read from its held messages, as a dictionary; {} while its start has
## not come. Nothing here depends on the order the messages came in.
func _parse(key: String, h: Dictionary) -> Dictionary:
	var s: Dictionary = h["start"]
	if s.is_empty():
		return {}
	var members: Array = s["members"]
	var by: String = String(s["by"])
	var start_t: int = int(s["t"])
	var at: int = int(s["at"])
	var len_ms: Variant = s.get("len_ms", null)
	var natural: int = at + (int(len_ms) if len_ms != null else MAX_LEN_MS)
	var events: Dictionary = {}
	var reports: Dictionary = {}
	var stops: Array = []
	var slots: Dictionary = h["slots"]
	for x: String in slots:
		if not members.has(x):
			continue
		var ev: Array = []
		var reps: Array = []
		var sts: Array = []
		var sl: Dictionary = slots[x]
		for c: int in sl:
			var m: Dictionary = sl[c]
			match String(m["m"]):
				M_START:
					if x == by and c == 1:
						ev.append([1, "join", int(m["t"])])
				M_JOIN:
					if not (x == by and c == 1):
						ev.append([c, "join", int(m["t"])])
				M_LEAVE:
					ev.append([c, "leave", int(m["t"])])
				M_REPORT:
					reps.append([c, m["result"]])
				M_STOP:
					sts.append([c, int(m["t"]), int(m["at"])])
		if x == _me and _left_at.has(key):
			ev.append([MAX_COUNTER + 1, "leave", int(_left_at[key])])
		ev.sort_custom(func(p: Array, q: Array) -> bool: return int(p[0]) < int(q[0]))
		events[x] = ev
		var best_c: int = -1
		for r: Array in reps:
			if int(r[0]) > best_c and result_error(String(s["kind"]), r[1]) == "" and _newest(ev, int(r[0]), null) == "join":
				best_c = int(r[0])
				reports[x] = _whole(r[1] as Dictionary)
		for st: Array in sts:
			if _newest(ev, int(st[0]), null) == "join" and int(st[1]) >= start_t:
				stops.append(int(st[2]))
	var end: int = natural
	var cancelled: bool = false
	for stop_at: int in stops:
		end = mini(end, stop_at)
		if stop_at <= at:
			cancelled = true
	return {"id": key.substr(0, NONCE_BYTES * 2), "key": key, "n": int(s["n"]), "kind": String(s["kind"]), "by": by, "at": at, "t": start_t, "len": len_ms,
		"args": _whole(s["args"] as Dictionary), "members": members.duplicate(), "events": events,
		"reports": reports, "stops": stops, "end": end, "natural": natural, "cancelled": cancelled,
		"lost": false, "lost_to": "", "keep": 0, "alive": true}


## Do two acts' lives overlap? A life runs from the start's own instant to the end.
static func _overlap(x: Dictionary, y: Dictionary) -> bool:
	return int(x["t"]) < int(y["end"]) and int(y["t"]) < int(x["end"])


## THE ONE PURE FUNCTION. The held set and the present instant `now` (null: the
## clock is not ready) give: every act read from its messages ("acts"), their
## order by instant then id ("order"), which are lost and to whom, how long each
## is kept ("keep"), which are still held at `now` ("alive"), the acts that
## survive ("survivors", alive and not lost) and the one this phone reads as its
## current ("current": the first survivor not yet over, else the last survivor;
## with no clock, the last survivor).
func _read(now: Variant) -> Dictionary:
	var t: Variant = _num(now)
	var key: String = "%d|%s" % [_version, "null" if t == null else str(float(t))]
	if key == _cache_key:
		return _cache
	var acts: Dictionary = {}
	for id: String in _held:
		var a: Dictionary = _parse(id, _held[id])
		if not a.is_empty():
			acts[id] = a
	# A start with counter k ENDS the same sender's starts with counter k -
	# LIVE_STARTS or less, at its own instant (cancelling one not yet begun).
	for mine_key: String in acts:
		var old: Dictionary = acts[mine_key]
		for other: String in acts:
			var newer: Dictionary = acts[other]
			if String(newer["by"]) == String(old["by"]) and int(newer["n"]) >= int(old["n"]) + LIVE_STARTS:
				old["end"] = mini(int(old["end"]), int(newer["t"]))
				if int(newer["t"]) <= int(old["at"]):
					old["cancelled"] = true
	var order: Array = acts.keys()
	order.sort_custom(func(x: String, y: String) -> bool:
		var ax: int = int((acts[x] as Dictionary)["at"])
		var ay: int = int((acts[y] as Dictionary)["at"])
		return ax < ay or (ax == ay and x < y))
	var holders: Array = []
	for id: String in order:
		var z: Dictionary = acts[id]
		for xid: String in holders:
			if _overlap(acts[xid], z):
				z["lost"] = true
				z["lost_to"] = xid
				break
		if not bool(z["lost"]):
			holders.append(id)
	for i in range(order.size() - 1, -1, -1):
		var x: Dictionary = acts[order[i]]
		var keep: int = int(x["end"]) + KEEP_AFTER_MS
		for j in range(i + 1, order.size()):
			var y: Dictionary = acts[order[j]]
			if _overlap(x, y):
				keep = maxi(keep, int(y["keep"]))
		x["keep"] = keep
	var survivors: Array = []
	for id: String in order:
		var a: Dictionary = acts[id]
		a["alive"] = t == null or float(int(a["keep"])) >= float(t)
		if bool(a["alive"]) and not bool(a["lost"]):
			survivors.append(id)
	var current: String = ""
	if not survivors.is_empty():
		current = String(survivors[survivors.size() - 1])
		if t != null:
			for id: String in survivors:
				if float(int((acts[id] as Dictionary)["end"])) > float(t):
					current = id
					break
	_cache_key = key
	_cache = {"acts": acts, "order": order, "survivors": survivors, "current": current}
	return _cache


func _cur(now: Variant) -> Dictionary:
	var snap: Dictionary = _read(now)
	var id: String = String(snap["current"])
	return (snap["acts"] as Dictionary)[id] if id != "" else {}


## Who of the act has joined, sorted, from the messages made at or before `t_max`
## (null: all).
func _roster_of(a: Dictionary, t_max: Variant) -> Array:
	var out: Array = []
	for x: String in (a["events"] as Dictionary):
		if _newest((a["events"] as Dictionary)[x], MAX_COUNTER + 2, t_max) == "join":
			out.append(x)
	out.sort()
	return out


## This phone's state in an act: "joined", "left" (it joined and left, or declined
## the offer), or "offered".
func _state_of(a: Dictionary) -> String:
	if _roster_of(a, null).has(_me):
		return "joined"
	if _declined.has(String(a["key"])) or not ((a["events"] as Dictionary).get(_me, []) as Array).is_empty():
		return "left"
	return "offered"


## Is this phone in the act, or the one that started it: the acts it loses are its.
func _mine(a: Dictionary) -> bool:
	return String(a["by"]) == _me or _roster_of(a, null).has(_me)


## The acts that are lost at `now` and this phone's: act key -> {"act", "by",
## "to", "to_by", "reason"}.
func _lost_mine(now: Variant) -> Dictionary:
	var out: Dictionary = {}
	var snap: Dictionary = _read(now)
	for id: String in (snap["order"] as Array):
		var a: Dictionary = (snap["acts"] as Dictionary)[id]
		if bool(a["lost"]) and bool(a["alive"]) and _mine(a):
			out[id] = _lost_row(snap, a)
	return out


## One lost act as the readers give it: its id and starter, the id and starter of
## the act that outranked it.
func _lost_row(snap: Dictionary, a: Dictionary) -> Dictionary:
	var to: Dictionary = (snap["acts"] as Dictionary)[String(a["lost_to"])]
	return {"act": String(a["id"]), "by": String(a["by"]), "to": String(to["id"]), "to_by": String(to["by"]), "reason": REASON_LOST}


## The first act in `after` that is not in `before`; {} for none.
static func _newly(before: Dictionary, after: Dictionary) -> Dictionary:
	for id: String in after:
		if not before.has(id):
			return after[id]
	return {}


# -- the readers --------------------------------------------------------------------

## Who has joined the act this phone reads as its current, sorted. `now`: the
## present instant (null: the last survivor). [] for no act.
func roster(now: Variant = null) -> Array:
	var a: Dictionary = _cur(now)
	return _roster_of(a, null) if not a.is_empty() else []


## The same read from the messages the senders made at or before `instant_ms`
## (their own "t"): who took part at that instant, whatever they did after it.
## A shot's record is made from this. [] when `instant_ms` is not a number.
func roster_at(instant_ms: Variant, now: Variant = null) -> Array:
	var a: Dictionary = _cur(now)
	if a.is_empty() or _num(instant_ms) == null:
		return []
	return _roster_of(a, float(instant_ms))


## (ck1) Each joined member of the current act -> the room instant ("t") its
## newest join was made at (the starter's start counts as its join). The same
## signed numbers on every phone that holds the same messages: the pair round
## (air_round.gd) is planned from them.
func joined_at(now: Variant = null) -> Dictionary:
	var a: Dictionary = _cur(now)
	var out: Dictionary = {}
	if a.is_empty():
		return out
	for x: String in (a["events"] as Dictionary):
		var best_c: int = -1
		var kind: String = ""
		var t: int = 0
		for e: Array in (a["events"] as Dictionary)[x]:
			if int(e[0]) > best_c:
				best_c = int(e[0])
				kind = String(e[1])
				t = int(e[2])
		if kind == "join":
			out[x] = t
	return out


## The results said in the current act, by id (a detached copy).
func results(now: Variant = null) -> Dictionary:
	var a: Dictionary = _cur(now)
	return (a["reports"] as Dictionary).duplicate(true) if not a.is_empty() else {}


## The acts that are lost at `now`, still held: [{"act", "by", "to", "to_by",
## "reason", "mine"}], in order: the one that outranked each is "to" (its id) and
## "to_by" (its starter).
func lost(now: Variant = null) -> Array:
	var out: Array = []
	var snap: Dictionary = _read(now)
	for id: String in (snap["order"] as Array):
		var a: Dictionary = (snap["acts"] as Dictionary)[id]
		if bool(a["lost"]) and bool(a["alive"]):
			var row: Dictionary = _lost_row(snap, a)
			row["mine"] = _mine(a)
			out.append(row)
	return out


## Where this phone stands in the current act, at `now` (the room's clock in ms,
## or null when it is not ready): "idle" (no act), "offered" (not joined), "left",
## "cancelled" (a stop in the countdown: the act never goes), "no_clock" (joined,
## but the clock is not ready: it cannot know the instant), "counting" (before
## the instant), "running", "ended".
func phase(now: Variant) -> String:
	var a: Dictionary = _cur(now)
	if a.is_empty():
		return "idle"
	var me: String = _state_of(a)
	if me != "joined":
		return me
	if bool(a["cancelled"]):
		return "cancelled"
	var t: Variant = _num(now)
	if t == null:
		return "no_clock"
	if float(t) >= float(int(a["end"])):
		return "ended"
	return "counting" if float(t) < float(int(a["at"])) else "running"


## The seconds left to the instant, a whole number from 1 up while this phone is
## counting down; null at any other time (no act, not joined, left, cancelled, the
## instant has come, the clock is not ready).
func countdown(now: Variant) -> Variant:
	if phase(now) != "counting":
		return null
	return ceili((float(int(_cur(now)["at"])) - float(_num(now))) / 1000.0)


## The shell's beat: each whole second of the countdown once ("count"), the
## instant once ("go"), the end (or the cancel) once ("ended"). -> {"phase",
## "count": int or null, "go": bool, "ended": bool, "active": bool}.
func tick(now: Variant) -> Dictionary:
	_see(_num(now))
	if _num(now) != null:
		_prune(float(_num(now)))
	var cur: Dictionary = _cur(now)
	var id: String = String(cur["key"]) if not cur.is_empty() else ""
	if id != _tick_act:
		_tick_act = id
		_said = -1
		_went = false
		_finished = false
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
	return active(now) and String(_cur(now)["kind"]) == KIND_SONG


func records(now: Variant) -> bool:
	return active(now) and String(_cur(now)["kind"]) == KIND_SHOT


func buzzes(now: Variant) -> bool:
	return active(now) and String(_cur(now)["kind"]) == KIND_RHYTHM


## The current act, detached: {"act", "kind", "by", "at", "args", "members",
## "state" ("joined" | "offered" | "left"), "cancelled", "end_at" (its end as the
## held messages give it: a stop, or its length, or an hour after its instant),
## "len_ms" when it has one}; {} for none.
func current(now: Variant = null) -> Dictionary:
	var a: Dictionary = _cur(now)
	if a.is_empty():
		return {}
	var out: Dictionary = {"act": a["id"], "kind": a["kind"], "by": a["by"], "at": a["at"],
		"args": (a["args"] as Dictionary).duplicate(true), "members": (a["members"] as Array).duplicate(),
		"state": _state_of(a), "cancelled": a["cancelled"], "end_at": a["end"]}
	if a["len"] != null:
		out["len_ms"] = a["len"]
	return out


# -- the start -----------------------------------------------------------------------

## ONE TAP STARTS AN ACT. `kind`: "rhythm", "song" or "shot". `clock`:
## room_clock.gd's status() for this phone ({"ready", "instant_ms", ...}).
## `members`: the ids of the Hexys in the room (room.gd's gathering), this phone
## among them or not. `args`: exactly what the kind carries (a rhythm
## {"period_ms": n}, a song {"track": the file's SHA-256}, a shot {}). `own`: for
## a shot, this phone's own reading of the room's clock {"ok", "jitter_ms",
## "age_ms"} (shot_gate.gd own_quality()): asked always, no way round it; the
## starter judges its own clock and nobody else's. `lead_ms`: the countdown of a
## rhythm or a song, -1 for the kind's own; a shot's instant is the gate's own,
## so any other value is refused. `len_ms`: the act's length, -1 for none.
## -> {"ok", "reason", "send", "act": the id, "at": the instant, "lost": the act
##    of this phone's own this one outranked}; refused (ok false) with the reason
##    otherwise.
func start(kind: String, clock: Variant, members: Array, args: Dictionary = {}, own: Variant = {}, lead_ms: int = -1, len_ms: int = -1) -> Dictionary:
	var out: Dictionary = _reply(false, "")
	out["act"] = ""
	out["at"] = null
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
	# (gd6, build 724) a wide clock's bound never refuses a start: best effort
	_see(now)
	_prune(float(now))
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
	var t_now: int = int(roundf(float(now)))
	var at: int = 0
	if kind == KIND_SHOT:
		if lead_ms != -1:
			out["reason"] = "a shot's instant is the gate's own: %d ms after the tap" % ShotGate.ARM_LEAD_MS
			return out
		# (gd6, build 722: both phones refused at the tap, "a clock only good to 339-576 ms")
		# a shot is taken best effort: its own clock reading never refuses it; the
		# precision goes into the result line (together.gd shot_clock)
		at = int(ShotGate.instant(now, bool(args.get("hold", false))))
	else:
		var lead: int = int(LEAD_MS[kind]) if lead_ms < 0 else lead_ms
		if lead < MIN_LEAD_MS or lead > MAX_LEAD_MS:
			out["reason"] = "the countdown is %d to %d ms" % [MIN_LEAD_MS, MAX_LEAD_MS]
			return out
		at = t_now + lead
	var act: String = _new_id()
	if act == "":
		out["reason"] = "no act id could be made"
		return out
	var key: String = key_of(act, _me)
	# An act that outranks this one and would still be on holds the room.
	var end_z: int = at + (len_ms if len_ms != -1 else MAX_LEN_MS)
	var snap: Dictionary = _read(now)
	for xid: String in (snap["survivors"] as Array):
		var x: Dictionary = (snap["acts"] as Dictionary)[xid]
		var before: bool = int(x["at"]) < at or (int(x["at"]) == at and xid < key)
		if before and int(x["t"]) < end_z and t_now < int(x["end"]):
			out["reason"] = REASON_BUSY
			return out
	var fields: Dictionary = {"m": M_START, "v": VERSION, "by": _me, "act": act, "kind": kind, "at": at,
		"t": t_now, "c": 1, "n": _start_n + 1, "members": room, "args": args.duplicate(true)}
	if len_ms != -1:
		fields["len_ms"] = len_ms
	var made: Dictionary = _make(fields)
	if not bool(made["ok"]):
		out["reason"] = String(made["reason"])
		return out
	var lost_before: Dictionary = _lost_mine(now)
	_put(made["msg"])
	_start_n += 1
	out["ok"] = true
	out["joined"] = true
	out["act"] = act
	out["at"] = at
	out["lost"] = _newly(lost_before, _lost_mine(now))
	out["send"] = _to_room(made["msg"], room)
	return out


func _new_id() -> String:
	if _ids.is_valid():
		var v: Variant = _ids.call()
		return String(v) if v is String and _hex(String(v), NONCE_BYTES * 2) else ""
	return Crypto.new().generate_random_bytes(NONCE_BYTES).hex_encode()


# -- hearing -------------------------------------------------------------------------

## A message of an act, from `peer` (the id of the phone that carried it), heard
## at `now` (the room's clock in ms; null: not ready, nothing is heard). `own`:
## this phone's own reading of the room's clock, asked for a shot only (see
## start()). It decides one thing: is the message valid by itself; a valid
## message is added to the held set. The one thing this phone then DOES is make
## its own join, when the message is a start from one of its allies.
## -> {"ok", "reason", "send", "offer", "joined", "lost", "declined"}: ok false,
## with the reason, when the held set did not change (not valid, or already held);
## "offer" holds {"by", "kind", "act" (its id; its starter is "by"), "at"} when this phone reads the start as
## its offer; "joined" says this call made this phone's join; "declined" is the
## reason a join it would have made was not (a shot, the gate); "lost" holds
## {"act", "by", "to", "reason"} when an act of this phone's is lost now and was
## not before.
func hear(peer: String, msg: Variant, now: Variant, own: Variant = {}) -> Dictionary:
	var bad: String = _vetting(msg)
	if bad != "":
		return _reply(false, bad)
	var m: Dictionary = msg
	if _me == "" or peer == _me or String(m["by"]) == _me:
		return _reply(false, "from this phone itself")
	if String(m["by"]) != peer:
		return _reply(false, "carried by another phone")
	var t: Variant = _num(now)
	if t == null:
		return _reply(false, REASON_CLOCK)
	_see(t)
	var tf: float = float(t)
	if float(int(m["t"])) > tf + float(MAX_FUTURE_MS):
		_prune(tf)
		return _reply(false, "not on a clock this room shares")
	var is_start: bool = String(m["m"]) == M_START
	if is_start:
		if not (m["members"] as Array).has(_me):
			return _reply(false, "not addressed to this phone")
		if float(int(m["at"])) > tf + float(MAX_FUTURE_MS):
			_prune(tf)
			return _reply(false, "not on a clock this room shares")
		if float(int(m["at"])) < tf - float(SLACK_MS):
			_prune(tf)
			return _reply(false, "stale")
	var lost_before: Dictionary = _lost_mine(now)
	if not _put(m):
		return _reply(false, "already held")
	_prune(tf)
	var act: String = _key_of_msg(m)
	if not _held.has(act):
		return _reply(false, "forgotten")
	var out: Dictionary = _reply(true, "")
	if is_start and ((_held[act] as Dictionary)["start"] as Dictionary).get("sg", "") == String(m["sg"]):
		# (2026-12-07, owner) a shot takes this phone's camera: with ask_shots (the product's
		# together.gd) never joined by itself, an ally's too is an offer the person answers
		# (yes = join_ally, no = leave)
		if _allies.has(peer) and not _spoken_for(act) and not (ask_shots and String(m["kind"]) == KIND_SHOT):
			var why: String = _join_refusal(String(m["kind"]), int(m["at"]), tf, own)
			if why == "":
				var made: Dictionary = _stamp(act, M_JOIN, {}, int(roundf(tf)))
				if bool(made["ok"]):
					out["joined"] = true
					out["send"] = _to_room(made["msg"], m["members"])
				else:
					out["declined"] = String(made["reason"])
			else:
				out["declined"] = why
		var cur: Dictionary = _cur(now)
		if not cur.is_empty() and String(cur["key"]) == act and _state_of(cur) == "offered":
			out["offer"] = {"by": peer, "kind": String(m["kind"]), "act": String(m["act"]), "at": int(m["at"])}
	out["lost"] = _newly(lost_before, _lost_mine(now))
	return out


## message_error() and the boundary check on the whole message, envelope
## included, in one answer: "" or why not.
static func _vetting(msg: Variant) -> String:
	if not msg is Dictionary:
		return "not an act message"
	var m: Dictionary = msg
	var digest: PackedByteArray = _digest(m)
	var key: String = digest.hex_encode() + str(m.get("sg", "")) if not digest.is_empty() else ""
	if key != "" and _vetted.has(key):
		return ""
	var bad: String = message_error(m)
	if bad != "":
		return bad
	var unclean: String = Clean.refusal(m)
	if unclean != "":
		return "not clean: " + unclean
	if key != "":
		if _vetted.size() >= CACHE_MAX:
			_vetted.clear()
		_vetted[key] = true
	return ""


## Has this phone already joined, left or declined this act?
func _spoken_for(act: String) -> bool:
	if _declined.has(act) or _left_at.has(act):
		return true
	var slots: Dictionary = (_held[act] as Dictionary)["slots"]
	return slots.has(_me) and not (slots[_me] as Dictionary).is_empty()


## "" when this phone may join an act of `kind` with this instant, at `t`, with
## `own` its own reading of the room's clock; else why not. Only a shot asks:
## not after its instant, and only with a clock that passes the gate. It never
## looks at what else is held, so the join a phone makes does not depend on the
## order it heard things in.
func _join_refusal(kind: String, at: int, t: float, own: Variant) -> String:
	if kind != KIND_SHOT:
		return ""
	if t >= float(at):
		return "the take has begun"
	# (build 722) best effort: a clock's precision never refuses a join
	return ""


# -- the taps ---------------------------------------------------------------------------

## THE JOIN TAP, on that Hexy's node: it becomes an ally, once. The act on offer
## from it, if it is still joinable, is joined too. `own`: this phone's own
## reading of the room's clock, asked for a shot only: a reading that is missing,
## not ready, over 1.0 ms of jitter or over 300000 ms old refuses the join with
## the reason, and no join is sent.
## -> {"ok": the ally is kept, "reason", "send", "joined": the act on offer was
## joined, "offer": {}, "lost": {}}.
func join_ally(peer: String, now: Variant, own: Variant = {}) -> Dictionary:
	if _me == "" or not Tangle.is_id(peer) or peer == _me:
		return _reply(false, "not another Hexy")
	_allies[peer] = true
	var t: Variant = _num(now)
	_see(t)
	var out: Dictionary = _reply(true, "")
	var snap: Dictionary = _read(now)
	var found: Dictionary = {}
	for i in range((snap["order"] as Array).size() - 1, -1, -1):
		var a: Dictionary = (snap["acts"] as Dictionary)[(snap["order"] as Array)[i]]
		if String(a["by"]) == peer and bool(a["alive"]) and _state_of(a) != "joined":
			found = a
			break
	if found.is_empty():
		return out
	if _state_of(found) == "left":
		out["reason"] = "this phone left this act"
		return out
	if bool(found["lost"]):
		out["reason"] = REASON_LOST
		return out
	var why: String = _joinable(found, t, own)
	if why != "":
		out["reason"] = why
		return out
	var made: Dictionary = _stamp(String(found["key"]), M_JOIN, {}, int(roundf(float(t))))
	if not bool(made["ok"]):
		out["reason"] = String(made["reason"])
		return out
	out["send"] = _to_room(made["msg"], found["members"])
	out["joined"] = true
	return out


## "" when the act on offer may still be joined at `t`; else why not.
func _joinable(a: Dictionary, t: Variant, own: Variant) -> String:
	if t == null:
		return REASON_CLOCK
	if bool(a["cancelled"]):
		return "the act was cancelled"
	if float(t) >= float(int(a["end"])):
		return "the act is over"
	if float(t) > float(int(a["at"]) + OFFER_MS):
		return "the offer has lapsed"
	return _join_refusal(String(a["kind"]), int(a["at"]), float(t), own)


## LEAVE, one tap: this phone plays and records nothing from now on, in this act;
## the others go on. A phone that had joined tells the room; with no clock it
## still stops at once, and the message, made by again() when there is a clock,
## carries the last instant of the room's clock this phone held for the act (the
## act's start instant when it never held one), not the instant of the retry. One
## that only held the offer just declines it. The ally stays an ally.
func leave(now: Variant) -> Dictionary:
	var t: Variant = _num(now)
	_see(t)
	var a: Dictionary = _cur(now)
	if a.is_empty() or _state_of(a) == "left":
		return _reply(false, "this phone is not in an act")
	var id: String = String(a["key"])
	var send: Array = []
	if _state_of(a) == "joined":
		if t == null:
			var last: int = int(roundf(float(_last_now))) if _last_now != null else int(a["t"])
			_left_at[id] = maxi(last, int(a["t"]))
			_version += 1
		else:
			var made: Dictionary = _stamp(id, M_LEAVE, {}, int(roundf(float(t))))
			if not bool(made["ok"]):
				return _reply(false, String(made["reason"]))
			send = _to_room(made["msg"], a["members"])
	else:
		_declined[id] = true
		_version += 1
	return _reply(true, "", send)


## The newest message of `kind` this phone has made in act `id`; {} for none.
func _mine_of(id: String, kind: String) -> Dictionary:
	var best: Dictionary = {}
	var best_c: int = -1
	if _held.has(id):
		var slots: Dictionary = (_held[id] as Dictionary)["slots"]
		if slots.has(_me):
			for c: int in (slots[_me] as Dictionary):
				var m: Dictionary = (slots[_me] as Dictionary)[c]
				if String(m["m"]) == kind and c > best_c:
					best_c = c
					best = m
	return best


## STOP: any joined phone ends the act for all, at one instant 500 ms out. In
## the countdown that instant is not after the start's: the act is cancelled and
## nothing goes, on any phone. After the start the earliest stop wins. A phone
## sends at most ONE stop in an act: a second call answers with the first one's
## instant ({"at", "repeat": true}) and makes no new message, so the earliest is
## the one again() repeats.
func stop(now: Variant) -> Dictionary:
	var t: Variant = _num(now)
	_see(t)
	var a: Dictionary = _cur(now)
	if a.is_empty() or _state_of(a) != "joined":
		return _reply(false, "this phone is not in an act")
	var first: Dictionary = _mine_of(String(a["key"]), M_STOP)
	if not first.is_empty():
		var again_out: Dictionary = _reply(true, "")
		again_out["at"] = int(first["at"])
		again_out["repeat"] = true
		return again_out
	var ph: String = phase(now)
	if ph != "counting" and ph != "running":
		return _reply(false, REASON_CLOCK if ph == "no_clock" else "the act is over")
	var ti: int = int(roundf(float(t)))
	var made: Dictionary = _stamp(String(a["key"]), M_STOP, {"at": ti + STOP_LEAD_MS}, ti)
	if not bool(made["ok"]):
		return _reply(false, String(made["reason"]))
	var out: Dictionary = _reply(true, "", _to_room(made["msg"], a["members"]))
	out["at"] = ti + STOP_LEAD_MS
	out["repeat"] = false
	return out


## THE RESULT, and only the result: a rhythm's {"on_beat", "judged"} or a shot's
## {"spread_us", "covered"} (a song reports nothing). Once per phone per act,
## once the act has begun and not cancelled.
func report(result: Dictionary, now: Variant) -> Dictionary:
	var t: Variant = _num(now)
	_see(t)
	var a: Dictionary = _cur(now)
	if a.is_empty() or _state_of(a) != "joined":
		return _reply(false, "this phone is not in an act")
	var ph: String = phase(now)
	if ph == "cancelled":
		return _reply(false, "the act was cancelled")
	if ph != "running" and ph != "ended":
		return _reply(false, "the act has not begun" if ph == "counting" else REASON_CLOCK)
	if not _mine_of(String(a["key"]), M_REPORT).is_empty():
		return _reply(false, "already reported")
	var bad: String = result_error(String(a["kind"]), result)
	if bad != "":
		return _reply(false, bad)
	var made: Dictionary = _stamp(String(a["key"]), M_REPORT, {"result": result.duplicate(true)}, int(roundf(float(t))))
	if not bool(made["ok"]):
		return _reply(false, String(made["reason"]))
	return _reply(true, "", _to_room(made["msg"], a["members"]))


## The mesh does not promise arrival or order: this phone's newest message of
## each kind (start, join, leave, stop, report) for EVERY act it has a message in
## (the current one or not), addressed to that act's room, to be sent once more
## on the next link or pump. A message heard twice changes nothing, so what was
## lost is repaired and nothing is undone. A leave made with no clock is made
## now, if the clock is ready, for its own act whatever act is current, with the
## instant it was left at.
func again(now: Variant) -> Dictionary:
	var t: Variant = _num(now)
	_see(t)
	if t != null:
		var pending: Array = _left_at.keys()
		pending.sort()
		for key: String in pending:
			if _held.has(key) and not ((_held[key] as Dictionary)["start"] as Dictionary).is_empty():
				var made: Dictionary = _stamp(key, M_LEAVE, {}, int(_left_at[key]))
				if bool(made["ok"]):
					_left_at.erase(key)
					_version += 1
	var send: Array = []
	var keys: Array = _held.keys()
	keys.sort()
	for key: String in keys:
		var start: Dictionary = (_held[key] as Dictionary)["start"]
		if start.is_empty():
			continue
		for kind: String in SEND_ORDER:
			var m: Dictionary = _mine_of(key, kind)
			if not m.is_empty():
				send.append_array(_to_room(m, start["members"]))
	return _reply(true, "", send)
