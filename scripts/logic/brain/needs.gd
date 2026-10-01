class_name Needs
extends RefCounted

## NEED METERS (N15 §1, HEXY.md "Needs"). Pure, static, no Nodes, no signals.
##
## The creature wants; qwen says so through a card. A need is a METER READING
## (law: the fly decides — never a verdict), read from plain data so the tests
## need no scene. Each need carries the door it speaks through, the card type
## qwen should answer with, and the journey stage it belongs to (N15 §5).
##
## ctx keys (all optional, defaults below):
##   skills             Array of {id, name, last_scored_days: float, confirmed: bool}
##   doors              Dictionary door_name -> "open" | "closed" | "absent"
##   tier_allows        Dictionary door_name -> bool   (installable at this tier)
##   dawn_cast_days_ago float, -1 when never cast
##   regularity_mean    0..1 over 24 h        novelty_mean  0..1
##   flat_days          int / float
##   peer_now           bool                  peer_days_ago float, -1 when never
##   object_moved       bool
##
## Absent doors produce NOTHING (an absent addon is silence, not an error).
## A door that is "closed" and allowed at this tier is a `door` card.

## Journey has no ALLIES stage (HEXY.md table says MENTOR / ALLIES for a peer
## near); the nearest rung with a peer in the room is TRIALS, so peer_near
## binds there.
const STAGE_PEER_NEAR := "TRIALS"

const DOOR_ORDER: Array[String] = [
	"eye", "ear", "mouth", "place", "lens", "tarsi", "antenna", "pulse", "shutter", "speaker", "wire",
]

const MOTION_FADE_DAYS: float = 2.0
const DAWN_UNKNOWN_DAYS: float = 3.0
const FLAT_REGULARITY: float = 0.8
const FLAT_NOVELTY: float = 0.1
const FLAT_DAYS: float = 7.0
const NOBODY_DAYS: float = 14.0


static func _need(need: String, level: float, door: String, card_type: String, stage: String) -> Dictionary:
	return {
		"need": need,
		"level": clampf(level, 0.0, 1.0),
		"door": door,
		"card_type": card_type,
		"stage": stage,
	}


static func _door_state(ctx: Dictionary, door: String) -> String:
	var doors: Dictionary = ctx.get("doors", {})
	return String(doors.get(door, "absent"))


static func _never_or_at_least(days: float, gate: float) -> bool:
	return days < 0.0 or days >= gate


## Reads every need whose gate is crossed, highest level first.
static func read(ctx: Dictionary) -> Array:
	var out: Array = []

	# motion_fading: a confirmed skill not scored for MOTION_FADE_DAYS (tarsi).
	var worst_days: float = -1.0
	for raw in ctx.get("skills", []):
		var s: Dictionary = raw
		if not bool(s.get("confirmed", false)):
			continue
		var d: float = float(s.get("last_scored_days", 0.0))
		if d >= MOTION_FADE_DAYS and d > worst_days:
			worst_days = d
	if worst_days >= MOTION_FADE_DAYS:
		out.append(_need("motion_fading", 0.5 + 0.5 * minf(1.0, (worst_days - MOTION_FADE_DAYS) / 5.0),
			"tarsi", "line", "TRIALS"))

	# dawn_unknown: place open and no dawn cast in DAWN_UNKNOWN_DAYS (or never).
	if _door_state(ctx, "place") == "open":
		var dawn: float = float(ctx.get("dawn_cast_days_ago", -1.0))
		if _never_or_at_least(dawn, DAWN_UNKNOWN_DAYS):
			var lvl: float = 1.0 if dawn < 0.0 else 0.5 + 0.5 * minf(1.0, (dawn - DAWN_UNKNOWN_DAYS) / 7.0)
			out.append(_need("dawn_unknown", lvl, "place", "forecast", "THRESHOLD"))

	# flat_week: regular, nothing new, for FLAT_DAYS.
	var reg: float = float(ctx.get("regularity_mean", 0.0))
	var nov: float = float(ctx.get("novelty_mean", 1.0))
	var flat: float = float(ctx.get("flat_days", 0.0))
	if reg > FLAT_REGULARITY and nov < FLAT_NOVELTY and flat >= FLAT_DAYS:
		out.append(_need("flat_week", 0.5 + 0.5 * minf(1.0, (flat - FLAT_DAYS) / 7.0),
			"place", "forecast", "CALL"))

	# object_moved: the finder saw a known thing elsewhere (eye).
	if bool(ctx.get("object_moved", false)) and _door_state(ctx, "eye") == "open":
		out.append(_need("object_moved", 0.6, "eye", "line", "ORDINARY"))

	# peers over the wire.
	var peer_now: bool = bool(ctx.get("peer_now", false))
	var peer_days: float = float(ctx.get("peer_days_ago", -1.0))
	if peer_now:
		out.append(_need("peer_near", 0.9, "wire", "peer", STAGE_PEER_NEAR))
	elif _never_or_at_least(peer_days, NOBODY_DAYS):
		var lvl: float = 1.0 if peer_days < 0.0 else 0.5 + 0.5 * minf(1.0, (peer_days - NOBODY_DAYS) / 14.0)
		out.append(_need("nobody_near", lvl, "wire", "peer", "MENTOR"))

	# door_closed:<door>: closed and installable here -> a door card.
	var tier: Dictionary = ctx.get("tier_allows", {})
	for door in DOOR_ORDER:
		if _door_state(ctx, door) != "closed":
			continue
		if not bool(tier.get(door, false)):
			continue
		var stage: String = "ORDINARY"
		if door == "ear":
			stage = "MENTOR"
		elif door == "lens":
			stage = "THRESHOLD"
		out.append(_need("door_closed:%s" % door, 0.3, door, "door", stage))

	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["level"]) > float(b["level"]))
	return out


static func _need_label(need: String) -> String:
	if need.begins_with("door_closed:"):
		return "%s closed" % need.substr("door_closed:".length())
	return need.replace("_", " ")


## "[needs: motion fading · dawn unknown · nobody near]" — at most max_items,
## in the order given (read() already sorts by level). "" when empty.
static func needs_line(needs: Array, max_items: int = 3) -> String:
	if needs.is_empty() or max_items <= 0:
		return ""
	var labels: PackedStringArray = PackedStringArray()
	for raw in needs:
		if labels.size() >= max_items:
			break
		var n: Dictionary = raw
		labels.append(_need_label(String(n.get("need", ""))))
	return "[needs: %s]" % " · ".join(labels)


## "[doors: eye+ ear- lens-]" (HEXY.md Cards: `+` open, `-` closed) in DOOR_ORDER,
## skipping doors missing from the dictionary or "absent" (an absent addon is
## silence). "" when nothing to say.
static func doors_line(doors: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for door in DOOR_ORDER:
		if not doors.has(door):
			continue
		var state := String(doors[door])
		if state == "open":
			parts.append(door + "+")
		elif state == "closed":
			parts.append(door + "-")
	if parts.is_empty():
		return ""
	return "[doors: %s]" % " ".join(parts)
