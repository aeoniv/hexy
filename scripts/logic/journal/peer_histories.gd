extends RefCounted


## (hx1; B6/B8) THE RECEIVED HISTORIES: history cards (history_card.gd) other
## Hexys sent, kept per Hexy under user:// in one file through SafeWrite. A
## card older than seven days (Card.KEEP_HOURS) is dropped, oldest first; a
## card read back that fails the check is left out.

const Card := preload("res://scripts/logic/journal/history_card.gd")

var path: String
var _cards: Dictionary = {}   # hexy id -> {t -> card}


func _init(p: String) -> void:
	path = p
	var got: Dictionary = Card.SafeWriteScript.read_json(path)
	var data: Variant = got.get("value") if bool(got.get("ok", false)) else null
	if data is Dictionary and String(data.get("kind", "")) == Card.KIND + ".store" and data.get("cards") is Array:
		for c: Variant in data.cards:
			if c is Dictionary and Card.check(c, String(c.get("hexy", "")), int(c.get("t", -1)) if Card._whole(c.get("t")) else -1) == "":
				var k: Dictionary = Card.clean(c)
				var per: Dictionary = _cards.get(k.hexy, {})
				per[k.t] = k
				_cards[k.hexy] = per


## Keeps a checked card (an hour received again replaces it), drops what is
## older than Card.KEEP_HOURS before `now_t`, saves. False when not on disk.
func take(card: Dictionary, now_t: int) -> bool:
	var k: Dictionary = Card.clean(card)
	var per: Dictionary = _cards.get(k.hexy, {})
	per[k.t] = k
	_cards[k.hexy] = per
	drop_old(now_t)
	return save()


## Drops every card older than Card.KEEP_HOURS, oldest first; a Hexy with none
## left is forgotten. Returns how many were dropped.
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
			_cards.erase(id)
	return n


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


## The tick's key: {count, peers: [{hexy, t, figure}]}, the latest card's
## latest hour per Hexy (figure null when that hour is a hole), ids sorted.
## Drops the cards too old at `now_t` first (saved when any went).
func view(now_t: int) -> Dictionary:
	if drop_old(now_t) > 0:
		save()
	var peers: Array = []
	for id: String in ids():
		var last: Dictionary = cards(id).back()
		peers.append({"hexy": id, "t": last.t, "figure": last.figures[Card.HOURS - 1]})
	return {"count": peers.size(), "peers": peers}


func save() -> bool:
	var all: Array = []
	for id: String in ids():
		all.append_array(cards(id))
	return Card.SafeWriteScript.write_json(path, {"kind": Card.KIND + ".store", "v": Card.VERSION, "cards": all})
