extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## THE MATCH ON A TAP BY BOTH (step B18, D72) -- pure part: the taps between
## two phones, as one state machine. Two people's birth figures are compared
## only when BOTH tap; only the result is kept; nothing of a chart is sent
## before the taps.
##
## No radio, no file, no timer, no system clock. Times are handed in (the one
## clock's milliseconds, each phone on its own base), what must be sent is
## given back as plain dictionaries ({"to": peer, "msg": {...}}), and the
## mesh carries them (Mesh.send_wallet; they come back through
## Mesh.wallet_heard, under the id of the phone that carried them, already
## verified by the fabric). The rule that compares two figures is handed in
## (the q6 match rule's compare: this file loads nothing from q6) and so is
## the phone's own birth figure (a callable that answers the figure or null).
##
## THE FLOW, from one phone's side:
##   tap(peer)      a signed challenge goes out; once the peer's challenge
##                  arrives, the wish names it and is signed with this phone's
##                  key the way the
##                  wallet signs its entries (journal/tangle.gd: SHA-256 over
##                  a fixed spelling, RSA-2048, the Hexy's id is the hash of
##                  the key). Never a birth date, hour, place, figure or line.
##   hear(wish)     a valid wish from `peer` is held (60 s from its arrival).
##   both held      this phone holds its own wish and the other's valid one:
##                  it sends the other what the rule needs and nothing more
##                  (need_of: the Sun's and the Earth's king wen number and
##                  line at birth and at the design moment, the Sun's bits at
##                  birth, the profile -- exactly what match.gd's compare
##                  reads, lines 153-183).
##   hear(figure)   the other's figure comes, signed like the wish: it is
##                  checked against the two wishes (both nonces) and against
##                  the key that signed that Hexy's standing wish, the rule
##                  gives the answer, the two numbers are kept under that
##                  Hexy's id, and the figure is dropped in the same call: it
##                  is never held between calls.
##   again(peer)    the mesh does not promise arrival or order: what is still
##                  pending (the wish while it stands, the figure once both
##                  wishes stand) is given back to be sent once more.
##
## WHAT IS KEPT (state): per Hexy id, "sun_figure_distance" (0..6, the lines
## that differ between the two birth Sun figures) and "sun_line_distance"
## (0..5, how far apart the two birth Sun lines are: ix64-core's line
## relation, Companionship .. Karmic, is that number's name, so the name is
## not kept). Nothing else of what the rule answers is kept: not each
## person's profile, not the profile relation, not the four aspects' king wen
## numbers and lines (they would rebuild the other's figure), not the absent
## blocks. Both phones call the rule with the same two figures in the same
## order (the lower id first), so both keep the same two numbers.
##
## A wish lapses LAPSE_MS after it was made (own) or after it arrived (the
## other's): then nothing more is sent for it, and its pair is forgotten. A
## forged, unsigned, replayed or misaddressed wish changes nothing. A figure
## is taken only from the phone whose wish is held, for the very pair of
## wishes (it names both nonces, and both are inside what it is signed over),
## while both are live, and only when its signature holds against the key
## that signed that Hexy's wish: hear() does not trust the `peer` it is handed
## for a figure, so a forged, unsigned, replayed or wrongly bound figure
## changes nothing and is answered with a reason. A tap on a phone that
## holds no birth figure of its own is refused with REASON_NO_FIGURE (the
## birth is asked in the chat elsewhere).
##
## What this file does not do: carry a message (the mesh does, one hop per
## link, and does not promise arrival or order: again() says the pending
## messages once more); persist challenges (a fresh run mints new ones);
## check a figure's bits against its king wen
## number (that needs the q6 tables); keep the two wishes across a restart
## (they would lapse within a minute anyway).

const Tangle := preload("res://scripts/logic/journal/tangle.gd")

const VERSION: int = 1
## A wish not answered lapses after this (Claude's proposal, B18).
const LAPSE_MS: int = 60000
const KIND_WISH: String = Spine.RADIO.match_wish
const KIND_CHALLENGE: String = Spine.RADIO.match_challenge
const KIND_FIGURE: String = Spine.RADIO.match_figure
const KIND_MISSING: String = Spine.RADIO.match_birth_missing
const NONCE_BYTES: int = 16
## The recent nonces are a duplicate shortcut; only a receiver-made challenge
## decides whether a wish can stand, including after this cache forgets it.
const SEEN_MAX: int = 256
const KEY_MAX: int = 1024
const SIG_MAX: int = 512
const REASON_NO_FIGURE: String = "no birth figure of your own"

const WISH_FIELDS: PackedStringArray = ["m", "v", "by", "to", "t", "n", "c", "pk", "sg"]
const FIGURE_FIELDS: PackedStringArray = ["m", "v", "to", "wish", "answers", "fig", "sg"]
const RESULT_KEYS: PackedStringArray = ["sun_figure_distance", "sun_line_distance"]
const MAX_FIGURE_DISTANCE: int = 6
const MAX_LINE_DISTANCE: int = 5

## What the rule reads of a birth figure (match.gd compare, lines 153-183):
## [side, body, fields]; and the profile "p/d" (the two Sun lines).
const NEED: Array = [
	["personality", "sun", ["king_wen", "line", "bits"]],
	["personality", "earth", ["king_wen", "line"]],
	["design", "sun", ["king_wen", "line"]],
	["design", "earth", ["king_wen", "line"]],
]
## (gd6 connect) The Moon at birth and at the design moment (q6/moon.gd): sent when the phone
## holds it, left out by a figure that lacks it (an older build), so both still match.
const MOON_NEED: Array = [
	["personality", "moon", ["king_wen", "line"]],
	["design", "moon", ["king_wen", "line"]],
]
## (gd6 connect) The seven relations kept beside the two numbers (q6/match.gd rows_of): each a
## name of the rule's tables, or "" for a body one figure lacks.
const ROW_NAMES: PackedStringArray = ["", "Companionship", "Passionate", "Adventurous", "Romantic", "Orbital",
	"Karmic", "neutral", "harmony", "resonance", "dissonance"]
const ROW_COUNT: int = 7
const LOW: Dictionary = {"king_wen": 1, "line": 1, "bits": 0}
const HIGH: Dictionary = {"king_wen": 64, "line": 6, "bits": 63}

## The hand-in of the rule, as the other mesh parts are handed theirs (hand_ins.gd,
## row MatchWish.rule_script (mesh) <- BirthMatch (q6)): a script with a static
## compare(figure1, figure2). Used when no callable was handed to _init.
static var rule_script: Script = null

var _key: CryptoKey = null
var _pk: String = ""
var _me: String = ""
var _rule: Callable = Callable()
var _own: Callable = Callable()
## peer -> {"n": nonce, "at": ms, "wish": the signed wish}: this phone's wish
## to that Hexy.
var _mine: Dictionary = {}
## peer -> {"n": nonce, "at": ms, "pk": key}: that Hexy's valid wish to this
## phone, with the public key that signed it (the one its figure must hold
## against).
var _theirs: Dictionary = {}
## peer -> {"pair": "mine/theirs", "fig": need, "msg": the figure message}:
## this phone's figure went out for that pair of wishes (its own figure, until
## the result).
var _sent: Dictionary = {}
## nonce -> true, in the order seen.
var _seen: Dictionary = {}
## Challenges live only in this instance. A restart mints new challenges.
var _challenges: Dictionary = {}
var _remote_challenges: Dictionary = {}
var _run_prefix: String = ""
## peer -> {"sun_figure_distance": n, "sun_line_distance": n}: what is kept.
var _results: Dictionary = {}
## A missing birth is bound to our current wish, never saved.
var _missing: Dictionary = {}
## Lapses not yet told: [{"peer": id, "side": "mine" | "theirs"}].
var _gone: Array = []


## `p_key`: this phone's private key (Ledger.load_or_mint_key); its Hexy id is
## the SHA-256 of its public half. `p_rule`: Callable(figure1, figure2) giving
## the match rule's answer (an invalid one: the static rule_script's compare).
## `p_own_figure`: Callable() giving this person's
## birth figure (a Dictionary) or null when none is held.
func _init(p_key: CryptoKey, p_rule: Callable, p_own_figure: Callable) -> void:
	_key = p_key
	_pk = Tangle.public_of(p_key)
	_me = Tangle.id_of_key(_pk)
	_rule = p_rule
	_own = p_own_figure
	_run_prefix = Crypto.new().generate_random_bytes(NONCE_BYTES >> 1).hex_encode()


func my_id() -> String:
	return _me


# -- the figure the rule needs ---------------------------------------------------

## Of a birth figure, only what the rule reads, as whole numbers; {} when the
## figure is not whole (a part missing, a number out of range, a profile that
## is not the two Sun lines). Everything else the figure holds (the instant,
## the longitude, the place, the date) is left out here.
static func need_of(figure: Variant) -> Dictionary:
	if not figure is Dictionary:
		return {}
	var f: Dictionary = figure
	var out: Dictionary = {}
	for entry: Array in NEED:
		var side: String = entry[0]
		var body: String = entry[1]
		var of_side: Variant = f.get(side, null)
		if not of_side is Dictionary:
			return {}
		var activation: Variant = (of_side as Dictionary).get(body, null)
		if not activation is Dictionary:
			return {}
		var kept: Dictionary = {}
		for field: String in entry[2]:
			var v: Variant = (activation as Dictionary).get(field, null)
			if not Tangle.is_whole(v):
				return {}
			var n: int = int(v)
			if n < int(LOW[field]) or n > int(HIGH[field]):
				return {}
			kept[field] = n
		if not out.has(side):
			out[side] = {}
		(out[side] as Dictionary)[body] = kept
	var moons: Dictionary = {}
	for entry: Array in MOON_NEED:
		var mb: Variant = ((f.get(entry[0], {}) as Dictionary) if f.get(entry[0]) is Dictionary else {}).get(entry[1])
		if not mb is Dictionary:
			continue
		var mk: Dictionary = {}
		for field: String in entry[2]:
			var mv: Variant = (mb as Dictionary).get(field, null)
			if not Tangle.is_whole(mv) or int(mv) < int(LOW[field]) or int(mv) > int(HIGH[field]):
				mk = {}
				break
			mk[field] = int(mv)
		if not mk.is_empty():
			moons[entry[0]] = mk
	if moons.size() == MOON_NEED.size():
		for side: String in moons:
			(out[side] as Dictionary)["moon"] = moons[side]
	var birth_line: int = int(((out["personality"] as Dictionary)["sun"] as Dictionary)["line"])
	var design_line: int = int(((out["design"] as Dictionary)["sun"] as Dictionary)["line"])
	var profile: String = "%d/%d" % [birth_line, design_line]
	if not f.get("profile", null) is String or String(f["profile"]) != profile:
		return {}
	out["profile"] = profile
	return out


# -- the wish: its spelling, its signature ----------------------------------------

static func _field(s: String) -> String:
	return "%d:%s" % [s.to_utf8_buffer().size(), s]


## The bytes a wish is signed over: every field but the signature, in one
## order, so no two different wishes share a spelling.
static func _canonical(by: String, to: String, t: int, n: String, pk: String, challenge: String = "", marker: String = "") -> String:
	return "|".join(PackedStringArray([
		"hexy-match-wish-v%d" % VERSION, _field(by), _field(to), str(t), _field(n), _field(pk), _field(challenge), _field(marker),
	]))


static func _digest(by: String, to: String, t: int, n: String, pk: String, challenge: String = "", marker: String = "") -> PackedByteArray:
	return Tangle.sha256_hex(_canonical(by, to, t, n, pk, challenge, marker)).hex_decode()


static func _hex(s: String, length: int) -> bool:
	if s.length() != length:
		return false
	for c: String in s:
		if not Tangle.HEX.contains(c):
			return false
	return true


## What is wrong with a wish itself, in words; "" when nothing: "not a wish"
## (its shape), "unsigned" (no signature or no key), "forged" (the id is not
## the key's hash, or the signature does not hold over the fields). Who it is
## addressed to and whether it was seen before are for the phone holding it.
static func wish_error(wish: Variant) -> String:
	if not wish is Dictionary or String((wish as Dictionary).get("m", "")) != KIND_WISH:
		return "not a wish"
	var w: Dictionary = wish
	var sg: Variant = w.get("sg", "")
	var pk: Variant = w.get("pk", "")
	if not sg is String or String(sg) == "" or not pk is String or String(pk) == "":
		return "unsigned"
	if w.size() != WISH_FIELDS.size():
		return "not a wish"
	for field: String in WISH_FIELDS:
		if not w.has(field):
			return "not a wish"
	var by: Variant = w["by"]
	var to: Variant = w["to"]
	var n: Variant = w["n"]
	if not by is String or not to is String or not n is String or not w["c"] is String:
		return "not a wish"
	if not Tangle.is_whole(w["v"]) or int(w["v"]) != VERSION or not Tangle.is_whole(w["t"]) or int(w["t"]) < 0:
		return "not a wish"
	if not Tangle.is_id(String(by)) or not Tangle.is_id(String(to)) or not _hex(String(n), NONCE_BYTES * 2) or not _hex(String(w["c"]), NONCE_BYTES * 2):
		return "not a wish"
	if String(pk).length() > KEY_MAX or String(sg).length() > SIG_MAX:
		return "not a wish"
	if Tangle.id_of_key(String(pk)) != String(by):
		return "forged"
	if not _signature_holds(String(pk), String(sg), _digest(String(by), String(to), int(w["t"]), String(n), String(pk), String(w["c"]))):
		return "forged"
	return ""


## Does `sg` (base64) hold over `digest` against the public key `pk` (base64 DER)?
static func _signature_holds(pk: String, sg: String, digest: PackedByteArray) -> bool:
	if pk == "" or sg == "" or pk.length() > KEY_MAX or sg.length() > SIG_MAX:
		return false
	var sig: PackedByteArray = Marshalls.base64_to_raw(sg)
	if sig.size() != Tangle.SIG_BYTES:
		return false
	var pub: CryptoKey = CryptoKey.new()
	if pub.load_from_string(Tangle.to_pem(pk), true) != OK:
		return false
	return Crypto.new().verify(HashingContext.HASH_SHA256, digest, sig, pub)


## This phone's signature over `digest`, base64; "" when the key could not sign.
func _sign(digest: PackedByteArray) -> String:
	if _key == null or _pk == "":
		return ""
	var sig: PackedByteArray = Crypto.new().sign(HashingContext.HASH_SHA256, digest, _key)
	return Marshalls.raw_to_base64(sig) if sig.size() == Tangle.SIG_BYTES else ""


func _sign_wish(to: String, t: int, n: String, challenge: String) -> Dictionary:
	var sg: String = _sign(_digest(_me, to, t, n, _pk, challenge))
	if sg == "":
		return {}
	return {"m": KIND_WISH, "v": VERSION, "by": _me, "to": to, "t": t, "n": n, "c": challenge, "pk": _pk, "sg": sg}

func _challenge_for(peer: String) -> Dictionary:
	if not _challenges.has(peer):
		var n: String = _run_prefix + Crypto.new().generate_random_bytes(NONCE_BYTES >> 1).hex_encode()
		_challenges[peer] = {"n": n}
	return _challenges[peer] as Dictionary

func _send_challenge(peer: String, request: bool = true) -> Array:
	var c: Dictionary = _challenge_for(peer)
	var marker: String = "request" if request else "reply"
	var msg: Dictionary = {"m": KIND_CHALLENGE, "v": VERSION, "by": _me, "to": peer,
		"t": 0, "n": String(c.n), "q": request, "pk": _pk,
		"sg": _sign(_digest(_me, peer, 0, String(c.n), _pk, "", marker))}
	return [{"to": peer, "msg": msg}]

func _hear_challenge(peer: String, msg: Dictionary) -> Dictionary:
	if msg.size() != 9 or not msg.get("q") is bool or not Tangle.is_whole(msg.get("v")) or int(msg.v) != VERSION \
			or not Tangle.is_whole(msg.get("t")) or int(msg.t) != 0 \
			or String(msg.get("by", "")) != peer or String(msg.get("to", "")) != _me \
			or not _hex(String(msg.get("n", "")), NONCE_BYTES * 2) \
			or Tangle.id_of_key(String(msg.get("pk", ""))) != peer \
			or not _signature_holds(String(msg.get("pk", "")), String(msg.get("sg", "")),
				_digest(peer, _me, 0, String(msg.get("n", "")), String(msg.get("pk", "")), "",
					"request" if bool(msg.q) else "reply")):
		return _reply(false, "invalid challenge", [], {})
	var previous: String = String(_remote_challenges.get(peer, ""))
	if previous != "" and previous.substr(0, NONCE_BYTES) != String(msg.n).substr(0, NONCE_BYTES):
		# A new run of that phone retires every wish signed in its old run.
		_missing.erase(peer)
		_theirs.erase(peer)
		_sent.erase(peer)
		_challenges.erase(peer)
		if _mine.has(peer):
			(_mine[peer] as Dictionary)["wish"] = {}
	_remote_challenges[peer] = String(msg.n)
	var send: Array = []
	if bool(msg.q):
		send.append_array(_send_challenge(peer, false))
	if _mine.has(peer) and (_mine[peer] as Dictionary).get("wish", {}) == {}:
		var mine: Dictionary = _mine[peer]
		var wish: Dictionary = _sign_wish(peer, int(mine.at), String(mine.n), String(msg.n))
		mine["wish"] = wish
		if not wish.is_empty():
			send.append({"to": peer, "msg": wish})
		send.append_array(_flush(peer))
	return _reply(true, "", send, {})


# -- the figure message: its spelling, its signature --------------------------------

## The needs as one line, in the order of NEED: the profile, then each field.
static func _need_spelling(need: Dictionary) -> String:
	var values: PackedStringArray = PackedStringArray()
	for entry: Array in NEED:
		var body: Dictionary = (need[entry[0]] as Dictionary)[entry[1]]
		for field: String in entry[2]:
			values.append(str(int(body[field])))
	var spelt: String = _field(String(need["profile"])) + ":" + ",".join(values)
	# (gd6) the Moon only when sent: a figure without it spells as before
	if ((need["personality"] as Dictionary).get("moon")) is Dictionary:
		var mv: PackedStringArray = PackedStringArray()
		for entry: Array in MOON_NEED:
			var mb: Dictionary = (need[entry[0]] as Dictionary)[entry[1]]
			for field: String in entry[2]:
				mv.append(str(int(mb[field])))
		spelt += ";moon:" + ",".join(mv)
	return spelt


## What a figure message is signed over: the signer, the one it is for, the
## signer's wish nonce, the nonce of the wish it answers, and the needs. So a
## figure signed for one pair of wishes holds for no other pair, and a changed
## number does not hold. `need` is need_of's answer.
static func figure_digest(by: String, to: String, wish: String, answers: String, need: Dictionary) -> PackedByteArray:
	return Tangle.sha256_hex("|".join(PackedStringArray([
		"hexy-match-figure-v%d" % VERSION, _field(by), _field(to), _field(wish), _field(answers), _need_spelling(need),
	]))).hex_decode()


# -- the taps -------------------------------------------------------------------

## A tap on another Hexy's node: the wish goes out. {"ok", "reason", "send",
## "kept"}; refused, with the reason, when this phone holds no key or no whole
## birth figure of its own (REASON_NO_FIGURE), when `peer` is not another
## Hexy, or when a wish to it is still out. When that Hexy's wish is already
## held, this phone's figure goes out with the wish, in the same list.
func tap(peer: String, now_ms: int) -> Dictionary:
	_lapse(now_ms)
	if _me == "":
		return _reply(false, "this phone holds no key", [], {})
	if not Tangle.is_id(peer) or peer == _me:
		return _reply(false, "not another Hexy", [], {})
	if _own_need().is_empty():
		return _reply(false, REASON_NO_FIGURE, [], {})
	if _mine.has(peer):
		return _reply(false, "a wish to this Hexy is already out", [], {})
	var nonce: String = Crypto.new().generate_random_bytes(NONCE_BYTES).hex_encode()
	var challenge: String = String(_remote_challenges.get(peer, ""))
	var wish: Dictionary = _sign_wish(peer, now_ms, nonce, challenge) if challenge != "" else {}
	_mine[peer] = {"n": nonce, "at": now_ms, "wish": wish}
	var send: Array = _send_challenge(peer)
	if not wish.is_empty():
		send.append({"to": peer, "msg": wish.duplicate(true)})
	send.append_array(_flush(peer))
	return _reply(true, "", send, {})

func cancel(peer: String) -> void:
	_close(peer)


## A message of the match, from `peer` (the id of the phone that carried it),
## heard at `now_ms`. {"ok", "reason", "send", "kept"}: ok false with the reason
## when it changed nothing; "kept" is the result kept now, with its peer.
func hear(peer: String, msg: Dictionary, now_ms: int) -> Dictionary:
	_lapse(now_ms)
	var kind: String = String(msg.get("m", ""))
	if kind == KIND_CHALLENGE:
		return _hear_challenge(peer, msg)
	if kind == KIND_WISH:
		return _hear_wish(peer, msg, now_ms)
	if kind == KIND_FIGURE:
		return _hear_figure(peer, msg)
	if kind == KIND_MISSING:
		return _hear_missing(peer, msg)
	return _reply(false, "not a message of the match", [], {})


func _hear_wish(peer: String, msg: Dictionary, now_ms: int) -> Dictionary:
	var bad: String = wish_error(msg)
	if bad != "":
		return _reply(false, bad, [], {})
	if _me == "" or peer == _me or String(msg["to"]) != _me:
		return _reply(false, "misaddressed", [], {})
	if String(msg["by"]) != peer:
		return _reply(false, "carried by another phone", [], {})
	if String(msg["c"]) != String(_challenge_for(peer).n):
		return _reply(false, "answers another challenge", [], {})
	var nonce: String = String(msg["n"])
	if _seen.has(nonce):
		return _reply(false, "replayed", [], {})
	_seen[nonce] = true
	while _seen.size() > SEEN_MAX:
		_seen.erase(_seen.keys()[0])
	_missing.erase(peer)
	_theirs[peer] = {"n": nonce, "at": now_ms, "pk": String(msg["pk"])}
	_challenges.erase(peer)
	var send: Array = _flush(peer)
	send.append_array(_send_challenge(peer, false))
	send.append_array(_send_missing(peer))
	return _reply(true, "", send, {})


## Tell only the absence, signed for the wish being answered. No birth leaves.
func _send_missing(peer: String) -> Array:
	if not _theirs.has(peer) or not _own_need().is_empty():
		return []
	var nonce: String = String(_theirs[peer].n)
	var msg: Dictionary = {"m": KIND_MISSING, "v": VERSION, "by": _me, "to": peer,
		"n": nonce, "pk": _pk, "sg": _sign(_digest(_me, peer, 0, nonce, _pk, "", KIND_MISSING))}
	return [{"to": peer, "msg": msg}]


func _hear_missing(peer: String, msg: Dictionary) -> Dictionary:
	if msg.size() != 7 or not _mine.has(peer) or _theirs.has(peer) or not Tangle.is_whole(msg.get("v")) or int(msg.v) != VERSION \
			or String(msg.get("by", "")) != peer or String(msg.get("to", "")) != _me \
			or String(msg.get("n", "")) != String(_mine[peer].n) \
			or Tangle.id_of_key(String(msg.get("pk", ""))) != peer \
			or not _signature_holds(String(msg.get("pk", "")), String(msg.get("sg", "")),
				_digest(peer, _me, 0, String(msg.get("n", "")), String(msg.get("pk", "")), "", KIND_MISSING)):
		return _reply(false, "invalid missing birth", [], {})
	_missing[peer] = String(msg.n)
	return _reply(true, "", [], {})


func birth_missing(peer: String, now_ms: int) -> bool:
	_lapse(now_ms)
	return _mine.has(peer) and _missing.get(peer, "") == String(_mine[peer].n)


func _hear_figure(peer: String, msg: Dictionary) -> Dictionary:
	print("hexy proof: connect_match heard figure from=%s" % peer.left(8))
	var sg: Variant = msg.get("sg", "")
	if not sg is String or String(sg) == "":
		return _reply(false, "unsigned", [], {})
	if msg.size() != FIGURE_FIELDS.size():
		return _reply(false, "not a figure", [], {})
	for field: String in FIGURE_FIELDS:
		if not msg.has(field):
			return _reply(false, "not a figure", [], {})
	if not Tangle.is_whole(msg["v"]) or int(msg["v"]) != VERSION or not msg["wish"] is String \
			or not msg["answers"] is String or not msg["to"] is String or not msg["fig"] is Dictionary:
		return _reply(false, "not a figure", [], {})
	if _me == "" or String(msg["to"]) != _me:
		return _reply(false, "misaddressed", [], {})
	var mine: Dictionary = _mine.get(peer, {}) as Dictionary
	var theirs: Dictionary = _theirs.get(peer, {}) as Dictionary
	if mine.is_empty() or theirs.is_empty():
		return _reply(false, "no wish held for this Hexy", [], {})
	if String(msg["wish"]) != String(theirs["n"]) or String(msg["answers"]) != String(mine["n"]):
		return _reply(false, "answers another wish", [], {})
	var theirs_need: Dictionary = need_of(msg["fig"])
	if theirs_need.is_empty():
		return _reply(false, "the figure is not whole", [], {})
	# The signature must hold against the key that signed that Hexy's standing
	# wish, over both nonces and the needs: `peer` alone is not trusted.
	var digest: PackedByteArray = figure_digest(peer, _me, String(msg["wish"]), String(msg["answers"]), theirs_need)
	if not _signature_holds(String(theirs["pk"]), String(sg), digest):
		return _reply(false, "forged", [], {})
	# Here the two wishes are live and the figure is whole. This phone's own
	# figure goes out first when it has not yet (its own may have come late).
	var send: Array = _flush(peer)
	if not _sent.has(peer) or String((_sent[peer] as Dictionary)["pair"]) != _pair_of(peer):
		return _reply(false, REASON_NO_FIGURE, send, {})
	var rule: Callable = _the_rule()
	if not rule.is_valid():
		_close(peer)
		return _reply(false, "no rule to compare with", send, {})
	var mine_need: Dictionary = (_sent[peer] as Dictionary)["fig"] as Dictionary
	# The lower id first, on both phones: the same call, the same answer.
	var answer: Variant = rule.call(
		mine_need if _me < peer else theirs_need, theirs_need if _me < peer else mine_need)
	# What was received and what was sent are dropped here, kept or not.
	_close(peer)
	# (gd6, owner 2026-11-17 "use design moon") the friend's DESIGN Moon is the one compared
	if answer is Dictionary and theirs_need.get("design") is Dictionary and (theirs_need["design"] as Dictionary).get("moon") is Dictionary:
		var tmn: Dictionary = (theirs_need["design"] as Dictionary)["moon"]
		(answer as Dictionary)["their_moon"] = [int(tmn["king_wen"]), int(tmn["line"])]
	var kept: Dictionary = _kept_of(answer)
	print("hexy proof: connect_match result peer=%s ok=%s" % [peer.left(8), str(not kept.is_empty())])
	if kept.is_empty():
		return _reply(false, "the rule gave no answer", send, {})
	_results[peer] = kept.duplicate()
	kept["peer"] = peer
	return _reply(true, "", send, kept)


## The rule: the callable handed to _init, else the handed-in script's compare.
func _the_rule() -> Callable:
	if _rule.is_valid():
		return _rule
	if rule_script != null:
		return Callable(rule_script, "compare")
	return Callable()


## The two numbers of the rule's answer, or {} when it is not an answer.
static func _kept_of(answer: Variant) -> Dictionary:
	if not answer is Dictionary or (answer as Dictionary).has("absent"):
		return {}
	var a: Dictionary = answer
	var figure: Variant = a.get("sun_figure_distance", null)
	var line: Variant = a.get("sun_line_distance", null)
	if not Tangle.is_whole(figure) or not Tangle.is_whole(line):
		return {}
	if int(figure) < 0 or int(figure) > MAX_FIGURE_DISTANCE or int(line) < 0 or int(line) > MAX_LINE_DISTANCE:
		return {}
	var kept: Dictionary = {"sun_figure_distance": int(figure), "sun_line_distance": int(line)}
	# (gd6 connect) the seven relations, when the answer holds them whole
	var rows: Variant = a.get("rows", null)
	if rows is Array and (rows as Array).size() == ROW_COUNT:
		var ok: bool = true
		for r: Variant in rows:
			if not r is String or not ROW_NAMES.has(String(r)):
				ok = false
		if ok:
			kept["rows"] = (rows as Array).duplicate()
	# (gd6, owner 2026-11-17: compatibility = the Moon) the other's birth Moon [king wen, line]
	var tm: Variant = a.get("their_moon", null)
	if tm is Array and (tm as Array).size() == 2 and Tangle.is_whole(tm[0]) and Tangle.is_whole(tm[1]) \
			and int(tm[0]) >= 1 and int(tm[0]) <= 64 and int(tm[1]) >= 1 and int(tm[1]) <= 6:
		kept["their_moon"] = [int(tm[0]), int(tm[1])]
	return kept


## This phone's figure for the pair of wishes now live, when it has not gone
## out for that pair yet and this phone holds one: the message to send.
func _flush(peer: String) -> Array:
	var mine: Dictionary = _mine.get(peer, {}) as Dictionary
	var theirs: Dictionary = _theirs.get(peer, {}) as Dictionary
	if mine.is_empty() or theirs.is_empty():
		return []
	var pair: String = _pair_of(peer)
	if _sent.has(peer) and String((_sent[peer] as Dictionary)["pair"]) == pair:
		return []
	var need: Dictionary = _own_need()
	if need.is_empty():
		return []
	var sg: String = _sign(figure_digest(_me, peer, String(mine["n"]), String(theirs["n"]), need))
	if sg == "":
		return []
	var msg: Dictionary = {"m": KIND_FIGURE, "v": VERSION, "to": peer, "wish": String(mine["n"]),
		"answers": String(theirs["n"]), "fig": need.duplicate(true), "sg": sg}
	_sent[peer] = {"pair": pair, "fig": need, "msg": msg}
	return [{"to": peer, "msg": msg.duplicate(true)}]


## The two live nonces, as one name for the pair of wishes ("" when not both).
func _pair_of(peer: String) -> String:
	if not _mine.has(peer) or not _theirs.has(peer):
		return ""
	return "%s/%s" % [String((_mine[peer] as Dictionary)["n"]), String((_theirs[peer] as Dictionary)["n"])]


func _own_need() -> Dictionary:
	if not _own.is_valid():
		return {}
	return need_of(_own.call())


## The pair of wishes is done with (a result, or a refusal): nothing of it stays.
func _close(peer: String) -> void:
	_mine.erase(peer)
	_theirs.erase(peer)
	_sent.erase(peer)
	_missing.erase(peer)


## What this phone says to that Hexy again, for the mesh's own beat or a new
## link (the mesh does not promise that a message arrives, or arrives in its
## order): the same signed wish while it stands and, both wishes standing and
## the figure already sent for them, the same figure. The other phone refuses
## what it already took ("replayed" or "no wish held") and takes what it
## lacked. A lapsed wish is never said again.
func again(peer: String, now_ms: int) -> Dictionary:
	_lapse(now_ms)
	var send: Array = _send_missing(peer)
	if _mine.has(peer):
		send.append_array(_send_challenge(peer))
		var wish: Dictionary = (_mine[peer] as Dictionary).get("wish", {})
		if not wish.is_empty():
			send.append({"to": peer, "msg": wish.duplicate(true)})
		if _sent.has(peer) and String((_sent[peer] as Dictionary)["pair"]) == _pair_of(peer):
			send.append({"to": peer, "msg": ((_sent[peer] as Dictionary)["msg"] as Dictionary).duplicate(true)})
	return _reply(true, "", send, {})


# -- the lapse ------------------------------------------------------------------

## The mesh's beat or the screen's frame: wishes older than LAPSE_MS lapse.
## Nothing is ever sent from here. {"ok", "reason", "send", "kept", "lapsed"}:
## "lapsed" are the lapses since the last tick, [{"peer", "side"}].
func tick(now_ms: int) -> Dictionary:
	_lapse(now_ms)
	var out: Dictionary = _reply(true, "", [], {})
	out["lapsed"] = _gone.duplicate(true)
	_gone.clear()
	return out


func _lapse(now_ms: int) -> void:
	for peer: String in _mine.keys():
		if now_ms - int((_mine[peer] as Dictionary)["at"]) >= LAPSE_MS:
			_mine.erase(peer)
			_missing.erase(peer)
			_sent.erase(peer)
			_gone.append({"peer": peer, "side": "mine"})
	for peer: String in _theirs.keys():
		if now_ms - int((_theirs[peer] as Dictionary)["at"]) >= LAPSE_MS:
			_theirs.erase(peer)
			_sent.erase(peer)
			_gone.append({"peer": peer, "side": "theirs"})


## Which wishes stand with that Hexy now: {"mine": bool, "theirs": bool}.
func standing(peer: String, now_ms: int) -> Dictionary:
	_lapse(now_ms)
	return {"mine": _mine.has(peer), "theirs": _theirs.has(peer)}


# -- what is kept ---------------------------------------------------------------

## The result kept under that Hexy: {"sun_figure_distance", "sun_line_distance"},
## or {} when none is.
func result_of(peer: String) -> Dictionary:
	return (_results.get(peer, {}) as Dictionary).duplicate()


## What this part gives out to be stored: the results, nothing else (no
## wish, no nonce, no figure of either person).
func state() -> Dictionary:
	return {"v": VERSION, "results": _results.duplicate(true)}


## Takes back what state() gave. False, nothing changed, when any part of it is
## not exactly that.
func load_state(saved: Variant) -> bool:
	if not saved is Dictionary:
		return false
	var s: Dictionary = saved
	if s.size() != 2 or not Tangle.is_whole(s.get("v", null)) or int(s["v"]) != VERSION or not s.get("results", null) is Dictionary:
		return false
	var taken: Dictionary = {}
	for peer: Variant in (s["results"] as Dictionary):
		var row: Variant = (s["results"] as Dictionary)[peer]
		if not peer is String or not Tangle.is_id(String(peer)) or not row is Dictionary or (row as Dictionary).size() < RESULT_KEYS.size():
			return false
		var kept: Dictionary = _kept_of(row)
		if kept.size() != (row as Dictionary).size():
			return false
		taken[String(peer)] = kept
	_results = taken
	return true


static func _reply(ok: bool, reason: String, send: Array, kept: Dictionary) -> Dictionary:
	return {"ok": ok, "reason": reason, "send": send, "kept": kept}
