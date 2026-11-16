extends Node
## (port batch 5) THE CAST'S LEDGER: the parts of ix64-hexy scripts/net/ledger.gd that
## scripts/integration/oracle_cast.gd (ix64-hexy scripts/oracle/cast.gd) calls, copied
## verbatim, line ranges below, nothing rewritten. The rest of that file (the 機 balance, the
## ask/answer receipts, the fabric, peer_minds) is not carried: it preloads
## scripts/net/peer_minds.gd -> scripts/brain/agent_loop.gd, the Agent batch.
##
## THE KEY IS THE PORT'S. KEY_PATH is "user://device_key.pem" in both ledgers, so
## ensure_key() (verbatim) loads the one key scripts/logic/mesh/ledger.gd keeps
## (load_or_mint_key): a cast is signed by the same Hexy id the wallet entries are.
##
## Copied: ledger.gd 66-76 (RECEIPT_VERSION, HASH_BYTES, KID_CHARS), 88-106 (RSA_BITS,
## KEY_PATH, PEM heads, key_path), 151-231 (key, hashes), 241-316 (the receipt),
## 344-395 (sign, verify).

const RECEIPT_VERSION := 1
## Hashes are truncated to 128 bits before base64. Not thrift for its own sake:
## a receipt has to fit a Bluetooth-grade link (the 93 KiB/s floor this whole
## phase is designed against), and 128 bits of collision resistance on a favour
## between two phones that stood next to each other is not the weak link — the
## sybil problem the ROADMAP admits is unsolved is.
const HASH_BYTES := 16
## Fingerprint of a public key, hex. Sixteen hex characters = 64 bits, and it is
## never the thing trusted: the answerer already holds the full key from the ask
## it answered, and the fingerprint only says WHICH key to check against.
const KID_CHARS := 16

## THE KEY. Godot 4.7's Crypto class offers exactly one asymmetric algorithm —
## `generate_rsa` — and no ed25519 binding of any kind (probed against the
## shipping 4.7.1 build: generate_random_bytes, generate_rsa,
## generate_self_signed_certificate, sign, verify, encrypt, decrypt,
## hmac_digest, constant_time_compare, and nothing else). So RSA it is, at 2048
## bits, because it is verifiable on every device this ships to with no native
## code and no plugin. The cost is a 256-byte signature, which is most of a
## receipt; the benefit is that a phone verifies a peer's receipt with the
## engine it already has.
const RSA_BITS := 2048
const KEY_PATH := "user://device_key.pem"

const PEM_PUBLIC_HEAD := "-----BEGIN PUBLIC KEY-----"
const PEM_PUBLIC_TAIL := "-----END PUBLIC KEY-----"

## Overridable so two ledgers can run in one process (the test rig, and the
## alpha/beta pair on one desktop) without sharing an identity.
var key_path := KEY_PATH

var _crypto: Crypto = null
var _key: CryptoKey = null
var _pub_b64 := ""


# ── keys ─────────────────────────────────────────────────────────────────────


## The device keypair, generated once and kept. RSA-2048 generation is about
## 0.7 s on this desktop and is done lazily rather than at boot, so a phone that
## never asks anybody anything never pays for it.
func ensure_key() -> void:
	if _key != null:
		return
	_crypto = Crypto.new()
	var k := CryptoKey.new()
	if FileAccess.file_exists(key_path) and k.load(key_path, false) == OK:
		_key = k
	else:
		_key = _crypto.generate_rsa(RSA_BITS)
		# Private, and it stays that way: `user://` is the app's own sandbox on
		# Android, which is the only place this ever runs for real.
		_key.save(key_path, false)
	_pub_b64 = strip_pem(_key.save_to_string(true))


## The public half, as compact base64 DER — PEM armor and newlines stripped,
## because a wire format that carries "-----BEGIN PUBLIC KEY-----" on every
## message is paying 54 bytes for decoration.
func public_key() -> String:
	ensure_key()
	return _pub_b64


## Which key signed this, short. sha256 of the base64 public key, first 64 bits.
static func key_id(pub_b64: String) -> String:
	return sha256_hex(pub_b64.to_utf8_buffer()).substr(0, KID_CHARS)


static func strip_pem(pem: String) -> String:
	var out := ""
	for line in pem.split("\n", false):
		var s := line.strip_edges()
		if s == "" or s.begins_with("-----"):
			continue
		out += s
	return out


## Back to something CryptoKey.load_from_string will take. Wrapped at 64 columns
## because that is what PEM is and mbedtls is not asked to be generous.
static func to_pem(pub_b64: String) -> String:
	var body := ""
	var i := 0
	while i < pub_b64.length():
		body += pub_b64.substr(i, 64) + "\n"
		i += 64
	return "%s\n%s%s\n" % [PEM_PUBLIC_HEAD, body, PEM_PUBLIC_TAIL]


# ── hashing ──────────────────────────────────────────────────────────────────


static func sha256_hex(data: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish().hex_encode()


static func _digest(data: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish()


## A short, wire-sized hash of some bytes.
static func short_hash(data: PackedByteArray) -> String:
	return Marshalls.raw_to_base64(_digest(data).slice(0, HASH_BYTES))



# ── the receipt ──────────────────────────────────────────────────────────────
#
# One flat dictionary of short keys, under one body key, exactly the way an ask
# is. Short keys are not golf: at RSA-2048 the signature alone is 344 base64
# characters, and everything else in the receipt has to fit in what is left of a
# Bluetooth-native datagram.
#
#   v   format version
#   a   ASKER fabric id — who owes, who signed
#   b   ANSWERER fabric id — who is owed
#   c   correlation id, the `aid` of the ask this settles
#   h   short hash of the answer envelope, so the receipt names a specific answer
#   ji  amount, in 機
#   t   unix seconds, the minting device's clock. NOT trusted for ordering —
#       there is no global clock on a mesh and the tangle is what will order
#       these. It is here so a human reading a log can see when.
#   p   TWO PARENT REFERENCES, step (c)'s whole foothold. Hashes of two prior
#       receipts this one references, "" where there is no such receipt yet.
#       NOTHING reads them today. No approval, no weight, no merge — the point
#       is that the day something does, the format does not break.
#   kid which key signed, short
#   sg  the signature, base64


static func make_receipt(asker: String, answerer: String, aid: String,
		digest: String, amount: int, unix_time: int, parents: Array,
		kid: String) -> Dictionary:
	var p1 := String(parents[0]) if parents.size() > 0 else ""
	var p2 := String(parents[1]) if parents.size() > 1 else ""
	return {"v": RECEIPT_VERSION, "a": asker, "b": answerer, "c": aid,
		"h": digest, "ji": amount, "t": unix_time, "p": [p1, p2], "kid": kid,
		"sg": ""}


## What gets signed, and what a receipt's own hash is taken over: every field
## but the signature, in a fixed order that does not depend on how the
## dictionary was built.
static func canonical(r: Dictionary) -> String:
	var p: Array = r.get("p", ["", ""])
	return "".join(PackedStringArray([
		"hexy-receipt-v%d" % int(r.get("v", 0)),
		String(r.get("a", "")), String(r.get("b", "")), String(r.get("c", "")),
		String(r.get("h", "")), str(int(r.get("ji", 0))), str(int(r.get("t", 0))),
		String(p[0]) if p.size() > 0 else "",
		String(p[1]) if p.size() > 1 else "",
		String(r.get("kid", ""))]))


## A receipt's identity: the hash of everything it says. Independent of the
## signature, so the same receipt has the same name whoever re-signs it — which
## is what makes it usable as a parent reference.
##
## THE ONE HASH DOMAIN, and it is load-bearing. tangle.gd never defines its own
## hash — every store key it uses is `Ledger.receipt_hash()`, this function,
## called fresh on the exact Dictionary in hand (mint() calls it right before
## handing that same Dictionary to `_tangle.add()`; `take_receipt()` does the
## same on the wire copy before crediting). `canonical()` above casts `v`/`ji`/
## `t` to int and every field to String explicitly, so a Dictionary that has
## been through Android's JSON bridge (mesh_peer.gd: `JSON.stringify` out,
## `JSON.parse_string` in, which turns ints into floats) still canonicalizes to
## the same string. tests/ledger_smoke.gd and tests/tangle_smoke.gd both pin
## this: the hash a `minted`/`credited` signal reports is exactly the key the
## tangle stores the receipt under, on both sides of a real fabric hop and
## across a save/load round trip. (A two-phone device run once logged the
## ledger's `mZNl...` against a different `quvV...` inside the tangle for what
## looked like the same receipt — docs/ROADMAP.md's device-proof note. It could
## not be reproduced against this function with a real JSON round trip driving
## it, and is recorded here as flagged rather than diagnosed. If it recurs,
## check first whether the receipt Dictionary was mutated between the moment a
## hash was taken and the moment it was stored — canonical()'s field list is
## the only thing either file may legally build a hash from.)
static func receipt_hash(r: Dictionary) -> String:
	return short_hash(canonical(r).to_utf8_buffer())



## SIGN ARBITRARY BYTES WITH THIS DEVICE'S KEY. Added for Phase 5 step 3
## (scripts/body/practice.gd): a witness co-signing a practice fact is this
## phone's one identity saying "I was there", and a second keypair for it would
## be a second identity nobody asked for. The ledger owns the key and the
## digest, so the signing lives here and the caller brings only the bytes.
## Returns base64, or "" if there is no key to sign with.
##
## It moves NO 機 and touches no balance — signing is not spending, and the
## whole of what this adds to the economy is nothing.
func sign_bytes(data: PackedByteArray) -> String:
	ensure_key()
	if _key == null or _crypto == null:
		return ""
	return Marshalls.raw_to_base64(
		_crypto.sign(HashingContext.HASH_SHA256, _digest(data), _key))


## The other half, and static because a verifier needs no key of its own — the
## public key arrives with the signature and is checked by fingerprint at the
## call site (see practice.gd `_take_signature`).
static func verify_bytes(data: PackedByteArray, sig_b64: String,
		pub_b64: String) -> bool:
	if sig_b64 == "" or pub_b64 == "":
		return false
	var sig := Marshalls.base64_to_raw(sig_b64)
	if sig.is_empty():
		return false
	var pk := CryptoKey.new()
	if pk.load_from_string(to_pem(pub_b64), true) != OK:
		return false
	return Crypto.new().verify(HashingContext.HASH_SHA256, _digest(data),
		sig, pk)


## Does this receipt's signature actually check out against this public key?
## Static and pure: a test proves the arithmetic without a ledger, and the
## ledger below adds only the question of WHOSE key to use.
static func verify(r: Dictionary, pub_b64: String) -> bool:
	if pub_b64 == "" or not (r.get("sg", null) is String):
		return false
	var sig := Marshalls.base64_to_raw(String(r["sg"]))
	if sig.is_empty():
		return false
	var pk := CryptoKey.new()
	if pk.load_from_string(to_pem(pub_b64), true) != OK:
		return false
	var unsigned := r.duplicate(true)
	unsigned["sg"] = ""
	return Crypto.new().verify(HashingContext.HASH_SHA256,
		_digest(canonical(unsigned).to_utf8_buffer()), sig, pk)


