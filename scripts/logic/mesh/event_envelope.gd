class_name EventEnvelope
extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## The wire shape of every fabric event, SIGNED (step B6). Pure data, no
## transport knowledge: the same dictionary rides every link.
##
##   eid   unique event id, minted once at the origin. Dedup keys on this, not
##         on transport sequence numbers: a relayed event keeps its eid.
##   src   who spoke: the Hexy's id, the SHA-256 (hex) of its public key
##         (Ledger.hexy_id, the same id its wallet entries carry). Never the
##         transport id: after a relay that one is the relay's.
##   kind  String tag the app matches on.
##   b     the body, as the exact JSON text the origin signed. Carried as text
##         because a JSON round trip turns 1 into 1.0, and a signature must be
##         over bytes every phone reads alike.
##   t0    the hops the origin allowed (signed: a relay cannot widen it).
##   nb    the Hexys the origin is linked to directly now, sorted (signed): the
##         ring's edges are drawn from these. Each is a Hexy id (64 hex) or the
##         envelope is refused; each is signed with its own length.
##   o     [epoch, n], the origin's order (signed): its claims about its links
##         and its being heard are taken only from a message newer than the
##         last taken. epoch is fixed when the origin's mesh starts (wall ms,
##         never below the last epoch it kept: Identity.next_epoch), n counts
##         its messages since.
##   prov  "self" (the origin claims it) or "witnessed" (the origin saw someone
##         else do it). Provenance only, no scoring.
##   pk    the origin's public key, base64 DER (RSA-2048).
##   sg    RSA-2048 over SHA-256 of signed_text(), base64: 256 bytes.
##   ttl   hops this envelope may still travel; a relay lowers it (unsigned).
##   hops  relays already crossed; a relay raises it (unsigned).
##
## HOW A KEY IS FIRST LEARNED: from the message itself. Every envelope carries
## its key, and the id it speaks under is that key's SHA-256, so the first
## message from a Hexy proves who it is with nothing learned before. There is
## no trust on first use and no list of keys to keep.
## WHAT A FORGER CAN DO: make a key of its own and speak as a new Hexy (a
## stranger, never another Hexy); replay a message it heard, which is dropped
## as seen while its eid is among the last SEEN_CAP held, and after that is an
## old order: it moves no link and makes nobody look heard; as a relay, lie
## in the two unsigned counters (ttl, hops), never past the origin's t0 and
## never to pass for the origin on its link (MeshFabric binds a link only to
## a hello that proves that link's own token).
## WHAT IT CANNOT DO: speak as another Hexy, change a word of what another Hexy
## said, put a Hexy's id on a link that Hexy did not announce, or widen a
## message's reach past what its origin signed.

const LinkKeys := preload("res://scripts/logic/journal/tangle.gd")

const WIRE := "hexy-mesh/1"
const KEYS := ["eid", "src", "kind", "b", "t0", "nb", "o", "prov", "pk", "sg", "ttl", "hops"]
const PROV_SELF := "self"
const PROV_WITNESSED := "witnessed"
## THE HOP RULE (settled in step B6). A message travels at most three hops: the
## line of four phones the step checks, one hop past the original's 2 for
## figures, the original's own default (mesh_fabric.gd DEFAULT_TTL 3), and the
## radar's three circles, each a count of hops (D82). Below the original's
## most (8, event_envelope.gd MAX_TTL) because the mesh is the room and its
## doorways, not the building: every message is sent once by every phone within
## reach, so a wider rule costs every phone in a crowd.
const HOP_LIMIT := 3
## Nearby's largest BYTES payload (ConnectionsClient.MAX_BYTES_DATA_SIZE).
const MAX_WIRE_BYTES := 32768
## The most links one envelope may claim.
const MAX_NB := 64

## pk text -> CryptoKey, so a key is parsed once, not per message.
static var _keys: Dictionary = {}


## A signed envelope from `key` (whose public half `pk` is). `nb` is the
## origin's direct links now, `order` its [epoch, n]. ttl is clamped to
## 1..HOP_LIMIT.
static func make(eid: String, src: String, kind: String, body: Dictionary,
		ttl: int, prov: String, nb: Array, key: CryptoKey, pk: String,
		order: Array = [0, 0]) -> Dictionary:
	var hops_allowed: int = clampi(ttl, 1, HOP_LIMIT)
	var links: Array = []
	for id in nb:
		links.append(String(id))
	links.sort()
	var env := {"eid": eid, "src": src, "kind": kind, "b": JSON.stringify(body),
		"t0": hops_allowed, "nb": links, "o": [int(order[0]), int(order[1])], "prov": prov,
		"pk": pk, "sg": "", "ttl": hops_allowed, "hops": 0}
	if key != null:
		var digest: PackedByteArray = _digest(signed_text(env))
		env["sg"] = Marshalls.raw_to_base64(Crypto.new().sign(HashingContext.HASH_SHA256, digest, key))
	return env


## The bytes the signature covers: every field a relay must not change, each
## with its length in front, and the links as their count followed by each id
## with its own length, so no two different envelopes spell alike ([A, B] and
## ["A,B"] once did).
static func signed_text(d: Dictionary) -> String:
	var nb: Array = _strings(d.get("nb", []))
	var o: Array = order_of(d)
	var parts: Array = [WIRE, String(d.get("eid", "")), String(d.get("src", "")),
		String(d.get("kind", "")), String(d.get("prov", "")), str(int(d.get("t0", 0))),
		"%d.%d" % [int(o[0]), int(o[1])], str(nb.size())]
	parts.append_array(nb)
	parts.append(String(d.get("b", "")))
	var out := ""
	for p in parts:
		out += "%d:%s;" % [String(p).to_utf8_buffer().size(), String(p)]
	return out


## The origin's [epoch, n] ([-1, -1] when it is not two whole numbers >= 0).
static func order_of(d: Dictionary) -> Array:
	var o: Variant = d.get("o")
	if not (o is Array) or (o as Array).size() != 2:
		return [-1, -1]
	for v in (o as Array):
		if not (v is int or v is float) or float(v) != floorf(float(v)) or float(v) < 0.0:
			return [-1, -1]
	return [int(o[0]), int(o[1])]


## True when order `a` comes after order `b` (epoch first, then n).
static func newer(a: Array, b: Array) -> bool:
	return int(a[0]) > int(b[0]) or (int(a[0]) == int(b[0]) and int(a[1]) > int(b[1]))


static func _strings(v: Variant) -> Array:
	var out: Array = []
	if v is Array:
		for x in v:
			out.append(String(x))
	return out


static func _digest(text: String) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish()


## Why `d` is not a whole envelope ("" when it is): the shape alone, no key.
static func shape_error(d: Variant) -> String:
	if not (d is Dictionary):
		return "not an envelope"
	for k in KEYS:
		if not (d as Dictionary).has(k):
			return "no %s" % k
	for k in ["eid", "src", "kind", "b", "prov", "pk", "sg"]:
		if not (d[k] is String):
			return "%s is not text" % k
	for k in ["t0", "ttl", "hops"]:
		if not (d[k] is int or d[k] is float):
			return "%s is not a number" % k
	if not LinkKeys.is_id(String(d["src"])):
		return "its src is not a Hexy id"
	if not (d["nb"] is Array) or (d["nb"] as Array).size() > MAX_NB:
		return "nb is not a list of at most %d" % MAX_NB
	for id in (d["nb"] as Array):
		if not (id is String) or not LinkKeys.is_id(String(id)):
			return "nb holds something that is not a Hexy id"
	if int(order_of(d)[0]) < 0:
		return "its order is not two whole numbers"
	if d["prov"] != PROV_SELF and d["prov"] != PROV_WITNESSED:
		return "unknown provenance"
	return ""


## Why `d` must be dropped ("" when it holds): its shape, then that its src is
## its key's, then its signature. A message with no signature is refused here.
static func check(d: Variant) -> String:
	var shape: String = shape_error(d)
	if shape != "":
		return shape
	var env: Dictionary = d
	if String(env["sg"]) == "":
		return "unsigned"
	if LinkKeys.id_of_key(String(env["pk"])) != String(env["src"]):
		return "its src is not its key's"
	var sig_why: String = signature_error(env)
	if sig_why != "":
		return sig_why
	if not (JSON.parse_string(String(env["b"])) is Dictionary):
		return "its body is not an object"
	return ""


## Whether the signature holds over signed_text() ("" when it does), the shape
## aside: a test can ask this of a reshaped envelope.
static func signature_error(env: Dictionary) -> String:
	var pub: CryptoKey = _public(String(env.get("pk", "")))
	if pub == null:
		return "its key is not a key"
	var sig: PackedByteArray = Marshalls.base64_to_raw(String(env.get("sg", "")))
	if sig.size() != 256:
		return "a signature of %d bytes, not 256" % sig.size()
	if not Crypto.new().verify(HashingContext.HASH_SHA256, _digest(signed_text(env)), sig, pub):
		return "bad signature"
	return ""


static func _public(pk: String) -> CryptoKey:
	if _keys.has(pk):
		return _keys[pk]
	var k := CryptoKey.new()
	if k.load_from_string(LinkKeys.to_pem(pk), true) != OK:
		return null
	if _keys.size() >= 256:
		_keys.clear()
	_keys[pk] = k
	return k


## The body the origin signed, as a Dictionary ({} when it is not one).
static func body_of(d: Dictionary) -> Dictionary:
	var parsed: Variant = JSON.parse_string(String(d.get("b", "")))
	return parsed if parsed is Dictionary else {}


static func hops_of(d: Dictionary) -> int:
	return maxi(0, int(d.get("hops", 0)))


## Hops this envelope may still travel: its ttl, never past what the origin
## signed (t0 less the hops already crossed) nor the hop rule.
static func ttl_of(d: Dictionary) -> int:
	var left: int = mini(int(d.get("ttl", 0)), int(d.get("t0", 0)) - hops_of(d))
	return clampi(left, 0, HOP_LIMIT - hops_of(d))


## A body key a relay refuses to carry. PRIVACY LAW (docs/ROADMAP.md of the
## original): facts about a body and a mind in a room stop in that room --
## coordinates (geo), the exact heading (head), an ask and its answer, a
## settled receipt, a witness, notes, the clock's chirps and the sound's
## frames. (B6) The signature covers the body, so a relay can no longer strip
## these keys as the original did: an envelope that carries one is not relayed
## at all, which is the same law held more strictly. Each kind already rides at
## ttl 1; this is the half that holds when somebody forgets.
## (B6) `lt`, the link tokens a hello proves its links with (MeshFabric),
## joins for the routing reason: it is about the links of one phone and means
## nothing one hop further.
const PRIVATE_BODY_KEYS := ["geo", "head", "ask", "answer", "receipt", "witness",
	"notes", "chirp", "ready", "arrival", "rave", "clock",
	Spine.RADIO.track_want, Spine.RADIO.track_chunk, "live_frame", "lt"]


## True when a phone that handled `d` passes it on: hops are left and its body
## carries no private key.
static func may_relay(d: Dictionary, body: Dictionary) -> bool:
	if ttl_of(d) <= 1:
		return false
	for k in PRIVATE_BODY_KEYS:
		if body.has(k):
			return false
	return true


## A copy of this envelope one hop further out. Only the two unsigned counters
## change, so the signature still holds at the far end and dedup still
## recognises the original event.
static func relayed(d: Dictionary) -> Dictionary:
	var out := d.duplicate(true)
	out["ttl"] = maxi(0, ttl_of(d) - 1)
	out["hops"] = hops_of(d) + 1
	return out


## What a listener is handed: the envelope with its body as a Dictionary and
## without the key and signature (they were checked; nobody downstream needs
## them).
static func view(d: Dictionary, body: Dictionary) -> Dictionary:
	return {"eid": String(d["eid"]), "src": String(d["src"]), "kind": String(d["kind"]),
		"body": body, "ttl": ttl_of(d), "t0": int(d["t0"]), "hops": hops_of(d), "prov": String(d["prov"]),
		"o": order_of(d),
		"nb": _strings(d.get("nb", []))}
