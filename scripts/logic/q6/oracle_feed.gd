class_name OracleFeed
extends RefCounted

## N12 §6 — what the DOORS ORACLE row reads. Holds the last oracle result and a
## ring of the last RING surprises. The sheet reads this and nothing else.
##
## result: OracleSense.cast() output, optionally enriched by the caller with
##   surprise: float  (OracleTendency.surprise(prev, h), nats)
##   forecast: Array[{h, p}]  (OracleTendency.forecast(h, 3))

const KingWen = preload("res://scripts/logic/q6/king_wen.gd")

const RING: int = 40
const LINES: int = 6

signal changed()

var last: Dictionary = {}
var surprises := PackedFloat32Array()
var count: int = 0


func update(result: Dictionary) -> void:
	last = result.duplicate(true)
	count += 1
	if result.has("surprise"):
		surprises.append(float(result["surprise"]))
		if surprises.size() > RING:
			surprises = surprises.slice(surprises.size() - RING)
	changed.emit()


func has_result() -> bool:
	return not last.is_empty()


## Everything the row paints, as plain strings/arrays.
##   pill: "sense" · live: bool · glyph_line · glyph · number · name
##   leds: Array[bool] x6 (bottom line first) · forecast: Array[String] (top-3)
##   sparkline: PackedFloat32Array (<= 40, oldest first)
static func oracle_row_strings(feed: OracleFeed) -> Dictionary:
	var out := {"pill": "sense", "live": false, "glyph_line": "oracle: no cast yet",
		"glyph": "", "number": 0, "name": "", "leds": [false, false, false, false, false, false],
		"forecast": [] as Array[String], "sparkline": PackedFloat32Array()}
	if feed == null:
		return out
	out["sparkline"] = feed.surprises.duplicate()
	if not feed.has_result():
		return out
	var r: Dictionary = feed.last
	var h: int = int(r.get("h", r.get("lines", 0))) & 63
	var moving: int = int(r.get("moving", 0)) & 63
	var leds: Array = []
	var moved: PackedStringArray = PackedStringArray()
	for i in LINES:
		var on: bool = (moving >> i) & 1 == 1
		leds.append(on)
		if on:
			moved.append(str(i + 1))
	var mv: String = "no moving lines"
	if moved.size() == 1:
		mv = "line %s moving" % moved[0]
	elif moved.size() > 1:
		mv = "lines %s moving" % ",".join(moved)
	var parts: PackedStringArray = PackedStringArray([
		"%s %d %s" % [KingWen.glyph(h), KingWen.number(h), KingWen.name(h)], mv,
		"novelty %.2f" % float(r.get("novelty", 0.0))])
	if r.has("surprise"):
		parts.append("surprise %.1f" % float(r["surprise"]))
	if bool(r.get("thin", false)):
		parts.append("thin")
	var fc: Array[String] = []
	for f in (r.get("forecast", []) as Array):
		var fh: int = int(f.get("h", 0)) & 63
		fc.append("%s %d %s p %.2f" % [KingWen.glyph(fh), KingWen.number(fh), KingWen.name(fh),
			float(f.get("p", 0.0))])
	out["live"] = true
	out["glyph_line"] = " · ".join(parts)
	out["glyph"] = KingWen.glyph(h)
	out["number"] = KingWen.number(h)
	out["name"] = KingWen.name(h)
	out["leds"] = leds
	out["forecast"] = fc
	return out
