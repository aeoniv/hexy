extends RefCounted

## (hx1) THE RECEIVED HISTORIES: history cards (history_card.gd) other Hexys
## sent, kept per Hexy under user:// in one file through SafeWrite. Hours are
## UTC hour indexes. A card older than seven days (Card.KEEP_HOURS) is
## dropped, oldest first; at most MAX_PEERS Hexys are kept (the least recently
## heard goes); the view shows only Hexys heard within SHOW_HOURS. A card read
## back that fails the check is left out. take() only marks the store changed
## (a replayed card changes nothing); flush() writes it, once a tick.

const Card := preload("res://scripts/logic/journal/history_card.gd")
const MAX_PEERS := 32
const SHOW_HOURS := 24

var path: String
var _cards: Dictionary = {}   # hexy id -> {t -> card}
var _heard: Dictionary = {}   # hexy id -> [UTC hour last heard, order heard]
var _order: int = 0
var _dirty: bool = false


func _init(p: String) -> void:
	path = p
	var got: Dictionary = Card.SafeWriteScript.read_json(path)
	var data: Variant = got.get("value") if bool(got.get("ok", false)) else null
	if not (data is Dictionary and String(data.get("kind", "")) == Card.KIND + ".store" and data.get("cards") is Array):
		return
	var heard: Variant = data.get("heard", {})
	for c: Variant in data.cards:
		if c is Dictionary and Card.check(c, String(c.get("hexy", "")), int(c.get("t", -1)) if Card._whole(c.get("t")) else -1) == "":
			var k: Dictionary = Card.clean(c)
			var per: Dictionary = _cards.get(k.hexy, {})
			per[k.t] = k
			_cards[k.hexy] = per
	for id: Variant in _cards:
		var h: Variant = heard.get(id) if heard is Dictionary else null
		var at: int = int(h[0]) if h is Array and h.size() == 2 and Card._whole(h[0]) else int(_cards[id].keys().max())
		var n: int = int(h[1]) if h is Array and h.size() == 2 and Card._whole(h[1]) else 0
		_heard[id] = [at, n]
		_order = maxi(_order, n + 1)


## Keeps a checked card heard at UTC hour `now_t` (an hour received again
## replaces it), drops what is too old and the least recently heard past
## MAX_PEERS. Marks the store changed only when something did. True when kept.
func take(card: Dictionary, now_t: int) -> bool:
	var k: Dictionary = Card.clean(card)
	var per: Dictionary = _cards.get(k.hexy, {})
	if per.get(k.t) != k:
		per[k.t] = k
		_dirty = true
	_cards[k.hexy] = per
	var was: Variant = _heard.get(k.hexy)
	if not (was is Array) or int(was[0]) != now_t:
		_heard[k.hexy] = [now_t, _order]
		_order += 1
		_dirty = true
	drop_old(now_t)
	return _cards.has(k.hexy)


## Drops every card older than Card.KEEP_HOURS, oldest first; a Hexy with none
## left is forgotten; past MAX_PEERS the least recently heard go. Returns how
## many cards were dropped.
func drop_old(now_t: int) -> int:
	var n: int = 0
	for id: Variant in _cards.keys():
		var per: Dictionary = _cards[id]
		var ts: Array = per.keys()
		ts.sort()
		for t: Variant in ts:
			if int(t) < now_t - Card.KEEP_HOURS:
				per.erase(t)
				n += 1
		if per.is_empty():
			_forget(id)
	while _cards.size() > MAX_PEERS:
		var least: Variant = null
		for id: Variant in _cards:
			if least == null or _before(_heard[id], _heard[least]):
				least = id
		n += (_cards[least] as Dictionary).size()
		_forget(least)
	if n > 0:
		_dirty = true
	return n


func _forget(id: Variant) -> void:
	_cards.erase(id)
	_heard.erase(id)


static func _before(a: Array, b: Array) -> bool:
	return int(a[0]) < int(b[0]) or (int(a[0]) == int(b[0]) and int(a[1]) < int(b[1]))


func ids() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray(_cards.keys())
	out.sort()
	return out


## A Hexy's cards, oldest first.
func cards(id: String) -> Array:
	var per: Dictionary = _cards.get(id, {})
	var ts: Array = per.keys()
	ts.sort()
	var out: Array = []
	for t: Variant in ts:
		out.append((per[t] as Dictionary).duplicate(true))
	return out


## The UTC hour a Hexy was last heard; -1 never.
func heard_at(id: String) -> int:
	return int(_heard[id][0]) if _heard.has(id) else -1


## The tick's key: {count, peers: [{hexy, t, figure}]}, only Hexys heard within
## SHOW_HOURS of `now_t`; the latest card's latest hour each (figure null when
## that hour is a hole), ids sorted. Drops what is too old first.
func view(now_t: int) -> Dictionary:
	drop_old(now_t)
	var peers: Array = []
	for id: String in ids():
		if heard_at(id) < now_t - SHOW_HOURS:
			continue
		var last: Dictionary = cards(id).back()
		peers.append({"hexy": id, "t": last.t, "figure": last.figures[Card.HOURS - 1]})
	return {"count": peers.size(), "peers": peers}


## Writes the store when something changed since the last write. True when
## nothing was pending or the write held.
func flush() -> bool:
	if not _dirty:
		return true
	if save():
		_dirty = false
		return true
	return false


func dirty() -> bool:
	return _dirty


func save() -> bool:
	var all: Array = []
	for id: String in ids():
		all.append_array(cards(id))
	return Card.SafeWriteScript.write_json(path, {"kind": Card.KIND + ".store", "v": Card.VERSION,
		"cards": all, "heard": _heard})
