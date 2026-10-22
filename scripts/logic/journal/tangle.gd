extends RefCounted
## THE WALLET'S WEB OF SIGNED ENTRIES (step B10; the owner's words D49 to D52;
## contracts.json Wallet.append, Wallet.mint, Wallet.pay, Wallet.merge,
## Wallet.balance). Ported from the first prototype's web: ix64-hexy
## scripts/net/tangle.gd (two parents from the newest tips, lines 381 to 395;
## merge as a union by id, lines 281 to 286) and the receipt half of
## scripts/net/ledger.gd (the id a SHA-256 of the entry, lines 229 and 279 to
## 287; RSA-2048 signatures, lines 97 and 535 to 537). The key that signs is
## handed in (scripts/logic/mesh/ledger.gd makes and keeps it, one per
## install: Ledger.load_or_mint_key).
##
## WHO A HEXY IS: the SHA-256 (hex) of its public key (the key's DER bytes),
## and nothing else. An entry names its author by that id and carries the key,
## so any phone checks that the key hashes to the id and that the signature is
## that key's. The name a person gives their Hexy is only a label its entries
## carry, signed: two Hexys may share one, and no phone trusts "the first key
## seen for a name". So every phone admits or refuses an entry by the same
## rule, and the web cannot split on who is who.
##
## AN ENTRY is one mint or one payment of one coin:
##   v     format version (1)
##   kind  "mint": a sensed act, one coin to `by` | "pay": one coin from `by` to `to`
##   by    the Hexy that made and signed it: the SHA-256 of `pk`
##   name  the label its person gave that Hexy (at most 64 bytes; never an id)
##   to    the Hexy paid, by its id; "" for a mint
##   n     coins moved: always 1 (D52: a taught skill always costs one coin)
##   line  the line the act fed, 1..6 (mint) | 0 (pay)
##   day   the local day of the feed, days since 1970-01-01 in the minter's
##         zone, from the clock's day frame (mint) | 0 (pay)
##   act   what was sensed (mint) | the skill learned (pay)
##   t     the signer's wall clock, unix ms: breaks ties in the walk, never
##         puts an entry before its parents
##   p     two earlier entries' ids, sorted; "" where the web held none yet
##   pk    the signer's public key, base64 DER, RSA-2048
##   id    the SHA-256 (hex) of every field above, in canonical()'s spelling
##   sg    the signature over the id's 32 bytes, RSA-2048 with SHA-256, base64
##         (256 bytes)
## Every number is a whole number a JSON number carries exactly (at most
## 2^53 - 1 either way); any other number refuses the entry. So the entry kept
## spells exactly the bytes that were hashed and signed.
##
## TAKEN OR REFUSED ALOUD. An entry comes in through merge() (append()
## is merge of one) or load_web(). It is refused, with the reason (the
## `refused` signal, the result and refusals()), when it is not an entry,
## moves other than one coin, names no line or no skill, has a bad id, an
## author that is not its key's, or a bad signature. An entry whose parents
## this web does not hold yet is refused with the missing ids and is not
## remembered. It can be offered again after its parents. A payment the payer
## cannot cover is refused at the tap (pay()); one that comes from another
## phone is kept and moves nothing (below), because whether it is covered
## depends on entries this phone may not hold yet.
##
## THE WALK (Wallet.balance; AC-H12). A balance is counted by walking the web
## in one fixed order: an entry only after both its parents; among the entries
## ready at the same point, the earliest `t` first, then the smaller id. Every
## phone holding the same entries walks them in the same order, whatever order
## they arrived in and whatever its own clock says, so every phone counts the
## same balances. Walking:
##   - a mint adds one coin to `by`; a second mint of the same line on the same
##     local day by the same Hexy moves nothing (at most six a day, D50);
##   - a payment moves one coin from `by` to `to` when `by` holds one at that
##     point; otherwise it is VOID: it stays in the web and moves nothing.
## THE DOUBLE-SPEND RULE: when one coin is paid twice (a Hexy restored from a
## copy of itself, or two phones with one key), the payment first in the walk
## keeps the coin and every later one is void, on every phone.
##
## KEPT. A web with a path writes every change through SafeWrite before it
## counts it: a mint, a payment or a merge that cannot be written is undone and
## said aloud ("the wallet was not written"), so a balance never counts an
## entry the next load would not hold. load_web() takes the file's entries in
## beside the ones held: it never clears the web. A file that is there and
## cannot be read leaves the web as it is and stops every write until a load
## succeeds (the file mended, put back or taken away by hand), so nothing is
## ever written over a history that could not be read.
##
## CHANGED FROM THE FIRST PROTOTYPE: nothing is given at install (it gave 9,
## ledger.gd lines 56 and 113); a payer with no coin is refused (it paid from
## 0, lines 438 to 448); balances are walked in one order, not folded from 9
## each with a floor (tangle.gd lines 411 to 424); the id is the whole SHA-256
## (it kept 128 bits, ledger.gd line 72); the canonical spelling gives each
## field its length (it joined fields with nothing between, lines 281 to 287,
## so two different receipts could share one); every entry carries its
## signer's key and is named for it, so every phone checks every entry
## (synced receipts could not be checked there, tangle.gd rule 2, and the key
## was learned from the asker's own ask, ledger.gd lines 494 to 497); parents
## must be held before an entry counts (they were never checked); and nothing
## is evicted (a cap of 512 evicted the oldest, lines 460 to 494, and a coin
## must not vanish with its entry).

const SafeWrite := preload("res://scripts/logic/journal/safe_write.gd")

## An entry was refused: why, in words.
signal refused(reason: String)
## An entry moves nothing in the walk (kept in the web): which, and why.
signal voided(id: String, reason: String)
signal effect_changed(id: String, moves: bool)
signal entry_added(id: String)

const VERSION := 1
const KIND_MINT := "mint"
const KIND_PAY := "pay"
## (gd6, owner 2026-10-22: "no obstacles, the goal is engagement") A TOGETHER COIN: one
## coin to `by` for a moment shared with `to` (the same skill seen on both phones within
## 2 s). Not under the one-mint-a-line-a-day rule: every together moment pays. Its only
## bound is the moment itself: `act` names it ("together <skill> <id>") and the same
## `by`, `to` and `act` mint once. Line 6 (people), its local day.
const KIND_TOGETHER := "together"
## One coin per entry: a mint is one coin, a taught skill always costs one.
const COIN := 1
const PRICE := 1
const LINES := 6
## RSA-2048: a signature is 256 bytes.
const SIG_BYTES := 256
const KEEP_REFUSALS := 32
## A name (the label) is at most 64 bytes of UTF-8.
const NAME_BYTES := 64
## A single signed entry must fit inside a 32,768-byte mesh envelope.
const ENTRY_BYTES := 24000
## The largest whole number a JSON number carries exactly: 2^53 - 1.
const WHOLE_MAX := 9007199254740991
const PEM_PUBLIC_HEAD := "-----BEGIN PUBLIC KEY-----"
const PEM_PUBLIC_TAIL := "-----END PUBLIC KEY-----"
const FIELDS: PackedStringArray = ["v", "kind", "by", "name", "to", "n", "line", "day", "act", "t", "p", "pk", "id", "sg"]
const NUMBERS: PackedStringArray = ["v", "n", "line", "day", "t"]
const TEXTS: PackedStringArray = ["kind", "by", "name", "to", "act", "pk", "id", "sg"]
const HEX := "0123456789abcdef"

## This Hexy's id: the SHA-256 of its public key ("" for a web that only reads).
var me: String = ""
## The name its person gave this Hexy: a label its entries carry, never an id.
var name: String = ""
## Where the web is kept ("" keeps it in memory only).
var path: String = ""
var _key: CryptoKey = null
var _pk: String = ""
## id -> the entry, as canonical() reads it
var _by_id: Dictionary = {}
var _dirty: bool = true
var _order: Array[String] = []
## id -> {"moves": bool, "why": String}
var _effect: Dictionary = {}
## Hexy id -> coins
var _bal: Dictionary = {}
var _refusals: Array[String] = []
## Why the file at `path` could not be read; "" when it could, or is absent.
## While it is set nothing is written and nothing is taken in.
var _fault: String = ""
## The web in memory contains entries absent from the readable file.
var _pending_save: bool = false
var exchange_run: int = 0
var exchange_seen: Dictionary = {}

func next_exchange_run() -> int:
	if exchange_run >= WHOLE_MAX:
		return -1
	exchange_run += 1
	if path != "" and not save():
		exchange_run -= 1
		return -1
	return exchange_run

func observe_exchange_run(peer: String, run: int) -> bool:
	var previous: int = int(exchange_seen.get(peer, 0))
	if run <= previous:
		return run == previous
	exchange_seen[peer] = run
	if path != "" and not save():
		if previous == 0:
			exchange_seen.erase(peer)
		else:
			exchange_seen[peer] = previous
		return false
	return true


## `p_name` is the name its person gave this Hexy (a label only); `key` is this
## phone's private key (Ledger.load_or_mint_key), null for a web that only
## reads and merges: this Hexy's id is the SHA-256 of its public half. Nothing
## is read from disk here: a fresh web holds nothing (nothing is given at
## install); load_web() reads `path`.
func _init(p_name: String = "", p_key: CryptoKey = null, p_path: String = "") -> void:
	name = p_name
	_key = p_key
	_pk = public_of(p_key)
	me = id_of_key(_pk)
	path = p_path


# -- the entry: its spelling, its id, its signature -----------------------------

## The public half of a key, as compact base64 DER (PEM armour stripped).
static func public_of(key: CryptoKey) -> String:
	if key == null:
		return ""
	return strip_pem(key.save_to_string(true))


## WHO A HEXY IS: the SHA-256 (hex) of its public key's DER bytes; "" for no key.
static func id_of_key(pk_b64: String) -> String:
	if pk_b64 == "":
		return ""
	var der: PackedByteArray = Marshalls.base64_to_raw(pk_b64)
	if der.is_empty():
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(der)
	return ctx.finish().hex_encode()


static func strip_pem(pem: String) -> String:
	var out := ""
	for line in pem.split("\n", false):
		var s := line.strip_edges()
		if s == "" or s.begins_with("-----"):
			continue
		out += s
	return out


static func to_pem(pub_b64: String) -> String:
	var body := ""
	var i := 0
	while i < pub_b64.length():
		body += pub_b64.substr(i, 64) + "\n"
		i += 64
	return "%s\n%s%s\n" % [PEM_PUBLIC_HEAD, body, PEM_PUBLIC_TAIL]


static func sha256_hex(text: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode()


## A SHA-256 as this web spells it: 64 of 0-9 a-f.
static func is_id(s: String) -> bool:
	if s.length() != 64:
		return false
	for c: String in s:
		if not HEX.contains(c):
			return false
	return true


## A whole number a JSON number carries exactly: an int, or a float with no
## fraction (a JSON round trip makes every number a float), within 2^53 - 1.
static func is_whole(v: Variant) -> bool:
	if v is int:
		var i: int = v
		return i >= -WHOLE_MAX and i <= WHOLE_MAX
	if v is float:
		var f: float = v
		return is_finite(f) and f == floorf(f) and absf(f) <= float(WHOLE_MAX)
	return false


## The two parents, sorted, padded with "".
static func parents_of_entry(e: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var raw: Variant = e.get("p", [])
	if raw is Array:
		for v: Variant in (raw as Array):
			out.append(str(v))
	while out.size() < 2:
		out.append("")
	while out.size() > 2:
		out.pop_back()
	out.sort()
	return out


## A string field with its byte length in front, so no two different entries
## share a spelling.
static func _field(s: String) -> String:
	return "%d:%s" % [s.to_utf8_buffer().size(), s]


## The bytes the id is taken over: every field but the id and the signature,
## in one order, numbers as integers. An entry is taken only when each number
## is a whole number (shape_error), so int() changes no value: the bytes
## checked are the bytes that were signed.
static func canonical(e: Dictionary) -> String:
	var p: Array[String] = parents_of_entry(e)
	return "|".join(PackedStringArray([
		"hexy-wallet-v%d" % int(e.get("v", 0)),
		_field(str(e.get("kind", ""))), _field(str(e.get("by", ""))), _field(str(e.get("name", ""))),
		_field(str(e.get("to", ""))),
		str(int(e.get("n", 0))), str(int(e.get("line", 0))), str(int(e.get("day", 0))),
		_field(str(e.get("act", ""))), str(int(e.get("t", 0))),
		_field(p[0]), _field(p[1]), _field(str(e.get("pk", ""))),
	]))


static func entry_id(e: Dictionary) -> String:
	return sha256_hex(canonical(e))


## An unsigned entry (no id, no signature): sign_entry() finishes it. `by` is
## the signer's id (id_of_key(pk)); `label` the name its person gave it.
static func make_entry(kind: String, by: String, to: String, line: int, day: int,
		act: String, t_ms: int, parents: Array, pk: String, label: String = "") -> Dictionary:
	var e: Dictionary = {"v": VERSION, "kind": kind, "by": by, "name": label, "to": to, "n": COIN,
		"line": line, "day": day, "act": act, "t": t_ms, "p": parents, "pk": pk, "id": "", "sg": ""}
	e["p"] = parents_of_entry(e)
	return e


## Sets the entry's id and signs it with `key`. False when the engine could
## not sign.
static func sign_entry(e: Dictionary, key: CryptoKey) -> bool:
	if key == null:
		return false
	e["p"] = parents_of_entry(e)
	var id: String = entry_id(e)
	var sig: PackedByteArray = Crypto.new().sign(HashingContext.HASH_SHA256, id.hex_decode(), key)
	if sig.size() != SIG_BYTES:
		return false
	e["id"] = id
	e["sg"] = Marshalls.raw_to_base64(sig)
	return true


## Does the signature check out against the key the entry carries?
static func signature_holds(e: Dictionary) -> bool:
	var pk_b64: String = str(e.get("pk", ""))
	var sg: String = str(e.get("sg", ""))
	if pk_b64 == "" or sg == "":
		return false
	var sig: PackedByteArray = Marshalls.base64_to_raw(sg)
	if sig.size() != SIG_BYTES:
		return false
	var pk := CryptoKey.new()
	if pk.load_from_string(to_pem(pk_b64), true) != OK:
		return false
	return Crypto.new().verify(HashingContext.HASH_SHA256, entry_id(e).hex_decode(), sig, pk)


## What is wrong with this entry's shape, in words; "" when nothing.
static func shape_error(v: Variant) -> String:
	if not (v is Dictionary):
		return "not an entry"
	if JSON.stringify(v).to_utf8_buffer().size() > ENTRY_BYTES:
		return "entry exceeds the mesh message limit"
	var e: Dictionary = v
	for k: String in TEXTS:
		if not (e.get(k) is String):
			return "no %s" % k
	for k: String in NUMBERS:
		if not (e.get(k) is int or e.get(k) is float):
			return "no %s" % k
		if not is_whole(e[k]):
			return "%s is not a whole number within 2^53: %s" % [k, str(e[k])]
	if int(e["v"]) != VERSION:
		return "format %d is not this wallet's" % int(e["v"])
	var p: Variant = e.get("p")
	if not (p is Array) or (p as Array).size() != 2 or not ((p as Array)[0] is String) or not ((p as Array)[1] is String):
		return "an entry names two parents"
	for q: Variant in (p as Array):
		if String(q) != "" and not is_id(String(q)):
			return "a parent is named by its id"
	if String((p as Array)[0]) != "" and String((p as Array)[0]) == String((p as Array)[1]):
		return "the same parent twice"
	if not is_id(String(e["by"])):
		return "no Hexy signed it: an author is the SHA-256 of a key"
	if String(e["name"]).to_utf8_buffer().size() > NAME_BYTES:
		return "a name is at most %d bytes" % NAME_BYTES
	if int(e["n"]) != COIN:
		return "an entry moves one coin, never %d" % int(e["n"])
	if int(e["t"]) <= 0:
		return "no time"
	match String(e["kind"]):
		KIND_MINT:
			if String(e["to"]) != "":
				return "a mint pays no one"
			if int(e["line"]) < 1 or int(e["line"]) > LINES:
				return "no such line: %d" % int(e["line"])
			if int(e["day"]) <= 0:
				return "a mint names its local day"
			if String(e["act"]).strip_edges() == "":
				return "a mint names the act sensed"
		KIND_PAY:
			if String(e["to"]) == "":
				return "a payment names whom it pays"
			if not is_id(String(e["to"])):
				return "a payment names whom it pays by its id"
			if String(e["to"]) == String(e["by"]):
				return "a Hexy cannot pay itself"
			if int(e["line"]) != 0 or int(e["day"]) != 0:
				return "a payment names no line and no day"
			if String(e["act"]).strip_edges() == "":
				return "a coin pays only for a taught skill: no skill named"
		KIND_TOGETHER:
			if not is_id(String(e["to"])) or String(e["to"]) == String(e["by"]):
				return "a together coin names the other Hexy by its id"
			if int(e["line"]) != 6 or int(e["day"]) <= 0:
				return "a together coin is line 6 on its local day"
			if not String(e["act"]).begins_with("together "):
				return "a together coin names its moment"
		_:
			return "a coin is only minted or paid, never '%s'" % String(e["kind"])
	return ""


## The entry as this web keeps it: its fields only, numbers as integers,
## parents sorted (a JSON round trip or another key order changes nothing).
## Only for an entry whose shape holds: each number is whole, so nothing is cut.
static func coerce(e: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: String in FIELDS:
		out[k] = e.get(k)
	for k: String in NUMBERS:
		out[k] = int(out[k])
	for k: String in TEXTS:
		out[k] = String(out[k])
	out["p"] = parents_of_entry(e)
	return out


## Shape aside, what refuses this entry by itself, the same on every phone;
## "" when nothing.
static func alone_error(e: Dictionary) -> String:
	if entry_id(e) != String(e["id"]):
		return "bad id: its content is another entry"
	var pk: String = e["pk"]
	var der: PackedByteArray = Marshalls.base64_to_raw(pk)
	if der.is_empty() or Marshalls.raw_to_base64(der) != pk:
		return "no key: the key it carries is not spelled as one"
	if id_of_key(pk) != String(e["by"]):
		return "its author is not its key's: a Hexy is the SHA-256 of the key it signs with"
	if not signature_holds(e):
		return "bad signature"
	return ""


# -- reading the web -------------------------------------------------------------

func public_key() -> String:
	return _pk


func size() -> int:
	return _by_id.size()


func has(id: String) -> bool:
	return _by_id.has(id)


func get_entry(id: String) -> Dictionary:
	return (_by_id.get(id, {}) as Dictionary).duplicate(true)


## Every id, sorted.
func ids() -> Array[String]:
	var out: Array[String] = []
	for id: String in _by_id:
		out.append(id)
	out.sort()
	return out


## Every id in the walk's order.
func order() -> Array[String]:
	_walk()
	return _order.duplicate()


## Every entry, in the walk's order (parents first).
func entries() -> Array:
	return entries_for(order())


## The entries named that this web holds, in the walk's order.
func entries_for(wanted: Array) -> Array:
	var want: Dictionary = {}
	for v: Variant in wanted:
		want[str(v)] = true
	var out: Array = []
	for id: String in order():
		if want.has(id):
			out.append(get_entry(id))
	return out


## Of the ids offered, the ones this web lacks, in
## the order offered.
func lacking(offered: Array) -> Array[String]:
	var out: Array[String] = []
	for v: Variant in offered:
		var id: String = str(v)
		if id == "" or _by_id.has(id) or out.has(id):
			continue
		out.append(id)
	return out


## Missing-parent entries are not kept and remain requestable.
func waiting() -> Array:
	return []


func needs_save() -> bool:
	return _pending_save


## Why the file could not be read; "" when it could. While it is not "",
## nothing is written and nothing is taken in.
func fault() -> String:
	return _fault


func balance(who: String) -> int:
	_walk()
	return int(_bal.get(who, 0))


## Every Hexy's coins, as walked.
func balances() -> Dictionary:
	_walk()
	return _bal.duplicate()


## {"moves": bool, "why": String} for an entry held, {} otherwise.
func status(id: String) -> Dictionary:
	_walk()
	return (_effect.get(id, {}) as Dictionary).duplicate()


## The entries that move nothing, in the walk's order: [{id, why}].
func voids() -> Array:
	_walk()
	var out: Array = []
	for id: String in _order:
		var eff: Dictionary = _effect[id]
		if not bool(eff["moves"]):
			out.append({"id": id, "why": String(eff["why"])})
	return out


## Every refusal said, oldest first (the last 32).
func refusals() -> Array[String]:
	return _refusals.duplicate()


## THE TIPS: the entries no entry names as a parent, newest first (latest `t`,
## then the smaller id), the order of the first prototype's order_key.
func tips() -> Array[String]:
	var named: Dictionary = {}
	for id: String in _by_id:
		for p: String in (_by_id[id] as Dictionary)["p"]:
			if p != "":
				named[p] = true
	var out: Array[String] = []
	for id: String in _by_id:
		if not named.has(id):
			out.append(id)
	out.sort_custom(_newer)
	return out


## THE TWO PARENTS A NEW ENTRY NAMES: the two newest tips; with fewer than
## two tips, the newest entries held; "" where the web holds fewer than two.
func select_parents() -> Array[String]:
	var picked: Array[String] = []
	for id: String in tips():
		if picked.size() >= 2:
			break
		picked.append(id)
	if picked.size() < 2:
		var all: Array[String] = ids()
		all.sort_custom(_newer)
		for id: String in all:
			if picked.size() >= 2:
				break
			if not picked.has(id):
				picked.append(id)
	while picked.size() < 2:
		picked.append("")
	return picked


func _newer(a: String, b: String) -> bool:
	var ta: int = int((_by_id[a] as Dictionary)["t"])
	var tb: int = int((_by_id[b] as Dictionary)["t"])
	if ta != tb:
		return ta > tb
	return a < b


# -- the walk ----------------------------------------------------------------------

## Earlier in the walk among entries ready at the same point: the earlier
## `t`, then the smaller id.
func _walk_before(a: String, b: String) -> bool:
	var ta: int = int((_by_id[a] as Dictionary)["t"])
	var tb: int = int((_by_id[b] as Dictionary)["t"])
	if ta != tb:
		return ta < tb
	return a < b


func _walk() -> void:
	if not _dirty:
		return
	_order.clear()
	_effect.clear()
	_bal.clear()
	var children: Dictionary = {}
	var waiting_on: Dictionary = {}
	var ready: Array[String] = []
	for id: String in _by_id:
		var n: int = 0
		for p: String in (_by_id[id] as Dictionary)["p"]:
			if p == "":
				continue
			n += 1
			if not children.has(p):
				children[p] = []
			(children[p] as Array).append(id)
		waiting_on[id] = n
		if n == 0:
			ready.append(id)
	ready.sort_custom(_walk_before)
	var minted: Dictionary = {}
	while not ready.is_empty():
		var id: String = ready.pop_front()
		_order.append(id)
		_effect[id] = _apply(_by_id[id], minted)
		for c: Variant in children.get(id, []):
			var cid: String = String(c)
			waiting_on[cid] = int(waiting_on[cid]) - 1
			if int(waiting_on[cid]) == 0:
				ready.insert(ready.bsearch_custom(cid, _walk_before), cid)
	_dirty = false


func _apply(e: Dictionary, minted: Dictionary) -> Dictionary:
	var by: String = e["by"]
	if String(e["kind"]) == KIND_MINT:
		var k: String = "%s|%d|%d" % [by, int(e["line"]), int(e["day"])]
		if minted.has(k):
			return {"moves": false, "why": "line %d was already minted on that day" % int(e["line"])}
		minted[k] = true
		_bal[by] = int(_bal.get(by, 0)) + int(e["n"])
		return {"moves": true, "why": ""}
	if String(e["kind"]) == KIND_TOGETHER:
		var kt: String = "T|%s|%s|%s" % [by, String(e["to"]), String(e["act"])]
		if minted.has(kt):
			return {"moves": false, "why": "that moment together was already paid"}
		minted[kt] = true
		_bal[by] = int(_bal.get(by, 0)) + int(e["n"])
		return {"moves": true, "why": ""}
	if int(_bal.get(by, 0)) < int(e["n"]):
		return {"moves": false, "why": "the payer held no coin at that point"}
	var to: String = e["to"]
	_bal[by] = int(_bal.get(by, 0)) - int(e["n"])
	_bal[to] = int(_bal.get(to, 0)) + int(e["n"])
	return {"moves": true, "why": ""}


# -- taking entries in -----------------------------------------------------------

## One entry from anywhere (Wallet.append): merge of one.
func append(entry: Dictionary) -> Dictionary:
	return merge([entry])


## THE MERGE (Wallet.merge): a union by id. Each entry is checked on its own
## (shape, id, author, signature: the same on every phone), then taken once
## both its parents are held or included in the same batch. An entry still
## missing parents is refused and remains requestable. With a path, it is written before it
## counts: a merge that cannot be written takes nothing and says so.
## {ok (nothing refused, and written when there is a path), added: [ids],
##  duplicates, refused: [{id, why}], waiting: [] (compatibility),
##  void: [{id, why}] (added and moving nothing), changed: [{id,
##  moves, why}] (entries held before whose effect the new ones changed),
##  saved, reason (when nothing was taken)}
func merge(entries_in: Array) -> Dictionary:
	if _fault != "":
		var why: String = "the wallet file could not be read (%s): nothing is taken in until it is" % _fault
		_say(why)
		return {"ok": false, "reason": why, "added": [], "duplicates": 0, "refused": [], "waiting": [],
			"void": [], "changed": [], "saved": false}
	_walk()
	var before: Dictionary = _effect.duplicate(true)
	var held: Dictionary = _by_id.duplicate()
	var got: Dictionary = _take(entries_in)
	got["saved"] = false
	var grew: bool = not (got["added"] as Array).is_empty()
	if (grew or _pending_save) and path != "":
		if not save():
			_by_id = held
			_dirty = true
			var not_written: String = "the wallet was not written: nothing was taken in"
			_say(not_written)
			got["ok"] = false
			got["reason"] = not_written
			got["added"] = []
			got["waiting"] = []
			got["void"] = []
			got["changed"] = []
			return got
		got["saved"] = true
	_effects(got, before)
	for id: String in got["added"]:
		entry_added.emit(id)
	return got


## Checks each entry on its own, then takes every entry whose parents are held
## (parents first); entries still missing parents are refused with their
## missing ids and are not remembered. Writes nothing.
## {ok, added, duplicates, refused, waiting}
func _take(entries_in: Array) -> Dictionary:
	var refused_out: Array = []
	var dup: int = 0
	var came: Dictionary = {}
	for v: Variant in entries_in:
		var why: String = shape_error(v)
		if why != "":
			refused_out.append(_refuse(_id_hint(v), why))
			continue
		var e: Dictionary = coerce(v as Dictionary)
		why = alone_error(e)
		if why != "":
			refused_out.append(_refuse(String(e["id"]), why))
			continue
		var id: String = e["id"]
		if _by_id.has(id) or came.has(id):
			dup += 1
			continue
		came[id] = e
	var pool: Dictionary = came.duplicate()
	var added: Array[String] = _admit_ready(pool)
	for id: String in pool:
		refused_out.append(_refuse(id, "missing parents: %s" % str(_missing(pool[id]))))
	if not added.is_empty():
		_dirty = true
	return {"ok": refused_out.is_empty(), "added": added, "duplicates": dup, "refused": refused_out, "waiting": []}


## Takes out of `pool` every entry whose parents are held or taken before it,
## parents first. The ids taken, in the order taken.
func _admit_ready(pool: Dictionary) -> Array[String]:
	var added: Array[String] = []
	var need: Dictionary = {}
	var kids: Dictionary = {}
	var ready: Array[String] = []
	var in_pool: Array = pool.keys()
	in_pool.sort()
	for id: String in in_pool:
		var n: int = 0
		for p: String in (pool[id] as Dictionary)["p"]:
			if p == "" or _by_id.has(p):
				continue
			n += 1
			if not kids.has(p):
				kids[p] = []
			(kids[p] as Array).append(id)
		need[id] = n
		if n == 0:
			ready.append(id)
	while not ready.is_empty():
		var id: String = ready.pop_front()
		_by_id[id] = pool[id]
		pool.erase(id)
		added.append(id)
		for c: Variant in kids.get(id, []):
			var cid: String = String(c)
			need[cid] = int(need[cid]) - 1
			if int(need[cid]) == 0:
				ready.append(cid)
	return added


## What the entries taken did to the walk: `void` and `changed` in `got`, and
## the `voided` signal for each.
func _effects(got: Dictionary, before: Dictionary) -> void:
	_walk()
	var voided_out: Array = []
	for v: Variant in got["added"]:
		var id: String = String(v)
		var eff: Dictionary = _effect[id]
		if not bool(eff["moves"]):
			voided_out.append({"id": id, "why": String(eff["why"])})
			voided.emit(id, String(eff["why"]))
	var changed: Array = []
	for id: String in before:
		var was: Dictionary = before[id]
		var now: Dictionary = _effect[id]
		if bool(was["moves"]) != bool(now["moves"]):
			changed.append({"id": id, "moves": bool(now["moves"]), "why": String(now["why"])})
			effect_changed.emit(id, bool(now["moves"]))
			if not bool(now["moves"]):
				voided.emit(id, String(now["why"]))
	got["void"] = voided_out
	got["changed"] = changed


## The parents of `e` this web does not hold.
func _missing(e: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for p: String in e["p"]:
		if p != "" and not _by_id.has(p):
			out.append(p)
	return out


static func _id_hint(v: Variant) -> String:
	if v is Dictionary and (v as Dictionary).get("id") is String:
		return String((v as Dictionary)["id"])
	return ""


func _refuse(id: String, why: String) -> Dictionary:
	_say(why if id == "" else "%s: %s" % [id.substr(0, 12), why])
	return {"id": id, "why": why}


func _say(reason: String) -> void:
	_refusals.append(reason)
	while _refusals.size() > KEEP_REFUSALS:
		_refusals.pop_front()
	refused.emit(reason)


func _no(reason: String) -> Dictionary:
	_say(reason)
	return {"ok": false, "reason": reason}


# -- this Hexy's own entries ---------------------------------------------------------

## A COIN FROM A SENSED ACT (Wallet.mint; D50, Claude's reading): the first
## feed of each line in a local day mints one coin to this Hexy, so at most six
## a day. `feed` is the act that fed the line (the journal's row: kind
## "sensed", the add-on that sensed it, the line); `day` is the clock's day
## frame (Clock.local_day()). A tap, typed text or a timer is never kind
## "sensed" and mints nothing; nothing is minted at install.
## {ok, id, entry, balance} | {ok: false, reason}.
func mint(feed: Dictionary, day: Dictionary) -> Dictionary:
	var kind: String = str(feed.get("kind", ""))
	if kind != "sensed":
		return _no("no coin: a coin comes only from a sensed act, not a '%s' one" % kind)
	if feed.has("feeds") and not bool(feed["feeds"]):
		return _no("no coin: this act fed no line")
	if str(feed.get("addon", "")).strip_edges() == "":
		return _no("no coin: nothing sensed the act")
	var line_v: Variant = feed.get("line", 0)
	if not is_whole(line_v) or int(line_v) < 1 or int(line_v) > LINES:
		return _no("no coin: no such line: %s" % str(line_v))
	var line: int = int(line_v)
	if str(day.get("frame", "")) != "local_day" or not is_whole(day.get("day")) or int(day["day"]) <= 0:
		return _no("no coin: no local day")
	var d: int = int(day["day"])
	if _minted(me, line, d):
		return _no("no coin: already fed today (line %d)" % line)
	var act: String = str(feed.get("act", "")).strip_edges()
	if act == "":
		act = str(feed.get("addon", "")).strip_edges()
	return _add_own(KIND_MINT, "", line, d, act)


## ONE COIN FOR A TAUGHT SKILL (Wallet.pay; D52, D51): this Hexy, the learner,
## pays `to`, the teacher (by its id), one coin, always one. `linked` names the
## Hexys linked in the mesh now, by their ids: with no link to `to` the
## payment is refused (coins live only inside the mesh). A learner with no
## coin is refused and nothing moves. {ok, id, entry, balance} | {ok: false, reason}.
func pay(to: String, skill: String, linked: Array) -> Dictionary:
	if to == "":
		return _no("no one to pay")
	if to == me:
		return _no("a Hexy cannot pay itself")
	if not linked.has(to):
		return _no("no link to %s: coins move only inside the mesh" % to.substr(0, 12))
	if skill.strip_edges() == "":
		return _no("a coin pays only for a taught skill: no skill named")
	var have: int = balance(me)
	if have < PRICE:
		return _no("no coin: %d coins, a skill costs one" % have)
	return _add_own(KIND_PAY, to, 0, 0, skill.strip_edges())


## (gd6) ONE COIN FOR A MOMENT TOGETHER (KIND_TOGETHER): {ok, id, entry, balance} | {ok: false, reason}.
func mint_together(to: String, moment: String, day: Dictionary) -> Dictionary:
	if not is_id(to) or to == me:
		return _no("no coin: no other Hexy named")
	if str(day.get("frame", "")) != "local_day" or not is_whole(day.get("day")) or int(day["day"]) <= 0:
		return _no("no coin: no local day")
	var act: String = "together " + moment.strip_edges()
	for id: String in _by_id:
		var e: Dictionary = _by_id[id]
		if String(e["kind"]) == KIND_TOGETHER and String(e["by"]) == me and String(e["to"]) == to and String(e["act"]) == act:
			return _no("no coin: that moment together was already paid")
	return _add_own(KIND_TOGETHER, to, 6, int(day["day"]), act)


func _minted(by: String, line: int, day: int) -> bool:
	for id: String in _by_id:
		var e: Dictionary = _by_id[id]
		if String(e["kind"]) == KIND_MINT and String(e["by"]) == by and int(e["line"]) == line and int(e["day"]) == day:
			return true
	return false


## The name its entries carry, cut to NAME_BYTES.
func _label() -> String:
	var s: String = name
	while s.to_utf8_buffer().size() > NAME_BYTES:
		s = s.substr(0, s.length() - 1)
	return s


func _add_own(kind: String, to: String, line: int, day: int, act: String) -> Dictionary:
	if me == "" or _key == null:
		return _no("this phone holds no key to sign with")
	if _fault != "":
		return _no("nothing moved: the wallet file could not be read (%s), and nothing is written over it" % _fault)
	_walk()
	var before: Dictionary = _effect.duplicate(true)
	var e: Dictionary = make_entry(kind, me, to, line, day, act, Clock.the().wall_ms(), select_parents(), _pk, _label())
	var why: String = shape_error(e)
	if why != "":
		return _no("nothing moved: %s" % why)
	if not sign_entry(e, _key):
		return _no("the engine could not sign the entry")
	why = shape_error(e)
	if why != "":
		return _no("nothing moved: %s" % why)
	var id: String = e["id"]
	_by_id[id] = e
	_dirty = true
	_walk()
	var eff: Dictionary = _effect[id]
	if not bool(eff["moves"]):
		_drop(id)
		return _no("no coin at that point of the web: %s" % String(eff["why"]))
	if path != "" and not save():
		_drop(id)
		return _no("the wallet was not written: nothing moved")
	_effects({"added": [id]}, before)
	entry_added.emit(id)
	return {"ok": true, "id": id, "entry": e.duplicate(true), "balance": balance(me)}


func _drop(id: String) -> void:
	_by_id.erase(id)
	_dirty = true


# -- kept on the phone ---------------------------------------------------------------

## Writes the web to `path` through SafeWrite. Never over a file that could
## not be read.
func save() -> bool:
	if path == "" or _fault != "":
		return false
	var written: bool = SafeWrite.write_json(path, {"v": VERSION, "entries": entries(), "waiting": [],
		"exchange_run": exchange_run, "exchange_seen": exchange_seen})
	if written:
		_pending_save = false
	return written


## Reads and validates the entire stored web before taking its union with
## memory. A damaged primary faults the wallet even when its backup is valid;
## the backup may be older than a spent payment. A valid older primary leaves
## memory-only entries pending save. {ok, loaded, pending_save} or
## {ok: false, reason, backup_available}.
func load_web() -> Dictionary:
	if path == "":
		return {"ok": false, "reason": "no path"}
	var read: Dictionary = _read_web(path)
	if not bool(read.get("ok", false)):
		if String(read.get("error", "")) == "not_found" and not FileAccess.file_exists(path + ".bak"):
			_fault = ""
			_pending_save = _pending_save or not _by_id.is_empty()
			return {"ok": true, "loaded": 0, "refused": [], "waiting": [], "used_backup": false,
				"pending_save": _pending_save}
		var backup: Dictionary = _read_web(path + ".bak")
		if not bool(backup.get("ok", false)):
			return _unreadable("the wallet could not be read: %s; backup: %s" % [read.get("error", ""), backup.get("error", "")])
		var damaged: Dictionary = _unreadable("the wallet could not be read: %s; a valid backup is available" % String(read.get("error", "")))
		damaged["backup_available"] = true
		damaged["loaded"] = 0
		return damaged
	var rows: Array = read["rows"]
	exchange_run = maxi(exchange_run, int(read.get("exchange_run", 0)))
	for peer: String in (read.get("exchange_seen", {}) as Dictionary):
		exchange_seen[peer] = maxi(int(exchange_seen.get(peer, 0)), int(read.exchange_seen[peer]))
	var on_disk: Dictionary = {}
	for row: Dictionary in rows:
		on_disk[String(row["id"])] = true
	var memory_only: bool = false
	for id: String in _by_id:
		if not on_disk.has(id):
			memory_only = true
			break
	_walk()
	var before: Dictionary = _effect.duplicate(true)
	var got: Dictionary = _take(rows)
	_fault = ""
	_pending_save = memory_only
	_effects(got, before)
	return {"ok": true, "loaded": (got["added"] as Array).size(), "refused": got["refused"], "waiting": got["waiting"],
		"used_backup": false, "pending_save": _pending_save}


## Validate a whole file in isolation before it can change the held web.
func _read_web(file: String) -> Dictionary:
	if not FileAccess.file_exists(file):
		return {"ok": false, "error": "not_found"}
	var f: FileAccess = FileAccess.open(file, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "open_failed"}
	var raw: String = f.get_as_text()
	f.close()
	var value: Variant = JSON.parse_string(raw)
	if not (value is Dictionary):
		return {"ok": false, "error": "invalid_json"}
	var doc: Dictionary = value
	if not is_whole(doc.get("v")) or int(doc["v"]) != VERSION or not (doc.get("entries") is Array) or not (doc.get("waiting") is Array):
		return {"ok": false, "error": "wrong wallet fields"}
	if not is_whole(doc.get("exchange_run", 0)) or int(doc.get("exchange_run", 0)) < 0:
		return {"ok": false, "error": "invalid exchange run"}
	if not doc.get("exchange_seen", {}) is Dictionary:
		return {"ok": false, "error": "invalid exchange seen"}
	for peer: String in (doc.get("exchange_seen", {}) as Dictionary):
		if not is_whole((doc.exchange_seen as Dictionary)[peer]) or int(doc.exchange_seen[peer]) < 0:
			return {"ok": false, "error": "invalid exchange seen"}
	var rows: Array = (doc["entries"] as Array).duplicate()
	rows.append_array(doc["waiting"] as Array)
	var held: Dictionary = _by_id
	var was_dirty: bool = _dirty
	_by_id = {}
	var checked: Dictionary = _take(rows)
	var valid: bool = bool(checked["ok"]) and int(checked["duplicates"]) == 0 and _by_id.size() == rows.size()
	_by_id = held
	_dirty = was_dirty
	if not valid:
		return {"ok": false, "error": "invalid wallet entry"}
	return {"ok": true, "rows": rows, "exchange_run": int(doc.get("exchange_run", 0)),
		"exchange_seen": doc.get("exchange_seen", {})}


## The file is there and cannot be read: the web held stays as it is, and
## nothing is written over the file until a load succeeds.
func _unreadable(reason: String) -> Dictionary:
	_fault = reason
	return _no("%s: the web held is kept, and nothing is written until the file is mended" % reason)
