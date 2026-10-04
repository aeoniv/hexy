extends RefCounted
## THE BRAIN FACADE the ring calls: feel. One step = one beat of the real
## Character (scripts/logic/brain/character.gd), exactly the frozen app's
## _on_tick: `bus_tick(now_ms)` -- the six needs decay (half-life) and couple
## (FlyConductance), the fly brain (connectome tier with the pack, the sketch
## circuits without it) spends what it was handed -- then the readout:
##   needs[6]  the six fills, 0..1, line 1 (body) first
##   X         Character.lines(): need_i >= 0.5 -> line i (bit i - 1)
##   k         Character.changing_line(now): the line nearest 0.5 strictly
##             inside CHANGING_BAND (0.15), 0 = none
##   moving    every line strictly inside the band, as a six-bit mask (the
##             glossary's "moving lines"; becoming = X ^ moving)
##   fed[6]    Character.fed(i): a real feed or act touched need i since
##             launch. All false means the needs are still the seed fills
##             [0.6 x5, 0.0], and a k read from them comes from the seed alone.
##   heading_rad  (B3) the brain's own heading, the central complex's bump
##             (Character.get_fly_state().heading_rad), read raw: whether it
##             is a heading in the world is the shell's to say (only while a
##             compass bearing reaches the brain; else absent)
## (B3) sample.halteres, when the shell hands it, is every motion frame since
## the last beat, each with its compass bearing: Character.bus_tick lives each
## over its own interval (D32: motion and compass feed the brain every tick).
##
## The Character is HANDED IN (the shell builds it through HexyStore, as the
## frozen app did: store.get_character()). With none, nothing is inferred:
## needs are six nulls and X, k and moving are null (absent, never 0). Nothing here persists the needs: the
## frozen product never saved them (Character.to_dict had no product caller),
## so each launch starts from Character's own initial fills.

const CharacterScript = preload("res://scripts/logic/brain/character.gd")

var character: Object = null


func _init(p_character: Object = null) -> void:
	character = p_character


## (s7) contracts.json Brain.feed(line, strength, source, now_ms): need
## `line` restored by `strength` -- Character.feed, the one write path. Called
## by the shell only for a restoration the journal has committed (a sensed
## act). {ok, reason}: refused for no Character, a line outside 1..6, a
## strength <= 0, or the connection line from a source that is not
## "attested" (Character's own rule: only another body says so).
func feed(line: int, strength: float, source: String, now_ms: int) -> Dictionary:
	if character == null:
		return {"ok": false, "reason": "no character"}
	var why: Array = []
	var on_refused: Callable = func(w: String) -> void: why.append(w)
	character.refused.connect(on_refused)
	character.feed(line, strength, source, now_ms)
	character.refused.disconnect(on_refused)
	if not why.is_empty():
		return {"ok": false, "reason": String(why[0])}
	return {"ok": true, "reason": "fed", "need": float(character.get_fullness(line - 1))}


func step(sample: Dictionary, dt: float = -1.0) -> Dictionary:
	var now_ms: Variant = sample.get("time_ms")
	if character == null or not (now_ms is int):
		return {"time_ms": now_ms, "needs": [null, null, null, null, null, null],
			"moving": null, "k": null, "X": null, "tier": null, "heading_rad": null,
			"fed": [null, null, null, null, null, null]}
	character.bus_tick(int(now_ms), dt, sample.get("halteres", []) as Array if sample.get("halteres") is Array else [])
	var needs: Array = []
	var fed: Array = []
	var moving: int = 0
	for i in range(CharacterScript.NEED_COUNT):
		var f: float = float(character.get_fullness(i))
		needs.append(f)
		fed.append(bool(character.fed(i)))
		if absf(f - CharacterScript.OPEN_THRESHOLD) < CharacterScript.CHANGING_BAND:
			moving |= 1 << i
	return {
		"time_ms": now_ms,
		"needs": needs,
		"fed": fed,
		"X": int(character.lines()),
		"k": int(character.changing_line(int(now_ms))),
		"moving": moving,
		"tier": String(character.ffbrain_tier()),
		"heading_rad": float(character.get_fly_state().get("heading_rad", 0.0)),
	}
