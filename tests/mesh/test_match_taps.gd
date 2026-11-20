extends SceneTree
## Step B18 (pure part of the taps): the match on a tap by both.
## scripts/logic/mesh/match_wish.gd, with stand-in phones (one instance each,
## its own test key, passing dictionaries to each other as the mesh would, each
## through a JSON round trip) and a capture of every message put on the wire.
##
## Gates of B18 held here (AC-P2r, the taps' half): one person taps and the
## other receives only a signed wish, the capture holds no birth date, hour,
## place, figure or line; both tap and both keep the same two numbers while the
## other's figure and line are in no stored state; swapping the people gives the
## same numbers on both phones; a wish not answered lapses at 60 s and nothing
## more is sent; a forged, unsigned, replayed or misaddressed wish changes
## nothing; a phone with no birth figure cannot tap; a figure message that is
## unsigned, signed by another key, bound to another wish or changed after it
## was signed changes nothing (at hear(), the callable boundary).

const MW := preload("res://scripts/logic/mesh/match_wish.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const BF := preload("res://scripts/logic/q6/birth_figure.gd")
const BM := preload("res://scripts/logic/q6/match.gd")
const SRC := "res://scripts/logic/mesh/match_wish.gd"

## Keys of a figure (of BirthFigure.of_local and of the birth record) that are
## never on the wire or in a stored state.
const CHART_KEYS: Array[String] = [
	"birth_unix", "birth_jd", "anchor", "formula", "frame", "given", "date", "time", "hour", "place",
	"utc_offset_minutes", "longitude", "wheel_index", "solar_arc", "jd", "unix", "days_before_birth",
	"absent", "bodies", "bodies_reason", "color_tone_base",
]
## What a figure message may hold, at any depth.
const FIGURE_KEYS: Array[String] = [
	"m", "v", "to", "wish", "answers", "fig", "sg", "profile", "personality", "design", "sun", "earth",
	"king_wen", "line", "bits",
	"moon",  # (gd6 connect) the Moon at birth and at design is part of the need
]
## The keys of a figure that must not be in a stored state at any depth.
const FIGURE_ONLY_KEYS: Array[String] = [
	"fig", "profile", "personality", "design", "sun", "earth", "king_wen", "line", "bits", "wish", "answers",
]

var failures: int = 0
var checks: int = 0
var rule: Callable = func(a: Dictionary, b: Dictionary) -> Dictionary: return BM.compare(a, b)
var capture: Array = []
var phones: Dictionary = {}


func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST MATCH TAPS (B18, challenge bound) ---")
	var figs: Array = _figures()
	_test_controls(figs)
	_test_reduced_figure_is_enough(figs)
	_test_challenge_exchange(figs)
	_test_challenge_replay(figs)
	_test_missing_birth_reply(figs)
	_test_same_call_on_both(figs)
	_test_rule_gates(figs)
	_test_state_round_trip(figs)
	_test_source()
	print("--- %d checks, %d failed ---" % [checks, failures])
	quit(1 if failures > 0 else 0)

func _wish_from_capture(by: String) -> Dictionary:
	for row: Dictionary in capture:
		if String(row["from"]) == by and String((row["msg"] as Dictionary).get("m", "")) == MW.KIND_WISH:
			return (row["msg"] as Dictionary).duplicate(true)
	return {}

func _test_challenge_exchange(figs: Array) -> void:
	for order: int in range(3):
		_reset()
		var a: Dictionary = _phone(0, figs[0])
		var b: Dictionary = _phone(1, figs[1])
		var ta: Dictionary = a["mw"].tap(b["id"], 1000)
		var tb: Dictionary = b["mw"].tap(a["id"], 1000) if order == 2 else {}
		if order == 1:
			_deliver(b, b["mw"].tap(a["id"], 1000), 1010)
			_deliver(a, ta, 1020)
		elif order == 2:
			_deliver_many([[b, tb], [a, ta]], 1020)
		else:
			_deliver(a, ta, 1010)
			check(a["mw"].standing(b["id"], 1020).mine and b["mw"].standing(a["id"], 1020).theirs,
				"one tap leaves two standing sides, without a figure")
			check(not _kinds().has(MW.KIND_FIGURE), "no figure leaves before both taps")
			_deliver(b, b["mw"].tap(a["id"], 1030), 1040)
		var want: Array = _expected(figs[0], figs[1])
		check(_numbers(a, b["id"]) == want and _numbers(b, a["id"]) == want,
			"both results agree with messages in order %d" % order)
		var old: Dictionary = _wish_from_capture(a["id"])
		var before: Dictionary = b["mw"].standing(a["id"], 1100)
		var replay: Array = _deliver(a, {"send": [{"to": b["id"], "msg": old}]}, 1100)
		check(not replay[0]["r"].ok and b["mw"].standing(a["id"], 1100) == before,
			"duplicate wish changes no standing mark in order %d" % order)
		check(not JSON.stringify(a["mw"].state()).contains("personality") and not JSON.stringify(b["mw"].state()).contains("design"),
			"only the two match numbers are stored")
		var restored: Object = MW.new(Keys.key(0), rule, func() -> Variant: return figs[0])
		check(restored.load_state(JSON.parse_string(JSON.stringify(a["mw"].state())))
			and restored.result_of(b["id"]) == a["mw"].result_of(b["id"]),
			"only the two-number result survives a restart")
		for row: Dictionary in capture:
			if String((row["msg"] as Dictionary).get("m", "")) == MW.KIND_FIGURE:
				var late_figure: Array = _deliver(phones[String(row["from"])],
					{"send": [{"to": row["to"], "msg": row["msg"]}]}, 1200)
				check(not late_figure[0]["r"].ok, "old figure is refused after the pair closes")
				break

func _test_missing_birth_reply(figs: Array) -> void:
	_reset()
	var a: Dictionary = _phone(0, figs[0])
	var b: Dictionary = _phone(1, null)
	_deliver(a, a.mw.tap(b.id, 1000), 1010)
	check(a.mw.birth_missing(b.id, 1010) and b.mw.standing(a.id, 1010).theirs, "signed missing-birth reply leaves the caller wish standing")
	check(not _kinds().has(MW.KIND_FIGURE) and a.mw.result_of(b.id).is_empty(), "missing birth never produces a figure or number")
	var report: Dictionary = capture.filter(func(row): return row.msg.m == MW.KIND_MISSING)[0].msg
	var bad: Dictionary = report.duplicate(true)
	bad.n = "0".repeat(32)
	check(not a.mw.hear(b.id, bad, 1020).ok, "missing-birth reply cannot answer another nonce")
	bad = report.duplicate(true)
	bad.to = b.id
	check(not a.mw.hear(b.id, bad, 1020).ok, "misaddressed missing-birth reply is refused")
	b.figure = figs[1]
	_deliver(b, b.mw.tap(a.id, 2000), 2010)
	check(_numbers(a, b.id) == _expected(figs[0], figs[1]) and _numbers(b, a.id) == _expected(figs[0], figs[1]), "birth supplied inside the minute lets both taps complete")
	check(not a.mw.birth_missing(b.id, 2020) and not a.mw.hear(b.id, report, 2020).ok, "old missing-birth reply cannot replace a completed result")
	_reset()
	a = _phone(0, figs[0])
	b = _phone(1, null)
	_deliver(a, a.mw.tap(b.id, 1000), 1010)
	check(not a.mw.birth_missing(b.id, 61000), "missing-birth status expires with the wish")


func _test_challenge_replay(figs: Array) -> void:
	_reset()
	var a: Dictionary = _phone(0, figs[0])
	var b: Dictionary = _phone(1, figs[1])
	_deliver(a, a["mw"].tap(b["id"], 1000), 1010)
	var old: Dictionary = _wish_from_capture(a["id"])
	check(not old.is_empty() and MW.wish_error(old) == "", "recorded wish is signed and whole")
	var tampered: Dictionary = old.duplicate(true)
	tampered["c"] = "0".repeat(32)
	check(MW.wish_error(tampered) == "forged", "changing the receiver's challenge breaks the signature")
	var unsigned: Dictionary = old.duplicate(true)
	unsigned.erase("sg")
	check(MW.wish_error(unsigned) == "unsigned", "an unsigned wish is refused")
	var repeated: Array = _deliver(a, {"send": [{"to": b["id"], "msg": old}]}, 1020)
	check(not repeated[0]["r"].ok and b["mw"].standing(a["id"], 1020).theirs,
		"a duplicate cannot make a second wish")
	var fresh_b: Object = MW.new(Keys.key(1), rule, func() -> Variant: return figs[1])
	phones[b["id"]]["mw"] = fresh_b
	var receiver_replay: Array = _deliver(a, {"send": [{"to": b["id"], "msg": old}]}, 1030)
	check(not receiver_replay[0]["r"].ok and not fresh_b.standing(a["id"], 1030).theirs,
		"receiver restart invalidates the old challenge")
	# Restore the live receiver. Its first accepted wish consumed its challenge.
	phones[b["id"]]["mw"] = b["mw"]
	a["mw"] = MW.new(Keys.key(0), rule, func() -> Variant: return figs[0])
	phones[a["id"]]["mw"] = a["mw"]
	_deliver(a, a["mw"].tap(b["id"], 1500), 1510)
	var sender_replay: Array = _deliver(a, {"send": [{"to": b["id"], "msg": old}]}, 1520)
	check(not sender_replay[0]["r"].ok,
		"a new sender run retires its old wish even while the peer is live")
	b["mw"].tick(62000)
	sender_replay = _deliver(a, {"send": [{"to": b["id"], "msg": old}]}, 62010)
	check(not sender_replay[0]["r"].ok and not b["mw"].standing(a["id"], 62010).theirs,
		"sender restart cannot revive its lapsed wish")
	var c: Dictionary = _phone(2, figs[2])
	var foreign: String = String(c["mw"]._challenge_for(a["id"]).n)
	var wrong: Dictionary = a["mw"]._sign_wish(b["id"], 61040, "1".repeat(32), foreign)
	var wrong_route: Array = _deliver(a, {"send": [{"to": b["id"], "msg": wrong}]}, 62050)
	check(not wrong_route[0]["r"].ok and not b["mw"].standing(a["id"], 62050).theirs,
		"another phone's challenge cannot bind a wish")
	# More accepted wishes than the former nonce cache held cannot revive the old one.
	for i: int in range(300):
		var challenge: String = String(b["mw"]._challenge_for(a["id"]).n)
		var wish: Dictionary = a["mw"]._sign_wish(b["id"], 62000 + i, "%032x" % (i + 10), challenge)
		_deliver(a, {"send": [{"to": b["id"], "msg": wish}]}, 63000 + i)
	b["mw"].tick(130000)
	var prior: Dictionary = b["mw"].standing(a["id"], 130000)
	var old_route: Array = _deliver(a, {"send": [{"to": b["id"], "msg": old}]}, 130001)
	check(not old_route[0]["r"].ok and b["mw"].standing(a["id"], 130001) == prior,
		"old wish stays dead after 300 other messages")


# -- the people and the phones ------------------------------------------------------

## Four people, with more in their birth record than the figure holds (the
## place, the hour): what a phone's journal may hold must never travel.
func _figures() -> Array:
	var out: Array = []
	var born: Array = [
		[1988, 7, 14, 9, 30, -180, "Sao Paulo"],
		[1990, 11, 2, 22, 5, 0, "Lisbon"],
		[1975, 3, 21, 4, 45, 60, "Madrid"],
		[2001, 12, 31, 23, 59, -300, "Quito"],
	]
	for b: Array in born:
		var f: Dictionary = BF.of_local(int(b[0]), int(b[1]), int(b[2]), int(b[3]), int(b[4]), int(b[5]))
		f["place"] = String(b[6])
		f["hour"] = "%02d:%02d" % [int(b[3]), int(b[4])]
		out.append(f)
	return out


## A stand-in phone: its own test key, its own figure (null: none held).
func _phone(key_index: int, figure: Variant, p_rule: Callable = Callable()) -> Dictionary:
	var p: Dictionary = {"figure": figure}
	var k: CryptoKey = Keys.key(key_index)
	p["key"] = k
	p["id"] = Ledger.hexy_id(k)
	p["mw"] = MW.new(k, p_rule if p_rule.is_valid() else rule, func() -> Variant: return p["figure"])
	phones[p["id"]] = p
	return p


## Puts what `result` says must be sent on the wire, in order; each message is
## captured, carried through a JSON round trip, heard by its addressee at
## `now`, and what that phone answers goes on the wire too. Returns every
## hear() answer: [{"by": id, "r": answer}].
func _deliver(from: Dictionary, result: Dictionary, now: int) -> Array:
	return _deliver_many([[from, result]], now)


## The same for several senders whose messages are all on the wire before any
## is heard: [[phone, result], ...]; one queue, so each link keeps its order.
func _deliver_many(sends: Array, now: int) -> Array:
	var queue: Array = []
	for pair: Array in sends:
		for item: Dictionary in (pair[1] as Dictionary)["send"]:
			queue.append([(pair[0] as Dictionary)["id"], item])
	var heard: Array = []
	while not queue.is_empty():
		var q: Array = queue.pop_front()
		var item: Dictionary = q[1]
		capture.append({"from": String(q[0]), "to": String(item["to"]), "msg": (item["msg"] as Dictionary).duplicate(true)})
		var wire: Dictionary = JSON.parse_string(JSON.stringify(item["msg"]))
		var dst: Dictionary = phones[String(item["to"])]
		var r: Dictionary = dst["mw"].hear(String(q[0]), wire, now)
		heard.append({"by": dst["id"], "r": r})
		for s: Dictionary in r["send"]:
			queue.append([dst["id"], s])
	return heard


func _reset() -> void:
	capture = []
	phones = {}


func _kinds() -> Array:
	var out: Array = []
	for c: Dictionary in capture:
		out.append(String((c["msg"] as Dictionary).get("m", "")))
	return out


## Every key of every dictionary at any depth, and every string leaf.
func _walk(v: Variant, keys: Array, leaves: Array) -> void:
	if v is Dictionary:
		for k: Variant in (v as Dictionary):
			keys.append(str(k))
			_walk((v as Dictionary)[k], keys, leaves)
	elif v is Array:
		for e: Variant in (v as Array):
			_walk(e, keys, leaves)
	elif v is String or v is int or v is float:
		leaves.append(v)


func _keys_of(v: Variant) -> Array:
	var keys: Array = []
	var leaves: Array = []
	_walk(v, keys, leaves)
	return keys


func _leaves_of(v: Variant) -> Array:
	var keys: Array = []
	var leaves: Array = []
	_walk(v, keys, leaves)
	return leaves


func _has_any(haystack: Array, needles: Array) -> bool:
	for n: Variant in needles:
		if haystack.has(n):
			return true
	return false


## The values that would give a person's birth away: the instant, the Julian
## day, the longitude of the Sun at birth and at design, the date and time the
## person gave, the place and hour of the record.
func _birth_values(f: Dictionary) -> Array:
	var out: Array = [
		int(f["birth_unix"]), float(f["birth_jd"]), float(f["anchor"]), String(f["place"]), String(f["hour"]),
		String((f["given"] as Dictionary)["date"]), String((f["given"] as Dictionary)["time"]),
		float(((f["personality"] as Dictionary)["sun"] as Dictionary)["longitude"]),
		float(((f["design"] as Dictionary)["sun"] as Dictionary)["longitude"]),
		float((f["design"] as Dictionary)["jd"]), int(float((f["design"] as Dictionary)["unix"])),
	]
	return out


## True when nothing in `captured` (messages) shows the person's birth: no
## chart key, none of the birth values as a leaf (a number or a whole string).
func _no_birth_in(captured: Array, people: Array) -> bool:
	for c: Dictionary in captured:
		var msg: Dictionary = c["msg"]
		if _has_any(_keys_of(msg), CHART_KEYS):
			return false
		var leaves: Array = _leaves_of(msg)
		for f: Dictionary in people:
			if _has_any(leaves, _birth_values(f)):
				return false
	return true


## True when `v` holds none of the figure's keys at any depth.
func _no_figure_keys(v: Variant) -> bool:
	var keys: Array = _keys_of(v)
	return not _has_any(keys, FIGURE_ONLY_KEYS) and not _has_any(keys, CHART_KEYS)


## Every value a phone's script variables hold, as one list (keys of its
## dictionaries and arrays and leaves), so "nothing is held" is proved on the
## whole object and not only on what state() gives out.
func _held_by(mw: Object) -> Array:
	var held: Array = []
	for prop: Dictionary in mw.get_property_list():
		if (int(prop["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
			continue
		var v: Variant = mw.get(String(prop["name"]))
		if v is Dictionary or v is Array:
			held.append(v)
	return held


func _numbers(p: Dictionary, with_id: String) -> Array:
	var r: Dictionary = p["mw"].result_of(with_id)
	return [r.get("sun_figure_distance", null), r.get("sun_line_distance", null)]


func _expected(f1: Dictionary, f2: Dictionary) -> Array:
	var r: Dictionary = BM.compare(f1, f2)
	return [int(r["sun_figure_distance"]), int(r["sun_line_distance"])]


## Both taps, then every message delivered: `first` taps, then `second`.
func _both_tap(first: Dictionary, second: Dictionary, now: int) -> void:
	var t1: Dictionary = first["mw"].tap(second["id"], now)
	_deliver(first, t1, now + 50)
	var t2: Dictionary = second["mw"].tap(first["id"], now + 1000)
	_deliver(second, t2, now + 1050)


# -- the tests -----------------------------------------------------------------

func _test_controls(figs: Array) -> void:
	# the scanner finds what it is meant to find, and is silent on what is clean
	var dirty: Dictionary = {"a": [{"b": {"birth_unix": 5}}]}
	check(_has_any(_keys_of(dirty), CHART_KEYS), "control: the scanner finds a chart key at depth")
	check(not _has_any(_keys_of({"m": "match_wish", "x": [1, 2]}), CHART_KEYS), "control: the scanner is silent on a clean message")
	var f: Dictionary = figs[0]
	check(_has_any(_leaves_of({"x": [{"y": int(f["birth_unix"])}]}), _birth_values(f)), "control: the scanner finds the birth instant at depth")
	check(_has_any(_leaves_of({"place": "Sao Paulo"}), _birth_values(f)), "control: the scanner finds the place")
	# the whitelist
	var need: Dictionary = MW.need_of(f)
	check(not need.is_empty(), "need_of: a whole figure gives its needs")
	var ks: Array = _keys_of(need)
	var only: bool = true
	for k: String in ks:
		if not FIGURE_KEYS.has(k):
			only = false
	check(only and not _has_any(ks, CHART_KEYS), "need_of: only the rule's fields, nothing of the instant, the longitude, the place or the hour (%s)" % str(ks))
	check(int(need["personality"]["sun"]["bits"]) == int(f["personality"]["sun"]["bits"]) and (need["personality"]["earth"] as Dictionary).size() == 2
		and (need["design"]["sun"] as Dictionary).size() == 2 and (need["design"]["earth"] as Dictionary).size() == 2,
		"need_of: the Sun's bits at birth, king wen and line for the four, the profile")
	check(MW.need_of({"refused": "month"}).is_empty() and MW.need_of(null).is_empty() and MW.need_of({}).is_empty(), "need_of: a refused, null or empty figure gives nothing")
	var broken: Array = []
	for what: String in ["line7", "king65", "king0", "profile", "float", "bool", "design", "string", "bits64"]:
		var g: Dictionary = f.duplicate(true)
		match what:
			"line7": g["personality"]["sun"]["line"] = 7
			"king65": g["design"]["earth"]["king_wen"] = 65
			"king0": g["personality"]["earth"]["king_wen"] = 0
			"profile": g["profile"] = "1/1" if String(g["profile"]) != "1/1" else "2/2"
			"float": g["design"]["sun"]["line"] = 2.5
			"bool": g["design"]["sun"]["line"] = true
			"design": g.erase("design")
			"string": g["personality"]["sun"]["king_wen"] = "12"
			"bits64": g["personality"]["sun"]["bits"] = 64
		if not MW.need_of(g).is_empty():
			broken.append(what)
	check(broken.is_empty(), "need_of: refuses a line out of range, a king wen out of range, a profile that is not the Sun lines, a part missing, a float, a bool, a string %s" % str(broken))
	# a floated whole number (what a JSON trip gives) is taken
	var wired: Variant = JSON.parse_string(JSON.stringify(need))
	check(MW.need_of({"personality": wired["personality"], "design": wired["design"], "profile": wired["profile"]}) == need, "need_of: whole numbers after a JSON trip are taken as the same needs")


## The rule gives the same answer on what is sent as on the whole figures: the
## list of fields is exactly what match.gd reads (it would not hold if it read more).
func _test_reduced_figure_is_enough(figs: Array) -> void:
	var same: bool = true
	var pairs: int = 0
	var distinct: Dictionary = {}
	for i in figs.size():
		for j in figs.size():
			if i == j:
				continue
			var whole: Dictionary = BM.compare(figs[i], figs[j])
			var reduced: Dictionary = BM.compare(MW.need_of(figs[i]), MW.need_of(figs[j]))
			pairs += 1
			distinct["%s/%s" % [str(whole["sun_figure_distance"]), str(whole["sun_line_distance"])]] = true
			if whole != reduced:
				same = false
	check(pairs == 12 and same, "the rule answers the same on the needs as on the whole figures, on all %d ordered pairs" % pairs)
	check(distinct.size() >= 2, "the four people do not all give one pair of numbers (%s)" % str(distinct.keys()))


func _test_one_taps(figs: Array) -> void:
	_reset()
	var a: Dictionary = _phone(0, figs[0])
	var b: Dictionary = _phone(1, figs[1])
	var t: Dictionary = a["mw"].tap(b["id"], 1000)
	check(bool(t["ok"]) and (t["send"] as Array).size() == 1, "one taps: one message goes out")
	var wish: Dictionary = (t["send"] as Array)[0]["msg"]
	check(String((t["send"] as Array)[0]["to"]) == String(b["id"]) and String(wish["m"]) == "match_wish", "one taps: it is a wish, addressed to the other")
	var names: Array = wish.keys()
	names.sort()
	var want: Array = Array(MW.WISH_FIELDS)
	want.sort()
	check(names == want, "one taps: the wish holds who asks, who is asked, when, a number used once, the key and the signature, and nothing else %s" % str(names))
	check(String(wish["by"]) == String(a["id"]) and String(wish["to"]) == String(b["id"]) and int(wish["t"]) == 1000, "one taps: by, to and when are the phone's, the other's and the time handed in")
	check(MW.wish_error(wish) == "", "one taps: the wish holds against its own key (signature, id from key)")
	var heard: Array = _deliver(a, t, 1050)
	check(heard.size() == 1 and bool(heard[0]["r"]["ok"]) and (heard[0]["r"]["send"] as Array).is_empty(), "one taps: the other receives it and sends nothing back")
	check(capture.size() == 1 and _kinds() == ["match_wish"], "one taps: the capture holds the one wish")
	check(_no_birth_in(capture, figs), "one taps: the capture holds no birth date, hour, place, figure or line (keys and values searched at any depth)")
	check(_no_figure_keys(capture.map(func(c: Dictionary) -> Dictionary: return c["msg"])), "one taps: no figure key in the capture")
	check(b["mw"].standing(a["id"], 1100) == {"mine": false, "theirs": true} and a["mw"].standing(b["id"], 1100) == {"mine": true, "theirs": false},
		"one taps: the other holds the wish, nobody holds a result")
	check(a["mw"].result_of(b["id"]).is_empty() and b["mw"].result_of(a["id"]).is_empty(), "one taps: no result on either phone")
	check(a["mw"].state() == {"v": 1, "results": {}} and b["mw"].state() == {"v": 1, "results": {}}, "one taps: nothing to store on either phone")


func _test_both_tap(figs: Array) -> void:
	_reset()
	var a: Dictionary = _phone(0, figs[0])
	var b: Dictionary = _phone(1, figs[1])
	var t1: Dictionary = a["mw"].tap(b["id"], 1000)
	_deliver(a, t1, 1050)
	var before: int = capture.size()
	var t2: Dictionary = b["mw"].tap(a["id"], 2000)
	check(bool(t2["ok"]) and (t2["send"] as Array).size() == 2, "both tap: the second tap sends its wish and, the first wish being held, its figure")
	var first_of_two: Dictionary = (t2["send"] as Array)[0]["msg"]
	var second_of_two: Dictionary = (t2["send"] as Array)[1]["msg"]
	check(String(first_of_two["m"]) == "match_wish" and String(second_of_two["m"]) == "match_figure", "both tap: the wish goes before the figure")
	var heard: Array = _deliver(b, t2, 2050)
	var kinds: Array = _kinds()
	check(kinds == ["match_wish", "match_wish", "match_figure", "match_figure"], "both tap: four messages in all: two wishes, two figures %s" % str(kinds))
	check(before == 1, "both tap: before the second tap the capture holds the one wish")
	var expected: Array = _expected(figs[0], figs[1])
	check(_numbers(a, b["id"]) == expected and _numbers(b, a["id"]) == expected, "both tap: both phones keep the two numbers the rule gives for the two figures %s" % str(expected))
	check(_numbers(a, b["id"]) == _numbers(b, a["id"]), "both tap: the two phones keep the same two numbers")
	var kept_by_a: Dictionary = {}
	for h: Dictionary in heard:
		if String(h["by"]) == String(a["id"]) and not (h["r"]["kept"] as Dictionary).is_empty():
			kept_by_a = h["r"]["kept"]
	check(not kept_by_a.is_empty() and String(kept_by_a["peer"]) == String(b["id"]) and kept_by_a.size() == 3, "both tap: the answer that kept it names the Hexy and the two numbers only")
	check(_no_birth_in(capture, [figs[0], figs[1]]), "both tap: no birth instant, date, hour, place or longitude on the wire, figures included")
	# what a figure message holds is exactly the needs, and nothing else
	var exact: bool = true
	for c: Dictionary in capture:
		var msg: Dictionary = c["msg"]
		if String(msg["m"]) != "match_figure":
			continue
		var sender: Dictionary = phones[String(c["from"])]
		if (msg["fig"] as Dictionary) != MW.need_of(sender["figure"]):
			exact = false
		var keys: Array = _keys_of(msg)
		for k: String in keys:
			if not FIGURE_KEYS.has(k):
				exact = false
	check(exact, "both tap: each figure message holds the sender's needs and no other key")
	var signed: bool = true
	for c: Dictionary in capture:
		var msg2: Dictionary = c["msg"]
		if String(msg2["m"]) == "match_figure" and String(msg2["sg"]).length() < 300:
			signed = false
	check(signed, "both tap: each figure message carries a signature")
	# what is stored
	var sa: Dictionary = a["mw"].state()
	var sb: Dictionary = b["mw"].state()
	check(sa == {"v": 1, "results": {String(b["id"]): {"sun_figure_distance": expected[0], "sun_line_distance": expected[1]}}}, "both tap: A's state is the two numbers under B's id")
	check(sb == {"v": 1, "results": {String(a["id"]): {"sun_figure_distance": expected[0], "sun_line_distance": expected[1]}}}, "both tap: B's state is the two numbers under A's id")
	check(_no_figure_keys(sa) and _no_figure_keys(sb), "both tap: no figure key in what is stored")
	var clean: bool = true
	for p: Dictionary in [a, b]:
		for held: Variant in _held_by(p["mw"]):
			# what the object still holds: the results, the nonces seen
			if not _no_figure_keys(held):
				clean = false
	check(clean, "both tap: after the result nothing of either figure or line is held anywhere in either phone (every script variable searched)")
	var sees_results: bool = false
	for held: Variant in _held_by(a["mw"]):
		if held is Dictionary and (held as Dictionary).has(b["id"]):
			sees_results = true
	check(sees_results, "control: the search over every script variable does reach what is held (A's results under B's id)")
	check(a["mw"].standing(b["id"], 3000) == {"mine": false, "theirs": false} and b["mw"].standing(a["id"], 3000) == {"mine": false, "theirs": false},
		"both tap: the two wishes are used up")
	var heard_numbers: bool = true
	for h: Dictionary in heard:
		for n: String in ["sun_figure_distance", "sun_line_distance"]:
			var v: Variant = (h["r"]["kept"] as Dictionary).get(n, null)
			if v != null and (not v is int or int(v) < 0 or int(v) > (6 if n == "sun_figure_distance" else 5)):
				heard_numbers = false
	check(heard_numbers, "both tap: the figure distance is 0..6 and the line distance 0..5, as whole numbers")


func _test_order_and_swap(figs: Array) -> void:
	var expected: Array = _expected(figs[0], figs[1])
	var runs: Array = []
	# A taps first, B taps first, crossed taps, and the two people swapped between the two phones
	for variant: String in ["a_first", "b_first", "crossed", "swapped", "swapped_b_first"]:
		_reset()
		var a: Dictionary = _phone(2, figs[0] if not variant.begins_with("swapped") else figs[1])
		var b: Dictionary = _phone(3, figs[1] if not variant.begins_with("swapped") else figs[0])
		match variant:
			"a_first", "swapped":
				_both_tap(a, b, 1000)
			"b_first", "swapped_b_first":
				_both_tap(b, a, 1000)
			"crossed":
				var ta: Dictionary = a["mw"].tap(b["id"], 1000)
				var tb: Dictionary = b["mw"].tap(a["id"], 1000)
				check((ta["send"] as Array).size() == 1 and (tb["send"] as Array).size() == 1, "crossed taps: each sends only its wish")
				_deliver_many([[a, ta], [b, tb]], 1020)
		runs.append([_numbers(a, b["id"]), _numbers(b, a["id"])])
	var all_same: bool = true
	for r: Array in runs:
		if r[0] != expected or r[1] != expected:
			all_same = false
	check(all_same, "swap: whoever taps first, crossed taps, and the two people swapped between the phones: the same two numbers on both phones %s" % str(runs))


func _test_three_phones(figs: Array) -> void:
	_reset()
	var a: Dictionary = _phone(0, figs[0])
	var b: Dictionary = _phone(1, figs[1])
	var c: Dictionary = _phone(2, figs[2])
	_both_tap(a, b, 1000)
	_both_tap(c, a, 5000)
	check(_numbers(a, b["id"]) == _expected(figs[0], figs[1]) and _numbers(a, c["id"]) == _expected(figs[0], figs[2]), "three phones: A keeps one result under B and one under C, each the rule's for that pair")
	check(_numbers(b, a["id"]) == _numbers(a, b["id"]) and _numbers(c, a["id"]) == _numbers(a, c["id"]), "three phones: B's and C's results equal A's")
	check(b["mw"].result_of(c["id"]).is_empty() and c["mw"].result_of(b["id"]).is_empty(), "three phones: B and C, who never tapped each other, hold nothing of each other")
	check((a["mw"].state()["results"] as Dictionary).size() == 2 and (b["mw"].state()["results"] as Dictionary).size() == 1, "three phones: one result per Hexy tapped")
	check(_no_birth_in(capture, figs), "three phones: no birth instant, date, hour, place or longitude on the wire")


## Both phones call the rule with the same two figures in the same order.
func _test_same_call_on_both(figs: Array) -> void:
	_reset()
	var calls: Array = []
	var recording: Callable = func(x: Dictionary, y: Dictionary) -> Dictionary:
		calls.append(JSON.stringify([x, y]))
		return BM.compare(x, y)
	var a: Dictionary = _phone(4, figs[2], recording)
	var b: Dictionary = _phone(5, figs[3], recording)
	_both_tap(a, b, 1000)
	check(calls.size() == 2 and calls[0] == calls[1], "the rule is called with the same two figures in the same order on both phones")
	var lower: Dictionary = a if String(a["id"]) < String(b["id"]) else b
	var first: Variant = JSON.parse_string(String(calls[0]))
	check(first is Array and (first as Array)[0]["profile"] == MW.need_of(lower["figure"])["profile"], "the figure of the lower id is the first")


func _test_lapse(figs: Array) -> void:
	_reset()
	var a: Dictionary = _phone(0, figs[0])
	var b: Dictionary = _phone(1, figs[1])
	var t: Dictionary = a["mw"].tap(b["id"], 10000)
	_deliver(a, t, 10100)
	var tk: Dictionary = a["mw"].tick(69999)
	check((tk["lapsed"] as Array).is_empty() and bool(a["mw"].standing(b["id"], 69999)["mine"]), "lapse: at 59.999 s the wish still stands")
	tk = a["mw"].tick(70000)
	check(tk["lapsed"] == [{"peer": b["id"], "side": "mine"}] and not bool(a["mw"].standing(b["id"], 70000)["mine"]), "lapse: at 60 s the wish has lapsed and is told once")
	check((a["mw"].tick(70001)["lapsed"] as Array).is_empty(), "lapse: the lapse is told once")
	check((tk["send"] as Array).is_empty() and capture.size() == 1, "lapse: the tick sent nothing")
	tk = b["mw"].tick(70099)
	check((tk["lapsed"] as Array).is_empty() and bool(b["mw"].standing(a["id"], 70099)["theirs"]), "lapse: the held wish stands 60 s from its arrival (59.999 s)")
	tk = b["mw"].tick(70100)
	check(tk["lapsed"] == [{"peer": a["id"], "side": "theirs"}], "lapse: the held wish lapses 60 s from its arrival")
	# the other taps late: nothing more is sent and no figure ever
	var late: Dictionary = b["mw"].tap(a["id"], 80000)
	check(bool(late["ok"]) and (late["send"] as Array).size() == 1 and String((late["send"] as Array)[0]["msg"]["m"]) == "match_wish", "lapse: a late tap sends its wish only, the first wish having lapsed")
	var heard: Array = _deliver(b, late, 80050)
	check((heard[0]["r"]["send"] as Array).is_empty() and capture.size() == 2 and not _kinds().has("match_figure"), "lapse: the late wish finds no live wish: nothing is sent, no figure on the wire")
	check(a["mw"].result_of(b["id"]).is_empty() and b["mw"].result_of(a["id"]).is_empty(), "lapse: no result")
	# a late figure after a lapse (no tick, found out on hearing)
	_reset()
	var a2: Dictionary = _phone(2, figs[0])
	var b2: Dictionary = _phone(3, figs[1])
	var ta: Dictionary = a2["mw"].tap(b2["id"], 0)
	_deliver(a2, ta, 50)
	var tb: Dictionary = b2["mw"].tap(a2["id"], 100)
	var held_wish: Dictionary = (tb["send"] as Array)[0]
	var held_figure: Dictionary = (tb["send"] as Array)[1]
	var r1: Dictionary = a2["mw"].hear(String(b2["id"]), JSON.parse_string(JSON.stringify(held_wish["msg"])), 150)
	check(bool(r1["ok"]) and (r1["send"] as Array).size() == 1, "lapse: A hears B's wish in time and sends its figure")
	var late_fig: Dictionary = a2["mw"].hear(String(b2["id"]), JSON.parse_string(JSON.stringify(held_figure["msg"])), 60000)
	check(not bool(late_fig["ok"]) and (late_fig["send"] as Array).is_empty() and a2["mw"].result_of(b2["id"]).is_empty(), "lapse: B's figure after 60 s is refused, nothing is sent, no result")
	var on_time: Dictionary = b2["mw"].hear(String(a2["id"]), JSON.parse_string(JSON.stringify((r1["send"] as Array)[0]["msg"])), 59000)
	check(bool(on_time["ok"]) and not b2["mw"].result_of(a2["id"]).is_empty(), "lapse: A's figure inside B's 60 s is taken")
	# a re-tap after the lapse is a new wish
	_reset()
	var a3: Dictionary = _phone(2, figs[0])
	var b3: Dictionary = _phone(3, figs[1])
	var first: Dictionary = a3["mw"].tap(b3["id"], 0)
	var again_early: Dictionary = a3["mw"].tap(b3["id"], 59999)
	var again_late: Dictionary = a3["mw"].tap(b3["id"], 60000)
	check(bool(first["ok"]) and not bool(again_early["ok"]) and bool(again_late["ok"]), "lapse: a second tap is refused while the wish stands and goes out as a new wish after the lapse")
	check(String((first["send"] as Array)[0]["msg"]["n"]) != String((again_late["send"] as Array)[0]["msg"]["n"]), "lapse: the new wish has a new number")


## A wish from A to B, made and not yet delivered: {"a", "b", "wish"}.
func _fresh_wish(figs: Array, ka: int = 0, kb: int = 1) -> Dictionary:
	_reset()
	var a: Dictionary = _phone(ka, figs[0])
	var b: Dictionary = _phone(kb, figs[1])
	var t: Dictionary = a["mw"].tap(b["id"], 1000)
	return {"a": a, "b": b, "wish": (t["send"] as Array)[0]["msg"]}


func _refused_and_unchanged(b: Dictionary, a: Dictionary, msg: Dictionary, want_reason: String, label: String) -> void:
	var wire: Dictionary = JSON.parse_string(JSON.stringify(msg))
	var r: Dictionary = b["mw"].hear(String(a["id"]), wire, 2000)
	check(not bool(r["ok"]) and String(r["reason"]) == want_reason and (r["send"] as Array).is_empty() and (r["kept"] as Dictionary).is_empty(),
		"%s: refused (%s), nothing sent, nothing kept" % [label, String(r["reason"])])
	check(b["mw"].standing(a["id"], 2000) == {"mine": false, "theirs": false} and b["mw"].state() == {"v": 1, "results": {}},
		"%s: nothing changed" % label)


func _test_forged_and_unsigned(figs: Array) -> void:
	var s: Dictionary = _fresh_wish(figs)
	var a: Dictionary = s["a"]
	var b: Dictionary = s["b"]
	var wish: Dictionary = s["wish"]
	var c: Dictionary = _phone(2, figs[2])
	# forged
	var bad_sig: Dictionary = wish.duplicate()
	var sg: String = String(bad_sig["sg"])
	bad_sig["sg"] = sg.substr(0, 10) + ("B" if sg[10] != "B" else "C") + sg.substr(11)
	_refused_and_unchanged(b, a, bad_sig, "forged", "forged (a signature changed)")
	var bad_time: Dictionary = wish.duplicate()
	bad_time["t"] = int(wish["t"]) + 1
	_refused_and_unchanged(b, a, bad_time, "forged", "forged (the time changed)")
	var bad_nonce: Dictionary = wish.duplicate()
	bad_nonce["n"] = "0".repeat(32)
	_refused_and_unchanged(b, a, bad_nonce, "forged", "forged (the number changed)")
	var as_c: Dictionary = wish.duplicate()
	as_c["by"] = c["id"]
	_refused_and_unchanged(b, a, as_c, "forged", "forged (another id on A's key)")
	var c_signs: Dictionary = (c["mw"].tap(b["id"], 1000)["send"] as Array)[0]["msg"]
	var c_as_a: Dictionary = c_signs.duplicate()
	c_as_a["by"] = a["id"]
	_refused_and_unchanged(b, a, c_as_a, "forged", "forged (C's wish under A's id)")
	var key_swapped: Dictionary = c_signs.duplicate()
	key_swapped["by"] = a["id"]
	key_swapped["pk"] = wish["pk"]
	_refused_and_unchanged(b, a, key_swapped, "forged", "forged (C's signature under A's key)")
	# unsigned and malformed
	var no_sg: Dictionary = wish.duplicate()
	no_sg.erase("sg")
	_refused_and_unchanged(b, a, no_sg, "unsigned", "unsigned (no signature)")
	var empty_sg: Dictionary = wish.duplicate()
	empty_sg["sg"] = ""
	_refused_and_unchanged(b, a, empty_sg, "unsigned", "unsigned (an empty signature)")
	var no_pk: Dictionary = wish.duplicate()
	no_pk.erase("pk")
	_refused_and_unchanged(b, a, no_pk, "unsigned", "unsigned (no key)")
	var extra: Dictionary = wish.duplicate()
	extra["figure"] = {"line": 3}
	_refused_and_unchanged(b, a, extra, "not a wish", "malformed (a field more)")
	var no_to: Dictionary = wish.duplicate()
	no_to.erase("to")
	_refused_and_unchanged(b, a, no_to, "not a wish", "malformed (a field less)")
	var version: Dictionary = wish.duplicate()
	version["v"] = 2
	_refused_and_unchanged(b, a, version, "not a wish", "malformed (another version)")
	# none of that burned the genuine wish
	var genuine: Dictionary = b["mw"].hear(String(a["id"]), JSON.parse_string(JSON.stringify(wish)), 2100)
	check(bool(genuine["ok"]) and bool(b["mw"].standing(a["id"], 2100)["theirs"]), "forged and unsigned: the genuine wish is still taken afterwards")


func _test_replayed(figs: Array) -> void:
	var s: Dictionary = _fresh_wish(figs)
	var a: Dictionary = s["a"]
	var b: Dictionary = s["b"]
	var wish: Dictionary = s["wish"]
	var wire: Dictionary = JSON.parse_string(JSON.stringify(wish))
	var first: Dictionary = b["mw"].hear(String(a["id"]), wire, 1000)
	var second: Dictionary = b["mw"].hear(String(a["id"]), wire, 50000)
	check(bool(first["ok"]) and not bool(second["ok"]) and String(second["reason"]) == "replayed" and (second["send"] as Array).is_empty(), "replayed: the same wish heard twice is refused the second time")
	check((b["mw"].tick(61000)["lapsed"] as Array).size() == 1, "replayed: the second hearing did not renew the first (it lapsed 60 s after the first)")
	# after a completed match the old wish and the old figure change nothing
	_reset()
	var a2: Dictionary = _phone(0, figs[0])
	var b2: Dictionary = _phone(1, figs[1])
	var ta: Dictionary = a2["mw"].tap(b2["id"], 1000)
	_deliver(a2, ta, 1050)
	var tb: Dictionary = b2["mw"].tap(a2["id"], 2000)
	_deliver(b2, tb, 2050)
	var done: Array = _numbers(a2, b2["id"])
	var old_wish_a: Dictionary = (ta["send"] as Array)[0]["msg"]
	var old_figure_a: Dictionary = {}
	for c: Dictionary in capture:
		if String(c["from"]) == String(a2["id"]) and String((c["msg"] as Dictionary)["m"]) == "match_figure":
			old_figure_a = c["msg"]
	var count: int = capture.size()
	var r1: Dictionary = b2["mw"].hear(String(a2["id"]), JSON.parse_string(JSON.stringify(old_wish_a)), 2100)
	var r2: Dictionary = b2["mw"].hear(String(a2["id"]), JSON.parse_string(JSON.stringify(old_figure_a)), 2100)
	check(not bool(r1["ok"]) and String(r1["reason"]) == "replayed" and (r1["send"] as Array).is_empty(), "replayed: the first wish heard again after the match is refused")
	check(not bool(r2["ok"]) and (r2["send"] as Array).is_empty() and (r2["kept"] as Dictionary).is_empty(), "replayed: the figure heard again after the match is refused")
	check(_numbers(a2, b2["id"]) == done and _numbers(b2, a2["id"]) == done and capture.size() == count, "replayed: the result is as it was and nothing more went out")
	# the same wish, carried again at a time when the other has tapped, starts nothing
	var tb2: Dictionary = b2["mw"].tap(a2["id"], 3000)
	check(bool(tb2["ok"]) and (tb2["send"] as Array).size() == 1, "replayed: a new tap needs a new wish from the other (the old one does not stand in)")


func _test_misaddressed(figs: Array) -> void:
	var s: Dictionary = _fresh_wish(figs)
	var a: Dictionary = s["a"]
	var b: Dictionary = s["b"]
	var c: Dictionary = _phone(2, figs[2])
	var for_c: Dictionary = (a["mw"].tap(c["id"], 1000)["send"] as Array)[0]["msg"]
	_refused_and_unchanged(b, a, for_c, "misaddressed", "misaddressed (a wish for C heard by B)")
	# a genuine wish for B, carried by C
	var wish: Dictionary = s["wish"]
	var r: Dictionary = b["mw"].hear(String(c["id"]), JSON.parse_string(JSON.stringify(wish)), 2000)
	check(not bool(r["ok"]) and String(r["reason"]) == "carried by another phone" and (r["send"] as Array).is_empty() and b["mw"].standing(a["id"], 2000) == {"mine": false, "theirs": false},
		"misaddressed: A's wish carried by C is refused (the sender must be the asker)")
	var r2: Dictionary = b["mw"].hear(String(b["id"]), JSON.parse_string(JSON.stringify(wish)), 2000)
	check(not bool(r2["ok"]) and b["mw"].standing(a["id"], 2000) == {"mine": false, "theirs": false}, "misaddressed: nothing is taken as from itself")
	# a wish aimed at oneself
	check(not bool(a["mw"].tap(a["id"], 1500)["ok"]) and not bool(a["mw"].tap("nobody", 1500)["ok"]), "misaddressed: no tap on oneself or on something that is not a Hexy")
	# a figure for another phone
	_reset()
	var a2: Dictionary = _phone(0, figs[0])
	var b2: Dictionary = _phone(1, figs[1])
	var c2: Dictionary = _phone(2, figs[2])
	var ta: Dictionary = a2["mw"].tap(b2["id"], 1000)
	_deliver(a2, ta, 1050)
	var tb: Dictionary = b2["mw"].tap(a2["id"], 1100)
	var fig_b: Dictionary = (tb["send"] as Array)[1]["msg"]
	var elsewhere: Dictionary = fig_b.duplicate(true)
	elsewhere["to"] = c2["id"]
	var r3: Dictionary = a2["mw"].hear(String(b2["id"]), JSON.parse_string(JSON.stringify(elsewhere)), 1200)
	check(not bool(r3["ok"]) and String(r3["reason"]) == "misaddressed" and a2["mw"].result_of(b2["id"]).is_empty(), "misaddressed: a figure for another phone is refused")
	var r4: Dictionary = a2["mw"].hear(String(c2["id"]), JSON.parse_string(JSON.stringify(fig_b)), 1200)
	check(not bool(r4["ok"]) and String(r4["reason"]) == "no wish held for this Hexy" and a2["mw"].result_of(c2["id"]).is_empty() and a2["mw"].result_of(b2["id"]).is_empty(),
		"misaddressed: B's figure carried by C, who holds no wish with A, is refused")


func _test_no_figure(figs: Array) -> void:
	_reset()
	var a: Dictionary = _phone(0, null)
	var b: Dictionary = _phone(1, figs[1])
	var t: Dictionary = a["mw"].tap(b["id"], 1000)
	check(not bool(t["ok"]) and String(t["reason"]) == MW.REASON_NO_FIGURE and (t["send"] as Array).is_empty(), "no figure: a tap on a phone with no birth figure is refused with the reason (%s)" % String(t["reason"]))
	check(a["mw"].standing(b["id"], 1000) == {"mine": false, "theirs": false}, "no figure: no wish stands")
	# a figure that was refused is none
	a["figure"] = BF.of_local(2020, 13, 1, 0, 0, 0)
	check(not bool(a["mw"].tap(b["id"], 1000)["ok"]), "no figure: a refused figure is none")
	a["figure"] = {"personality": {}, "design": {}, "profile": "1/1"}
	check(not bool(a["mw"].tap(b["id"], 1000)["ok"]), "no figure: a figure with parts missing is none")
	check(capture.is_empty(), "no figure: nothing was put on the wire")
	# B asks the phone with no figure: it holds the wish, answers nothing, cannot tap
	a["figure"] = null
	var tb: Dictionary = b["mw"].tap(a["id"], 2000)
	var heard: Array = _deliver(b, tb, 2050)
	check(bool(heard[0]["r"]["ok"]) and (heard[0]["r"]["send"] as Array).is_empty() and capture.size() == 1, "no figure: it holds B's wish and sends nothing (no figure to send)")
	check(not bool(a["mw"].tap(b["id"], 2100)["ok"]) and capture.size() == 1, "no figure: and it still cannot tap")
	# the birth is given later; then the tap goes out with the figure at once
	a["figure"] = figs[0]
	var late: Dictionary = a["mw"].tap(b["id"], 3000)
	check(bool(late["ok"]) and (late["send"] as Array).size() == 2, "no figure: once the birth is given the tap sends its wish and its figure (B's wish stands)")
	_deliver(a, late, 3050)
	check(_numbers(a, b["id"]) == _expected(figs[0], figs[1]) and _numbers(b, a["id"]) == _expected(figs[0], figs[1]), "no figure: and both keep the two numbers")
	# the figure goes away between the tap and the answer
	_reset()
	var a2: Dictionary = _phone(0, figs[0])
	var b2: Dictionary = _phone(1, figs[1])
	_deliver(a2, a2["mw"].tap(b2["id"], 1000), 1050)
	a2["figure"] = null
	var tb2: Dictionary = b2["mw"].tap(a2["id"], 2000)
	var heard2: Array = _deliver(b2, tb2, 2050)
	var refused_for_figure: bool = false
	for h: Dictionary in heard2:
		if String(h["by"]) == String(a2["id"]) and String(h["r"]["reason"]) == MW.REASON_NO_FIGURE:
			refused_for_figure = true
	check(refused_for_figure and a2["mw"].result_of(b2["id"]).is_empty() and b2["mw"].result_of(a2["id"]).is_empty(), "no figure: a phone that lost its figure sends none and keeps no result")
	check(_kinds() == ["match_wish", "match_wish", "match_figure"], "no figure: only B's figure went out %s" % str(_kinds()))


## Figure messages that must change nothing, then the genuine one.
func _test_figure_gates(figs: Array) -> void:
	_reset()
	var a: Dictionary = _phone(0, figs[0])
	var b: Dictionary = _phone(1, figs[1])
	var c: Dictionary = _phone(2, figs[2])
	var ta: Dictionary = a["mw"].tap(b["id"], 1000)
	_deliver(a, ta, 1050)
	var tb: Dictionary = b["mw"].tap(a["id"], 1100)
	var wish_b: Dictionary = JSON.parse_string(JSON.stringify((tb["send"] as Array)[0]["msg"]))
	var fig_b: Dictionary = JSON.parse_string(JSON.stringify((tb["send"] as Array)[1]["msg"]))
	var r: Dictionary = a["mw"].hear(String(b["id"]), wish_b, 1150)
	check(bool(r["ok"]) and (r["send"] as Array).size() == 1, "figure gates: A holds both wishes and has sent its figure")
	var cases: Array = []
	var m1: Dictionary = fig_b.duplicate(true)
	m1["fig"]["personality"]["sun"]["line"] = 7
	cases.append([m1, "the figure is not whole", "a line out of range"])
	var m2: Dictionary = fig_b.duplicate(true)
	m2["fig"]["profile"] = "6/6" if String(m2["fig"]["profile"]) != "6/6" else "5/5"
	cases.append([m2, "the figure is not whole", "a profile that is not the Sun lines"])
	var m3: Dictionary = fig_b.duplicate(true)
	m3["fig"].erase("design")
	cases.append([m3, "the figure is not whole", "a part missing"])
	var m4: Dictionary = fig_b.duplicate(true)
	m4["wish"] = "f".repeat(32)
	cases.append([m4, "answers another wish", "another wish of the sender"])
	var m5: Dictionary = fig_b.duplicate(true)
	m5["answers"] = "f".repeat(32)
	cases.append([m5, "answers another wish", "another wish of the receiver"])
	var m6: Dictionary = fig_b.duplicate(true)
	m6["extra"] = 1
	cases.append([m6, "not a figure", "a field more"])
	var m7: Dictionary = fig_b.duplicate(true)
	m7.erase("fig")
	cases.append([m7, "not a figure", "no figure"])
	var m8: Dictionary = fig_b.duplicate(true)
	m8["v"] = 9
	cases.append([m8, "not a figure", "another version"])
	for item: Array in cases:
		var rr: Dictionary = a["mw"].hear(String(b["id"]), item[0], 1200)
		check(not bool(rr["ok"]) and String(rr["reason"]) == String(item[1]) and (rr["send"] as Array).is_empty() and (rr["kept"] as Dictionary).is_empty()
			and a["mw"].result_of(b["id"]).is_empty() and a["mw"].standing(b["id"], 1200) == {"mine": true, "theirs": true},
			"figure gates: %s changes nothing (%s)" % [String(item[2]), String(rr["reason"])])
	var from_c: Dictionary = a["mw"].hear(String(c["id"]), fig_b.duplicate(true), 1200)
	check(not bool(from_c["ok"]) and a["mw"].result_of(c["id"]).is_empty(), "figure gates: a figure from a phone that holds no wish with A changes nothing")
	# a figure with more inside it than the rule reads is taken for what it needs only
	var padded: Dictionary = fig_b.duplicate(true)
	padded["fig"]["birth_unix"] = 584000000
	padded["fig"]["personality"]["sun"]["longitude"] = 12.5
	padded["fig"]["place"] = "Madrid"
	var ok: Dictionary = a["mw"].hear(String(b["id"]), padded, 1300)
	var expected: Array = _expected(figs[0], figs[1])
	check(bool(ok["ok"]) and _numbers(a, b["id"]) == expected, "figure gates: the genuine figure, with fields more inside, gives the same two numbers")
	check(_no_figure_keys(a["mw"].state()) and _no_figure_keys(_held_by(a["mw"])), "figure gates: and none of it, nor of what it carried more, is held")


## A rule that does not answer, or answers out of range, keeps nothing.
func _test_rule_gates(figs: Array) -> void:
	var r_absent: Callable = func(_a: Dictionary, _b: Dictionary) -> Dictionary: return {"absent": "a birth figure is missing or was refused"}
	var r_seven: Callable = func(_a: Dictionary, _b: Dictionary) -> Dictionary: return {"sun_figure_distance": 7, "sun_line_distance": 1}
	var r_six: Callable = func(_a: Dictionary, _b: Dictionary) -> Dictionary: return {"sun_figure_distance": 1, "sun_line_distance": 6}
	var r_minus: Callable = func(_a: Dictionary, _b: Dictionary) -> Dictionary: return {"sun_figure_distance": -1, "sun_line_distance": 1}
	var r_half: Callable = func(_a: Dictionary, _b: Dictionary) -> Dictionary: return {"sun_figure_distance": 1.5, "sun_line_distance": 1}
	var r_none: Callable = func(_a: Dictionary, _b: Dictionary) -> Dictionary: return {"profile1": "1/1"}
	var r_null: Callable = func(_a: Dictionary, _b: Dictionary) -> Variant: return null
	var rules: Array = [
		["a rule that says it is absent", r_absent], ["a figure distance of 7", r_seven],
		["a line distance of 6", r_six], ["a negative distance", r_minus],
		["a fractional distance", r_half], ["no numbers", r_none], ["a rule that answers nothing", r_null],
	]
	for item: Array in rules:
		_reset()
		var a: Dictionary = _phone(0, figs[0], item[1])
		var b: Dictionary = _phone(1, figs[1], item[1])
		_both_tap(a, b, 1000)
		check(a["mw"].result_of(b["id"]).is_empty() and b["mw"].result_of(a["id"]).is_empty() and a["mw"].state()["results"] == {}
			and a["mw"].standing(b["id"], 3000) == {"mine": false, "theirs": false},
			"rule gates: %s keeps nothing and the wishes are used up" % String(item[0]))
	# no rule handed in
	_reset()
	var a2: Dictionary = _phone(0, figs[0])
	var b2: Dictionary = _phone(1, figs[1])
	var none: Object = MW.new(Keys.key(1), Callable(), func() -> Variant: return figs[1])
	phones[b2["id"]]["mw"] = none
	_both_tap(a2, b2, 1000)
	check(none.result_of(a2["id"]).is_empty() and not a2["mw"].result_of(b2["id"]).is_empty(), "rule gates: a phone with no rule handed in keeps nothing (the other, with one, keeps its result)")
	# the whole answer of the rule is not kept: only two numbers
	_reset()
	var a3: Dictionary = _phone(0, figs[0])
	var b3: Dictionary = _phone(1, figs[1])
	_both_tap(a3, b3, 1000)
	var stored: Dictionary = a3["mw"].result_of(b3["id"])
	var names: Array = stored.keys()
	names.sort()
	# (gd6 connect, owner 2026-11-17) beside the two numbers: the seven relation rows and the friend's design Moon.
	check(names.has("sun_figure_distance") and names.has("sun_line_distance") and names.all(func(k): return ["sun_figure_distance", "sun_line_distance", "rows", "their_moon"].has(k)), "rule gates: of everything the rule answers, only the two numbers, the seven rows and the friend's Moon are kept %s" % str(names))
	var whole: Dictionary = BM.compare(figs[0], figs[1])
	var held: Array = _keys_of(a3["mw"].state())
	check(not _has_any(held, ["profile1", "profile2", "profile_compatibility", "lines_compatibility", "profile1_hexagram", "profile1_line", "compatibility"]) and whole.has("lines_compatibility"),
		"rule gates: not the profiles, the profile relation, nor the aspects' king wen numbers and lines")


func _test_state_round_trip(figs: Array) -> void:
	_reset()
	var a: Dictionary = _phone(0, figs[0])
	var b: Dictionary = _phone(1, figs[1])
	_both_tap(a, b, 1000)
	var saved: Dictionary = a["mw"].state()
	var back: Variant = JSON.parse_string(JSON.stringify(saved))
	var fresh: Object = MW.new(Keys.key(0), rule, func() -> Variant: return null)
	check(fresh.load_state(back) and fresh.result_of(b["id"]) == a["mw"].result_of(b["id"]) and fresh.state() == saved, "state: what was stored, after a JSON trip, is taken back and gives the same state")
	var untouched: Object = MW.new(Keys.key(0), rule, func() -> Variant: return null)
	var id_b: String = String(b["id"])
	var bad: Array = [
		null, [], {}, {"v": 1}, {"v": 2, "results": {}}, {"v": 1, "results": []},
		{"v": 1, "results": {"x": {"sun_figure_distance": 1, "sun_line_distance": 1}}},
		{"v": 1, "results": {id_b: {}}},
		{"v": 1, "results": {id_b: {"sun_figure_distance": 1}}},
		{"v": 1, "results": {id_b: {"sun_figure_distance": 7, "sun_line_distance": 1}}},
		{"v": 1, "results": {id_b: {"sun_figure_distance": 1, "sun_line_distance": 6}}},
		{"v": 1, "results": {id_b: {"sun_figure_distance": 1, "sun_line_distance": 1, "king_wen": 5}}},
		{"v": 1, "results": {id_b: {"king_wen": 5, "line": 3}}},
		{"v": 1, "results": {id_b: {"sun_figure_distance": 1, "sun_line_distance": 1}}, "figure": {}},
	]
	var accepted: int = 0
	for candidate: Variant in bad:
		if untouched.load_state(candidate):
			accepted += 1
	check(accepted == 0, "state: a state that is not exactly the results (an id that is not a Hexy, a missing, extra or out-of-range number, a field more) is refused (%d taken)" % accepted)
	check(untouched.state() == {"v": 1, "results": {}}, "state: and a refused state changes nothing")
	check(a["mw"].state().keys().size() == 2 and (a["mw"].state()["results"][id_b] as Dictionary).has("sun_figure_distance") and (a["mw"].state()["results"][id_b] as Dictionary).has("sun_line_distance"), "state: it gives out two parts, the version and the results, each result the two numbers (and the rows and Moon)")


func _test_tap_edges(figs: Array) -> void:
	_reset()
	var nokey: Object = MW.new(null, rule, func() -> Variant: return figs[0])
	var b: Dictionary = _phone(1, figs[1])
	check(not bool(nokey.tap(b["id"], 0)["ok"]) and nokey.my_id() == "", "tap edges: a phone with no key cannot tap and has no id")
	var a: Dictionary = _phone(0, figs[0])
	check(a["mw"].my_id() == Ledger.hexy_id(Keys.key(0)), "tap edges: the phone's id is the hash of its key, the Hexy's id of the wallet")
	var t: Dictionary = a["mw"].tap(b["id"], 5)
	check(bool(t["ok"]) and not bool(a["mw"].tap(b["id"], 6)["ok"]) and String(a["mw"].tap(b["id"], 6)["reason"]) == "a wish to this Hexy is already out", "tap edges: a second tap while the wish stands is refused with the reason")
	var m: Dictionary = a["mw"].hear(String(b["id"]), {"m": "skill_ask"}, 10)
	check(not bool(m["ok"]) and (m["send"] as Array).is_empty(), "tap edges: a message of another kind is none of the match's")
	# a wish after a JSON round trip is the same wish
	var wire: Variant = JSON.parse_string(JSON.stringify((t["send"] as Array)[0]["msg"]))
	check(MW.wish_error(wire) == "", "tap edges: a wish still holds after a JSON round trip (numbers as floats)")
	check(MW.wish_error(null) == "not a wish" and MW.wish_error({}) == "not a wish" and MW.wish_error({"m": "match_wish"}) == "unsigned", "tap edges: null and empty are no wish, a wish with no signature is unsigned")


## The mesh does not promise arrival or order: again() says the pending messages
## once more, and a message that came too early is taken when it comes again.
func _test_again(figs: Array) -> void:
	_reset()
	var a: Dictionary = _phone(0, figs[0])
	var b: Dictionary = _phone(1, figs[1])
	var t: Dictionary = a["mw"].tap(b["id"], 1000)
	# the wish is lost on the way; A says it again, the very same wish
	var again: Dictionary = a["mw"].again(b["id"], 5000)
	check(bool(again["ok"]) and (again["send"] as Array).size() == 1 and (again["send"] as Array)[0]["msg"] == (t["send"] as Array)[0]["msg"], "again: a wish that stands is said again, the same signed wish")
	_deliver(a, again, 5050)
	check(b["mw"].standing(a["id"], 5100)["theirs"], "again: the wish that was lost is taken when it comes again")
	var twice: Dictionary = b["mw"].hear(String(a["id"]), JSON.parse_string(JSON.stringify((t["send"] as Array)[0]["msg"])), 5200)
	check(not bool(twice["ok"]) and String(twice["reason"]) == "replayed", "again: and the first copy, arriving late, is refused as replayed")
	check((a["mw"].again("f".repeat(64), 5000)["send"] as Array).is_empty() and (b["mw"].again(a["id"], 5000)["send"] as Array).is_empty(), "again: nothing to say to a Hexy with no wish of this phone's")
	# a figure that comes before the wish it names is lost, and said again
	var tb: Dictionary = b["mw"].tap(a["id"], 6000)
	var wish_b: Dictionary = JSON.parse_string(JSON.stringify((tb["send"] as Array)[0]["msg"]))
	var fig_b: Dictionary = JSON.parse_string(JSON.stringify((tb["send"] as Array)[1]["msg"]))
	var early: Dictionary = a["mw"].hear(String(b["id"]), fig_b, 6050)
	check(not bool(early["ok"]) and (early["send"] as Array).is_empty() and a["mw"].result_of(b["id"]).is_empty(), "again: a figure before the wish it names changes nothing")
	var r: Dictionary = a["mw"].hear(String(b["id"]), wish_b, 6100)
	check(bool(r["ok"]) and (r["send"] as Array).size() == 1, "again: then the wish comes and A sends its figure")
	var back: Dictionary = b["mw"].again(a["id"], 6200)
	check((back["send"] as Array).size() == 2, "again: B says its wish and its figure once more")
	var heard: Array = _deliver(b, back, 6250)
	check(not bool(heard[0]["r"]["ok"]) and bool(heard[1]["r"]["ok"]), "again: A refuses the wish it holds and takes the figure it lacked")
	_deliver(a, r, 6300)
	var expected: Array = _expected(figs[0], figs[1])
	check(_numbers(a, b["id"]) == expected and _numbers(b, a["id"]) == expected, "again: both phones keep the same two numbers")
	check((a["mw"].again(b["id"], 6400)["send"] as Array).is_empty() and (b["mw"].again(a["id"], 6400)["send"] as Array).is_empty(), "again: after the result there is nothing to say")
	# a lapsed wish is not said again
	_reset()
	var a2: Dictionary = _phone(2, figs[0])
	var b2: Dictionary = _phone(3, figs[1])
	a2["mw"].tap(b2["id"], 0)
	check((a2["mw"].again(b2["id"], 59999)["send"] as Array).size() == 1 and (a2["mw"].again(b2["id"], 60000)["send"] as Array).is_empty(), "again: a wish is said again until it lapses, never after")


## The base64 signature of `key_index`'s key over the digest of a figure message.
func _sign_figure(key_index: int, by: String, to: String, wish: String, answers: String, need: Dictionary) -> String:
	var sig: PackedByteArray = Crypto.new().sign(HashingContext.HASH_SHA256, MW.figure_digest(by, to, wish, answers, need), Keys.key(key_index))
	return Marshalls.raw_to_base64(sig)


## A figure message that is not B's own, for A's standing pair of wishes, changes
## nothing at hear(): no result, nothing sent, the wishes still standing.
func _test_figure_signature(figs: Array) -> void:
	_reset()
	var a: Dictionary = _phone(0, figs[0])
	var b: Dictionary = _phone(1, figs[1])
	var c: Dictionary = _phone(2, figs[2])
	# an old pair of wishes: B's figure for it is made and kept back
	_deliver(a, a["mw"].tap(b["id"], 0), 50)
	var tb1: Dictionary = b["mw"].tap(a["id"], 100)
	var fig_b1: Dictionary = JSON.parse_string(JSON.stringify((tb1["send"] as Array)[1]["msg"]))
	a["mw"].hear(String(b["id"]), JSON.parse_string(JSON.stringify((tb1["send"] as Array)[0]["msg"])), 150)
	# the new pair, after both old wishes lapsed: B's wish reaches A, B's figure is kept back
	var ta2: Dictionary = a["mw"].tap(b["id"], 61000)
	_deliver(a, ta2, 61050)
	var tb2: Dictionary = b["mw"].tap(a["id"], 61100)
	check((tb2["send"] as Array).size() == 2, "figure signature: B's second tap sends its wish and its figure")
	var wish_b2: Dictionary = JSON.parse_string(JSON.stringify((tb2["send"] as Array)[0]["msg"]))
	var fig_b2: Dictionary = JSON.parse_string(JSON.stringify((tb2["send"] as Array)[1]["msg"]))
	var sent_by_a: Dictionary = a["mw"].hear(String(b["id"]), wish_b2, 61150)
	check(bool(sent_by_a["ok"]) and (sent_by_a["send"] as Array).size() == 1, "figure signature: A holds the new pair and has sent its figure")
	var fig_a2: Dictionary = (sent_by_a["send"] as Array)[0]["msg"]
	var n_b2: String = String(fig_b2["wish"])
	var n_a2: String = String(fig_b2["answers"])
	var n_b1: String = String(fig_b1["wish"])
	check(n_b1 != n_b2 and String(fig_b1["answers"]) != n_a2, "figure signature: the old pair and the new pair name other wishes")
	var need_b: Dictionary = MW.need_of(figs[1])
	# control: the test's own spelling of what is signed is the code's (RSA PKCS#1 v1.5 is deterministic)
	var own_sig: PackedByteArray = Marshalls.base64_to_raw(String(fig_b2["sg"]))
	check(Crypto.new().verify(HashingContext.HASH_SHA256, MW.figure_digest(String(b["id"]), String(a["id"]), n_b2, n_a2, need_b), own_sig, Keys.key(1)),
		"control: the figure's signature is B's key over (B, A, B's wish, A's wish, the needs), as the test spells it")
	check(not Crypto.new().verify(HashingContext.HASH_SHA256, MW.figure_digest(String(b["id"]), String(a["id"]), n_b1, n_a2, need_b), own_sig, Keys.key(1)),
		"control: and over no other wish")
	check(MW.need_of(fig_b2["fig"]) == need_b and String(fig_b1["sg"]) != String(fig_b2["sg"]), "control: the two figures hold the same needs and differ in what they are bound to")
	var cases: Array = []
	var no_sg: Dictionary = fig_b2.duplicate(true)
	no_sg.erase("sg")
	cases.append([no_sg, "unsigned", "no signature"])
	var empty_sg: Dictionary = fig_b2.duplicate(true)
	empty_sg["sg"] = ""
	cases.append([empty_sg, "unsigned", "an empty signature"])
	var junk_sg: Dictionary = fig_b2.duplicate(true)
	junk_sg["sg"] = "AAAA"
	cases.append([junk_sg, "forged", "a signature that is not one"])
	var by_c: Dictionary = fig_b2.duplicate(true)
	by_c["sg"] = _sign_figure(2, String(b["id"]), String(a["id"]), n_b2, n_a2, need_b)
	cases.append([by_c, "forged", "a signature by another key (C's, over the right fields)"])
	var by_a: Dictionary = fig_b2.duplicate(true)
	by_a["sg"] = String(fig_a2["sg"])
	cases.append([by_a, "forged", "A's own signature on B's figure"])
	var other_receiver: Dictionary = fig_b2.duplicate(true)
	other_receiver["sg"] = _sign_figure(1, String(b["id"]), String(c["id"]), n_b2, n_a2, need_b)
	cases.append([other_receiver, "forged", "B's signature for another receiver"])
	cases.append([fig_b1, "answers another wish", "B's own figure, valid, bound to its older wish"])
	var rebound: Dictionary = fig_b1.duplicate(true)
	rebound["wish"] = n_b2
	rebound["answers"] = n_a2
	cases.append([rebound, "forged", "B's older figure moved onto the new wishes"])
	var half_rebound: Dictionary = fig_b2.duplicate(true)
	half_rebound["wish"] = n_b1
	cases.append([half_rebound, "answers another wish", "the new figure moved onto the older wish"])
	var changed_line: Dictionary = fig_b2.duplicate(true)
	var earth_line: int = int(changed_line["fig"]["personality"]["earth"]["line"])
	changed_line["fig"]["personality"]["earth"]["line"] = earth_line % 6 + 1
	cases.append([changed_line, "forged", "a line changed after signing"])
	var changed_king: Dictionary = fig_b2.duplicate(true)
	var king: int = int(changed_king["fig"]["design"]["sun"]["king_wen"])
	changed_king["fig"]["design"]["sun"]["king_wen"] = king % 64 + 1
	cases.append([changed_king, "forged", "a king wen number changed after signing"])
	var changed_bits: Dictionary = fig_b2.duplicate(true)
	var bits: int = int(changed_bits["fig"]["personality"]["sun"]["bits"])
	changed_bits["fig"]["personality"]["sun"]["bits"] = bits ^ 1
	cases.append([changed_bits, "forged", "the Sun's bits changed after signing"])
	cases.append([fig_a2, "misaddressed", "A's own figure sent back to A"])
	for item: Array in cases:
		var rr: Dictionary = a["mw"].hear(String(b["id"]), JSON.parse_string(JSON.stringify(item[0])), 61200)
		check(not bool(rr["ok"]) and String(rr["reason"]) == String(item[1]) and (rr["send"] as Array).is_empty() and (rr["kept"] as Dictionary).is_empty()
			and a["mw"].result_of(b["id"]).is_empty() and a["mw"].state() == {"v": 1, "results": {}}
			and a["mw"].standing(b["id"], 61200) == {"mine": true, "theirs": true},
			"figure signature: %s changes nothing (%s)" % [String(item[2]), String(rr["reason"])])
	# the same figure carried under another phone's id is none either
	var carried: Dictionary = a["mw"].hear(String(c["id"]), JSON.parse_string(JSON.stringify(fig_b2)), 61200)
	check(not bool(carried["ok"]) and a["mw"].result_of(c["id"]).is_empty() and a["mw"].result_of(b["id"]).is_empty(), "figure signature: B's figure handed in as C's changes nothing")
	# none of that burned the genuine figure: B's own, for this pair, is taken
	var genuine: Dictionary = a["mw"].hear(String(b["id"]), JSON.parse_string(JSON.stringify(fig_b2)), 61300)
	check(bool(genuine["ok"]) and a["mw"].result_of(b["id"]) == {"sun_figure_distance": _expected(figs[0], figs[1])[0], "sun_line_distance": _expected(figs[0], figs[1])[1]},
		"figure signature: the genuine figure, after all the refusals, is still taken and gives the rule's two numbers")
	# and once taken, the same genuine figure is a replay: it changes nothing
	var again_figure: Dictionary = a["mw"].hear(String(b["id"]), JSON.parse_string(JSON.stringify(fig_b2)), 61400)
	check(not bool(again_figure["ok"]) and (again_figure["kept"] as Dictionary).is_empty() and a["mw"].standing(b["id"], 61400) == {"mine": false, "theirs": false},
		"figure signature: the genuine figure heard again is refused")


## The rule handed in as a script (hand_ins.gd: MatchWish.rule_script), not as a callable.
func _test_rule_script_hand_in(figs: Array) -> void:
	_reset()
	check(MW.rule_script == null, "hand-in: the rule script is null until the shell sets it")
	var a: Dictionary = _bare_phone(0, figs[0])
	var b: Dictionary = _bare_phone(1, figs[1])
	_both_tap(a, b, 1000)
	check(a["mw"].result_of(b["id"]).is_empty() and b["mw"].result_of(a["id"]).is_empty(), "hand-in: with no rule handed in, in either way, nothing is kept")
	MW.rule_script = BM
	_reset()
	var a2: Dictionary = _bare_phone(0, figs[0])
	var b2: Dictionary = _bare_phone(1, figs[1])
	_both_tap(a2, b2, 1000)
	var expected: Array = _expected(figs[0], figs[1])
	check(_numbers(a2, b2["id"]) == expected and _numbers(b2, a2["id"]) == expected, "hand-in: with the rule script set and no callable, both phones keep the rule's two numbers")
	MW.rule_script = null
	check(MW.rule_script == null, "hand-in: the static is put back")


## A phone with no rule callable at all (the rule, if any, is the static script's).
func _bare_phone(key_index: int, figure: Variant) -> Dictionary:
	var p: Dictionary = {"figure": figure}
	var k: CryptoKey = Keys.key(key_index)
	p["key"] = k
	p["id"] = Ledger.hexy_id(k)
	p["mw"] = MW.new(k, Callable(), func() -> Variant: return p["figure"])
	phones[p["id"]] = p
	return p


func _test_source() -> void:
	var text: String = FileAccess.get_file_as_string(SRC)
	check(text != "" and not text.contains("res://scripts/logic/q6"), "source: the file loads nothing from the q6 folder")
	check(not text.contains("res://scripts/integration") and not text.contains("res://ui"), "source: nor the shell nor the ui")
	var clockless: bool = true
	for call: String in ["Time.", "OS.", "Clock", "randi", "randf", "FileAccess", "DirAccess", "await", "Timer"]:
		if text.contains(call):
			clockless = false
	check(clockless, "source: no system time, no clock, no file, no timer, no randomness but the key's own and the nonce")
