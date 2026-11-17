class_name BirthMatch
extends RefCounted
## THE MATCH (step B18, D72) -- pure part: ix64-core's compatibility rule for
## two birth figures (scripts/logic/q6/birth_figure.gd, BirthFigure.of_utc).
##
## Ported from ix64-core apps/humandesign/humandesign/humandesign_app.py:
##   calculate_lines_compatibility, lines 3496-3544 -> line_relation()
##     for each planet aspect the two lines (1..6) look up the unordered pair in
##     the knowledge base's lines_compatibility; no pair -> "neutral"; a line
##     missing -> "unknown".
##   get_profile_compatibility, lines 3912-3941 -> profile_relation()
##     the exact unordered pair {mine, theirs} in profile_compatibility, with
##     len(pair) == 2; anything else (a profile with itself included) -> "neutral".
##   the result's shape, main(), lines 4242-4283: profile1, profile2,
##     profile_compatibility, lines_compatibility {aspect name -> compatibility,
##     profile1/2_hexagram, profile1/2_line}, then channel_, attributes_ and
##     variables_compatibility, the two charts, their books of lines, the
##     unified diagnosis and the six-channel pairings (all ABSENT here).
## The tables are apps/humandesign/data_in/hd_knowledge_base.json's own,
## verbatim (lines_compatibility, lines 13-47; planets_aspects, lines 86-113;
## profile_compatibility, lines 461-486), its "1".."6" strings read as the ints
## the Python normalises them to (humandesign_app.py lines 3514-3533).
##
## A birth figure holds the Sun and the Earth at birth and at the design moment,
## so four of ix64-core's 26 aspects and the profile are read. Every other part
## of ix64-core's result needs bodies or subdivisions the phone does not compute
## and is returned ABSENT with the reason -- never filled in.
## Pure: no clock, no file, no network, no state; swapping the two people swaps
## profile1/profile2 and leaves every relation the same.

const Q6Graph := preload("res://scripts/logic/q6/graph.gd")

## hd_knowledge_base.json "lines_compatibility", in its order.
const LINES_COMPATIBILITY: Array = [
	["Companionship", [[1, 1], [2, 2], [3, 3], [4, 4], [5, 5], [6, 6]]],
	["Passionate", [[1, 2], [2, 3], [3, 4], [4, 5], [5, 6]]],
	["Adventurous", [[1, 3], [2, 4], [3, 5], [4, 6]]],
	["Romantic", [[1, 4], [2, 5], [3, 6]]],
	["Orbital", [[1, 5], [2, 6]]],
	["Karmic", [[1, 6]]],
]

## hd_knowledge_base.json "profile_compatibility", in its order.
const PROFILE_COMPATIBILITY: Array = [
	["harmony", [["1/3", "4/1"], ["1/4", "4/6"], ["2/4", "5/2"], ["2/5", "5/1"], ["3/5", "6/3"], ["3/6", "6/2"]]],
	["resonance", [["1/3", "1/4"], ["2/4", "2/5"], ["3/5", "3/6"], ["4/1", "4/6"], ["5/1", "5/2"], ["6/2", "6/3"]]],
	["dissonance", [["4/1", "5/1"], ["5/2", "6/2"], ["1/3", "6/3"], ["1/4", "2/4"], ["2/5", "3/5"], ["3/6", "4/6"]]],
]

## hd_knowledge_base.json "planets_aspects", in its order: [key, aspect name].
const PLANETS_ASPECTS: Array = [
	["SouthNode_Birth", "Personality Past Theme"],
	["NorthNode_Birth", "Personality Trajectory"],
	["SouthNode_Design", "Design Foundation"],
	["NorthNode_Design", "Design Destiny Path"],
	["Sun_Birth", "Personality Life's Work"],
	["Earth_Birth", "Personality Evolution"],
	["Sun_Design", "Design Radiance"],
	["Earth_Design", "Design Purpose"],
	["Moon_Birth", "Personality Drive"],
	["Mercury_Birth", "Personality Communication"],
	["Moon_Design", "Design Attraction"],
	["Mercury_Design", "Design Mind"],
	["Venus_Birth", "Personality Intelligence Quotient"],
	["Mars_Birth", "Personality Emotional Quotient"],
	["Venus_Design", "Design Spiritual Quotient"],
	["Mars_Design", "Design Vocation"],
	["Saturn_Birth", "Personality Logic"],
	["Jupiter_Birth", "Personality Culture"],
	["Saturn_Design", "Design Intuition"],
	["Jupiter_Design", "Design Prosperity"],
	["Uranus_Birth", "Personality Unusualness"],
	["Neptune_Birth", "Personality Imagination"],
	["Uranus_Design", "Design Individuality"],
	["Neptune_Design", "Design Mystery"],
	["Pluto_Birth", "Personality Truth"],
	["Pluto_Design", "Design Transformation"],
]

## The aspects a birth figure supplies: key -> [side, body] in BirthFigure's result.
const SUPPLIED: Dictionary = {
	"Sun_Birth": ["personality", "sun"],
	"Earth_Birth": ["personality", "earth"],
	"Sun_Design": ["design", "sun"],
	"Earth_Design": ["design", "earth"],
	# (gd6 connect, owner 2026-11-17: compatibility "requires sun and moon") q6/moon.gd
	"Moon_Birth": ["personality", "moon"],
	"Moon_Design": ["design", "moon"],
}

## (gd6 connect) The six rows Connect draws, in order, then the profile: Sun, Earth, Moon at birth,
## then at the design moment. Each row's relation is one of LINES_COMPATIBILITY's names (or the
## profile's), "" when a figure lacks that body.
const ROWS: Array = ["Sun_Birth", "Earth_Birth", "Moon_Birth", "Sun_Design", "Earth_Design", "Moon_Design"]
const ROW_ASPECT: Dictionary = {
	"Sun_Birth": "Personality Life's Work", "Earth_Birth": "Personality Evolution", "Moon_Birth": "Personality Drive",
	"Sun_Design": "Design Radiance", "Earth_Design": "Design Purpose", "Moon_Design": "Design Attraction",
}
## The tone a relation is drawn in (Claude's reading of the table, gd6): the same line or three
## apart (the trigrams' corresponding lines, Romantic) agree; one or two apart move together;
## four or five apart (Orbital, Karmic) pull. Profiles: harmony and resonance agree, dissonance pulls.
const TONE: Dictionary = {
	"Companionship": "harmonic", "Romantic": "harmonic", "Passionate": "neutral", "Adventurous": "neutral",
	"Orbital": "challenging", "Karmic": "challenging", "neutral": "neutral",
	"harmony": "harmonic", "resonance": "harmonic", "dissonance": "challenging",
}


## The tone of a relation name: "harmonic" / "neutral" / "challenging", "" when unknown.
static func tone(relation: String) -> String:
	return String(TONE.get(relation, ""))


## The seven relations of a compare() answer: the six rows' line relations, then the profile's;
## "" for a row whose body a figure lacks.
static func rows_of(answer: Dictionary) -> Array:
	var out: Array = []
	var lines: Dictionary = answer.get("lines_compatibility", {})
	for key: String in ROWS:
		var row: Variant = lines.get(ROW_ASPECT[key])
		out.append(String((row as Dictionary).get("compatibility", "")) if row is Dictionary else "")
	out.append(String(answer.get("profile_compatibility", "")) if tone(String(answer.get("profile_compatibility", ""))) != "" else "")
	return out

const ABSENT_BODY_REASON: String = "needs %s, which the phone does not compute: ix64-core reads it from an ephemeris (swisseph); it joins along the way (D73)"
const ABSENT_CHANNELS: String = "needs the gates of all 13 bodies on both sides (humandesign_app.py calculate_channel_compatibility, lines 3214-3252); a birth figure holds the Sun and the Earth only"
const ABSENT_ATTRIBUTES: String = "needs digestion, diet, cognition, environment, perspective, awareness, motivation and the rest, from the whole chart's colours, tones, centres and type (calculate_attributes_compatibility, line 3547); not computed on the phone"
const ABSENT_VARIABLES: String = "needs the four arrows: the colour of the Sun and of the North Node at both moments (calculate_variables, lines 2238-2312; calculate_variables_compatibility, lines 3431-3493); the nodes are not computed and colour is not given"
const ABSENT_DIAGNOSIS: String = "not ported: a reading across the aspects (build_unified_hexagram_diagnosis, line 315; build_six_channels_pairings, line 3728); B18 names the line, profile, channel and attribute rules"
const ABSENT_CHART: String = "never in the match: it is a person's whole chart, which stays on that person's phone; only the result is kept (D72)"
## ix64-core's result blocks a birth figure does not supply, in main()'s order.
const ABSENT_BLOCKS: Array = [
	["channel_compatibility", ABSENT_CHANNELS],
	["attributes_compatibility", ABSENT_ATTRIBUTES],
	["variables_compatibility", ABSENT_VARIABLES],
	["activated_body_profile1", ABSENT_CHART],
	["activated_body_profile2", ABSENT_CHART],
	["activated_lines_book_profile1", ABSENT_CHART],
	["activated_lines_book_profile2", ABSENT_CHART],
	["unified_hexagram_diagnosis", ABSENT_DIAGNOSIS],
	["six_channels_pairings", ABSENT_DIAGNOSIS],
]


## The relation of two lines 1..6 (calculate_lines_compatibility's inner loop).
## A line that is not 1..6 counts as missing: "unknown".
static func line_relation(line1: int, line2: int) -> String:
	if line1 < 1 or line1 > 6 or line2 < 1 or line2 > 6:
		return "unknown"
	for rule: Array in LINES_COMPATIBILITY:
		for pair: Array in rule[1]:
			if (line1 == pair[0] and line2 == pair[1]) or (line1 == pair[1] and line2 == pair[0]):
				return String(rule[0])
	return "neutral"


## The relation of two profiles "p/d" (get_profile_compatibility).
static func profile_relation(profile1: String, profile2: String) -> String:
	if profile1 == "" or profile2 == "":
		return "unknown (profile string not found)"
	var wanted: Dictionary = {profile1: true, profile2: true}
	for rule: Array in PROFILE_COMPATIBILITY:
		for pair: Array in rule[1]:
			# set(pair) == wanted and len(pair) == 2
			var as_set: Dictionary = {}
			for p: String in pair:
				as_set[p] = true
			if pair.size() == 2 and as_set == wanted:
				return String(rule[0])
	return "neutral"


## The body an aspect key names ("NorthNode_Design" -> "North Node").
static func body_of(aspect_key: String) -> String:
	var planet: String = aspect_key.split("_")[0]
	if planet == "NorthNode":
		return "North Node"
	if planet == "SouthNode":
		return "South Node"
	return planet


## Two birth figures compared the way ix64-core's compatibility result reads
## them, for the parts a birth figure supplies; the rest absent with the reason.
## "sun_figure_distance" (0..6, lines that differ between the two birth Sun
## figures) and "sun_line_distance" (0..5) are the plan's proposal (B18, D66),
## not ix64-core's.
static func compare(figure1: Dictionary, figure2: Dictionary) -> Dictionary:
	for f: Dictionary in [figure1, figure2]:
		if not (f.has("personality") and f.has("design") and f.has("profile")):
			return {"absent": "a birth figure is missing or was refused"}
	var lines: Dictionary = {}
	for entry: Array in PLANETS_ASPECTS:
		var key: String = entry[0]
		var aspect: String = entry[1]
		if not SUPPLIED.has(key):
			lines[aspect] = {"absent": ABSENT_BODY_REASON % body_of(key)}
			continue
		var where: Array = SUPPLIED[key]
		var b1: Variant = (figure1[where[0]] as Dictionary).get(where[1])
		var b2: Variant = (figure2[where[0]] as Dictionary).get(where[1])
		if not (b1 is Dictionary and b2 is Dictionary):
			lines[aspect] = {"absent": "a figure holds no %s" % body_of(key)}
			continue
		var a1: Dictionary = b1
		var a2: Dictionary = b2
		lines[aspect] = {
			"compatibility": line_relation(int(a1["line"]), int(a2["line"])),
			"profile1_hexagram": int(a1["king_wen"]),
			"profile2_hexagram": int(a2["king_wen"]),
			"profile1_line": int(a1["line"]),
			"profile2_line": int(a2["line"]),
		}
	var sun1: Dictionary = figure1["personality"]["sun"]
	var sun2: Dictionary = figure2["personality"]["sun"]
	var out: Dictionary = {
		"profile1": String(figure1["profile"]),
		"profile2": String(figure2["profile"]),
		"profile_compatibility": profile_relation(String(figure1["profile"]), String(figure2["profile"])),
		"lines_compatibility": lines,
	}
	for block: Array in ABSENT_BLOCKS:
		out[block[0]] = {"absent": block[1]}
	out["sun_figure_distance"] = Q6Graph.distance(int(sun1["bits"]), int(sun2["bits"]))
	out["sun_line_distance"] = absi(int(sun1["line"]) - int(sun2["line"]))
	out["rows"] = rows_of(out)
	return out
