class_name Dyad
extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")

## THE DYADIC RELATIONAL HYPERGRAM (4096-State Engine).
##
## Defines the interaction between two 64-state Hexagrams (Phone A and Phone B)
## in the Hexy peer-to-peer mesh. Together, two 6-bit hexagrams form a 12-bit
## composite Hypergram (2^12 = 4096 states).
##
## Computes line-by-line biological resonance across all 6 axes, net energy flux,
## dyadic coherence, and archetype naming.

const KingWen := preload("res://scripts/logic/q6/king_wen.gd")

const LINE_NAMES: Array[String] = Spine.LINE_TITLES

const LINE_BIOLOGY: Array[String] = [
	"Dopamine / Motor Excitation",
	"NPF / Nutrient Conservation",
	"Octopamine / Alertness",
	"dFB / Circadian Stillness",
	"Acetylcholine / Sensory Focus",
	"fruitless / Social Cohesion"
]

## Relational classification for each corresponding line pair (A_i, B_i)
const HARMONIC_YANG: String = "harmonic_yang"    ## (1, 1): Mutual firm activation
const DONOR_A_TO_B: String = "donor_a_to_b"      ## (1, 0): Outward active transfer
const RECIPIENT_B_TO_A: String = "recipient_b_to_a" ## (0, 1): Inward receptive flow
const DORMANT_YIN: String = "dormant_yin"        ## (0, 0): Shared resting stillness


## Combines two 6-bit hexagrams into a single 12-bit hypergram index (0..4095).
static func hypergram_index(a: int, b: int) -> int:
	return ((a & 63) << 6) | (b & 63)


## Extracts the two 6-bit hexagram components from a 12-bit hypergram index.
static func decompose_hypergram(idx: int) -> Dictionary:
	var safe: int = idx & 4095
	return {
		"self_bits": (safe >> 6) & 63,
		"peer_bits": safe & 63
	}


## Returns the relational state for a single line index (0..5).
static func line_state(a: int, b: int, line_idx: int) -> String:
	var bit_a: int = (a >> clampi(line_idx, 0, 5)) & 1
	var bit_b: int = (b >> clampi(line_idx, 0, 5)) & 1
	if bit_a == 1 and bit_b == 1:
		return HARMONIC_YANG
	elif bit_a == 1 and bit_b == 0:
		return DONOR_A_TO_B
	elif bit_a == 0 and bit_b == 1:
		return RECIPIENT_B_TO_A
	else:
		return DORMANT_YIN


## Returns the detailed interaction descriptor for all 6 biological lines.
static func line_interactions(a: int, b: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(6):
		var state: String = line_state(a, b, i)
		var bit_a: int = (a >> i) & 1
		var bit_b: int = (b >> i) & 1
		out.append({
			"line": i,
			"name": LINE_NAMES[i],
			"biology": LINE_BIOLOGY[i],
			"a_bit": bit_a,
			"b_bit": bit_b,
			"state": state
		})
	return out


## Computes relational Coherence [0.0..1.0] between Phone A and Phone B.
## Coherence measures harmonic alignment:
## - Matching Yang lines (1, 1): Full active resonance (1.0)
## - Matching Yin lines (0, 0): Harmonious resting stillness (0.85)
## - Complementary lines (1, 0) / (0, 1): Energetic polar exchange (0.60)
static func coherence(a: int, b: int) -> float:
	var sum_score: float = 0.0
	for i in range(6):
		var s: String = line_state(a, b, i)
		match s:
			HARMONIC_YANG:
				sum_score += 1.0
			DORMANT_YIN:
				sum_score += 0.85
			_:
				sum_score += 0.60
	return clampf(sum_score / 6.0, 0.0, 1.0)


## Computes net energy flux [-1.0..+1.0] from A to B.
## Positive: A is more energized / donor.
## Negative: A is more receptive / grounded.
## Zero: Equilibrated balance.
static func flux(a: int, b: int) -> float:
	var count_a: int = 0
	var count_b: int = 0
	for i in range(6):
		count_a += (a >> i) & 1
		count_b += (b >> i) & 1
	return clampf(float(count_a - count_b) / 6.0, -1.0, 1.0)


## Returns the most active or dynamic axis between the two phones.
## Prioritizes active donor/recipient polarities, then harmonic yang.
static func dominant_axis(a: int, b: int) -> int:
	var best_axis: int = 0
	var best_score: int = -1
	for i in range(6):
		var s: String = line_state(a, b, i)
		var score: int = 0
		match s:
			DONOR_A_TO_B, RECIPIENT_B_TO_A:
				score = 3
			HARMONIC_YANG:
				score = 2
			DORMANT_YIN:
				score = 1
		if score > best_score:
			best_score = score
			best_axis = i
	return best_axis


## Generates the full dyadic summary for UI cards, sheets, and telemetry.
static func describe_dyad(a: int, b: int) -> Dictionary:
	var safe_a: int = a & 63
	var safe_b: int = b & 63
	var idx: int = hypergram_index(safe_a, safe_b)
	var coh: float = coherence(safe_a, safe_b)
	var flx: float = flux(safe_a, safe_b)
	var dom: int = dominant_axis(safe_a, safe_b)

	var name_a: String = KingWen.name(safe_a)
	var name_b: String = KingWen.name(safe_b)
	var num_a: int = KingWen.number(safe_a)
	var num_b: int = KingWen.number(safe_b)

	var title: String = ""
	if safe_a == safe_b:
		title = "#%d %s · RESONANT UNITY" % [num_a, name_a]
	elif safe_a == (safe_b ^ 63):
		title = "#%d %s // #%d %s · POLAR COMPLEMENT" % [num_a, name_a, num_b, name_b]
	else:
		title = "#%d %s \u2192 #%d %s" % [num_a, name_a, num_b, name_b]

	return {
		"index": idx,
		"self_bits": safe_a,
		"peer_bits": safe_b,
		"self_number": num_a,
		"self_name": name_a,
		"self_glyph": KingWen.glyph(safe_a),
		"peer_number": num_b,
		"peer_name": name_b,
		"peer_glyph": KingWen.glyph(safe_b),
		"coherence": coh,
		"flux": flx,
		"dominant_axis": dom,
		"dominant_name": LINE_NAMES[dom],
		"dominant_biology": LINE_BIOLOGY[dom],
		"title": title
	}
