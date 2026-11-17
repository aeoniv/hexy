extends SceneTree
## Step B18 (pure part): the match -- ix64-core's compatibility rule for two
## birth figures. Golden table: tests/golden/birth_match_golden.json, made once
## by tools/birth_golden.py match with apps/humandesign's own venv: real
## HumanDesign charts, calculate_lines_compatibility, get_profile_compatibility
## and hex_line_for_aspect (humandesign_app.py). AC-P2r (pure part: the rule and
## the swap), AC-P2q (the result says what is absent).

const BF := preload("res://scripts/logic/q6/birth_figure.gd")
const BM := preload("res://scripts/logic/q6/match.gd")
const Q6Graph := preload("res://scripts/logic/q6/graph.gd")
const GOLDEN: String = "res://tests/golden/birth_match_golden.json"
const SRC_PATH: String = "res://scripts/logic/q6/match.gd"
const EDGE_MARGIN_DEG: float = 0.02
const OURS: Array[String] = ["Sun_Birth", "Earth_Birth", "Sun_Design", "Earth_Design"]
const LINE_FIELDS: Array[String] = ["compatibility", "profile1_hexagram", "profile2_hexagram", "profile1_line", "profile2_line"]

var failures: int = 0
var doc: Dictionary = {}


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _init() -> void:
	print("\n--- TEST MATCH RULE (B18) ---")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(GOLDEN))
	check(parsed is Dictionary and parsed.get("pairs") is Array, "golden table loads (%s)" % GOLDEN)
	if parsed is Dictionary:
		doc = parsed
		_test_tables_match_the_knowledge_base()
		_test_line_rule_all_36()
		_test_profile_rule_all_144()
		_test_rule_on_real_charts()
		_test_phone_figures_equal_humandesign()
		_test_whole_result_on_the_phone()
		_test_swap()
	_test_line_relation_is_line_distance()
	_test_absent_and_refused()
	_test_purity_and_scan()
	if failures == 0:
		print("--- ALL MATCH RULE TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- MATCH RULE TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _aspect_name(key: String) -> String:
	for e: Array in BM.PLANETS_ASPECTS:
		if String(e[0]) == key:
			return String(e[1])
	return ""


## The port's planets_aspects is the knowledge base's, same keys, names, order.
func _test_tables_match_the_knowledge_base() -> void:
	var kb: Array = doc["planets_aspects"]
	var same: bool = kb.size() == BM.PLANETS_ASPECTS.size()
	for i in range(mini(kb.size(), BM.PLANETS_ASPECTS.size())):
		if String(kb[i][0]) != String(BM.PLANETS_ASPECTS[i][0]) or String(kb[i][1]) != String(BM.PLANETS_ASPECTS[i][1]):
			same = false
	check(same, "the 26 planet aspects are hd_knowledge_base.json's, in its order")


## calculate_lines_compatibility on every pair of lines (36), as ix64-core answers.
func _test_line_rule_all_36() -> void:
	var bad: Array[String] = []
	for r: Array in doc["lines_rule"]:
		var got: String = BM.line_relation(int(r[0]), int(r[1]))
		if got != String(r[2]):
			bad.append("%d/%d: %s != %s" % [int(r[0]), int(r[1]), got, String(r[2])])
	check((doc["lines_rule"] as Array).size() == 36 and bad.is_empty(),
		"the line relation equals calculate_lines_compatibility on all 36 pairs of lines %s" % str(bad))


## get_profile_compatibility on every ordered pair of the twelve profiles (144).
func _test_profile_rule_all_144() -> void:
	var bad: Array[String] = []
	var same_profile_neutral: bool = true
	for r: Array in doc["profile_rule"]:
		var got: String = BM.profile_relation(String(r[0]), String(r[1]))
		if got != String(r[2]):
			bad.append("%s+%s: %s != %s" % [r[0], r[1], got, r[2]])
		if String(r[0]) == String(r[1]) and got != "neutral":
			same_profile_neutral = false
	check((doc["profile_rule"] as Array).size() == 144 and bad.is_empty(),
		"the profile relation equals get_profile_compatibility on all 144 ordered pairs %s" % str(bad))
	check(same_profile_neutral, "a profile with itself is neutral, never harmony (test_profile.py)")


## The rule fed humandesign's own lines and profiles, pair by pair.
func _test_rule_on_real_charts() -> void:
	var bad: int = 0
	var n: int = 0
	for p: Dictionary in doc["pairs"]:
		if BM.profile_relation(String(p["profile1"]), String(p["profile2"])) != String(p["profile_compatibility"]):
			bad += 1
		for key: String in OURS:
			var e: Dictionary = p["lines_compatibility"][_aspect_name(key)]
			n += 1
			if BM.line_relation(int(e["profile1_line"]), int(e["profile2_line"])) != String(e["compatibility"]):
				bad += 1
	check(bad == 0, "on %d real chart pairs the rule gives humandesign's relation for the profile and %d aspect pairs (%d wrong)" % [
		(doc["pairs"] as Array).size(), n, bad])


func _clear(b: Dictionary) -> bool:
	return float(b["sun_edge"]) > EDGE_MARGIN_DEG and float(b["design_sun_edge"]) > EDGE_MARGIN_DEG


func _hl(a: Dictionary) -> Array:
	return [int(a["king_wen"]), int(a["line"])]


func _want(b: Dictionary, key: String) -> Array:
	return [int(b[key][0]), int(b[key][1])]


## The birth figures the phone computes for humandesign's births (anchor 302.0
## there, derived here) agree with humandesign's chart away from a line's edge.
func _test_phone_figures_equal_humandesign() -> void:
	var bad: Array[String] = []
	var clear: int = 0
	for b: Dictionary in doc["births"]:
		if not _clear(b):
			continue
		clear += 1
		var f: Dictionary = BF.of_utc(int(b["unix"]))
		if _hl(f["personality"]["sun"]) != _want(b, "sun") or _hl(f["personality"]["earth"]) != _want(b, "earth") \
				or _hl(f["design"]["sun"]) != _want(b, "design_sun") or _hl(f["design"]["earth"]) != _want(b, "design_earth") \
				or String(f["profile"]) != String(b["profile"]):
			bad.append(String(b["utc"]))
	check(clear > 0 and bad.is_empty(),
		"%d of %d humandesign births clear of a line edge: the phone's Sun, Earth and profile equal humandesign's %s" % [
			clear, (doc["births"] as Array).size(), str(bad)])


## The whole chain on the phone: births -> BirthFigure -> BirthMatch.compare,
## against humandesign's result for the same two births.
func _test_whole_result_on_the_phone() -> void:
	var births: Array = doc["births"]
	var figs: Array = []
	for b: Dictionary in births:
		figs.append(BF.of_utc(int(b["unix"])))
	var bad: Array[String] = []
	var n: int = 0
	for p: Dictionary in doc["pairs"]:
		var ia: int = int(p["a"])
		var ib: int = int(p["b"])
		if not (_clear(births[ia]) and _clear(births[ib])):
			continue
		n += 1
		var got: Dictionary = BM.compare(figs[ia], figs[ib])
		var ok: bool = String(got["profile1"]) == String(p["profile1"]) and String(got["profile2"]) == String(p["profile2"]) \
			and String(got["profile_compatibility"]) == String(p["profile_compatibility"])
		for key: String in OURS:
			var name: String = _aspect_name(key)
			var want: Dictionary = p["lines_compatibility"][name]
			var have: Dictionary = got["lines_compatibility"][name]
			for field: String in LINE_FIELDS:
				if str(have.get(field)) != str(want[field]) and not (want[field] is float and int(want[field]) == int(have.get(field, -99))):
					ok = false
		if not ok:
			bad.append("%d-%d" % [ia, ib])
	check(n >= 200 and bad.is_empty(),
		"on %d pairs the phone's result equals humandesign's: profiles, profile relation, and the four Sun/Earth aspects field by field %s" % [n, str(bad)])


## Swapping the two people swaps profile1/profile2 and keeps every relation --
## on the phone, and ix64-core answers its reversed pairs the same way.
func _test_swap() -> void:
	var births: Array = doc["births"]
	var bad: int = 0
	var n: int = 0
	for i in range(births.size()):
		for j in range(i + 1, births.size()):
			var a: Dictionary = BF.of_utc(int(births[i]["unix"]))
			var b: Dictionary = BF.of_utc(int(births[j]["unix"]))
			var ab: Dictionary = BM.compare(a, b)
			var ba: Dictionary = BM.compare(b, a)
			n += 1
			if ab["profile1"] != ba["profile2"] or ab["profile_compatibility"] != ba["profile_compatibility"] \
					or ab["sun_figure_distance"] != ba["sun_figure_distance"] or ab["sun_line_distance"] != ba["sun_line_distance"]:
				bad += 1
				continue
			for key: String in OURS:
				var x: Dictionary = ab["lines_compatibility"][_aspect_name(key)]
				var y: Dictionary = ba["lines_compatibility"][_aspect_name(key)]
				if x["compatibility"] != y["compatibility"] or x["profile1_line"] != y["profile2_line"] \
						or x["profile1_hexagram"] != y["profile2_hexagram"]:
					bad += 1
	check(bad == 0, "swapping the two people on the phone: profiles swap, every relation stays (%d of %d pairs differ)" % [bad, n])
	# ix64-core's own reversed pairs: same relations as the forward ones.
	var forward: Dictionary = {}
	for p: Dictionary in doc["pairs"]:
		forward["%d-%d" % [int(p["a"]), int(p["b"])]] = p
	var rev: int = 0
	var rev_bad: int = 0
	for p: Dictionary in doc["pairs"]:
		var key: String = "%d-%d" % [int(p["b"]), int(p["a"])]
		if int(p["a"]) > int(p["b"]) and forward.has(key):
			rev += 1
			var f: Dictionary = forward[key]
			if String(f["profile_compatibility"]) != String(p["profile_compatibility"]):
				rev_bad += 1
			for k: String in OURS:
				if String(f["lines_compatibility"][_aspect_name(k)]["compatibility"]) != String(p["lines_compatibility"][_aspect_name(k)]["compatibility"]):
					rev_bad += 1
	check(rev > 0 and rev_bad == 0, "ix64-core answers %d reversed pairs with the same relations (%d differ)" % [rev, rev_bad])


## B18 plan: the line relation depends only on how far apart the lines are (0..5).
func _test_line_relation_is_line_distance() -> void:
	var names: Array[String] = ["Companionship", "Passionate", "Adventurous", "Romantic", "Orbital", "Karmic"]
	var bad: int = 0
	for a in range(1, 7):
		for b in range(1, 7):
			if BM.line_relation(a, b) != names[absi(a - b)]:
				bad += 1
	check(bad == 0, "the six relations are the six line distances 0..5 (%d wrong)" % bad)
	check(BM.line_relation(0, 3) == "unknown" and BM.line_relation(3, 7) == "unknown",
		"a missing line gives unknown, as ix64-core does")
	var a: Dictionary = BF.of_utc(584040600)
	var b: Dictionary = BF.of_utc(631368000)
	var r: Dictionary = BM.compare(a, b)
	check(int(r["sun_figure_distance"]) == Q6Graph.distance(int(a["personality"]["sun"]["bits"]), int(b["personality"]["sun"]["bits"]))
			and int(r["sun_line_distance"]) == absi(int(a["personality"]["sun"]["line"]) - int(b["personality"]["sun"]["line"])),
		"the plan's two numbers: lines that differ between the two Sun figures (%d) and the Sun line distance (%d)" % [
			int(r["sun_figure_distance"]), int(r["sun_line_distance"])])


## What a birth figure cannot supply is absent with its reason, never filled.
func _test_absent_and_refused() -> void:
	var r: Dictionary = BM.compare(BF.of_utc(584040600), BF.of_utc(631368000))
	var lines: Dictionary = r["lines_compatibility"]
	var order_ok: bool = lines.keys().size() == 26
	var absent_ok: bool = true
	var i: int = 0
	for e: Array in BM.PLANETS_ASPECTS:
		if i < lines.keys().size() and String(lines.keys()[i]) != String(e[1]):
			order_ok = false
		i += 1
		var v: Dictionary = lines.get(String(e[1]), {})
		var ours: bool = OURS.has(String(e[0])) or String(e[0]).begins_with("Moon_")
		if ours and (v.has("absent") or not v.has("compatibility")):
			absent_ok = false
		if not ours and (not v.has("absent") or v.has("compatibility") or String(v["absent"]).find(BM.body_of(String(e[0]))) == -1):
			absent_ok = false
	check(order_ok, "lines_compatibility holds the 26 aspects in ix64-core's order")
	check(absent_ok, "6 aspects are read (Sun, Earth and Moon, both sides); the 20 others are absent, each naming its body")
	check(lines["Personality Drive"].has("compatibility")
			and String(lines["Design Destiny Path"]["absent"]).find("North Node") != -1,
		"e.g. Personality Drive is the Moon's (read), Design Destiny Path needs the North Node")
	# Every other block of ix64-core's result (main(), lines 4263-4283) is absent with a reason.
	var blocks: Array[String] = ["channel_compatibility", "attributes_compatibility", "variables_compatibility",
		"activated_body_profile1", "activated_body_profile2", "activated_lines_book_profile1",
		"activated_lines_book_profile2", "unified_hexagram_diagnosis", "six_channels_pairings"]
	for k: String in blocks:
		check(r.get(k) is Dictionary and r[k].size() == 1 and String(r[k].get("absent", "")) != "",
			"%s is absent, with the reason" % k)
	check(String(r["activated_body_profile2"]["absent"]).find("D72") != -1,
		"the other person's whole chart is never part of the result (D72)")
	var refused: Dictionary = BF.of_local(1988, 13, 1, 12, 0, 0)
	check(BM.compare(refused, BF.of_utc(0)).has("absent") and BM.compare(BF.of_utc(0), {}).has("absent"),
		"a refused or missing birth figure gives no match, only absent")


func _test_purity_and_scan() -> void:
	var a: Dictionary = BF.of_utc(584040600)
	var b: Dictionary = BF.of_utc(1800600480)
	var m1: RefCounted = BM.new()
	check(BM.compare(a, b) == m1.compare(a, b) and BM.compare(a, b) == BM.compare(a, b),
		"the same two figures give the same result on two instances and on every call")
	var f: FileAccess = FileAccess.open(SRC_PATH, FileAccess.READ)
	check(f != null, "match.gd is readable for the scan")
	if f == null:
		return
	var src: String = f.get_as_text()
	var banned: Array[String] = [
		"Time.", "OS.", "Engine.", "get_ticks", "unix_time", "system", "Input.",
		"PacketPeer", "StreamPeer", "HTTP", "ENet", "WebSocket", "Senses", "Sense",
		"Clock", "signal ", "randi", "randf", "RandomNumber", "FileAccess", "DirAccess",
		"load(", "Mesh", "Wmn", "Journal", "Store", "Plugin", "JavaClass", "get_node", "Node.",
	]
	var found: Array[String] = []
	for line in src.split("\n"):
		var code: String = line.split("#")[0].replace("preload(", "")
		for w in banned:
			if code.find(w) != -1 and not found.has(w):
				found.append(w)
	check(found.is_empty(), "code scan: no clock, file, network, mesh, plugin, screen or randomness (found %s)" % str(found))
	var members: int = 0
	for line in src.split("\n"):
		if line.begins_with("var ") or line.begins_with("static var "):
			members += 1
	check(members == 0, "no state: match.gd declares no member variables")
