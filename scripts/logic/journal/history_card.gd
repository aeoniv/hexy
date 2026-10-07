extends RefCounted

## (hx1; B6/B8) THE HISTORY CARD: what one Hexy hands a Hexy linked directly,
## once per hour of link, after the wallet's entries (actions.gd). Small and
## whole: no levels, only figures.
##
##   {kind: KIND, v: VERSION, hexy: the sender's id, t: the UTC hour index
##    (wall ms / 3 600 000) of its latest hour, figures: 24 entries, the hours
##    t-23 .. t oldest first, each a 6-bit int (0..63, line 1 the low bit) or
##    null for an hour the sender holds no row of, periods: {day, figures: 12
##    entries, the day's periods as lived, each 0..63 or null}}
##
## THE CHECK (check()): the kind and version; the id is the SIGNED sender's
## (the fabric drops any envelope whose signature does not hold, so the src
## handed in is the key's; a card naming another Hexy is refused); the size
## bound (MAX_BYTES as JSON); the age bound (t no older than KEEP_HOURS and
## no more than one hour ahead of mine); every figure whole, 0..63 or null.
## Anything else is malformed: dropped with one log line, never kept.
##
## THE STORE: peer_histories.gd.

const SafeWriteScript := preload("res://scripts/logic/journal/safe_write.gd")
const ForecastScript := preload("res://scripts/logic/q6/oracle_forecast.gd")

const KIND := "hexy.history_card"
const VERSION := 1
const HOURS := 24
const PERIODS := 12
## Seven days of hours.
const KEEP_HOURS := 7 * 24
## A card as JSON: 24 + 12 figures, an id and a few keys fit well under this.
const MAX_BYTES := 1024
const MAX_ID := 128


## My card at UTC hour index `now_t` from a LinesHistory (levels_at, read at my
## local hour index `local_t`, -1: same as now_t) and the tick's periods
## ({day, present, lived}); {} when there is no id or no hour.
static func make(my_id: String, now_t: int, history: Object, periods: Variant, local_t: int = -1) -> Dictionary:
	if local_t < 0:
		local_t = now_t
	if my_id == "" or now_t < HOURS or local_t < HOURS or history == null:
		return {}
	var figures: Array = []
	for t in range(local_t - HOURS + 1, local_t + 1):
		var levels: Array = history.levels_at(t / HOURS, t % HOURS)
		figures.append(null if levels.is_empty() else ForecastScript.figure(levels))
	var p: Dictionary = {"day": null, "figures": []}
	if periods is Dictionary and (periods.get("day") is int or periods.get("day") is float):
		p.day = int(periods.day)
	var lived: Array = periods.get("lived", []) if periods is Dictionary else []
	for k in range(PERIODS):
		var row: Variant = lived[k] if k < lived.size() else null
		var f: Variant = row.get("figure") if row is Dictionary else null
		p.figures.append(int(f) & 63 if (f is int or f is float) else null)
	return {"kind": KIND, "v": VERSION, "hexy": my_id, "t": now_t, "figures": figures, "periods": p}


## True when this value says it is a history card (then check() decides).
static func is_card(value: Variant) -> bool:
	return value is Dictionary and String((value as Dictionary).get("kind", "")) == KIND


## "" when the card holds; else why it is dropped. `signer`: the signed src it
## came from; `now_t`: my hour index.
static func check(card: Variant, signer: String, now_t: int) -> String:
	if not (card is Dictionary):
		return "not a card"
	var c: Dictionary = card
	if String(c.get("kind", "")) != KIND or not _whole(c.get("v")) or int(c.v) != VERSION:
		return "another kind or version"
	if JSON.stringify(c).to_utf8_buffer().size() > MAX_BYTES:
		return "too big"
	var id: Variant = c.get("hexy")
	if not (id is String) or id == "" or String(id).length() > MAX_ID:
		return "no id"
	if signer == "" or id != signer:
		return "the id is not the signer's"
	if not _whole(c.get("t")) or int(c.t) < 0:
		return "no hour"
	if int(c.t) < now_t - KEEP_HOURS or int(c.t) > now_t + 1:
		return "too old or ahead"
	if not _figures(c.get("figures"), HOURS):
		return "figures malformed"
	var p: Variant = c.get("periods")
	if not (p is Dictionary) or not (p.get("day") == null or _whole(p.get("day"))) or not _figures(p.get("figures"), PERIODS):
		return "periods malformed"
	if c.size() != 6:
		return "unknown keys"
	return ""


## The card as kept: JSON floats back to ints.
static func clean(c: Dictionary) -> Dictionary:
	var figures: Array = []
	for f: Variant in c.figures:
		figures.append(null if f == null else int(f))
	var pf: Array = []
	for f: Variant in c.periods.figures:
		pf.append(null if f == null else int(f))
	return {"kind": KIND, "v": VERSION, "hexy": String(c.hexy), "t": int(c.t), "figures": figures,
		"periods": {"day": null if c.periods.day == null else int(c.periods.day), "figures": pf}}


static func _whole(v: Variant) -> bool:
	return v is int or (v is float and is_finite(float(v)) and float(v) == floorf(float(v)) and absf(float(v)) < 9.0e15)


static func _figures(a: Variant, n: int) -> bool:
	if not (a is Array) or (a as Array).size() != n:
		return false
	for f: Variant in a:
		if f != null and (not _whole(f) or int(f) < 0 or int(f) > 63):
			return false
	return true
