class_name PairRelation
extends RefCounted

## One shared relation between two peers, identical on both phones.
##
## Geometry: figures live on Q6 = (Z2)^6. The pair {a, b} is unordered (S2),
## so the only data both phones agree on is the orbit invariant of the
## diagonal action g·(a, b) = (a^g, b^g) plus the swap: m = a XOR b.
##   - m is swap-invariant (a^b == b^a) and translation-invariant ((a^g)^(b^g) == a^b).
##   - Changing lines = set bits of m. They are undirected: no donor/recipient.
##   - distance = popcount(m) = Hamming geodesic on Q6 (Q6.distance / Q6.path).
##
## Activity rule (RULE_VERSION 1): each of the six lines owns one activity.
## The suggestion is the activity of the LOWEST changing line, i.e. the first
## edge turned by the canonical geodesic Q6.path(a, m) — and also by
## Q6.path(b, m), since both walks flip bits of m bottom to top. It reads
## only m, so it is the same on both phones. If both peers' capabilities are
## known, walk the changing lines upward and take the first eligible one.
## Replaces the preview rule `activities[self % 6]`, which read one phone's own
## figure (differs per phone) and is not a function of the group structure.

const Q6Graph := preload("res://scripts/logic/q6/graph.gd")
const DyadScript := preload("res://scripts/logic/q6/dyad.gd")

const RULE_VERSION: int = 1

const STATUS_OK: String = "ok"
const STATUS_SAME: String = "same_figure"
const STATUS_BLOCKED: String = "blocked"
const STATUS_INVALID: String = "invalid"

## Index = line (0 bottom .. 5 top), matching Dyad.LINE_NAMES.
const LINE_ACTIVITIES: Array[Dictionary] = [
	{"id": "teach_movement", "label": "Teach one movement", "needs": ["motion"]},
	{"id": "joint_observation", "label": "Make a joint observation", "needs": ["camera"]},
	{"id": "short_rhythm", "label": "Share a short rhythm", "needs": ["haptic"]},
	{"id": "gentle_cue", "label": "Rehearse a gentle cue", "needs": ["haptic"]},
	{"id": "call_response", "label": "Try a call and response", "needs": ["audio"]},
	{"id": "skill_exchange", "label": "Exchange a skill candidate", "needs": ["mesh"]},
]


## Canonical pair id: stable peer ids sorted, never "self first".
static func pair_id(id_x: String, id_y: String) -> String:
	return "%s|%s" % [id_x, id_y] if id_x < id_y else "%s|%s" % [id_y, id_x]


## Changing lines (zero-based, ascending) of m.
static func changing_lines(m: int) -> Array[int]:
	var out: Array[int] = ([] as Array[int])
	for i in range(Q6Graph.DIM):
		if ((m >> i) & 1) == 1:
			out.append(i)
	return out


## Capabilities a peer lacks for `line`'s activity; caps is {name: bool}.
static func missing_needs(line: int, caps: Dictionary) -> Array[String]:
	var out: Array[String] = ([] as Array[String])
	for need in LINE_ACTIVITIES[line]["needs"]:
		if not bool(caps.get(need, false)):
			out.append(String(need))
	return out


## Plain snapshot, same on both phones. caps_* = {capability: bool} or null (unknown).
static func relate(id_x: String, bits_x: int, id_y: String, bits_y: int,
		caps_x: Variant = null, caps_y: Variant = null) -> Dictionary:
	var snap: Dictionary = {
		"rule_version": RULE_VERSION,
		"pair_id": "",
		"a": -1,
		"b": -1,
		"index": -1,
		"changing_lines": ([] as Array[int]),
		"changing_mask": 0,
		"distance": 0,
		"status": STATUS_INVALID,
		"line": -1,
		"activity_id": "",
		"suggestion": "",
		"reason": "",
	}
	if id_x == "" or id_y == "" or id_x == id_y:
		snap["reason"] = "need two distinct stable peer ids"
		return snap

	# Canonical order: a belongs to the smaller id.
	var swap: bool = id_y < id_x
	var id_lo: String = id_y if swap else id_x
	var id_hi: String = id_x if swap else id_y
	var a: int = (bits_y if swap else bits_x) & 63
	var b: int = (bits_x if swap else bits_y) & 63
	var caps_lo: Variant = caps_y if swap else caps_x
	var caps_hi: Variant = caps_x if swap else caps_y

	var m: int = a ^ b
	var lines: Array[int] = changing_lines(m)
	snap["pair_id"] = pair_id(id_lo, id_hi)
	snap["a"] = a
	snap["b"] = b
	snap["index"] = DyadScript.hypergram_index(a, b)
	snap["changing_lines"] = lines
	snap["changing_mask"] = m
	snap["distance"] = Q6Graph.popcount(m)

	if m == 0:
		snap["status"] = STATUS_SAME
		snap["reason"] = "same figure: no changing lines"
		return snap

	# Capability gate; unknown capabilities are a missing prerequisite.
	var unknown: Array[String] = ([] as Array[String])
	if not (caps_lo is Dictionary):
		unknown.append(id_lo)
	if not (caps_hi is Dictionary):
		unknown.append(id_hi)
	var first: int = lines[0]
	if not unknown.is_empty():
		snap["status"] = STATUS_BLOCKED
		snap["line"] = first
		snap["activity_id"] = String(LINE_ACTIVITIES[first]["id"])
		snap["reason"] = "missing prerequisite: capabilities unknown for %s" % ", ".join(unknown)
		return snap

	for line in lines:
		if missing_needs(line, caps_lo).is_empty() and missing_needs(line, caps_hi).is_empty():
			snap["status"] = STATUS_OK
			snap["line"] = line
			snap["activity_id"] = String(LINE_ACTIVITIES[line]["id"])
			snap["suggestion"] = String(LINE_ACTIVITIES[line]["label"])
			var skipped: String = "" if line == first else ", lower lines ineligible"
			snap["reason"] = "lowest eligible changing line %d (%s)%s" % [
				line + 1, DyadScript.LINE_NAMES[line], skipped]
			return snap

	var gaps: Array[String] = ([] as Array[String])
	for need in missing_needs(first, caps_lo):
		gaps.append("%s lacks %s" % [id_lo, need])
	for need in missing_needs(first, caps_hi):
		gaps.append("%s lacks %s" % [id_hi, need])
	snap["status"] = STATUS_BLOCKED
	snap["line"] = first
	snap["activity_id"] = String(LINE_ACTIVITIES[first]["id"])
	snap["reason"] = "missing prerequisite: no changing line eligible; %s" % ", ".join(gaps)
	return snap
