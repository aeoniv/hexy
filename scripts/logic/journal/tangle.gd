extends RefCounted
## THE WALLET'S WEB OF SIGNED ENTRIES (step B10; the owner's words D49 to D52;
## contracts.json Wallet.append, Wallet.mint, Wallet.pay, Wallet.merge,
## Wallet.balance). Ported from the first prototype's web: ix64-hexy
## scripts/net/tangle.gd (two parents from the newest tips, lines 381 to 395;
## merge as a union by id, lines 281 to 286) and the receipt half of
## scripts/net/ledger.gd (the id a SHA-256 of the entry, lines 229 and 279 to
## 287; RSA-2048 signatures, lines 97 and 535 to 537). The key that signs is
## handed in (scripts/logic/mesh/ledger.gd keeps it, one per install); the
## Hexy that signs is named by its fabric id (scripts/logic/mesh/identity.gd),
## never by a second id.
##
## AN ENTRY is one mint or one payment of one coin:
##   v     format version (1)
##   kind  "mint": a sensed act, one coin to `by` | "pay": one coin from `by` to `to`
##   by    the Hexy that made and signed it (its fabric id)
##   to    the Hexy paid; "" for a mint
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
##
## TAKEN OR REFUSED ALOUD. An entry comes in through merge() (append() is
## merge of one): it is refused, with the reason (the `refused` signal, the
## result and refusals()), when it is not an entry, moves other than one coin,
## names no line or no skill, has a bad id, a bad signature, an unknown parent,
## or is signed in this phone's name with another key. Parents come first
## whatever order a batch arrives in. A payment the payer cannot cover is
## refused at the tap (pay()); one that comes from another phone is kept and
## moves nothing (below), because whether it is covered depends on entries
## this phone may not hold yet.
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
## THE KEY RULE: a Hexy's entries answer to the key of its first entry in the
## walk; an entry in its name under another key moves nothing. (Open: how a
## Hexy's key is first learned; contracts.json mesh "open keys". A forger whose
## entry walks before the real Hexy's first entry would hold that name here;
## this phone's own name is guarded at intake.)
##
## CHANGED FROM THE FIRST PROTOTYPE: nothing is given at install (it gave 9,
## ledger.gd lines 56 and 113); a payer with no coin is refused (it paid from
## 0, lines 438 to 448); balances are walked in one order, not folded from 9
## each with a floor (tangle.gd lines 411 to 424); the id is the whole SHA-256
## (it kept 128 bits, ledger.gd line 72); the canonical spelling gives each
## field its length (it joined fields with nothing between, lines 281 to 287,
## so two different receipts could share one); every entry carries its
## signer's key, so every phone checks every entry (synced receipts could not
## be checked there, tangle.gd rule 2); parents must be held (they were never
## checked); and nothing is evicted (a cap of 512 evicted the oldest, lines 460
## to 494, and a coin must not vanish with its entry).

const SafeWrite := preload("res://scripts/logic/journal/safe_write.gd")

## An entry was refused: why, in words.
signal refused(reason: String)
## An entry moves nothing in the walk (kept in the web): which, and why.
signal voided(id: String, reason: String)

const VERSION := 1
const KIND_MINT := "mint"
const KIND_PAY := "pay"
## One coin per entry: a mint is one coin, a taught skill always costs one.
const COIN := 1
const PRICE := 1
const LINES := 6
## RSA-2048: a signature is 256 bytes.
const SIG_BYTES := 256
const KEEP_REFUSALS := 32
const PEM_PUBLIC_HEAD := "-----BEGIN PUBLIC KEY-----"
const PEM_PUBLIC_TAIL := "-----END PUBLIC KEY-----"
const FIELDS: PackedStringArray = ["v", "kind", "by", "to", "n", "line", "day", "act", "t", "p", "pk", "id", "sg"]

## This Hexy's fabric id ("" for a web that only reads).
var me: String = ""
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
## fabric id -> coins
var _bal: Dictionary = {}
var _refusals: Array[String] = []


## `key` is this phone's private key (scripts/logic/mesh/ledger.gd), null for
## a web that only reads and merges. Nothing is read from disk here: a fresh
## web holds nothing (nothing is given at install); load_web() reads `path`.
func _init(p_me: String = "", p_key: CryptoKey = null, p_path: String = "") -> void:
	me = p_me
	_key = p_key
	_pk = public_of(p_key)
	path = p_path


# -- the entry: its spelling, its id, its signature -----------------------------

## The public half of a key, as compact base64 DER (PEM armour stripped).
static func public_of(key: CryptoKey) -> String:
	if key == null:
		return ""
	return strip_pem(key.save_to_string(true))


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
## in one order, numbers as integers (a JSON round trip turns them to floats).
static func canonical(e: Dictionary) -> String:
	var p: Array[String] = parents_of_entry(e)
	return "|".join(PackedStringArray([
		"hexy-wallet-v%d" % int(e.get("v", 0)),
		_field(str(e.get("kind", ""))), _field(str(e.get("by", ""))), _field(str(e.get("to", ""))),
		str(int(e.get("n", 0))), str(int(e.get("line", 0))), str(int(e.get("day", 0))),
		_field(str(e.get("act", ""))), str(int(e.get("t", 0))),
		_field(p[0]), _field(p[1]), _field(str(e.get("pk", ""))),
	]))


static func entry_id(e: Dictionary) -> String:
	return sha256_hex(canonical(e))


## An unsigned entry (no id, no signature): sign_entry() finishes it.
static func make_entry(kind: String, by: String, to: String, line: int, day: int,
		act: String, t_ms: int, parents: Array, pk: String) -> Dictionary:
	var e: Dictionary = {"v": VERSION, "kind": kind, "by": by, "to": to, "n": COIN,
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
	var e: Dictionary = v
	for k in ["kind", "by", "to", "act", "pk", "id", "sg"]:
		if not (e.get(k) is String):
			return "no %s" % k
	for k in ["v", "n", "line", "day", "t"]:
		var n: Variant = e.get(k)
		if not (n is int or n is float):
			return "no %s" % k
	if int(e["v"]) != VERSION:
		return "format %d is not this wallet's" % int(e["v"])
	var p: Variant = e.get("p")
	if not (p is Array) or (p as Array).size() != 2 or not ((p as Array)[0] is String) or not ((p as Array)[1] is String):
		return "an entry names two parents"
	if String((p as Array)[0]) != "" and String((p as Array)[0]) == String((p as Array)[1]):
		return "the same parent twice"
	if String(e["by"]) == "":
		return "no Hexy signed it"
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
			if String(e["to"]) == String(e["by"]):
				return "a Hexy cannot pay itself"
			if int(e["line"]) != 0 or int(e["day"]) != 0:
				return "a payment names no line and no day"
			if String(e["act"]).strip_edges() == "":
				return "a coin pays only for a taught skill: no skill named"
		_:
			return "a coin is only minted or paid, never '%s'" % String(e["kind"])
	return ""


## The entry as this web keeps it: its fields only, numbers as integers,
## parents sorted (a JSON round trip or another key order changes nothing).
static func coerce(e: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: String in FIELDS:
		out[k] = e.get(k)
	for k in ["v", "n", "line", "day", "t"]:
		out[k] = int(out[k])
	for k in ["kind", "by", "to", "act", "pk", "id", "sg"]:
		out[k] = str(out[k])
	out["p"] = parents_of_entry(e)
	return out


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


## Of the ids offered, the ones this web lacks, in the order offered.
func lacking(offered: Array) -> Array[String]:
	var out: Array[String] = []
	for v: Variant in offered:
		var id: String = str(v)
		if id == "" or _by_id.has(id) or out.has(id):
			continue
		out.append(id)
	return out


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
	var waiting: Dictionary = {}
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
		waiting[id] = n
		if n == 0:
			ready.append(id)
	ready.sort_custom(_walk_before)
	var keys: Dictionary = {}
	var minted: Dictionary = {}
	while not ready.is_empty():
		var id: String = ready.pop_front()
		_order.append(id)
		_effect[id] = _apply(_by_id[id], keys, minted)
		for c: Variant in children.get(id, []):
			var cid: String = String(c)
			waiting[cid] = int(waiting[cid]) - 1
			if int(waiting[cid]) == 0:
				ready.insert(ready.bsearch_custom(cid, _walk_before), cid)
	_dirty = false


func _apply(e: Dictionary, keys: Dictionary, minted: Dictionary) -> Dictionary:
	var by: String = e["by"]
	if not keys.has(by):
		keys[by] = e["pk"]
	elif String(keys[by]) != String(e["pk"]):
		return {"moves": false, "why": "signed with another key than %s's first entry" % by}
	if String(e["kind"]) == KIND_MINT:
		var k: String = "%s|%d|%d" % [by, int(e["line"]), int(e["day"])]
		if minted.has(k):
			return {"moves": false, "why": "line %d was already minted on that day" % int(e["line"])}
		minted[k] = true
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
## (shape, id, signature, this phone's name), then taken once both its parents
## are held, whatever order the batch came in; what is still missing a parent
## at the end is refused. Saved when `path` is set and something was added.
## {ok (nothing refused), added: [ids], duplicates, refused: [{id, why}],
##  void: [{id, why}] (added and moving nothing), changed: [{id, moves, why}]
##  (entries held before whose effect the new ones changed), saved}
func merge(entries_in: Array) -> Dictionary:
	var got: Dictionary = _take(entries_in)
	got["saved"] = false
	if not (got["added"] as Array).is_empty() and path != "":
		got["saved"] = save()
	return got


func _take(entries_in: Array) -> Dictionary:
	_walk()
	var before: Dictionary = _effect.duplicate(true)
	var added: Array[String] = []
	var refused_out: Array = []
	var dup: int = 0
	var waiting: Array[Dictionary] = []
	for v: Variant in entries_in:
		var why: String = shape_error(v)
		if why != "":
			refused_out.append(_refuse(_id_hint(v), why))
			continue
		var e: Dictionary = coerce(v as Dictionary)
		why = _alone_error(e)
		if why != "":
			refused_out.append(_refuse(String(e["id"]), why))
			continue
		if _by_id.has(String(e["id"])):
			dup += 1
			continue
		waiting.append(e)
	# Parents first, whatever order the entries came in.
	var progress: bool = true
	while progress and not waiting.is_empty():
		progress = false
		var still: Array[Dictionary] = []
		for e: Dictionary in waiting:
			var id: String = e["id"]
			if _by_id.has(id):
				dup += 1
				continue
			if _parents_held(e):
				_by_id[id] = e
				added.append(id)
				progress = true
			else:
				still.append(e)
		waiting = still
	for e: Dictionary in waiting:
		refused_out.append(_refuse(String(e["id"]), "unknown parent: %s" % _missing_parent(e)))
	if not added.is_empty():
		_dirty = true
	_walk()
	var voided_out: Array = []
	for id: String in added:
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
			if not bool(now["moves"]):
				voided.emit(id, String(now["why"]))
	return {"ok": refused_out.is_empty(), "added": added, "duplicates": dup,
		"refused": refused_out, "void": voided_out, "changed": changed}


## Shape aside, what refuses this entry by itself; "" when nothing.
func _alone_error(e: Dictionary) -> String:
	if entry_id(e) != String(e["id"]):
		return "bad id: its content is another entry"
	if not signature_holds(e):
		return "bad signature"
	if me != "" and _pk != "" and String(e["by"]) == me and String(e["pk"]) != _pk:
		return "signed in this Hexy's name with another key"
	return ""


func _parents_held(e: Dictionary) -> bool:
	for p: String in e["p"]:
		if p != "" and not _by_id.has(p):
			return false
	return true


func _missing_parent(e: Dictionary) -> String:
	for p: String in e["p"]:
		if p != "" and not _by_id.has(p):
			return p
	return ""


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
	var line: int = int(feed.get("line", 0))
	if line < 1 or line > LINES:
		return _no("no coin: no such line: %d" % line)
	if str(day.get("frame", "")) != "local_day" or not (day.get("day") is int or day.get("day") is float) or int(day["day"]) <= 0:
		return _no("no coin: no local day")
	var d: int = int(day["day"])
	if _minted(me, line, d):
		return _no("no coin: already fed today (line %d)" % line)
	var act: String = str(feed.get("act", "")).strip_edges()
	if act == "":
		act = str(feed.get("addon", "")).strip_edges()
	return _add_own(KIND_MINT, "", line, d, act)


## ONE COIN FOR A TAUGHT SKILL (Wallet.pay; D52, D51): this Hexy, the learner,
## pays `to`, the teacher, one coin, always one. `linked` names the Hexys
## linked in the mesh now: with no link to `to` the payment is refused (coins
## live only inside the mesh). A learner with no coin is refused and nothing
## moves. {ok, id, entry, balance} | {ok: false, reason}.
func pay(to: String, skill: String, linked: Array) -> Dictionary:
	if to == "":
		return _no("no one to pay")
	if to == me:
		return _no("a Hexy cannot pay itself")
	if not linked.has(to):
		return _no("no link to %s: coins move only inside the mesh" % to)
	if skill.strip_edges() == "":
		return _no("a coin pays only for a taught skill: no skill named")
	var have: int = balance(me)
	if have < PRICE:
		return _no("no coin: %d coins, a skill costs one" % have)
	return _add_own(KIND_PAY, to, 0, 0, skill.strip_edges())


func _minted(by: String, line: int, day: int) -> bool:
	for id: String in _by_id:
		var e: Dictionary = _by_id[id]
		if String(e["kind"]) == KIND_MINT and String(e["by"]) == by and int(e["line"]) == line and int(e["day"]) == day:
			return true
	return false


func _add_own(kind: String, to: String, line: int, day: int, act: String) -> Dictionary:
	if me == "" or _key == null:
		return _no("this phone holds no key to sign with")
	var e: Dictionary = make_entry(kind, me, to, line, day, act, Clock.the().wall_ms(), select_parents(), _pk)
	if not sign_entry(e, _key):
		return _no("the engine could not sign the entry")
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
	return {"ok": true, "id": id, "entry": e.duplicate(true), "balance": balance(me)}


func _drop(id: String) -> void:
	_by_id.erase(id)
	_dirty = true


# -- kept on the phone ---------------------------------------------------------------

## Writes the web to `path` through SafeWrite, entries in the walk's order.
func save() -> bool:
	if path == "":
		return false
	return SafeWrite.write_json(path, {"v": VERSION, "entries": entries()})


## Reads the web at `path` (an absent file is a fresh install: nothing). Each
## entry is checked again as it comes in, as from any phone.
## {ok, loaded, refused: [{id, why}]} | {ok: false, reason}.
func load_web() -> Dictionary:
	_by_id.clear()
	_dirty = true
	if path == "":
		return {"ok": false, "reason": "no path"}
	var read: Dictionary = SafeWrite.read_json(path)
	if not bool(read.get("ok", false)):
		if String(read.get("error", "")) == "not_found":
			return {"ok": true, "loaded": 0, "refused": []}
		return _no("the wallet could not be read: %s" % String(read.get("error", "")))
	var value: Variant = read.get("value")
	if not (value is Dictionary) or not ((value as Dictionary).get("entries") is Array):
		return _no("the wallet file holds no entries")
	var got: Dictionary = _take((value as Dictionary)["entries"])
	return {"ok": true, "loaded": (got["added"] as Array).size(), "refused": got["refused"]}
