extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## (lg1) THE ADD-ON HANDSHAKE, "agree". Two halves of one add-on between two
## Hexys linked directly: MINE is an add-on attached here (its sha256), THEIRS
## is the same sha256 read from that peer's addon_offer (a Hexy offers only what
## it has attached, addon_host.gd shareable()). When both halves are on, this
## side sends ONE addon_agree {hash, id} to that peer; when it hears the peer's
## addon_agree for a hash it also has on, both sides have said it and the pair
## is AGREED -- each side learns it from the other's message, never from its
## own guess. A half going off (detached here, or the peer unlinked) forgets
## the pair, and turning on again agrees again.
##
## Pure: no mesh, no clock, no node. The caller (the add-on share, on its one
## send road through Clean) hands in what it hears and sends the rows this
## returns: {send: [{to, msg}], learned: [{peer, hash, id}]}. The message is
## one new kind on the same wire as addon_offer / addon_want / addon_chunk.

const CleanScript = preload("res://scripts/logic/mesh/clean.gd")

const KIND: String = Spine.RADIO.addon_agree

## hash -> id, the add-ons attached here.
var _mine: Dictionary = {}
## peer -> {hash: id}, read from that peer's offers (or its agree).
var _theirs: Dictionary = {}
## peer -> {hash: true}, agree sent to that peer.
var _sent: Dictionary = {}
## peer -> {hash: true}, the peer's agree heard.
var _heard: Dictionary = {}


static func message(h: String, id: String) -> Dictionary:
	return {"m": KIND, KIND: {"hash": h, "id": id}}


## The add-ons on here now: [{hash, id}]. Replaces the last set.
func set_mine(on: Array) -> Dictionary:
	_mine.clear()
	for row: Variant in on:
		if row is Dictionary and String((row as Dictionary).get("hash", "")) != "":
			_mine[String(row.hash)] = String((row as Dictionary).get("id", ""))
	for table: Dictionary in [_sent, _heard]:
		for peer: String in table:
			for h: String in (table[peer] as Dictionary).keys():
				if not _mine.has(h):
					(table[peer] as Dictionary).erase(h)
	return _agree_rows()


## A peer's addon_offer (the wire body {hash, name, ...}) was heard.
func offer_heard(peer: String, body: Variant) -> Dictionary:
	if peer == "" or not (body is Dictionary):
		return _result()
	var h: String = String((body as Dictionary).get("hash", ""))
	if h == "":
		return _result()
	if not _theirs.has(peer):
		_theirs[peer] = {}
	_theirs[peer][h] = String((body as Dictionary).get("name", "")).get_basename()
	return _agree_rows()


## The Hexys linked directly now: every pair with a peer gone is forgotten.
func set_linked(peers: Array) -> void:
	for table: Dictionary in [_theirs, _sent, _heard]:
		for p: String in table.keys():
			if not peers.has(p):
				table.erase(p)


## A peer's message heard: answers only addon_agree. Learned when the hash is on
## here too; an agree for an add-on not on here is ignored (one half is off).
func heard(peer: String, msg: Variant) -> Dictionary:
	var out: Dictionary = _result()
	if peer == "" or not (msg is Dictionary) or String((msg as Dictionary).get("m", "")) != KIND:
		return out
	var body: Variant = (msg as Dictionary).get(KIND)
	if not (body is Dictionary):
		return out
	var h: String = String((body as Dictionary).get("hash", ""))
	if h == "" or not _mine.has(h):
		return out
	# Their agree says their half is on: it counts as their offer too.
	if not _theirs.has(peer):
		_theirs[peer] = {}
	_theirs[peer][h] = _mine[h]
	var was: bool = agreed(peer, h)
	if not _heard.has(peer):
		_heard[peer] = {}
	_heard[peer][h] = true
	out = _agree_rows()
	if not was and agreed(peer, h):
		(out.learned as Array).append({"peer": peer, "hash": h, "id": _mine[h]})
	return out


## Both halves on and both agrees said.
func agreed(peer: String, h: String) -> bool:
	return _mine.has(h) and (_theirs.get(peer, {}) as Dictionary).has(h) \
		and (_sent.get(peer, {}) as Dictionary).has(h) and (_heard.get(peer, {}) as Dictionary).has(h)


## [{peer, hash, id}] of every agreed pair, sorted.
func pairs() -> Array:
	var out: Array = []
	for peer: String in _heard:
		for h: String in _heard[peer]:
			if agreed(peer, h):
				out.append({"peer": peer, "hash": h, "id": _mine[h]})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.peer) + String(a.hash) < String(b.peer) + String(b.hash))
	return out


func _agree_rows() -> Dictionary:
	var out: Dictionary = _result()
	for peer: String in _theirs:
		for h: String in _theirs[peer]:
			if _mine.has(h) and not (_sent.get(peer, {}) as Dictionary).has(h):
				var msg: Dictionary = message(h, String(_mine[h]))
				if CleanScript.refusal(msg, peer) != "":
					continue
				if not _sent.has(peer):
					_sent[peer] = {}
				_sent[peer][h] = true
				(out.send as Array).append({"to": peer, "msg": msg})
	return out


static func _result() -> Dictionary:
	return {"send": [], "learned": []}
